#!/usr/bin/env bash
# System state and current resource consumption.
section "01 — System & current resources"

run_cmd 01_uname.txt                  uname -a
run_sh  02_os.txt                     'cat /etc/redhat-release /etc/os-release 2>/dev/null'
run_cmd 03_uptime.txt                 uptime
run_cmd 04_free.txt                   free -m
run_cmd 05_meminfo.txt                cat /proc/meminfo
run_sh  06_cpuinfo.txt                "grep -E 'model name|cpu MHz|processor' /proc/cpuinfo"
run_cmd 07_nproc.txt                  nproc
run_cmd 08_loadavg.txt                cat /proc/loadavg

# 30 seconds of vmstat to characterize current load (60s wall time)
log "Capturing 30s of vmstat — please wait..."
CMD_TIMEOUT=60 run_cmd 09_vmstat_30s.txt vmstat 1 30

run_sh  10_top_by_mem.txt             'top -b -n 1 -o %MEM | head -60'
run_sh  11_top_by_cpu.txt             'top -b -n 1 -o %CPU | head -60'
run_cmd 12_ps_tree.txt                ps auxf
run_cmd 13_df.txt                     df -hT
run_cmd 14_swap.txt                   swapon --show
run_sh  15_disk_partitions.txt        'lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINT,MODEL'

if have iostat; then
  log "Capturing 10× 2s iostat — please wait..."
  CMD_TIMEOUT=40 run_cmd 16_iostat.txt iostat -xz 2 10
else
  warn "iostat not installed (sysstat package) — skipping 16_iostat.txt"
fi

# Top RSS consumers, all processes
run_sh  17_top_rss_processes.txt      "ps -eo pid,user,rss,vsz,pcpu,comm --sort=-rss | head -40"
# Memory totals by process name
run_sh  18_rss_by_command.txt         "ps -eo rss,comm | awk 'NR>1{m[\$2]+=\$1} END {for(c in m) printf \"%10d MB  %s\n\", m[c]/1024, c}' | sort -rn | head -30"
