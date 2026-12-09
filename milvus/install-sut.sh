#!/bin/bash

yum install -yq docker git htop python3-pip
pip3 install dool
sleep 10

systemctl enable docker
systemctl start  docker

# 安装 local benchmark 所需要的工具
yum install -yq python3.13 python3.13-pip python3.13-devel gcc
pip3.13 install vectordb-bench ujson

ARCH=$(arch)
curl -SL https://github.com/docker/compose/releases/download/v2.12.2/docker-compose-linux-${ARCH} \
      -o /usr/bin/docker-compose
chmod +x /usr/bin/docker-compose

ver="v2.6.24"
# ver="v2.6.18"
# ver="v2.6.5"
# 如果有本地SSD 盘，脚本执行后会挂载在/data
bash  /root/ec2-test-suite/tools/setup_nvme_instance_store.sh
mkdir -p /data 
cd /data
wget https://github.com/milvus-io/milvus/releases/download/${ver}/milvus-standalone-docker-compose.yml \
  -O docker-compose.yml

# minio 在 dockerhub 镜像问题，替换信息
sed -i "s/image: minio/image: quay.io\/minio/g" docker-compose.yml

## 启动 milvus 容器
docker-compose up -d
sleep 90

## 查看状态
docker-compose ps

# 启动 dool 监控
# cd /tmp/ && python3 -m http.server 9527 &
# DOOL_FILE="/tmp/dool-sut.txt"
# nohup dool --nocolor --bytes --time --cpu --sys --mem --vm --net --net-packets --disk --io --disk-wait --top-cpu --top-io --freespace all 60 \
#   1> ${DOOL_FILE} 2>&1 &
