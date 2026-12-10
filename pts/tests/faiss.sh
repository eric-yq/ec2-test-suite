#!/bin/bash

source /root/.bashrc
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)   ## .../pts/tests 目录
SCRIPT_FILE=$(basename "${BASH_SOURCE[0]}")             # 完整脚本名称 testname.sh
testname=${SCRIPT_FILE%.*}                       # 文件名 testname，不包含扩展名 sh

################################################################################################
# 进入 python 3.11虚拟环境
source "$VENV/bin/activate"
dnf install -y python3.11-devel swig openblas-devel > /dev/null
pip install numpy faiss-cpu > /dev/null

# 执行基准测试
phoronix-test-suite batch-benchmark ${testname} > ${PTS_RESULT_DIR}/${testname}.txt

# 退出python 3.11 虚拟环境
deactivate