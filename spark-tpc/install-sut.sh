#!/bin/bash
# =============================================================================
# spark-tpc-bench.sh — 单机 Spark TPC-DS / TPC-H 一键基准测试（不依赖 Phoronix）
#
# 适用：全新 Amazon Linux 2023 EC2 实例（x86_64 / aarch64 均可），root 运行
# 流程：依赖安装 → 存储准备(实例存储 NVMe 自动 RAID0) → Spark/工具安装 →
#       并行数据生成 → 转 Parquet → 查询运行 → 结果汇总
#
# 用法示例：
#   ./spark-tpc-bench.sh -b all   -s 100             # TPC-DS + TPC-H，SF=100，每条查询跑 3 次
#   ./spark-tpc-bench.sh -b tpcds -s 1000 -i 1       # 只跑 TPC-DS，SF=1000，每条 1 次
#   ./spark-tpc-bench.sh -b tpch  -s 100 -G          # 复用已生成的 Parquet，只跑查询
#   ./spark-tpc-bench.sh -b tpcds -s 100 -q q3,q14a,q64
#   ./spark-tpc-bench.sh -b tpcds -s 500 -T 1          # dool 每 1 秒采样（默认 5 秒）
# 建议放在 screen 里运行：screen -R ttt -L，然后执行 ./spark-tpc-bench.sh -b tpcds -s 500
# =============================================================================
set -euo pipefail

usage() { cat <<EOF
用法: $0 -s <SF> [选项]
  -b  基准：tpcds | tpch | all（默认 all）
  -s  Scale Factor，例如 10 / 100 / 1000（默认 100）
  -i  每条查询运行次数，结果取中位数（默认 3）
  -q  只跑指定查询，逗号分隔，例如 q1,q5,q14a
  -d  数据根目录（默认：检测到实例存储 NVMe 时自动 RAID0 并挂载到 /data，否则用根盘 /data）
  -k  保留原始文本数据（默认转成 Parquet 后删除，节省空间）
  -G  跳过数据生成和加载，复用已有的 Parquet
  -C  每次查询前执行 drop_caches（冷缓存测试）
  -F  磁盘空间不足时仍然继续（不推荐）
  -T  dool 采样间隔，秒（默认 5）
  -h  帮助
EOF
exit 1; }

BENCH=all; SF=100; ITER=3; QUERIES=""; DATA_ROOT=""; KEEP_RAW=0; SKIP_GEN=0; DROP_CACHE=0; FORCE=0; DOOL_INTERVAL=5
while getopts "b:s:i:q:d:kGCFT:h" o; do
  case $o in
    b) BENCH=$OPTARG ;; s) SF=$OPTARG ;; i) ITER=$OPTARG ;; q) QUERIES=$OPTARG ;;
    d) DATA_ROOT=$OPTARG ;; k) KEEP_RAW=1 ;; G) SKIP_GEN=1 ;; C) DROP_CACHE=1 ;; F) FORCE=1 ;; T) DOOL_INTERVAL=$OPTARG ;;
    *) usage ;;
  esac
done
[ "$(id -u)" -eq 0 ] || { echo "请用 root 运行" >&2; exit 1; }
case $BENCH in tpcds) BENCHES="tpcds" ;; tpch) BENCHES="tpch" ;; all) BENCHES="tpcds tpch" ;; *) usage ;; esac
[[ "$SF" =~ ^[0-9]+$ ]] || { echo "SF 必须是正整数" >&2; exit 1; }
[[ "$DOOL_INTERVAL" =~ ^[0-9]+$ ]] && [ "$DOOL_INTERVAL" -ge 1 ] || { echo "-T 必须是正整数（秒）" >&2; exit 1; }

# ----------------------------- 固定参数 -------------------------------------
SPARK_VER=3.5.3
SPARK_URL=https://archive.apache.org/dist/spark/spark-${SPARK_VER}/spark-${SPARK_VER}-bin-hadoop3.tgz
SPARK_HOME=/opt/spark-${SPARK_VER}
TOOLS=/opt/tpc-tools
LOG=/var/log/spark-tpc-bench.log
NPROC=$(nproc)
PAR=$(( NPROC < 2 ? 2 : NPROC ))                 # 数据生成并行度 = vCPU 数
MEM_GB=$(awk '/MemTotal/{print int($2/1024/1024)}' /proc/meminfo)

log() { echo "[$(date '+%F %T')] $*" | tee -a "$LOG"; }
die() { log "ERROR: $*"; exit 1; }
imds() {
  local tk; tk=$(curl -s -m 2 -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 60" || true)
  curl -s -m 2 -H "X-aws-ec2-metadata-token: $tk" "http://169.254.169.254/latest/meta-data/$1" || echo unknown
}
ITYPE=$(imds instance-type)

# ----------------------------- 1. 依赖 --------------------------------------
install_deps() {
  log "安装依赖包"
  # 注意：AL2023 自带 curl-minimal，不能再装 curl（会冲突）；wget 同理按需安装
  dnf install -y -q java-17-amazon-corretto-devel python3 git gcc make flex bison \
      mdadm xfsprogs tar wget bc numactl util-linux > /dev/null
  dnf install -y -q byacc > /dev/null 2>&1 || true
  dnf install -y -q python3-pip awscli-2 > /dev/null 2>&1 || dnf install -y -q python3-pip > /dev/null
  command -v dool > /dev/null || pip3 install -q dool > /dev/null 2>&1 || die "dool 安装失败"
  command -v aws  > /dev/null || log "WARN: 没有 aws CLI，最后无法上传 S3"
  export JAVA_HOME=$(dirname "$(dirname "$(readlink -f "$(command -v java)")")")
}

# ----------------------------- 2. 存储 --------------------------------------
setup_storage() {
  if [ -n "$DATA_ROOT" ]; then mkdir -p "$DATA_ROOT"; return; fi
  DATA_ROOT=/data
  if mountpoint -q /data; then log "/data 已挂载，直接使用"; return; fi
  mapfile -t DEVS < <(lsblk -dpno NAME,MODEL | awk '/Instance Storage/{print $1}')
  if [ ${#DEVS[@]} -eq 0 ]; then
    log "未发现实例存储 NVMe，使用根盘上的 /data"; mkdir -p /data; return
  fi
  local dev
  if [ ${#DEVS[@]} -eq 1 ]; then dev=${DEVS[0]}
  else
    log "发现 ${#DEVS[@]} 块实例存储 NVMe，创建 RAID0：${DEVS[*]}"
    mdadm --create /dev/md0 --level=0 --raid-devices=${#DEVS[@]} "${DEVS[@]}" --force --run > /dev/null
    dev=/dev/md0
  fi
  mkfs.xfs -f -q "$dev"; mkdir -p /data; mount -o noatime "$dev" /data
  log "已挂载 $dev 到 /data（xfs, noatime）"
}

check_space() {
  # 估算峰值：原始文本 ≈1.1×SF GB，Parquet ≈0.4×SF GB，shuffle/spill ≈0.5×SF GB（每个基准）
  local nb need avail
  nb=$(echo $BENCHES | wc -w)
  need=$(( SF * 2 * nb + 20 ))
  [ "$SKIP_GEN" -eq 1 ] && need=$(( SF * nb / 2 + 20 ))
  avail=$(df --output=avail -BG "$DATA_ROOT" | tail -1 | tr -dc '0-9')
  log "磁盘：$DATA_ROOT 可用 ${avail}G，预计峰值需要约 ${need}G"
  if [ "$avail" -lt "$need" ]; then
    [ "$FORCE" -eq 1 ] && log "WARN: 空间可能不足，因 -F 继续" || die "磁盘空间不足（可用 ${avail}G < 需要约 ${need}G），请减小 SF 或换更大实例；确认要继续请加 -F"
  fi
}

# ----------------------------- 3. Spark 与工具 -------------------------------
# Spark 安装包：优先用 awscli 从 S3 software/ 目录下载；S3 没有时才从 Apache 下载，并自动传一份到 S3
SPARK_S3_CACHE=s3://ec2-core-benchmark-ericyq/software/spark-${SPARK_VER}-bin-hadoop3.tgz
install_spark() {
  [ -x "$SPARK_HOME/bin/spark-submit" ] && return
  local tgz=/tmp/spark-${SPARK_VER}.tgz from=""
  log "下载并安装 Spark ${SPARK_VER}"
  # 1) S3 缓存
  command -v aws > /dev/null || { dnf install -y -q awscli-2 > /dev/null 2>&1 || true; }
  if command -v aws > /dev/null && aws s3 cp --only-show-errors "$SPARK_S3_CACHE" "$tgz"; then
    from=s3
    log "已从 $SPARK_S3_CACHE 下载 Spark 安装包"
  else
    # 2) Apache CDN → 3) archive.apache.org（最慢，兜底）；每个源 3 分钟超时，失败换下一个
    for url in "https://dlcdn.apache.org/spark/spark-${SPARK_VER}/spark-${SPARK_VER}-bin-hadoop3.tgz" \
               "https://downloads.apache.org/spark/spark-${SPARK_VER}/spark-${SPARK_VER}-bin-hadoop3.tgz" \
               "$SPARK_URL"; do
      log "尝试下载：$url"
      if curl -fL --connect-timeout 10 --max-time 1800 --speed-limit 1048576 --speed-time 180 -s -o "$tgz" "$url"; then
        from=$url; break
      fi
      log "WARN: 下载失败或速度低于 1MB/s 超过 3 分钟，换下一个源"
    done
  fi
  [ -n "$from" ] || die "Spark 下载失败"
  tar tzf "$tgz" > /dev/null 2>&1 || die "Spark 安装包损坏：$tgz"
  tar xzf "$tgz" -C /opt && mv /opt/spark-${SPARK_VER}-bin-hadoop3 "$SPARK_HOME"
  # 不是从 S3 拿的，就传一份到 S3，后面的实例直接用缓存
  if [ "$from" != s3 ] && command -v aws > /dev/null; then
    aws s3 cp --only-show-errors "$tgz" "$SPARK_S3_CACHE" && log "已缓存 Spark 安装包到 $SPARK_S3_CACHE" || true
  fi
  rm -f "$tgz"
  log "Spark 安装完成（来源：$from）"
}

install_tools() {
  mkdir -p "$TOOLS"
  # 老式 K&R C 源码：用 gnu89 + -fcommon 编译，兼容新版 GCC
  local cc="gcc -std=gnu89 -fcommon -O2 -Wno-implicit-int -Wno-implicit-function-declaration -Wno-error"
  local yacc="yacc"; command -v yacc > /dev/null || yacc="bison -y"

  if [ ! -x "$TOOLS/tpcds-kit/tools/dsdgen" ]; then
    log "编译 TPC-DS dsdgen"
    rm -rf "$TOOLS/tpcds-kit"
    git clone -q --depth 1 https://github.com/databricks/tpcds-kit.git "$TOOLS/tpcds-kit"
    make -s -C "$TOOLS/tpcds-kit/tools" OS=LINUX CC="$cc" YACC="$yacc" -j"$NPROC" > /dev/null 2>&1 \
      || make -C "$TOOLS/tpcds-kit/tools" OS=LINUX CC="$cc" YACC="$yacc" || die "dsdgen 编译失败"
  fi
  if [ ! -x "$TOOLS/tpch-kit/dbgen/dbgen" ]; then
    log "编译 TPC-H dbgen"
    rm -rf "$TOOLS/tpch-kit"
    git clone -q --depth 1 https://github.com/gregrahn/tpch-kit.git "$TOOLS/tpch-kit"
    make -s -C "$TOOLS/tpch-kit/dbgen" MACHINE=LINUX DATABASE=POSTGRESQL CC="$cc" -j"$NPROC" > /dev/null 2>&1 \
      || make -C "$TOOLS/tpch-kit/dbgen" MACHINE=LINUX DATABASE=POSTGRESQL CC="$cc" || die "dbgen 编译失败"
  fi
  # 查询语句：使用 Apache Spark 源码仓库自带的 TPC-DS(v1.4, 103 条) / TPC-H(22 条) 查询
  if [ ! -d "$TOOLS/spark-src/sql/core/src/test/resources/tpch" ]; then
    log "获取 Spark 仓库中的 TPC-DS / TPC-H 查询"
    rm -rf "$TOOLS/spark-src"
    git clone -q --depth 1 --filter=blob:none --sparse -b v${SPARK_VER} https://github.com/apache/spark.git "$TOOLS/spark-src"
    git -C "$TOOLS/spark-src" sparse-checkout set sql/core/src/test/resources/tpcds sql/core/src/test/resources/tpch
  fi
}

# ----------------------------- 4. 数据生成（并行） ---------------------------
gen_tpcds() {
  local raw=$1
  log "TPC-DS 生成数据：SF=$SF，并行 $PAR 个 dsdgen 进程 → $raw"
  cd "$TOOLS/tpcds-kit/tools"
  seq 1 "$PAR" | xargs -P "$PAR" -I{} ./dsdgen -SCALE "$SF" -PARALLEL "$PAR" -CHILD {} \
      -DIR "$raw" -FORCE Y -TERMINATE N -QUIET Y > /dev/null
}

gen_tpch() {
  local raw=$1
  log "TPC-H 生成数据：SF=$SF，并行 $PAR 个 dbgen 进程 → $raw"
  cd "$TOOLS/tpch-kit/dbgen"
  export DSS_PATH=$raw DSS_CONFIG=$TOOLS/tpch-kit/dbgen
  ./dbgen -q -f -s "$SF" -T l > /dev/null                  # nation + region（不分片）
  # c=customer o=orders+lineitem p=part+partsupp s=supplier，所有分片放进同一个进程池
  for t in c o p s; do for i in $(seq 1 "$PAR"); do echo "$t $i"; done; done \
    | xargs -P "$PAR" -n 2 sh -c './dbgen -q -f -s '"$SF"' -C '"$PAR"' -S "$1" -T "$0" > /dev/null'
}

# ----------------------------- 5. PySpark 程序 ------------------------------
write_runner() {
  cat > "$TOOLS/spark_tpc.py" <<'PYEOF'
import sys, os, re, glob, time, json, math, statistics, gc
from pyspark.sql import SparkSession

mode, bench, sf = sys.argv[1], sys.argv[2], int(sys.argv[3])
cfg = json.loads(sys.argv[4])
spark = SparkSession.builder.appName(f"{bench}-sf{sf}-{mode}").getOrCreate()
spark.sparkContext.setLogLevel("ERROR")
pq_root = cfg["parquet"]

def free_shuffle():
    # 主动释放上一轮查询的 shuffle 文件（不计入查询耗时）。
    # Spark 只有在 driver GC 回收掉对应对象后才删 shuffle 文件；driver 堆很大时 GC 很少发生，
    # 多条查询的 shuffle 会在 spark.local.dir 里一直累积，可能把磁盘写满（2026-12-23 TPC-H SF500：
    # r7i/r8a/r8i.8xlarge 因 No space left on device 失败）。
    # 先回收 Python 端的 DataFrame 引用，再触发 JVM GC；配合 spark.cleaner.referenceTracking.blocking=true，
    # ContextCleaner 会逐个同步删除，稍等片刻让清理线程处理完。
    gc.collect()
    spark.sparkContext._jvm.System.gc()
    time.sleep(3)

def split_top(s):
    parts, depth, cur = [], 0, ""
    for ch in s:
        if ch == "(": depth += 1
        elif ch == ")": depth -= 1
        if ch == "," and depth == 0:
            parts.append(cur); cur = ""
        else:
            cur += ch
    parts.append(cur)
    return parts

def map_type(t):
    t = re.sub(r"\s+", "", t.lower())
    if t.startswith(("char", "varchar")): return "STRING"
    if t.startswith(("decimal", "numeric")): return t.replace("numeric", "decimal").upper()
    if t in ("integer", "int", "identifier", "bigint"): return "BIGINT"   # SF 大时主键会超过 INT 范围
    if t == "date": return "DATE"
    return "STRING"

def parse_ddl(path):
    txt = open(path).read()
    tables = {}
    for m in re.finditer(r"create\s+table\s+(\w+)\s*\((.*?)\)\s*;", txt, re.S | re.I):
        cols = []
        for p in split_top(m.group(2)):
            p = p.strip()
            if not p or p.lower().startswith(("primary", "foreign", "constraint", "unique", "key")):
                continue
            cm = re.match(r"(\w+)\s+(\w+(\s*\([^)]*\))?)", p)
            if cm: cols.append((cm.group(1).lower(), map_type(cm.group(2))))
        tables[m.group(1).lower()] = cols
    return tables

if mode == "load":
    tables = parse_ddl(cfg["ddl"])
    trailing = bench == "tpch"            # dbgen 每行末尾多一个 '|'
    stat = {}
    for t, cols in tables.items():
        pat = f"{cfg['raw']}/{t}_[0-9]*.dat" if bench == "tpcds" else f"{cfg['raw']}/{t}.tbl*"
        if not glob.glob(pat):
            print(f"[WARN] {t}: 没有数据文件 {pat}", flush=True); continue
        schema = ", ".join(f"`{c}` {ty}" for c, ty in cols) + (", `_trail` STRING" if trailing else "")
        t0 = time.time()
        df = spark.read.csv(pat, sep="|", schema=schema, header=False, dateFormat="yyyy-MM-dd")
        df.select([c for c, _ in cols]).write.mode("overwrite").parquet(f"{pq_root}/{t}")
        stat[t] = round(time.time() - t0, 1)
        print(f"[load] {t:<24s} {stat[t]:>8.1f}s", flush=True)
    json.dump(stat, open(f"{pq_root}/_load_time.json", "w"), indent=1)
    open(f"{pq_root}/_DONE", "w").write("ok")

elif mode == "run":
    for t in sorted(os.listdir(pq_root)):
        if not t.startswith("_"):
            spark.read.parquet(f"{pq_root}/{t}").createOrReplaceTempView(t)
    qdir, iters, drop = cfg["qdir"], int(cfg["iter"]), cfg["drop"] == "1"
    natural = lambda s: [int(x) if x.isdigit() else x for x in re.split(r"(\d+)", s)]
    allq = sorted([f[:-4] for f in os.listdir(qdir) if f.endswith(".sql")], key=natural)
    sel = [q.strip() for q in cfg["queries"].split(",") if q.strip()]
    qlist = [q for q in allq if (not sel or q in sel)]
    out_csv = open(cfg["csv"], "w")
    # 每次运行的精确起止时间（epoch 秒，含小数），用于和 dool 采样对齐、给查询分类（计算密集 / IO 密集）
    runs_csv = open(cfg["runs_csv"], "w"); runs_csv.write("query,run,start_epoch,end_epoch,seconds,status\n")
    out_csv.write("query,status,rows,start_time,end_time," + ",".join(f"run{i+1}_s" for i in range(iters)) + ",median_s\n")
    now = lambda: time.strftime("%Y-%m-%d %H:%M:%S")
    medians, failed = [], []
    for q in qlist:
        sql = open(f"{qdir}/{q}.sql").read().strip().rstrip(";")
        times, rows, status = [], 0, "ok"
        q_start = now()
        print(f"[{bench}] {q:<6s} START {q_start}", flush=True)
        for i in range(iters):
            if drop: os.system("sync; echo 3 > /proc/sys/vm/drop_caches")
            spark.sparkContext.setJobDescription(f"{bench} {q} run{i+1}")
            t0 = time.time()
            try:
                rows = len(spark.sql(sql).collect())
            except Exception as e:
                status = "FAIL:" + str(e).splitlines()[0][:150].replace(",", ";")
                runs_csv.write(f"{q},{i+1},{t0:.3f},{time.time():.3f},,FAIL\n"); runs_csv.flush()
                free_shuffle()
                break
            t1 = time.time(); times.append(t1 - t0)
            runs_csv.write(f"{q},{i+1},{t0:.3f},{t1:.3f},{t1 - t0:.3f},ok\n"); runs_csv.flush()
            free_shuffle()
        med = statistics.median(times) if status == "ok" else float("nan")
        if status == "ok": medians.append(med)
        else: failed.append(q)
        q_end = now()
        cells = [f"{x:.3f}" for x in times] + [""] * (iters - len(times))
        out_csv.write(f"{q},{status},{rows},{q_start},{q_end}," + ",".join(cells) + f",{med:.3f}\n"); out_csv.flush()
        print(f"[{bench}] {q:<6s} END   {q_end} {status[:4]:<4s} median={med:9.2f}s rows={rows}", flush=True)
    out_csv.close(); runs_csv.close()
    summ = {
        "bench": bench, "sf": sf, "queries_total": len(qlist), "queries_ok": len(medians),
        "failed": failed, "iterations": iters,
        "total_median_s": round(sum(medians), 2),
        "geomean_s": round(math.exp(sum(math.log(max(m, 1e-3)) for m in medians) / len(medians)), 3) if medians else None,
    }
    json.dump(summ, open(cfg["summary"], "w"), indent=1)
    print(json.dumps(summ, ensure_ascii=False), flush=True)
spark.stop()
PYEOF
}

# ----------------------------- 6. Spark 资源配置 -----------------------------
spark_submit() {
  # 单机 local 模式：只有一个 driver JVM，所有 vCPU 都给它
  # cgroup 上限 = 总内存 - 1G（至少 90%）；JVM 堆 = 上限的 70%
  # 剩下 30% 留给堆外内存（Netty/direct buffer、metaspace、线程栈、python 进程），
  # 否则 JVM 总占用会超过 cgroup 上限，被直接杀掉
  local mem_mb=$(awk '/MemTotal/{print int($2/1024)}' /proc/meminfo)
  local limit_mb=$(( mem_mb - 1024 )); [ "$limit_mb" -lt $(( mem_mb * 90 / 100 )) ] && limit_mb=$(( mem_mb * 90 / 100 ))
  local driver_mb=$(( limit_mb * 70 / 100 )); [ "$driver_mb" -lt 1536 ] && driver_mb=1536
  local shuffle_parts=$(( NPROC * 4 > SF ? NPROC * 4 : SF ))
  mkdir -p "$DATA_ROOT/spark-tmp"
  # 用 cgroup 限制内存：超限时只杀掉 Spark，不会把整机拖死
  systemd-run --scope --quiet -p MemoryMax=${limit_mb}M -p MemorySwapMax=0 \
  env JAVA_HOME="$JAVA_HOME" PYSPARK_PYTHON=python3 \
  "$SPARK_HOME/bin/spark-submit" \
    --master "local[$NPROC]" \
    --driver-memory "${driver_mb}m" \
    --conf spark.local.dir="$DATA_ROOT/spark-tmp" \
    --conf spark.driver.maxResultSize=4g \
    --conf spark.sql.shuffle.partitions="$shuffle_parts" \
    --conf spark.sql.adaptive.enabled=true \
    --conf spark.sql.adaptive.coalescePartitions.enabled=true \
    --conf spark.sql.adaptive.advisoryPartitionSizeInBytes=128m \
    --conf spark.sql.adaptive.skewJoin.enabled=true \
    --conf spark.sql.autoBroadcastJoinThreshold=32m \
    --conf spark.sql.broadcastTimeout=1200 \
    --conf spark.sql.files.maxPartitionBytes=256m \
    --conf spark.sql.parquet.compression.codec=snappy \
    --conf spark.serializer=org.apache.spark.serializer.KryoSerializer \
    --conf spark.ui.enabled=false \
    --conf spark.cleaner.referenceTracking.blocking=true \
    --conf spark.cleaner.referenceTracking.blocking.shuffle=true \
    --conf "spark.driver.extraJavaOptions=-XX:+UseG1GC -XX:+ParallelRefProcEnabled" \
    "$TOOLS/spark_tpc.py" "$@"
}

# ----------------------------- dool 监控 ------------------------------------
# --freespace 后必须跟挂载点（/），否则 dool 会把间隔数字当成挂载点，采样退回默认 1 秒、且没有磁盘空间列
# 标准采集命令：--bytes → 磁盘/网络单位为 bytes/s（2026-12-10 之前的结果为 bits/s，对比时需 ÷8）
DOOL_PID=""
dool_start() {   # $1 = 输出文件
  dool --nocolor --bytes --time --cpu --sys --mem --vm --net --net-packets --disk --io --disk-wait --top-cpu --top-io --freespace / "$DOOL_INTERVAL" > "$1" 2>&1 &
  DOOL_PID=$!
  log "dool 监控开始（每 ${DOOL_INTERVAL}s 采样）→ $1"
}
dool_stop() {
  [ -n "$DOOL_PID" ] && kill "$DOOL_PID" 2>/dev/null && wait "$DOOL_PID" 2>/dev/null || true
  DOOL_PID=""
}
trap 'dool_stop' EXIT

# ----------------------------- 打包上传 S3 -----------------------------------
S3_DEST=s3://ec2-core-benchmark-ericyq/result_spark-tpc/
package_upload() {
  local res=$1 ip name tgz
  ip=$(imds local-ipv4)
  name="${ITYPE}_spark-tpc_${ip}_${BENCH}_sf${SF}_$(date +%Y%m%d_%H%M%S)"
  cp -f "$LOG" "$res/" 2>/dev/null || true
  tgz="$DATA_ROOT/results/${name}.tar.gz"
  tar czf "$tgz" -C "$(dirname "$res")" "$(basename "$res")"
  log "结果已打包：$tgz（$(du -h "$tgz" | cut -f1)）"
  if command -v aws > /dev/null && aws s3 cp --only-show-errors "$tgz" "$S3_DEST"; then
    log "已上传到 ${S3_DEST}$(basename "$tgz")"
  else
    log "WARN: 上传 S3 失败（检查实例 IAM 角色是否有 s3:PutObject 权限），本地文件保留在 $tgz"
  fi
}

# ----------------------------- 主流程 ---------------------------------------
main() {
  log "===== 开始：bench=$BENCH SF=$SF iter=$ITER 实例=$ITYPE vCPU=$NPROC 内存=${MEM_GB}G ====="
  install_deps
  setup_storage
  check_space
  install_spark
  install_tools
  write_runner

  local ts res; ts=$(date +%Y%m%d_%H%M%S)
  res="$DATA_ROOT/results/${BENCH}_sf${SF}_${ITYPE}_${ts}"
  mkdir -p "$res"
  { echo "instance_type: $ITYPE"; echo "vcpu: $NPROC"; echo "mem_gb: $MEM_GB"; echo "sf: $SF"; echo "iterations: $ITER"
    echo "spark: $SPARK_VER"; java -version 2>&1 | head -1; uname -r; lscpu | grep -E "Model name|^CPU\(s\)|L2|L3"
    df -h "$DATA_ROOT" | tail -1; } > "$res/sysinfo.txt"
  : > "$res/timing.txt"

  for b in $BENCHES; do
    local raw="$DATA_ROOT/raw/${b}_sf${SF}" pq="$DATA_ROOT/parquet/${b}_sf${SF}" ddl qdir t0
    if [ "$b" = tpcds ]; then ddl=$TOOLS/tpcds-kit/tools/tpcds.sql; qdir=$TOOLS/spark-src/sql/core/src/test/resources/tpcds
    else ddl=$TOOLS/tpch-kit/dbgen/dss.ddl; qdir=$TOOLS/spark-src/sql/core/src/test/resources/tpch; fi

    if [ "$SKIP_GEN" -eq 0 ] && [ ! -f "$pq/_DONE" ]; then
      local load_start; load_start=$(date +%s)
      echo "$b load_start $(date '+%F %T')" | tee -a "$res/timing.txt"
      dool_start "$res/${b}_load-dool.txt"
      if [ ! -f "$raw/_DONE" ]; then
        rm -rf "$raw"; mkdir -p "$raw"; t0=$(date +%s)
        "gen_$b" "$raw"; touch "$raw/_DONE"
        echo "$b gen_seconds $(( $(date +%s) - t0 )) raw_size $(du -sh "$raw" | cut -f1)" | tee -a "$res/timing.txt"
      fi
      log "$b 转换为 Parquet"
      rm -rf "$pq"; mkdir -p "$pq"; t0=$(date +%s)
      spark_submit load "$b" "$SF" "{\"raw\":\"$raw\",\"parquet\":\"$pq\",\"ddl\":\"$ddl\"}" 2>&1 | tee -a "$LOG" | grep -E "^\[(load|WARN)\]" || true
      [ -f "$pq/_DONE" ] || die "$b 加载 Parquet 失败，详见 $LOG"
      echo "$b load_seconds $(( $(date +%s) - t0 )) parquet_size $(du -sh "$pq" | cut -f1)" | tee -a "$res/timing.txt"
      [ "$KEEP_RAW" -eq 0 ] && rm -rf "$raw" && log "已删除原始文本数据 $raw"
      dool_stop
      echo "$b load_end $(date '+%F %T') load_total_seconds $(( $(date +%s) - load_start ))（生成+转Parquet）" | tee -a "$res/timing.txt"
    fi
    [ -f "$pq/_DONE" ] || die "没有找到 $pq 的 Parquet 数据（去掉 -G 重新生成）"

    sync; echo 3 > /proc/sys/vm/drop_caches
    log "$b 开始运行查询（每条 $ITER 次）"
    echo "$b run_start $(date '+%F %T')" | tee -a "$res/timing.txt"
    dool_start "$res/${b}_run-dool.txt"
    t0=$(date +%s)
    spark_submit run "$b" "$SF" "{\"parquet\":\"$pq\",\"qdir\":\"$qdir\",\"iter\":\"$ITER\",\"drop\":\"$DROP_CACHE\",\"queries\":\"$QUERIES\",\"csv\":\"$res/${b}_queries.csv\",\"runs_csv\":\"$res/${b}_runs.csv\",\"summary\":\"$res/${b}_summary.json\"}" \
      2>&1 | tee -a "$LOG" | grep -E "^\[$b\]|^\{" || true
    dool_stop
    echo "$b run_end $(date '+%F %T') run_seconds $(( $(date +%s) - t0 ))" | tee -a "$res/timing.txt"
  done

  # ----------------------------- 结果汇总 -----------------------------------
  {
    echo "================ Spark TPC Benchmark 汇总 ================"
    cat "$res/sysinfo.txt"; echo
    echo "---- 耗时（秒）----"; cat "$res/timing.txt"; echo
    for b in $BENCHES; do
      [ -f "$res/${b}_summary.json" ] || { echo "$b: 没有结果"; continue; }
      python3 - "$res/${b}_summary.json" <<'EOF'
import json, sys
s = json.load(open(sys.argv[1]))
print(f"[{s['bench'].upper()} SF={s['sf']}] 成功 {s['queries_ok']}/{s['queries_total']}  "
      f"中位数总耗时 {s['total_median_s']}s  几何平均 {s['geomean_s']}s  失败: {','.join(s['failed']) or '无'}")
EOF
    done
  } | tee "$res/SUMMARY.txt"
  package_upload "$res"
  log "全部完成，结果目录：$res"
}

main "$@"