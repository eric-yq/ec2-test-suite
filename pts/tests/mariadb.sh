#!/bin/bash

source /root/.bashrc
SCRIPT_FILE=$(basename "${BASH_SOURCE[0]}")   # 完整脚本名称 testname.sh
testname=${SCRIPT_FILE%.*}                    # 文件名 testname，不包含扩展名 sh

################################################################################################
TEST=$(phoronix-test-suite info ${testname} | awk '/Run Identifier:/{print $NF; exit}')

# 修改安装脚本: 主要修改生成的数据量，调整为约 150G.
PROFILE_DIR=/var/lib/phoronix-test-suite/test-profiles/${TEST}
INSTALL_DIR=/data/${TEST}
cd "$PROFILE_DIR"
[ -f install.sh.orig ] || cp install.sh install.sh.orig
c
diff install.sh.orig install.sh || true

# 删除已安装的测试
phoronix-test-suite remove-installed-test ${testname}
rm -rf ${INSTALL_DIR}

# 安装
phoronix-test-suite install ${testname}

# 执行基准测试：5*6=30 tests
yes | PRESET_OPTIONS_VALUES=" \
 ${testname}.threads=1,16,32,64,128; \
 ${testname}.Test=oltp_read_write,oltp_read_only,oltp_write_only,oltp_point_select,oltp_update_non_index,oltp_update_index" \
FORCE_TIMES_TO_RUN=3 \
 phoronix-test-suite benchmark ${testname} > ${PTS_RESULT_DIR}/${testname}.txt

