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
pip install "psycopg[binary]" > /dev/null

# 修改安装脚本
cd "$PROFILE_DIR"
[ -f install.sh.orig ] || cp install.sh install.sh.orig
sed -i -E '/pip/ s/ --user( |$)/\1/g' install.sh
diff install.sh.orig install.sh || true    # 应该只有 pip 那一行有变化

# 删除已安装的测试
phoronix-test-suite remove-installed-test ${testname}
rm -rf /data/pts/${testname}*

# 安装
phoronix-test-suite install ${testname} 》>> ${PTS_RESULT_DIR}/${testname}.txt
mkdir -p $INSTALL_DIR/.local/bin/
cp $VENV/bin/vectordbbench $INSTALL_DIR/.local/bin/
# 修改运行脚本：createdb/createuser 已存在时跳过
cd "$INSTALL_DIR"
cp -n pgvector pgvector.orig
sed -i -e 's|^pg_/bin/createdb vectordbbench.*|pg_/bin/createdb vectordbbench 2>/dev/null \|\| true|' \
       -e 's|^pg_/bin/createuser postgresuser.*|pg_/bin/createuser postgresuser -d -s --no-password 2>/dev/null \|\| true|' pgvector
grep -n -E "createdb|createuser" pgvector    # 两行末尾都应有 || true

# 执行基准测试
phoronix-test-suite batch-benchmark ${testname} > ${PTS_RESULT_DIR}/${testname}.txt

# 退出python 3.11 虚拟环境
deactivate