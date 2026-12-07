#!/bin/bash

# 标准测试

# 获取SUT_NAME，即目录名
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)   # 绝对路径，例如 /root/ec2-test-suite/pts/tests
PARENT_DIR=$(dirname "$SCRIPT_DIR")                        # 例如 /root/ec2-test-suite/pts
SUT_NAME=$(basename "$PARENT_DIR")                         # pts

# 设置环境变量，引入脚本和变量等
SCRIPTS="/root/ec2-test-suite/${SUT_NAME}/scripts"
TESTS="/root/ec2-test-suite/${SUT_NAME}/tests"
PROFILE="${TESTS}/profile/"
source ${SCRIPTS}/04_cleanup.sh
source /root/.bashrc

# 获取标准测试的 test 列表，执行测试
tests=$(cat ${PROFILE}/${SUT_NAME}.txt)
echo "[Info] Following tests will be performed: $tests"
for testname in ${tests} 
do
    # 启动一个监控，持续写到个相同的文件中
    DOOL_FILE="${PTS_RESULT_DIR}/dool-all.txt"
    echo "[Info] dool monitor records for test: ${testname}" >> ${DOOL_FILE}
    dool --cpu --sys --mem --net --net-packets --disk --io --proc-count --time --bits 30 >> ${DOOL_FILE} 2>&1 &
    DOOL_PID=$!

    # 删除已安装的测试
    phoronix-test-suite remove-installed-test ${testname} > /dev/null
    rm -rf /data/pts/${testname}*
   
    # 如果 tests 目录下有对应的测试脚本，则执行；否则直接运行 batch-benchmark
    custom="${TESTS}/${testname}.sh"
    if [ -f "$custom" ]; then
      echo "[Info] Perform customized test script: $custom"
      bash "$custom"
    else
      echo "[Info] Perform standard phoronix batch-benchmark $testname"
      FORCE_TIMES_TO_RUN=3 phoronix-test-suite batch-benchmark "$testname" > "${PTS_RESULT_DIR}/${testname}.txt" 2>&1
    fi
   
    # 保存结果 URL
    echo "${testname}:" >> ${DATA_DIR}/test-report-url-summary.txt
    # phoronix-test-suite info ${testname} | grep "Description: "  >> ${DATA_DIR}/test-report-url-summary.txt
    # 读取描述
    P=$(ls -d /var/lib/phoronix-test-suite/test-profiles/pts/${testname}-[0-9]* 2>/dev/null | sort -V | tail -1)
    desc=$(grep -m1 -oP '(?<=<Description>).*(?=</Description>)' "$P/test-definition.xml")
    echo "Description: $desc" >> ${DATA_DIR}/test-report-url-summary.txt
    echo >> ${DATA_DIR}/test-report-url-summary.txt
    # 整合结果
    grep "Results Uploaded To" ${PTS_RESULT_DIR}/${testname}.txt >> ${DATA_DIR}/test-report-url-summary.txt
    
    # 停止监控
    echo >> ${DOOL_FILE}
    echo >> ${DOOL_FILE}
    kill -9 ${DOOL_PID}
    cleanup
done