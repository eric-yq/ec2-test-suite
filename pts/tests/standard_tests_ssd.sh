#!/bin/bash

# 标准测试

source /root/.bashrc
source /root/ec2-test-suite/pts/scripts/04_cleanup.sh

# For EBS instance
# tests="sysbench stream cachebench ramspeed \
#   compress-zstd compress-lz4 blosc botan john-the-ripper openssl rustls \
#   ffmpeg x264 x265 vvenc svt-av1 rav1e tjbench graphics-magick smallpt draco perf-bench \
#   renaissance dacapobench java-scimark2 scimark2 cython-bench sonicjson simdjson \
#   redis memtier-benchmark valkey dragonflydb pogocache sqlite \
#   cassandra scylladb rocksdb speedb leveldb influxdb cockroach couchdb duckdb clickhouse spark \
#   c-ray lczero stockfish arrayfire mt-dgemm libxsmm mlpack mnn whisper-cpp whisperfile opencv \
#   build-linux-kernel build-python build-wasmer build-eigen \
#   "

# For local SSD instance
tests="mariadb sqlite cassandra scylladb rocksdb speedb leveldb influxdb cockroach couchdb 
  duckdb clickhouse"
for testname in ${tests} 
do
    # 启动一个监控
    DOOL_FILE="${PTS_RESULT_DIR}/${testname}-dool.txt"
    dool --cpu --sys --mem --net --net-packets --disk --io --proc-count --time --bits 30 > ${DOOL_FILE} 2>&1 &
    DOOL_PID=$!

    # 删除已安装的测试
    phoronix-test-suite remove-installed-test ${testname}
    rm -rf /data/pts/${testname}*

    # 执行基准测试
    FORCE_TIMES_TO_RUN=3 phoronix-test-suite batch-benchmark ${testname} > ${PTS_RESULT_DIR}/${testname}.txt
    # 保存结果 URL
    echo "${testname}:" >> ${DATA_DIR}/test-report-url-summary.txt
    phoronix-test-suite info ${testname} | grep "Description: "  >> ${DATA_DIR}/test-report-url-summary.txt
    grep "Results Uploaded To" ${PTS_RESULT_DIR}/${testname}.txt >> ${DATA_DIR}/test-report-url-summary.txt
    
    # 停止监控
    kill -9 ${DOOL_PID}
    cleanup
done