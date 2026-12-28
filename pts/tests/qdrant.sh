#!/bin/bash

source /root/.bashrc
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)   ## .../pts/tests 目录
SCRIPT_FILE=$(basename "${BASH_SOURCE[0]}")             # 完整脚本名称 testname.sh
testname=${SCRIPT_FILE%.*}                       # 文件名 testname，不包含扩展名 sh
ver=$(phoronix-test-suite info ${testname} | awk '/Profile Version:/{print $NF; exit}')
# 设置路径
PROFILE_DIR=/var/lib/phoronix-test-suite/test-profiles/pts/${testname}-${ver}
INSTALL_DIR=/data/pts/${testname}-${ver}

################################################################################################
# 进入 python 3.11虚拟环境
source "$VENV/bin/activate"

# 修改安装脚本
cd "$PROFILE_DIR"
# 1. 下载 musl 的静态编译版本（downloads.xml 文件中 aarch64 文件没问题，x86_64 有问题）
[ -f downloads.xml.orig ] || cp downloads.xml downloads.xml.orig 
sed -i 's/gnu/musl/g' downloads.xml
diff downloads.xml.orig downloads.xml || true
# 2. 安装脚本
[ -f install.sh.orig ] || cp install.sh install.sh.orig       # 只在第一次备份原始脚本
sed -i -e 's/ --user//g' \
       -e 's#/usr/bin/python3#python3#g' \
       -e 's#/usr/bin/pip3#pip3#g' \
       -e 's#\$HOME/\.local/bin/##g' \
       -e 's#~/\.local/bin/##g' \
       -e 's/gnu/musl/g' install.sh
echo "---- 修改内容 ----"
diff install.sh.orig install.sh || true

# 删除已安装的测试
phoronix-test-suite remove-installed-test ${testname}
rm -rf /data/pts/${testname}*

# 安装
phoronix-test-suite install ${testname} > ${PTS_RESULT_DIR}/${testname}.txt

# 修改测试脚本
INSTALL_DIR=/data/pts/qdrant-1.0.0
cd "$INSTALL_DIR"
cp -n qdrant qdrant.orig
head -1 qdrant.orig > qdrant
cat >> qdrant << 'EOF'
# 清掉上一轮残留的进程和数据
pkill -f qdrant-bin 2>/dev/null
while pgrep -f qdrant-bin >/dev/null; do sleep 1; done
rm -rf ./storage ./snapshots

./qdrant-bin --disable-telemetry &
QDRANT_PID=$!
# 等 Qdrant 就绪，最多 120 秒
for i in $(seq 1 120); do
  curl -sf http://localhost:6333/readyz >/dev/null && break
  sleep 1
done

vectordbbench qdrantlocal --load-concurrency 1 $@ > $LOG_FILE

# 停止并等进程真正退出
kill $QDRANT_PID
wait $QDRANT_PID 2>/dev/null
rm -rf ./storage ./snapshots
EOF
chmod +x qdrant
# cat qdrant

# 执行基准测试
phoronix-test-suite batch-benchmark ${testname} >> ${PTS_RESULT_DIR}/${testname}.txt

# 退出python 3.11 虚拟环境
deactivate
