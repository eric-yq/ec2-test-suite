#!/bin/bash

source /root/.bashrc
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)   ## .../pts/tests 目录
SCRIPT_FILE=$(basename "${BASH_SOURCE[0]}")             # 完整脚本名称 testname.sh
testname=${SCRIPT_FILE%.*}                       # 文件名 testname，不包含扩展名 sh

################################################################################################
# 执行基准测试: 2*3*2=12 tests；数据量分别对应约 150G，370G
yes | PRESET_OPTIONS_VALUES=" \
 ${testname}.scaling-factor=10000,25000; \
 ${testname}.clients=1,50,100" \
PRESET_OPTIONS=" \
 ${testname}.run-mode=Read Only,Read Write" \
FORCE_TIMES_TO_RUN=3 \
phoronix-test-suite benchmark ${testname} > ${PTS_RESULT_DIR}/${testname}.txt
