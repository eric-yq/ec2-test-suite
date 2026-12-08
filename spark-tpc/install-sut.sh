#!/bin/bash
# =============================================================================
# spark-tpc-bench.sh — 单机 Spark TPC-DS / TPC-H 一键基准测试（不依赖 Phoronix）
#
# 适用：全新 Amazon Linux 2023 EC2 实例（x86_64 / aarch64 均可），root 运行
# 流程：依赖安装 → 存储准备(实例存储 NVMe 自动 RAID0) → Spark/工具安装 →
#       并行数据生成 → 转 Parquet → 查询运行 → 结果汇总
#
# 用法示例：
#   ./spark-tpc-bench.sh -b all   -s 100             # TPC-DS + TPC-H，SF=100，每条查询跑 3 次
#   ./spark-tpc-bench.sh -b tpcds -s 1000 -i 1       # 只跑 TPC-DS，SF=1000，每条 1 次
#   ./spark-tpc-bench.sh -b tpch  -s 100 -G          # 复用已生成的 Parquet，只跑查询
#   ./spark-tpc-bench.sh -b tpcds -s 100 -q q3,q14a,q64
# 建议放在 tmux 里运行：tmux new -s tpc './spark-tpc-bench.sh -b all -s 100; bash'
# =============================================================================

echo "waiting."
