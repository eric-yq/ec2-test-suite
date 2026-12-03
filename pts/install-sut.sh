#!/bin/bash

SUT_NAME=$1

########################################################################################################
## 安装各种依赖关系
bash /root/ec2-test-suite/${SUT_NAME}/scripts/01_install_dependency.sh
source /root/.bashrc
source /root/ec2-test-suite/pts/scripts/04_cleanup.sh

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

########################################################################################################
## 提前在后台下载一些大文件
nohup bash /root/ec2-test-suite/${SUT_NAME}/scripts/03_download_test_files.sh 1>/tmp/download_test_files.log 2>&1 &

########################################################################################################
## core-to-core-latency 测试
# bash /root/ec2-test-suite/${SUT_NAME}/scripts/02_test_core-to-core-latency.sh

########################################################################################################
## 执行基准测试(标准)
echo "[INFO] Start to perform PTS tests ..."
bash /root/ec2-test-suite/${SUT_NAME}/tests/standard_tests.sh

########################################################################################################
## 执行一些定制测试参数的 test 项目
bash /root/ec2-test-suite/${SUT_NAME}/tests/custom_tests.sh

########################################################################################################
# 需要特殊执行脚本的 test 项目：例如修改安装脚本、特定 python 版本、特定测试选项等等。
# tests="pyperformance faiss qdrant pgvector spark-tpcds spark-tpch "
tests="pgvector"
for testname in ${tests} 
do
    bash ~/ec2-test-suite/${SUT_NAME}/tests/${testname}.sh
    cleanup
done

########################################################################################################
echo "[INFO] Complete ALL PTS TESTS."

# 所有结果打包并上传到 S3 bucket
phoronix-test-suite list-installed-tests > ${DATA_DIR}/pts-list-installed-tests.txt
ls -ltr ${PTS_RESULT_DIR} >> ${DATA_DIR}/pts-list-installed-tests.txt
df -h  >> ${DATA_DIR}/pts-list-installed-tests.txt
rm -rf ${LOG_DIR}/*
cp -r /var/log/cloud-init*.log /var/log/phoronix-test-suite-*.log /var/lib/cloud/ /root/userdata.sh ${LOG_DIR}
tar czfP ${DATA_DIR}-all.tar.gz ${DATA_DIR}
aws_s3_bucket_name=$(aws s3 ls | awk '{print $3}' | grep ec2-core-benchmark | head -1)
aws s3 cp ${DATA_DIR}-all.tar.gz s3://${aws_s3_bucket_name}/result_pts/ && \
echo "[INFO] Step3: Result files have been uploaded to s3 bucket. BYE BYE."

## Disable 服务，这样 reboot 后不会再次执行
# systemctl disable userdata.service

## 停止实例
INSTANCE_ID=$(ec2-metadata --quiet --instance-id )
aws ec2 stop-instances --instance-ids "${INSTANCE_ID}"
