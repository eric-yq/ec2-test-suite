#!/bin/bash

source /root/.bashrc
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)   ## .../pts/tests 目录
SCRIPT_FILE=$(basename "${BASH_SOURCE[0]}")             # 完整脚本名称 testname.sh
testname=${SCRIPT_FILE%.*}                       # 文件名 testname，不包含扩展名 sh

################################################################################################
# 执行基准测试，选择执行 
# Inception V4（图像分类，FP32 计算密集）
# Mobilenet Quant（图像分类，走 INT8 路径，依赖 NEON/AVX 的点积指令）
# Quantized COCO SSD MobileNet v1（目标检测,INT8，摄像头、安防检测）
# DeepLab V3（语义分割；背景虚化、自动驾驶感知；中等，空洞卷积，输出大）
yes | 
PRESET_OPTIONS=" \
 ${testname}.model=Inception V4,Mobilenet Quant,Quantized COCO SSD MobileNet v1,DeepLab V3" \
FORCE_TIMES_TO_RUN=3 \
phoronix-test-suite benchmark ${testname} > ${PTS_RESULT_DIR}/${testname}.txt
