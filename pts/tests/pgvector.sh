#!/bin/bash

source /root/.bashrc
SCRIPT_FILE=$(basename "${BASH_SOURCE[0]}")   # 完整脚本名称 testname.sh
testname=${SCRIPT_FILE%.*}                    # 文件名 testname，不包含扩展名 sh

################################################################################################
# 进入 python 3.11虚拟环境
source "$VENV/bin/activate"
pip install "psycopg[binary]"
phoronix-test-suite info pts/pgvector-1.0.0 

# 修改安装脚本
PROFILE_DIR=/var/lib/phoronix-test-suite/test-profiles/pts/pgvector-1.0.0
INSTALL_DIR=/data/pts/pgvector-1.0.0
cd "$PROFILE_DIR"
[ -f install.sh.orig ] || cp install.sh install.sh.orig
sed -i -E '/pip/ s/ --user( |$)/\1/g' install.sh
diff install.sh.orig install.sh || true    # 应该只有 pip 那一行有变化

# 删除已安装的测试
phoronix-test-suite remove-installed-test ${testname}
rm -rf /data/pts/${testname}*

# 安装
phoronix-test-suite install pts/pgvector-1.0.0
mkdir -p $INSTALL_DIR/.local/bin/
cp $VENV/bin/vectordbbench $INSTALL_DIR/.local/bin/
# 修改运行脚本：createdb/createuser 已存在时跳过
cd "$INSTALL_DIR"
cp -n pgvector pgvector.orig
sed -i -e 's|^pg_/bin/createdb vectordbbench.*|pg_/bin/createdb vectordbbench 2>/dev/null \|\| true|' \
       -e 's|^pg_/bin/createuser postgresuser.*|pg_/bin/createuser postgresuser -d -s --no-password 2>/dev/null \|\| true|' pgvector
grep -n -E "createdb|createuser" pgvector    # 两行末尾都应有 || true

# 启动一个监控
DOOL_FILE="${PTS_RESULT_DIR}/${testname}-dool.txt"
dool --cpu --sys --mem --net --net-packets --disk --io --proc-count --time --bits 60 > ${DOOL_FILE} 2>&1 &
DOOL_PID=$!

# 执行基准测试
phoronix-test-suite batch-benchmark ${testname} > ${PTS_RESULT_DIR}/${testname}.txt

# 保存结果 URL
echo "${testname}:" >> ${DATA_DIR}/test-report-url-summary.txt
phoronix-test-suite info ${testname} | grep "Description: "  >> ${DATA_DIR}/test-report-url-summary.txt
grep "Results Uploaded To" ${PTS_RESULT_DIR}/${testname}.txt >> ${DATA_DIR}/test-report-url-summary.txt

# 停止监控
kill -9 ${DOOL_PID}

# 退出python 3.11 虚拟环境
deactivate