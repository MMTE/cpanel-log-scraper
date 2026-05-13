#!/usr/bin/env bash
# bbb-collect.sh — minimal companion script for BigBlueButton VMs.
# Run this on each BBB server (separate from collect.sh, which is for cPanel).
#
# Usage:
#   sudo bash bbb-collect.sh                 # snapshot now
#   sudo bash bbb-collect.sh --duration 1800 # also sample fs_cli channels every 30s for 30 min
#
# Produces ./bbb-snapshot-<host>-<stamp>.tar.gz

set -u

DURATION=0
INTERVAL=30
while [ $# -gt 0 ]; do
  case "$1" in
    --duration) shift; DURATION="$1" ;;
    --interval) shift; INTERVAL="$1" ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "Unknown arg: $1" >&2; exit 2 ;;
  esac
  shift
done

HOST=$(hostname -s 2>/dev/null || hostname)
STAMP=$(date +%Y%m%d-%H%M)
OUT="${PWD}/bbb-snapshot-${HOST}-${STAMP}"
mkdir -p "$OUT"

echo "Collecting BBB diagnostics into $OUT"

# --- 1. System ---
uname -a                                   > "$OUT/01_uname.txt"
cat /etc/os-release                        > "$OUT/02_os.txt" 2>/dev/null
uptime                                     > "$OUT/03_uptime.txt"
free -m                                    > "$OUT/04_free.txt"
cat /proc/cpuinfo | grep -E 'model name|processor' > "$OUT/05_cpuinfo.txt"
nproc                                      > "$OUT/06_nproc.txt"
df -hT                                     > "$OUT/07_df.txt"
swapon --show                              > "$OUT/08_swap.txt"

# --- 2. BBB self-check ---
if command -v bbb-conf >/dev/null 2>&1; then
  bbb-conf --status                        > "$OUT/10_bbb_status.txt"  2>&1
  bbb-conf --check                         > "$OUT/11_bbb_check.txt"   2>&1
  bbb-conf --secret                        > "$OUT/12_bbb_secret.txt"  2>&1
  bbb-conf --version                       > "$OUT/13_bbb_version.txt" 2>&1
fi

# --- 3. Config files ---
cp -p /etc/bigbluebutton/bbb-web/bbb-web.properties \
   "$OUT/20_bbb_web_props.txt" 2>/dev/null
cp -p /etc/bigbluebutton/bbb-conf/apply-config.sh \
   "$OUT/21_apply_config.txt"  2>/dev/null
cp -p /usr/share/bbb-web/WEB-INF/classes/bigbluebutton.properties \
   "$OUT/22_bigbluebutton.properties.txt" 2>/dev/null
cp -p /usr/share/bbb-web/run-prod.sh "$OUT/23_bbb_web_run.txt" 2>/dev/null
# Java heap setting — critical for sizing
grep -E "Xmx|Xms" /usr/share/bbb-web/run-prod.sh /etc/bigbluebutton/* 2>/dev/null \
  > "$OUT/24_java_heap_settings.txt"

# --- 4. FreeSWITCH channels (peak indicator) ---
if command -v fs_cli >/dev/null 2>&1; then
  fs_cli -x 'show channels count'      > "$OUT/30_fs_channels_count.txt"     2>&1
  fs_cli -x 'show channels'            > "$OUT/31_fs_channels_detail.txt"    2>&1
  fs_cli -x 'show calls count'         > "$OUT/32_fs_calls_count.txt"        2>&1
  fs_cli -x 'sofia status'             > "$OUT/33_fs_sofia_status.txt"       2>&1
fi

# --- 5. Process memory ---
ps -eo pid,rss,vsz,pcpu,comm --sort=-rss | head -30 > "$OUT/40_top_processes.txt"
for proc in freeswitch kurento-media-server node java; do
  ps -eo pid,rss,vsz,pcpu,comm,args | grep -E "$proc" | grep -v grep \
    >> "$OUT/41_bbb_process_details.txt"
done

# --- 6. Logs (last 7 days, tail) ---
for log in \
  /var/log/bigbluebutton/bbb-web.log \
  /var/log/bigbluebutton/freeswitch.log \
  /var/log/bigbluebutton/kurento-media-server.log \
  /var/log/bigbluebutton/bbb-rap-worker.log \
  /var/log/syslog \
  /var/log/nginx/bigbluebutton.access.log \
  /var/log/nginx/bigbluebutton.error.log
do
  if [ -r "$log" ]; then
    name=$(echo "$log" | tr '/' '_' | sed 's/^_//')
    tail -n 3000 "$log" > "$OUT/50_log_${name}.txt" 2>&1
  fi
done

# --- 7. nginx config (BBB uses nginx as the front door) ---
cp -p /etc/nginx/sites-enabled/bigbluebutton "$OUT/60_nginx_bbb.conf" 2>/dev/null

# --- 8. systemd unit states (which BBB services are running?) ---
systemctl --no-pager list-units 'bbb-*' 'freeswitch*' 'kurento*' 'nginx*' \
  > "$OUT/70_systemd_units.txt" 2>&1

# --- 9. Connection counts ---
ss -s                                       > "$OUT/80_ss_summary.txt"
ss -tan | awk 'NR>1{print $1}' | sort | uniq -c > "$OUT/81_tcp_states.txt"
# WebRTC traffic uses UDP — show UDP listeners
ss -uan | head -50                          > "$OUT/82_udp_state.txt"

# --- 10. Optional time-bounded fs_cli sampling during a live class ---
if [ "$DURATION" -gt 0 ] && command -v fs_cli >/dev/null 2>&1; then
  count=$(( DURATION / INTERVAL ))
  (
    for i in $(seq 1 "$count"); do
      {
        echo "=== $(date -u '+%H:%M:%S UTC')  sample $i/$count ==="
        echo "--- channels ---"
        fs_cli -x 'show channels count' 2>/dev/null
        echo "--- calls ---"
        fs_cli -x 'show calls count' 2>/dev/null
        echo "--- mem ---"
        free -m | head -3
        echo "--- freeswitch RSS ---"
        ps -eo rss,comm | awk '/freeswitch/{print}' | head
        echo
      } >> "$OUT/90_live_sampling.txt"
      sleep "$INTERVAL"
    done
  ) &
  echo "Live sampling for ${DURATION}s in background (pid $!)"
  wait
fi

TARBALL="${OUT}.tar.gz"
tar czf "$TARBALL" -C "$(dirname "$OUT")" "$(basename "$OUT")" \
  && echo "Done. Tarball: $TARBALL ($(du -sh "$TARBALL" | awk '{print $1}'))" \
  || echo "Tar failed; raw dir at $OUT"
