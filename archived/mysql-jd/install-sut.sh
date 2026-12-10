#!/bin/bash

SUT_NAME=${1}
echo "$0: Install SUT_NAME: ${SUT_NAME}"

## functions
install_public_tools(){
	$PKGCMD update -y
	$PKGCMD install -y dmidecode net-tools htop git python3-pip
	pip3 install dool
}
install_mysql(){
    wget https://repo.mysql.com//${MYSQL_REPO}
    rpm -Uvh ${MYSQL_REPO}
    $PKGCMD install -y mysql-server --nogpgcheck
    $PKGCMD install -y mysql-devel --nogpgcheck
    $PKGCMD install -y mysql --nogpgcheck
}
modify_mycnf(){
	## 修改配置文件
    cp ${MYSQL_CONF} ${MYSQL_CONF}.bak
    IPADDR=$(ifconfig | grep "inet " | grep -v "127.0.0.1" | awk -F " " '{print $2}')
    sed -i "s/127.0.0.1/${IPADDR}/g" ${MYSQL_CONF}
    
    
	## 获取 CPU数 和 内存数量（MB）
	CPU_CORES=$(nproc)
	MEM_TOTAL_MB=$(free -m |grep Mem | awk -F " " '{print $2}')

	## 变量计算
	let XXX=${MEM_TOTAL_MB}*75/100

    mkdir -p /data/
    cat << EOF > ${MYSQL_CONF}
[mysqld]
server-id=123
datadir=/data/
log-bin=/data/mysql-bin
socket=/var/lib/mysql/mysql.sock
log-error=/var/log/mysqld.log
pid-file=/var/run/mysqld/mysqld.pid

######################################################
## yuanquan : performance related configrations
## if on EBS: suggest disable them all;
## if on instance store: suggest enable them all;
performance_schema=off
skip_log_bin=1
innodb_flush_log_at_trx_commit=1
binlog_expire_logs_seconds=3600
######################################################
# general
max_connections=4000
max_connect_errors=100000
table_open_cache=8000
table_open_cache_instances=16
back_log=1500
default_password_lifetime=0
ssl=0
max_prepared_stmt_count=1000000
character_set_server=latin1
collation_server=latin1_swedish_ci
transaction_isolation=REPEATABLE-READ
# files
innodb_file_per_table
innodb_log_file_size=2048M
innodb_log_files_in_group=16
innodb_open_files=4000
# buffers
innodb_buffer_pool_size=${XXX}M
innodb_buffer_pool_instances=16	
innodb_log_buffer_size=64M
# tune
# innodb_page_size=8192
innodb_doublewrite=0
innodb_thread_concurrency=0
innodb_max_dirty_pages_pct=90
innodb_max_dirty_pages_pct_lwm=10
join_buffer_size=4MB
sort_buffer_size=4MB
innodb_use_native_aio=1
innodb_stats_persistent=1
innodb_spin_wait_delay=6
innodb_max_purge_lag_delay=300000
innodb_max_purge_lag=0
innodb_flush_method=O_DIRECT
innodb_checksum_algorithm=none
innodb_io_capacity=10000
innodb_io_capacity_max=20000
innodb_lru_scan_depth=9000
innodb_change_buffering=none
innodb_read_only=0
innodb_page_cleaners=4
innodb_undo_log_truncate=off
# perf special
innodb_adaptive_flushing=1
innodb_flush_neighbors=0
innodb_read_io_threads=16
innodb_write_io_threads=16
innodb_purge_threads=4
innodb_adaptive_hash_index=0
# 20240815-new-added
innodb_use_fdatasync=ON
# From JD config
tmp_table_size=256MB
max_heap_table_size=256MB
read_buffer_size=2MB
read_rnd_buffer_size=8MB
table_definition_cache=2000
skip-name-resolve=1
EOF

    systemctl restart ${MYSQL_SERVICE}
	systemctl status  ${MYSQL_SERVICE}
}
init_start_mysql(){
	MYSQL_INIT_PASSWORD=$(grep 'temporary password' /var/log/mysqld.log | awk '{print $NF}')
	if [[ x${MYSQL_INIT_PASSWORD} == x ]]; then
        MYSQL_CMD_OPTIONS=""
    else 
        MYSQL_CMD_OPTIONS="--connect-expired-password -uroot -p${MYSQL_INIT_PASSWORD}"
    fi
    ## 修改初始密码
    cat create_remote_login_user.sql
	mysql ${MYSQL_CMD_OPTIONS} < create_remote_login_user.sql
}

# 主要流程
## 获取OS 、CPU 架构信息。
OS_NAME=$(egrep ^NAME /etc/os-release | awk -F "\"" '{print $2}')
OS_VERSION=$(egrep ^VERSION_ID /etc/os-release | awk -F "\"" '{print $2}') 
if   [[ "$OS_NAME" == "Amazon Linux" ]]; then
	if   [[ "$OS_VERSION" == "2" ]]; then
		PKGCMD=yum
		PKGCMD1=amazon-linux-extras
		MYSQL_REPO="mysql80-community-release-el7-7.noarch.rpm"
	elif [[ "$OS_VERSION" == "2023" ]]; then
		PKGCMD=dnf
		PKGCMD1=dnf
		MYSQL_REPO="mysql80-community-release-el9.rpm"
	else
		echo "$0: $OS_NAME $OS_VERSION not supported"
		exit 1
	fi
		
	# mysql conf
	MYSQL_SERVICE="mysqld"
	MYSQL_CONF="/etc/my.cnf"

	# 修改初始密码，
	cat << EOF > create_remote_login_user.sql
alter user 'root'@'localhost' identified with mysql_native_password by 'DoNotChangeMe@@123';
set global validate_password.policy=0;
alter user 'root'@'localhost' identified with mysql_native_password by 'gv2mysql';
create user 'root'@'%' identified with mysql_native_password by 'gv2mysql';
grant all privileges on *.* to 'root'@'%' with grant option;
flush privileges;
EOF

elif [[ "$OS_NAME" == "Ubuntu" ]]; then
	PKGCMD=apt
	PKGCMD1=apt
		
	# mysql conf
	MYSQL_SERVICE="mysql"
	MYSQL_CONF="/etc/mysql/mysql.conf.d/mysqld.cnf"
	
	# 修改初始密码
	cat << EOF > create_remote_login_user.sql
alter user 'root'@'localhost' identified with mysql_native_password by 'gv2mysql';
create user 'root'@'%' identified with mysql_native_password by 'gv2mysql';
grant all privileges on *.* to 'root'@'%' with grant option;
flush privileges;
EOF
	
else
	echo "$0: $OS_NAME not supported"
	exit 1
fi

# mysql installation
install_public_tools
install_mysql
modify_mycnf
init_start_mysql

# 启动 dool 监控
cd /tmp/ && python3 -m http.server 9527 &
DOOL_FILE="/tmp/dool-sut.txt"
nohup dool --nocolor --bytes --time --cpu --sys --mem --vm --net --net-packets --disk --io --disk-wait --top-cpu --top-io --freespace all 60 \
  1> ${DOOL_FILE} 2>&1 &