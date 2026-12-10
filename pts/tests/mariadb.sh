#!/bin/bash

source /root/.bashrc
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)   ## .../pts/tests 目录
SCRIPT_FILE=$(basename "${BASH_SOURCE[0]}")             # 完整脚本名称 testname.sh
testname=${SCRIPT_FILE%.*}                       # 文件名 testname，不包含扩展名 sh
testname_local="${testname}-ec2"

################################################################################################
# 获取最新版本的 profile: 例如 pts/mariadb-1.2.0
TEST=$(phoronix-test-suite info ${testname} | awk '/Run Identifier:/{print $NF; exit}')
PROFILE_ROOT=/var/lib/phoronix-test-suite/test-profiles
PROFILE_DIR=${PROFILE_ROOT}/${TEST}
INSTALL_DIR=/data/${TEST}

# 修改为使用定制化的 profile: local/mariadb-ec2
PROFILE_DIR_NEW=${PROFILE_ROOT}/local/${testname_local}
INSTALL_DIR_NEW=/data/local/${testname_local}
SRC="${SCRIPT_DIR}/local/${testname_local}.sh"
cp -r ${PROFILE_DIR} ${PROFILE_DIR_NEW}
mv ${PROFILE_DIR_NEW}/install.sh ${PROFILE_DIR_NEW}/install.sh.orig
cp -f "${SRC}" "${PROFILE_DIR_NEW}/install.sh" && echo "[Info] 已复制 ${SRC} → ${PROFILE_DIR_NEW}/install.sh"
ls -l ${PROFILE_DIR_NEW}

# 删除已安装的测试
phoronix-test-suite remove-installed-test ${testname_local}
rm -rf ${INSTALL_DIR_NEW}

# 安装
phoronix-test-suite install ${testname_local} > ${PTS_RESULT_DIR}/${testname}.txt

################################################################################################
# 执行基准测试: 4*6=24 tests，每个 test 10*3 分钟，总计 12 小时
yes | PRESET_OPTIONS_VALUES=" \
 ${testname_local}.threads=1,16,32,64" \
PRESET_OPTIONS=" \
 ${testname_local}.Test=oltp_read_write,oltp_read_only,oltp_write_only,oltp_point_select,oltp_update_non_index,oltp_update_index" \
FORCE_TIMES_TO_RUN=3 \
 phoronix-test-suite benchmark ${testname_local} >> ${PTS_RESULT_DIR}/${testname}.txt


# yes | PRESET_OPTIONS_VALUES=" \
#  ${testname}.threads=1,16,32,64,128; \
#  ${testname}.Test=oltp_read_write,oltp_read_only,oltp_write_only,oltp_point_select,oltp_update_non_index,oltp_update_index" \
# FORCE_TIMES_TO_RUN=3 \
#  phoronix-test-suite benchmark ${testname_local} > ${PTS_RESULT_DIR}/${testname}.txt