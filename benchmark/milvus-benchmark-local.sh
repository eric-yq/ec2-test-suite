#!/bin/bash

## 使用方法： bash milvus-benchmark.sh <IP地址> <CASETYPE>
# CASE_TYPE: Performance768D10M, Performance1024D1M, Performance768D1M

# set -e

SUT_IP_ADDR=${1:-127.0.0.1}
CASE_TYPE=${2:-Performance768D1M}
SUT_NAME="milvus"

INSTANCE_TYPE=$(ec2-metadata --quiet --instance-type)
OS_TYPE=al2023

RESULT_PATH="/root/benchmark-result-files"
mkdir -p ${RESULT_PATH}
RESULT_FILE="${RESULT_PATH}/${SUT_NAME}_${INSTANCE_TYPE}_${OS_TYPE}_${SUT_IP_ADDR}_${CASE_TYPE}.txt"

## 启动一个后台进程，执行dool命令，获取系统性能信息
DOOL_FILE="${RESULT_PATH}/${SUT_NAME}_${INSTANCE_TYPE}_${OS_TYPE}_${SUT_IP_ADDR}_${CASE_TYPE}_dool-sut.txt"
dool --nocolor --bytes --time --cpu --sys --mem --vm --net --net-packets --disk --io --disk-wait --top-cpu --top-io --freespace all 60 1>> ${DOOL_FILE} 2>&1 &

echo "Test Detail on $(date)====================================================================================" >> ${RESULT_FILE}
echo "Start to perform test: SUT_IP_ADDR=${1}, CASE_TYPE=${2}" >> ${RESULT_FILE}

# 设置数据集的保存目录
export DATASET_LOCAL_DIR="/root/vectordb_bench/dataset"
mkdir -p ${DATASET_LOCAL_DIR}

## 执行 benchmark
timestamp="$(date +%Y%m%d%H%M%S)"
vectordbbench milvushnsw \
  --case-type ${CASE_TYPE} \
  --m 30 --ef-construction 360 --ef-search 100 \
  --db-label milvusdb \
  --concurrency-duration 300 \
  --task-label milvus-${INSTANCE_TYPE}-${timestamp} \
  --uri http://${INSTANCE_IP_MASTER}:19530 1>>${RESULT_FILE} 2>&1

# cat /usr/local/lib/python3.13/site-packages/vectordb_bench/results/Milvus/result*milvus-${INSTANCE_TYPE}-${timestamp}*.json \
#   >> ${RESULT_FILE}
  
echo "Test End on $(date)====================================================" >> ${RESULT_FILE}

## 配置 AWSCLI
aws_s3_bucket_name=$(aws s3 ls | awk '{print $3}' | grep ec2-core-benchmark | head -1)


## 保存结果并上传到 S3 bucket
cd /root/
cp ${DOOL_FILE} ${RESULT_PATH}/
tar czf ${SUT_NAME}_${INSTANCE_TYPE}_${SUT_IP_ADDR}_${CASE_TYPE}.tar.gz ${RESULT_PATH}
aws s3 cp ${SUT_NAME}_${INSTANCE_TYPE}_${SUT_IP_ADDR}_${CASE_TYPE}.tar.gz s3://${aws_s3_bucket_name}/result_milvus/
aws s3 ls s3://${aws_s3_bucket_name}
echo "Upload ${SUT_NAME}_${INSTANCE_TYPE}_${SUT_IP_ADDR}_${CASE_TYPE}.tar.gz to s3://${aws_s3_bucket_name} ."

