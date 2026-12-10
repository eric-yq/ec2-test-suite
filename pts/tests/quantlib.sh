#!/bin/bash

source /root/.bashrc
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)   ## .../pts/tests 目录
SCRIPT_FILE=$(basename "${BASH_SOURCE[0]}")             # 完整脚本名称 testname.sh
testname=${SCRIPT_FILE%.*}                       # 文件名 testname，不包含扩展名 sh

################################################################################################
# 执行基准测试:
FORCE_TIMES_TO_RUN=1 \
  phoronix-test-suite batch-benchmark ${testname} > ${PTS_RESULT_DIR}/${testname}.txt

