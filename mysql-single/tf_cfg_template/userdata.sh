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
    # systemctl enable userdata.service
    
    echo "已创建并启用 systemd 服务 userdata.service"

    ### 等待 60 秒再执行 userdata 脚本
    sleep 60
    systemctl start userdata.service
    exit 0
fi

SUT_NAME="SUT_XXX"

yum install -y git awscli-2

##################################################################################################
# 如果有本地 SSD 盘，则设置磁盘lvm stripe，会自动挂载在 /data 目录。
cd /root/
git clone https://github.com/eric-yq/ec2-test-suite.git
bash ec2-test-suite/tools/setup_nvme_instance_store.sh
# 创建一个 /data 目录，如果没有本地 SSD 盘，上一步不会创建 /data 目录。
mkdir -p /data

##################################################################################################
# 安装 mysql
cd ec2-test-suite/${SUT_NAME}
bash install-sut.sh ${SUT_NAME}

## Disable 服务，这样 reboot 后不会再次执行
# systemctl disable userdata.service

##################################################################################################
# 安装 hammerdb：旧的 4.4 版本没有 arm 安装包，升级升到 6.1 版本(Oct 23, 2026)
echo "[Info] Installing HammerDB for MySQL benchmark..."
# cd /root/ && \
# wget https://github.com/TPC-Council/HammerDB/releases/download/v4.4/HammerDB-4.4-Linux.tar.gz > /dev/null && \
# tar zxf HammerDB-4.4-Linux.tar.gz && \
# rm -rf HammerDB-4.4-Linux.tar.gz && \
yum install -yq https://github.com/TPC-Council/HammerDB/releases/download/v6.1/hammerdb-6.1-1.el9.$(arch).rpm
# 准备运行时依赖包
cd /tmp
yum install -yq https://dev.mysql.com/get/mysql84-community-release-el9-1.noarch.rpm && \
yum download --repo mysql-8.4-lts-community mysql-community-libs  && \
rpm2cpio mysql-community-libs-8.4*.$(arch).rpm | cpio -idmv './usr/lib64/mysql/libmysqlclient.so.24*' && \
mkdir -p /opt/mysql84-libs && cp -a usr/lib64/mysql/libmysqlclient.so.24* /opt/mysql84-libs/ && \
echo /opt/mysql84-libs > /etc/ld.so.conf.d/mysql84.conf && ldconfig && \
echo "[Info] HammerDB installation complete"

##################################################################################################
# 执行环境信息：数据量按照是否带有本地盘设置。
INSTANCE_IP_MASTER=$(ec2-metadata --quiet --local-ipv4)
ins=$(ec2-metadata --quiet --instance-type)
## 获取实例标称内存容量
MEM_GB=$(( $(aws ec2 describe-instance-types --instance-types $ins \
  --query 'InstanceTypes[0].MemoryInfo.SizeInMiB' --output text) / 1024 ))
echo "[Info] 实例内存容量为：${MEM_GB}"
## 根据是否包含本地盘来设置数据量
if lsblk -dno MODEL | grep -q "Instance Storage"; then
  echo "[Info] 有实例存储：$(lsblk -dno NAME,MODEL | grep -c 'Instance Storage') 块"
  let data_size=${MEM_GB}*200/100
else
  echo "[Info] 没有实例存储，只有 EBS"
  let data_size=${MEM_GB}*100/100
fi
echo "[Info] 测试数据量设置为：${data_size} GB"

##################################################################################################
## 准备数据
cd /root/ec2-test-suite/mysql-single/
bash mysql-benchmark_v2_prepare.sh ${INSTANCE_IP_MASTER} ${data_size} ${ins} 

##################################################################################################
## 使用不同的vuser执行benchmark
# bash mysql-benchmark_v2_run.sh ${INSTANCE_IP_MASTER} 6 3 ${data_size} ${ins} 
bash mysql-benchmark_v2_run.sh ${INSTANCE_IP_MASTER} 60  1 ${data_size} ${ins} 
bash mysql-benchmark_v2_run.sh ${INSTANCE_IP_MASTER} 60  2 ${data_size} ${ins} 
bash mysql-benchmark_v2_run.sh ${INSTANCE_IP_MASTER} 60  4 ${data_size} ${ins} 
bash mysql-benchmark_v2_run.sh ${INSTANCE_IP_MASTER} 60  6 ${data_size} ${ins} 
bash mysql-benchmark_v2_run.sh ${INSTANCE_IP_MASTER} 60  8 ${data_size} ${ins} 
bash mysql-benchmark_v2_run.sh ${INSTANCE_IP_MASTER} 30 10 ${data_size} ${ins} 
bash mysql-benchmark_v2_run.sh ${INSTANCE_IP_MASTER} 30 12 ${data_size} ${ins} 
bash mysql-benchmark_v2_run.sh ${INSTANCE_IP_MASTER} 30 16 ${data_size} ${ins} 

echo "[Info] Complete to run MySQL HammerDB benchmark."

##################################################################################################
## 保存结果并上传到 S3 bucket
cd /root/
RESULT_FILE="${SUT_NAME}-${ins}-${INSTANCE_IP_MASTER}.tar.gz"
tar czf  ${RESULT_FILE} benchmark-result-files/* && \
aws_s3_bucket_name=$(aws s3 ls | awk '{print $3}' | grep ec2-core-benchmark | head -1) && \
aws s3 cp ${RESULT_FILE} s3://${aws_s3_bucket_name}/result_mysql-single/ && \
echo "[Info] Upload ${RESULT_FILE} to s3://${aws_s3_bucket_name} ."

##################################################################################################
# 停止实例
INSTANCE_ID=$(ec2-metadata --quiet --instance-id)
REGION_ID=$(ec2-metadata --quiet --region)
aws ec2 terminate-instances --instance-ids "${INSTANCE_ID}" --region "${REGION_ID}"