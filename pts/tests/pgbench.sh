#!/bin/bash

source /root/.bashrc
SCRIPT_FILE=$(basename "${BASH_SOURCE[0]}")   # 完整脚本名称 testname.sh
testname=${SCRIPT_FILE%.*}                    # 文件名 testname，不包含扩展名 sh

################################################################################################
# 执行基准测试: 2*4*2=16 tests
yes | PRESET_OPTIONS_VALUES=" \
 ${testname}.scaling-factor=100,1000; \
 ${testname}.clients=1,50,100,250" \
PRESET_OPTIONS=" \
 ${testname}.run-mode=Read Only,Read Write" \
FORCE_TIMES_TO_RUN=3 \
phoronix-test-suite benchmark ${testname} > ${PTS_RESULT_DIR}/${testname}.txt
