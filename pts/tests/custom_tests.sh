#!/bin/bash

# 一些定制化的测试项目。

source /root/.bashrc
source /root/ec2-test-suite/pts/scripts/04_cleanup.sh

################################################################################################
## 执行时间太长的，设置为只执行 1 次的tests:
tests1="openssl hpcg quantlib"
for testname in ${tests1} 
do
    # 启动一个监控
    DOOL_FILE="${PTS_RESULT_DIR}/${testname}-dool.txt"
    dool --cpu --sys --mem --net --net-packets --disk --io --proc-count --time --bits 60 > ${DOOL_FILE} 2>&1 &
    DOOL_PID=$!
    
    # 删除已安装的测试
    phoronix-test-suite remove-installed-test ${testname}
    rm -rf /data/pts/${testname}*
    
    # 执行基准测试
    FORCE_TIMES_TO_RUN=1 phoronix-test-suite batch-benchmark ${testname} > ${PTS_RESULT_DIR}/${testname}.txt
    # 保存结果 URL
    echo "${testname}:" >> ${DATA_DIR}/test-report-url-summary.txt
    phoronix-test-suite info ${testname} | grep "Description: "  >> ${DATA_DIR}/test-report-url-summary.txt
    grep "Results Uploaded To" ${PTS_RESULT_DIR}/${testname}.txt >> ${DATA_DIR}/test-report-url-summary.txt
   
    # 停止监控
    kill -9 ${DOOL_PID}
    cleanup
done

################################################################################################
## 需要使用 GCC 低版本的测试项目，OS 中已经安装有 GCC（11） 和 GCC14
tests1="keydb"
for testname in ${tests1} 
do
    # 启动一个监控
    DOOL_FILE="${PTS_RESULT_DIR}/${testname}-dool.txt"
    dool --cpu --sys --mem --net --net-packets --disk --io --proc-count --time --bits 60 > ${DOOL_FILE} 2>&1 &
    DOOL_PID=$!

    # 删除已安装的测试
    phoronix-test-suite remove-installed-test ${testname}
    rm -rf /data/pts/${testname}*
    
    # 执行基准测试
    CC=gcc CXX=g++ \
      phoronix-test-suite batch-benchmark ${testname} > ${PTS_RESULT_DIR}/${testname}.txt
    
    # 保存结果 URL
    echo "${testname}:" >> ${DATA_DIR}/test-report-url-summary.txt
    phoronix-test-suite info ${testname} | grep "Description: "  >> ${DATA_DIR}/test-report-url-summary.txt
    grep "Results Uploaded To" ${PTS_RESULT_DIR}/${testname}.txt >> ${DATA_DIR}/test-report-url-summary.txt
    
    # 停止监控
    kill -9 ${DOOL_PID}
    cleanup
done
