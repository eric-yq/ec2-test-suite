#!/bin/bash

source /root/.bashrc 

tests="compress-zstd compress-lz4 renaissance arrayfire graphics-magick smallpt \
       ffmpeg x264 x265 vvenc svt-av1 clickhouse spark spark-tpcds spark-tpch \
       "
for testname in ${tests} 
do
    echo "[Info][$(date +%Y%m%d.%H%M%S)] Start to download test files: ${testname} ..."
    phoronix-test-suite download-test-files ${testname}
done 

echo "[Info][$(date +%Y%m%d.%H%M%S)] Complete to download all test files."