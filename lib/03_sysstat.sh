#!/usr/bin/env bash
# sysstat (sar) historical CPU / memory / IO data. This is the highest-value
# artifact for sizing recommendations because it gives ~30 days of per-minute data.
section "03 — sysstat / sar historical data"

if ! have sar; then
  warn "sysstat not installed. To enable for future runs:"
  warn "    dnf install -y sysstat   # or yum install -y sysstat"
  warn "    systemctl enable --now sysstat   # or service sysstat start"
  echo "sysstat not installed at $(date)" > "$OUTDIR/30_sysstat_status.txt"
  return 0
fi

run_sh 30_sa_files.txt                'ls -la /var/log/sa/ 2>/dev/null'

# Capture summaries for the last N days where the binary file exists.
# Linux sa files are named sa01, sa02, ... (day of month). We probe up to 31.
for d in $(seq -w 1 31); do
  f="/var/log/sa/sa$d"
  if [ -f "$f" ]; then
    run_sh "31_sar_cpu_day${d}.txt"   "sar -u -f '$f' 2>/dev/null"
    run_sh "32_sar_mem_day${d}.txt"   "sar -r -f '$f' 2>/dev/null"
    run_sh "33_sar_load_day${d}.txt"  "sar -q -f '$f' 2>/dev/null"
    run_sh "34_sar_io_day${d}.txt"    "sar -b -f '$f' 2>/dev/null"
    run_sh "35_sar_swap_day${d}.txt"  "sar -W -f '$f' 2>/dev/null"
    run_sh "36_sar_net_day${d}.txt"   "sar -n DEV -f '$f' 2>/dev/null"
  fi
done

# Also bundle the binary sa files so we can re-query them later with different flags.
if compgen -G "/var/log/sa/sa[0-9]*" >/dev/null; then
  tar czf "$OUTDIR/39_sa_binary_files.tar.gz" -C /var/log sa/ 2>/dev/null \
    && ok "39_sa_binary_files.tar.gz (raw sa* archive)" \
    || warn "39_sa_binary_files.tar.gz (tar failed)"
fi
