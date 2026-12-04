#!/bin/bash

SUT_NAME=$1

SCRIPTS="/root/ec2-test-suite/${SUT_NAME}/scripts"
TESTS="/root/ec2-test-suite/${SUT_NAME}/tests"

########################################################################################################
## 安装各种依赖关系
bash   ${SCRIPTS}/01_install_dependency.sh
source ${SCRIPTS}/04_cleanup.sh
source /root/.bashrc

########################################################################################################
## 安装 Phoronix
cd /root/
wget https://github.com/phoronix-test-suite/phoronix-test-suite/releases/download/v10.8.4/phoronix-test-suite-10.8.4.tar.gz
tar zxf phoronix-test-suite-10.8.4.tar.gz
cd phoronix-test-suite/pts-core/commands/
cp ./batch_setup.php ./batch_setup.php.original.bak
sed -i.original.bak \
  -e "s:test identifier', true:test identifier', false:g" \
  -e "s:test description', true:test description', false:g" \
  -e "s:saved results file-name', true:saved results file-name', false:g" \
  ./batch_setup.php
cd /root/phoronix-test-suite/
./install-sh
## PTS：setup default user-configuration in /etc/phoronix-test-suite.xml
## following command use /usr/share/phoronix-test-suite/pts-core/commands/batch_setup.php
phoronix-test-suite batch-setup
sleep 3

echo "[INFO] Complte to install Phoronix Test Suites."

########################################################################################################
## 执行基准测试(标准)
# echo "[INFO] Start to perform PTS tests ..."
# bash ${TESTS}/standard_tests_ssd.sh

