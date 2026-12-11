#!/bin/bash

## 使用方法： bash mysql-benchmark_v2_run.sh <IP地址> <执行时间(分钟)> <VU_Number> <数据量(G)> <FLAG1(optional)>

# set -e

SUT_IP_ADDR=${1}
TPCC_DURATION=${2}
VUSER_NUM=${3}
DATA_SIZE=${4}
FLAG1=${5}

let WARES=${DATA_SIZE}*1024/90
let VUS=${VUSER_NUM}
echo "Warehouse: ${WARES}, Vusers: ${VUS}"

## 执行 benchmark 测试，准备数据
SUT_NAME="mysql-single"
INSTANCE_TYPE=$(ec2-metadata --quiet --instance-type)
OS_TYPE="al2023"
INSTANCE_IP_MASTER=${1}

cd /opt/HammerDB-6.1/

## 创建 运行 benchmark 脚本
RAMPUP_DURATION=3
let RUNTIMER_DURATION=$((${RAMPUP_DURATION}+${TPCC_DURATION}+1))*60

cat << EOF > tpcc_vurun.tcl
dbset db mysql
dbset bm TPC-C
diset connection mysql_host ${SUT_IP_ADDR}
diset tpcc mysql_pass gv2mysql
diset tpcc mysql_count_ware ${WARES}
diset tpcc mysql_num_vu 16
diset tpcc mysql_driver timed
diset tpcc mysql_rampup ${RAMPUP_DURATION}
diset tpcc mysql_duration ${TPCC_DURATION}
diset tpcc mysql_allwarehouse true
diset tpcc mysql_timeprofile true
vuset vu ${VUS}
vuset logtotemp 1
vuset showoutput 0
vuset unique 1
loadscript
vucreate
vurun
runtimer ${RUNTIMER_DURATION}
vudestroy
clearscript
EOF

## 执行 benchmark 测试
# source /tmp/temp-setting

RESULT_PATH="/root/benchmark-result-files"
mkdir -p ${RESULT_PATH}
RESULT_FILE="${RESULT_PATH}/${SUT_NAME}_${INSTANCE_TYPE}_${OS_TYPE}_${INSTANCE_IP_MASTER}.txt"

echo "Test Detail on $(date)====================================================================================" >> ${RESULT_FILE}
echo "Start to perform test: SUT_IP_ADDR=${1}, TPCC_DURATION=${2}, VUSER_NUM=${3}, Warehouse=${WARES}, FLAG1=${5}" >> ${RESULT_FILE}

## 执行 benchmark
export LD_LIBRARY_PATH=/opt/mysql84-libs:$LD_LIBRARY_PATH
./hammerdbcli auto tpcc_vurun.tcl > ./temp-output.log

## 获取 metric
grep "TEST RESULT" ./temp-output.log >> ${RESULT_FILE}
tail -n 17 /tmp/hdbxtprofile.log     >> ${RESULT_FILE}
