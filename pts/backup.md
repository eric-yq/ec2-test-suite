# 新测试项目待验证：
- phoronix-test-suite benchmark system/selenium  ❌ No display server was found, skippin
- phoronix-test-suite benchmark compress-7zip ✅ 加入标准测试
- phoronix-test-suite benchmark glibc-bench ✅ 不加入
- phoronix-test-suite benchmark spacy ✅ 加入标准测试

- 新增加 LiteRT：选择其中4 项测试。
- onednn: aarch64 安装问题较多，以后再确认。❌
- onnx: 需要调整 install.sh 和 downloads.xml ✅ 

################################################################################################
# 测试项备注：
- pgbench：i9g.4xlarge 上，在 clients=50 时，CPU 利用率就打满了，因此考虑只测试到 100 即可。
- mariadb 数据量太小，体现不到磁盘读写，重构为 local/mariadb-ec2

################################################################################################
# 有问题的测试项目：
- tidb：下载链接有问题。
- memcached: 运行有 hung 死的问题。
- tjbench：r8g 上段错误
- lczero：opencl相关测试coredump

################################################################################################
# 去掉的测试项：
- blogbench：年代久远，不要了。
- nginx：不要了
