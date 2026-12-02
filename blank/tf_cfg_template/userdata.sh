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
    # sleep 60
    systemctl start userdata.service
    exit 0
fi

################################################################################################################ 

SUT_NAME="SUT_XXX"

## 获取代码
cd /root/ && yum install -y git
git clone https://github.com/eric-yq/ec2-test-suite.git

########################################################################################################
## 安装各种依赖关系
bash ~/ec2-test-suite/${SUT_NAME}/scripts/01_install_dependency.sh
source /root/.bashrc

########################################################################################################
## 安装 Phoronix
wget -nv https://github.com/phoronix-test-suite/phoronix-test-suite/releases/download/v10.8.4/phoronix-test-suite-10.8.4.tar.gz
tar zxf phoronix-test-suite-10.8.4.tar.gz
cd ~/phoronix-test-suite/pts-core/commands/
cp ./batch_setup.php ./batch_setup.php.original.bak
sed -i.original.bak \
  -e "s:test identifier', true:test identifier', false:g" \
  -e "s:test description', true:test description', false:g" \
  -e "s:saved results file-name', true:saved results file-name', false:g" \
  ./batch_setup.php
cd ~/phoronix-test-suite/
./install-sh
## PTS：setup default user-configuration in /etc/phoronix-test-suite.xml
## following command use /usr/share/phoronix-test-suite/pts-core/commands/batch_setup.php
phoronix-test-suite batch-setup

########################################################################################################
## 提前在后台下载一些大文件
nohup bash ~/ec2-test-suite/${SUT_NAME}/scripts/03_download_test_files.sh 1>/tmp/download_test_files.log 2>&1 &

####################################################################################################
echo "[Info] Complete to prepare PTS env."
####################################################################################################
# 临时测试项目
####################################################################################################
# bash ~/ec2-test-suite/${SUT_NAME}/tests/pyperformance.sh

