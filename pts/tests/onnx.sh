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

# 安装依赖包
pip install flatbuffers

# 删除已安装的测试
phoronix-test-suite remove-installed-test ${testname}
rm -rf /data/pts/${testname}*

# 修改安装和测试脚本
cd "$PROFILE_DIR"
sed -i.bak "s/blob/raw/g" downloads.xml
sed -i.bak "s/tar -xf fcn-resnet101-11.tar.gz/#tar -xf fcn-resnet101-11.tar.gz/g" install.sh
sed -i '8s#^\./build\.sh #./build.sh --allow_running_as_root #' install.sh

# 执行基准测试
phoronix-test-suite batch-benchmark ${testname} >> ${PTS_RESULT_DIR}/${testname}.txt

# 退出python 3.11 虚拟环境
deactivate