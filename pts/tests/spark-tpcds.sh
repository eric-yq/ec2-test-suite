#!/bin/bash

source /root/.bashrc
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)   ## .../pts/tests 目录
SCRIPT_FILE=$(basename "${BASH_SOURCE[0]}")             # 完整脚本名称 testname.sh
testname=${SCRIPT_FILE%.*}                       # 文件名 testname，不包含扩展名 sh

################################################################################################
# 执行基准测试: spark-tpcds 需要使用 gcc11. 100，500G
yes | PRESET_OPTIONS_VALUES="${testname}.scale=100,500" FORCE_TIMES_TO_RUN=3 CC=gcc CXX=g++ \
  phoronix-test-suite benchmark ${testname} > ${PTS_RESULT_DIR}/${testname}.txt
