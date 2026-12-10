#!/bin/sh
# =============================================================================
# pts/mariadb install.sh —— 150GB 数据 + 物理快照复用版
#
# 和官方 pts/mariadb-1.2.0 的区别：
#   1. 数据量：--tables=64 --table-size=10000000（约 150 GB）
#   2. 只在安装时 prepare 一次，关库后复制一份黄金副本 .data.golden
#      （删除了 mariadb-dump / 每次 DROP + 导入 SQL 的逻辑）
#   3. 运行脚本每个组合开始前：关库 → 用黄金副本覆盖 .data → 启动 → 等待就绪
#      → drop_caches → sysbench run（--warmup-time=120 --time=600）
#   4. 用 cp --reflink=auto：xfs 开启 reflink 时秒级完成；否则为真实复制（需约 2 倍磁盘空间）
#
# 可调参数（下面 3 个变量）：数据量、运行时长、buffer pool 大小
# 建议复制成本地 profile（如 local/mariadb-150g）后再改，避免被官方版本覆盖
# =============================================================================

# SB_TABLES=16            # sysbench 表数量
# SB_TABLE_SIZE=1000000     # 每张表行数（64 × 1000 万 ≈ 150 GB）
# SB_WARMUP=60             # 预热时长（秒，不计入结果）
# SB_TIME=120             # 正式测试时长（秒）
SB_TABLES=64               # sysbench 表数量
SB_TABLE_SIZE=10000000     # 每张表行数（64 × 1000 万 ≈ 150 GB）
# SB_WARMUP=120              # 预热时长（秒，不计入结果），sysbench 1.0.20 不生效
SB_TIME=600                # 正式测试时长（秒）

rm -rf mariadb_
tar -xf mariadb-12.3.0.tar.gz
mkdir ~/mariadb_
cd mariadb-12.3.0/BUILD/
cmake -DCMAKE_INSTALL_PREFIX=$HOME/mariadb_ -DCMAKE_BUILD_TYPE=Release -DWITHOUT_ROCKSDB=1 .. > /dev/null
if [ "$OS_TYPE" = "BSD" ]
then
	gmake -j $NUM_CPU_CORES > /dev/null
else
	make -j $NUM_CPU_CORES  > /dev/null
fi
export PATH=$HOME/mariadb_/bin/:$HOME/mariadb-12.3.0/BUILD/extra/:$PATH
make install  > /dev/null
echo $? > ~/install-exit-status

cd ~/mariadb_
mkdir .data
chmod -R 777 .data
DBUSER=`basename $DEBUG_REAL_HOME`
RAM8P="$(($SYS_MEMORY * 75 / 100))"         # buffer pool = 内存 75%；想加大磁盘压力可改成固定值，如 RAM8P=32768
if [ "$(whoami)" = "root" ] ; then
    USER_OPT="--user=root"
else
    USER_OPT=""
fi
# MYSQLD_OPTS="--no-defaults --innodb-log-file-size=1G --innodb-buffer-pool-size=${RAM8P}M --query-cache-size=64M --max_connections=8200 --max-heap-table-size=512M --tmp-table-size=2G $USER_OPT --datadir=$HOME/mariadb_/.data"
# 20261210: 根据 150G 数据量进行优化
MYSQLD_OPTS="--no-defaults --innodb-buffer-pool-size=${RAM8P}M --innodb-log-file-size=8G --innodb-log-buffer-size=256M --innodb-flush-method=O_DIRECT --innodb-io-capacity=10000 --innodb-io-capacity-max=20000 --query-cache-type=0 --query-cache-size=0 --max_connections=8200 --max-prepared-stmt-count=1048576 --max-heap-table-size=512M --tmp-table-size=2G $USER_OPT --datadir=$HOME/mariadb_/.data"

./scripts/mariadb-install-db --no-defaults --user=$DBUSER --innodb-log-file-size=1G --innodb-buffer-pool-size=${RAM8P}M --query-cache-size=64M --max-heap-table-size=512M --tmp-table-size=2G --basedir=$HOME/mariadb_ --ldata=$HOME/mariadb_/.data
./bin/mariadbd-safe $MYSQLD_OPTS &
sleep 5
./bin/mariadb-admin -u $DBUSER password 'phoronix'
sleep 1
echo "DROP DATABASE IF EXISTS sbtest;" | ./bin/mariadb -h localhost -u $DBUSER -pphoronix --comments
echo "CREATE DATABASE sbtest;" | ./bin/mariadb -h localhost -u $DBUSER -pphoronix --comments

# ---- 只 prepare 一次（150GB，按 vCPU 数并行建表）----
sysbench oltp_common --threads=$NUM_CPU_CORES --rand-type=uniform --db-driver=mysql --mysql-db=sbtest \
  --mysql-host=localhost --mysql-port=3306 --mysql-user=$DBUSER --mysql-socket=/tmp/mysql.sock \
  --mysql-password=phoronix prepare --tables=$SB_TABLES --table-size=$SB_TABLE_SIZE
echo $? > ~/install-exit-status

# ---- 正常关库，生成黄金副本 ----
./bin/mariadb-admin -u $DBUSER -pphoronix shutdown
for i in $(seq 120); do pgrep -f "mariadbd.*$HOME/mariadb_" > /dev/null || break; sleep 1; done
rm -rf .data.golden
cp -a --reflink=auto .data .data.golden || echo 1 > ~/install-exit-status
cd ~

# ---- 生成运行脚本 ----
# 不带引号的 heredoc：$HOME / $DBUSER / $MYSQLD_OPTS / $SB_* 在安装时展开写入；
# 带反斜杠的 \$1 \$2 \$LOG_FILE \$(...) 留到运行时取值
cat > mariadb-ec2 <<EOF
#!/bin/sh
cd $HOME/mariadb_
# 1. 关掉可能在运行的实例
./bin/mariadb-admin -u $DBUSER -pphoronix shutdown > /dev/null 2>&1
for i in \$(seq 60); do pgrep -f "mariadbd.*$HOME/mariadb_" > /dev/null || break; sleep 1; done
pkill -f "mariadbd.*$HOME/mariadb_" > /dev/null 2>&1; sleep 2

# 2. 用黄金副本恢复数据（每个组合起点一致）
rm -rf .data && cp -a --reflink=auto .data.golden .data

# 3. 启动并等待就绪
./bin/mariadbd-safe $MYSQLD_OPTS > /dev/null 2>&1 &
for i in \$(seq 180); do ./bin/mariadb-admin -u $DBUSER -pphoronix ping > /dev/null 2>&1 && break; sleep 1; done

# 4. 冷缓存开始（需要 root）
sync; [ "\$(id -u)" -eq 0 ] && echo 3 > /proc/sys/vm/drop_caches

# 5. 运行测试:--warmup-time=$SB_WARMUP 无效参数
sysbench \$1 --threads=\$2 --time=$SB_TIME --rand-type=uniform --db-driver=mysql \\
  --mysql-db=sbtest --mysql-host=localhost --mysql-user=$DBUSER --mysql-password=phoronix \\
  --mysql-socket=/tmp/mysql.sock run --tables=$SB_TABLES --table-size=$SB_TABLE_SIZE > \$LOG_FILE 2>&1
echo \$? > ~/test-exit-status

# 6. 关库，释放内存给下一个组合
./bin/mariadb-admin -u $DBUSER -pphoronix shutdown > /dev/null 2>&1
EOF
chmod +x mariadb-ec2
