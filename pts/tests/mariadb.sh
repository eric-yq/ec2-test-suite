#!/bin/bash

source /root/.bashrc
SCRIPT_FILE=$(basename "${BASH_SOURCE[0]}")   # 完整脚本名称 testname.sh
testname=${SCRIPT_FILE%.*}                    # 文件名 testname，不包含扩展名 sh

################################################################################################
# 执行基准测试
yes | PRESET_OPTIONS_VALUES=" \
 ${testname}.threads=1; \
 ${testname}.Test=oltp_read_write" \
FORCE_TIMES_TO_RUN=1 \
 phoronix-test-suite benchmark ${testname} > ${PTS_RESULT_DIR}/${testname}.txt




