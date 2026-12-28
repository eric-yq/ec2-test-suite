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

# 删除已安装的测试
phoronix-test-suite remove-installed-test ${testname}
rm -rf /data/pts/${testname}*

# 修改安装和测试脚本
phoronix-test-suite download-test-files ${testname}
cd "$PROFILE_DIR"
sed -i.bak "s/--user//g" install.sh
phoronix-test-suite install ${testname} > ${PTS_RESULT_DIR}/${testname}.txt
cd "$INSTALL_DIR"
mkdir -p .local/bin/
cp $VENV/bin/pyperformance .local/bin/

# 执行基准测试
phoronix-test-suite batch-benchmark ${testname} >> ${PTS_RESULT_DIR}/${testname}.txt

# 退出python 3.11 虚拟环境
deactivate