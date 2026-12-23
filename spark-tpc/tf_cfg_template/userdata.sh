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
#####################################################################################

SUT_NAME="SUT_XXX"

yum install -yq git

## 获取代码
cd /root/
git clone https://github.com/eric-yq/ec2-test-suite.git

# 示例：分别执行 tpch 和 tpcds 的 sf=1000 benchmark
# ./spark-tpc-bench.sh -b tpch  -s 1000 -i 3
# ./spark-tpc-bench.sh -b tpcds -s 1000 -i 3

## 测试数据量：
# i8gd.4xlarge 等实例建议 SF=1000，
# r8gd.4xlarge 建议 SF=300
# EBS 实例建议 SF=300（需要 EBS 1000G）, SF=400(需要 EBS 1200G)
# 采用 EBS 时，实例建议 8xlarge，EBS 性能为稳定性能（非 burst）
ITYPE=$(ec2-metadata --quiet --instance-type 2>/dev/null)
case "$ITYPE" in
  i4i.4xlarge|i7i.4xlarge|i8g.4xlarge|i9g.4xlarge) DEFAULT_SF=1000 ;;
  *)            DEFAULT_SF=500  ;;
esac
SF=${SF:-$DEFAULT_SF}        # 运行前设置了 SF 就用你设的值，比如 SF=100 ./xxx.sh
echo "[Info] 实例 $ITYPE，测试数据量 SF=$SF"
# 执行 TPC-H
bash ec2-test-suite/${SUT_NAME}/install-sut.sh -b tpch  -s $SF -i 3
# 执行 TPC-DS
# bash ec2-test-suite/${SUT_NAME}/install-sut.sh -b tpcds -s $SF -i 3

## Disable 服务，这样 reboot 后不会再次执行
# systemctl disable userdata.service

# 停止实例
INSTANCE_ID=$(ec2-metadata --quiet --instance-id)
REGION_ID=$(ec2-metadata --quiet --region)
aws ec2 terminate-instances --instance-ids "${INSTANCE_ID}" --region "${REGION_ID}"
