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
bash ${SCRIPTS}/05_setup_pts.sh

########################################################################################################
## 提前在后台下载一些大文件
# nohup bash ${SCRIPTS}/03_download_test_files.sh 1>/tmp/download_test_files.log 2>&1 &

########################################################################################################
## core-to-core-latency 测试
# bash ${SCRIPTS}/02_test_core-to-core-latency.sh

########################################################################################################
## 执行基准测试(标准)
# echo "[INFO] Start to perform PTS tests ..."
# bash ${TESTS}/standard_tests_ssd.sh

########################################################################################################
## 执行一些定制测试参数的 test 项目
# bash ${TESTS}/tests/custom_tests.sh

########################################################################################################
# 需要特殊执行脚本的 test 项目：例如修改安装脚本、特定 python 版本、特定测试选项等等。
# tests="qdrant pgvector spark-tpcds spark-tpch"
# for testname in ${tests} 
# do
#     bash ${TESTS}/${testname}.sh
#     cleanup
# done

########################################################################################################
# echo "[INFO] Complete ALL PTS TESTS."
# 所有结果打包并上传到 S3 bucket
# bash ${SCRIPTS}/06_upload_results_to_s3.sh

# Disable 服务，这样 reboot 后不会再次执行
systemctl disable userdata.service

## 停止实例
# INSTANCE_ID=$(ec2-metadata --quiet --instance-id )
# aws ec2 stop-instances --instance-ids "${INSTANCE_ID}"
