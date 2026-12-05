#!/bin/bash

source /root/.bashrc

cargo install core-to-core-latency > /dev/null
python3 -m pip install cython numpy pandas matplotlib > /dev/null
curl -o ~/heatmap.py https://raw.githubusercontent.com/eric-yq/ec2-test-suite/refs/heads/main/tools/heatmap.py
## 测试 core-to-core-latency，并通过 heatmap.py 生成热力图，执行3次。
cpu_model=$(dmidecode -t Processor | grep -i Version | awk -F':'  '{print $2}' | sed s"/^ //g")
NPROCS=$(nproc)
for i in {1..3} 
do
	~/.cargo/bin/core-to-core-latency 5000 --csv > ${CFG_DIR}/perf-core-to-core-latency-${i}.csv
	python3 ~/heatmap.py -f "${CFG_DIR}/perf-core-to-core-latency-${i}.csv" -o "${CFG_DIR}/perf-core-to-core-latency-heatmap-${i}.png" -c "${cpu_model}" -n ${NPROCS}
	sleep 5
done