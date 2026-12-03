#!/bin/bash 

cleanup() {
  # 1. 杀掉残留进程（如果本机有你自己长期运行的同名服务，要把它从名单里去掉）
  # pkill -9 -f "run_benchmark|pyperformance|postgres|redis-server|valkey-server|memtier|qdrant" 2>/dev/null
  # 2. 清理没有进程挂载的共享内存段
  ipcs -m | awk 'NR>3 && $6==0 {print $2}' | xargs -r -n1 ipcrm -m 2>/dev/null
  # 3. 清理 tmpfs 里的临时文件（只删最近 10 小时内新建的）
  find /tmp /dev/shm -mindepth 1 -maxdepth 1 -mmin -600 ! -name 'systemd-*' -exec rm -rf {} + 2>/dev/null
  # 4. 刷盘，释放 page cache、dentry、inode 缓存
  sync; echo 3 > /proc/sys/vm/drop_caches
  # 5. 有 swap 时，把 swap 里的内容收回内存
  [ "$(swapon --show --noheadings | wc -l)" -gt 0 ] && swapoff -a && swapon -a
  # 6. 整理内存碎片
  echo 1 > /proc/sys/vm/compact_memory 2>/dev/null
  sleep 10
}

[[ "${BASH_SOURCE[0]}" == "$0" ]] && cleanup

