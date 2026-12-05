#!/bin/bash

source /root/.bashrc
SCRIPT_FILE=$(basename "${BASH_SOURCE[0]}")   # 完整脚本名称 testname.sh
testname=${SCRIPT_FILE%.*}                    # 文件名 testname，不包含扩展名 sh

################################################################################################
# 执行基准测试：5*8=40 tests
yes | PRESET_OPTIONS_VALUES=" \
 ${testname}.threads=1,16,32,64,128; \
 ${testname}.Test=oltp_read_write,oltp_read_only,oltp_write_only,oltp_point_select,oltp_update_non_index,oltp_update_index" \
FORCE_TIMES_TO_RUN=3 \
 phoronix-test-suite benchmark ${testname} > ${PTS_RESULT_DIR}/${testname}.txt
