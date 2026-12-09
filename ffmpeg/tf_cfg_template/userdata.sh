#!/bin/bash

## 暂时关闭补丁更新流程
sudo systemctl stop amazon-ssm-agent
sudo systemctl disable amazon-ssm-agent

# 实例启动成功之后的首次启动 OS， /root/userdata.sh 不存在，创建该 userdata.sh 文件并设置开启自动执行该脚本。
if [ ! -f "/root/userdata.sh" ]; then
    echo "首次启动 OS, 未找到 /root/userdata.sh，准备创建..."
    # 复制文件
    cp /var/lib/cloud/instance/scripts/part-001 /root/userdata.sh
    chmod +x /root/userdata.sh
    # 创建 systemd 服务单元
    cat > /etc/systemd/system/userdata.service << EOF
[Unit]
Description=Execute userdata script at boot
After=network.target

[Service]
Type=oneshot
User=root
ExecStart=/root/userdata.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
    # 启用服务
    systemctl daemon-reload
    systemctl enable userdata.service
    
    echo "已创建并启用 systemd 服务 userdata.service"

    ### 等待 60 秒再执行 userdata 脚本
    sleep 60
    systemctl start userdata.service
    exit 0
fi

################################################################################################################ 

SUT_NAME="SUT_XXX"

## 安装依赖包
yum install -yq awscli autoconf automake bzip2 bzip2-devel cmake freetype-devel zip python3-pip \
  gcc gcc-c++ git libtool make pkgconfig zlib-devel nasm yasm p7zip htop git cmake screen

## 使用 GCC 14 编译
yum install -y gcc14 gcc14-c++
export CC=/usr/bin/gcc14-cc
export CXX=/usr/bin/gcc14-g++

cd /root/ && rm -rf x264 x265_* ffmpeg-*

## 编译安装 x264
cd /root/
git clone https://code.videolan.org/videolan/x264.git
cd /root/x264/
./configure \
  --prefix="/root/ffmpeg_build" \
  --bindir="/root/ffmpeg_build/bin" \
  --enable-static \
  --extra-cflags="-O3 -g"
make -j $(nproc) && make install && \
 echo "[INFO] $(date +%Y%m%d%H%M%S): x264 complied." 

## 编译安装 x265， arm 上安装 gcc14
cd /root/
# 方案1: 主用 main 分支
git clone https://bitbucket.org/multicoreware/x265_git.git
cd /root/x265_git/build/linux
# 方案2: 使用 x265 4.1 稳定版本
# ver=4.1
# wget https://bitbucket.org/multicoreware/x265_git/downloads/x265_$ver.tar.gz
# tar zxf x265_$ver.tar.gz
# cd /root/x265_$ver/build/linux
cmake -G "Unix Makefiles" \
 -DCMAKE_INSTALL_PREFIX="/root/ffmpeg_build" \
 -DCMAKE_C_FLAGS="-Wno-unused-variable -Wunused-parameter -O3 -g" \
 -DCMAKE_CXX_FLAGS="-Wno-unused-variable -Wunused-parameter -O3 -g" \
 -DENABLE_SHARED:bool=off ../../source
make -j && make install && \
 echo "[INFO] $(date +%Y%m%d%H%M%S): x265 complied."
 
## 编译安装 ffmpeg
cd 
ver="7.1.3"
# ver="6.1.3"
wget https://ffmpeg.org/releases/ffmpeg-$ver.tar.xz
tar xf ffmpeg-$ver.tar.xz
cd /root/ffmpeg-$ver/
PATH="/root/bin:$PATH" PKG_CONFIG_PATH="/root/ffmpeg_build/lib/pkgconfig" \
 ./configure \
 --prefix="/root/ffmpeg_build" --bindir="/root/ffmpeg_build/bin" \
 --pkg-config-flags="--static" \
 --cc=gcc14-cc --cxx=gcc14-g++ \
 --extra-cflags="-I/root/ffmpeg_build/include" \
 --extra-ldflags="-L/root/ffmpeg_build/lib" \
 --extra-libs="-lpthread -lm" \
 --enable-gpl --enable-nonfree \
 --enable-libx264 --enable-libx265 \
 --disable-doc
make -j  && make install &&
 echo "[INFO] $(date +%Y%m%d%H%M%S): ffmpeg complied" 
echo "PATH=/root/ffmpeg_build/bin:$PATH" >> /etc/profile
source /etc/profile
ffmpeg -version
ffmpeg -hide_banner -codecs |grep 265
ffmpeg -hide_banner -codecs |grep 264

# 启动 dool 监控
sudo pip3 install dool
DOOL_FILE="/tmp/dool-sut.txt"
nohup dool --nocolor --bytes --time --cpu --sys --mem --vm --net --net-packets --disk --io --disk-wait --top-cpu --top-io --freespace all 60 \
  1> ${DOOL_FILE} 2>&1 &

################################################################################
## 测试 ffmpeg 编码性能
# 配置 AWS CLI
# aws_ak_value="akxxx"
# aws_sk_value="skxxx"
# aws_region_name=$(ec2-metadata --quiet --region)
# aws configure set aws_access_key_id ${aws_ak_value}
# aws configure set aws_secret_access_key ${aws_sk_value}
# aws configure set default.region ${aws_region_name}
aws_s3_bucket_name=$(aws s3 ls | awk '{print $3}' | grep ec2-core-benchmark | head -1)

## 下载 3 个视频文件 
cd /root/
aws s3 cp --recursive s3://${aws_s3_bucket_name}/insta360-videos/ .
mv PRO_VID_20220121_143251_00_005.mp4 input1.mp4
mv PRO_VID_20220129_120530_00_055.mp4 input2.mp4
mv VID_20180105_184256_00_172.mp4 input3.mp4

### X265 用例 -- CPU
# test0: x265, input1, veryfast
# test1: x265, input1, medium
# test2: x265, input1, slow
# test3: x265, input2, veryfast
# test4: x265, input2, medium
# test5: x265, input2, slow
# test6: x265, input3, veryfast
# test7: x265, input3, medium
# test8: x265, input3, slow
### X264 用例 -- CPU
# test9: x264, input1, veryfast
# test10: x264, input1, medium
# test11: x264, input1, slow
# test12: x264, input2, veryfast
# test13: x264, input2, medium
# test14: x264, input2, slow
# test15: x264, input3, veryfast
# test16: x264, input3, medium
# test17: x264, input3, slow
declare -a tests=(0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17)
declare -a c=(libx265 libx265 libx265 libx265 libx265 libx265 libx265 libx265 libx265 \
              libx264 libx264 libx264 libx264 libx264 libx264 libx264 libx264 libx264)
declare -a r=(input1.mp4 input1.mp4 input1.mp4 input2.mp4 input2.mp4 input2.mp4 input3.mp4 input3.mp4 input3.mp4 \
              input1.mp4 input1.mp4 input1.mp4 input2.mp4 input2.mp4 input2.mp4 input3.mp4 input3.mp4 input3.mp4)
declare -a p=(veryfast medium slow veryfast medium slow veryfast medium slow veryfast medium slow veryfast medium slow veryfast medium slow)

## 执行测试
for t in ${tests[@]}
do
    input=${r[t]}
    output="${input}__test${t}__output.mp4"
    RESULT_FILE="temp-output-${t}.txt"
    
    echo "[INFO] $(date +%Y%m%d%H%M%S): perform testcase-${t}: Codec=${c[t]}, Preset=${p[t]}, InputFile：$(du -smh $input)" \
      > ${RESULT_FILE}

    ffmpeg -y -noautorotate -threads $(nproc) -i ${input} -c:v ${c[t]} \
      -preset ${p[t]} -crf 28 -g 32 -b:v 30M -c:a copy  \
      ${output} 1>>${RESULT_FILE} 2>&1
     
    echo "[INFO] $(date +%Y%m%d%H%M%S): OutputFile：$(du -smh $output)" >> ${RESULT_FILE}
done

###################################################################################################
## 执行4K->1080P的转码测试
cd ~
wget https://download.blender.org/demo/movies/BBB/bbb_sunflower_2160p_60fps_normal.mp4.zip
unzip bbb_sunflower_2160p_60fps_normal.mp4.zip
input="bbb_sunflower_2160p_60fps_normal.mp4"

## x264 转码测试
output="bbb_sunflower_1080p_libx264.mp4"
RESULT_FILE="temp-output-4k-1080p-libx264.txt"
echo "[INFO] $(date +%Y%m%d%H%M%S): perform testcase-4k-1080p-libx264:" > ${RESULT_FILE}
ffmpeg -y -threads $(nproc) -i $input \
  -vf scale=1920:1080 -c:v libx264 -preset medium -crf 23 -c:a copy \
  $output 1>>${RESULT_FILE} 2>&1

## x265转码测试
output="bbb_sunflower_1080p_libx265.mp4"
RESULT_FILE="temp-output-4k-1080p-libx265.txt"
echo "[INFO] $(date +%Y%m%d%H%M%S): perform testcase-4k-1080p-libx265:" > ${RESULT_FILE}
ffmpeg -y -threads $(nproc) -i $input \
  -vf scale=1920:1080 -c:v libx265 -preset medium -crf 23 -c:a copy \
  $output 1>>${RESULT_FILE} 2>&1

## 汇总结果并打包
instance_type=$(ec2-metadata --quiet --instance-type)
timestamp=$(date +%Y%m%d-%H%M%S)
archive="ffmpeg_result_${instance_type}_${timestamp}"
mkdir -p ${archive}
cp *.txt *.sh ${DOOL_FILE} ${archive}
x264 --version  >> ${archive}/filesize.txt
x265 --version  >> ${archive}/filesize.txt
ffmpeg -version  >> ${archive}/filesize.txt
ffmpeg -hide_banner -codecs >> ${archive}/filesize.txt
du -smh *.mp4 >> ${archive}/filesize.txt
tar czf ${archive}.tar.gz ${archive}/
aws s3 cp ${archive}.tar.gz s3://${aws_s3_bucket_name}/result_ffmpeg/

## Disable 服务，这样 reboot 后不会再次执行
systemctl disable userdata.service

# 停止实例
INSTANCE_ID=$(ec2-metadata --quiet --instance-id)
REGION_ID=$(ec2-metadata --quiet --region)
aws ec2 terminate-instances --instance-ids "${INSTANCE_ID}" --region "${REGION_ID}"
