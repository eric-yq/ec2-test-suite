#!/bin/bash

source /root/.bashrc 

## 安装 Phoronix
cd /root/
URL="https://github.com/phoronix-test-suite/phoronix-test-suite/releases/download/v10.8.4/phoronix-test-suite-10.8.4.tar.gz"
wget -nv $URL  > /dev/null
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

# 从 OpenBenchmarking 拉取最新的 profile 列表
phoronix-test-suite openbenchmarking-refresh