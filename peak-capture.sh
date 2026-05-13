#!/usr/bin/env bash
# peak-capture.sh — run this DURING a live exam class on the cPanel VM to
# capture how the system actually behaves under real load.
#
# Default: samples every 10 seconds for 1 hour. Writes to ./peak-capture-<stamp>/
# and tars it at the end.
#
# Usage:
#   sudo bash peak-capture.sh                       # 1 hour, 10s interval
#   sudo bash peak-capture.sh --duration 1800       # 30 minutes
#   sudo bash peak-capture.sh --interval 5          # 5-second samples
#   sudo bash peak-capture.sh --duration 7200 --interval 30
#
# Tip: start it just before a known busy class begins, and the dataset will
# capture login spike, midclass steady state, and ramp-down.

set -u

DURATION=3600     # seconds
INTERVAL=10       # seconds
while [ $# -gt 0 ]; do
  case "$1" in
    --duration) shift; DURATION="$1" ;;
    --interval) shift; INTERVAL="$1" ;;
    -h|--help)
      sed -n '2,17p' "$0"; exit 0 ;;
    *) echo "Unknown arg: $1" >&2; exit 2 ;;
  esac
  shift
done

if [ "$(id -u)" -ne 0 ]; then
  echo "WARNING: not running as root. Some metrics may be incomplete." >&2
fi

HOST=$(hostname -s 2>/dev/null || hostname)
STAMP=$(date +%Y%m%d-%H%M)
OUT="${PWD}/peak-capture-${HOST}-${STAMP}"
mkdir -p "$OUT"
COUNT=$(( DURATION / INTERVAL ))

# Header
{
  echo "Peak capture started: $(date -u '+%Y-%m-%d %H:%M:%S UTC')"
  echo "Duration: ${DURATION}s   Interval: ${INTERVAL}s   Samples: ${COUNT}"
  echo "Host: $(hostname -f 2>/dev/null || hostname)"
} > "$OUT/00_RUN_INFO.txt"

echo "Capturing for $((DURATION/60)) min, interval ${INTERVAL}s -> $OUT"

# Helper: launch a background sampler if its tool exists.
maybe_bg() {
  local tool="$1"; shift
  if command -v "$tool" >/dev/null 2>&1; then
    "$@" &
    echo "$!"
  else
    echo "skipped: $tool not installed" >> "$OUT/00_RUN_INFO.txt"
  fi
}

pids=()

# Continuous samplers
pids+=("$(maybe_bg vmstat   bash -c "vmstat $INTERVAL $COUNT > '$OUT/10_vmstat.txt' 2>&1")")
pids+=("$(maybe_bg mpstat   bash -c "mpstat -P ALL $INTERVAL $COUNT > '$OUT/11_mpstat.txt' 2>&1")")
pids+=("$(maybe_bg sar      bash -c "sar -r $INTERVAL $COUNT > '$OUT/12_sar_mem.txt' 2>&1")")
pids+=("$(maybe_bg sar      bash -c "sar -W $INTERVAL $COUNT > '$OUT/13_sar_swap.txt' 2>&1")")
pids+=("$(maybe_bg sar      bash -c "sar -n DEV $INTERVAL $COUNT > '$OUT/14_sar_net.txt' 2>&1")")
pids+=("$(maybe_bg iostat   bash -c "iostat -xz $INTERVAL $COUNT > '$OUT/15_iostat.txt' 2>&1")")
pids+=("$(maybe_bg pidstat  bash -c "pidstat -r -u $INTERVAL $COUNT > '$OUT/16_pidstat.txt' 2>&1")")

# Periodic snapshot loop — captures process / connection state every interval
(
  for i in $(seq 1 "$COUNT"); do
    {
      echo "=========================================="
      echo "=== sample $i at $(date -u '+%H:%M:%S UTC') ==="
      echo "=========================================="
      echo ""
      echo "--- free -m ---"
      free -m
      echo ""
      echo "--- load + processes ---"
      uptime
      echo ""
      echo "--- top 15 by RSS ---"
      ps -eo pid,rss,pcpu,comm --sort=-rss | head -16
      echo ""
      echo "--- php-fpm/lsphp count & total RSS ---"
      ps -eo rss,comm 2>/dev/null | awk '/php-fpm|php_fpm|lsphp/{n++; sum+=$1} END{printf "  processes=%d  total_rss_MB=%.0f\n", n, sum/1024}'
      echo ""
      echo "--- TCP states ---"
      ss -tan 2>/dev/null | awk 'NR>1{print $1}' | sort | uniq -c | sort -rn
      echo ""
      echo "--- ESTABLISHED to local ports ---"
      ss -tan state established 2>/dev/null | awk 'NR>1{print $4}' | awk -F: '{print $NF}' | sort | uniq -c | sort -rn | head -10
      echo ""
      echo "--- MySQL processlist (top 10 by Time) ---"
      if command -v mysql >/dev/null 2>&1; then
        local_args=""
        [ -r /root/.my.cnf ] && local_args="--defaults-file=/root/.my.cnf"
        timeout 5 mysql $local_args -e "SELECT id, db, command, time, state, LEFT(info,80) AS info FROM information_schema.processlist ORDER BY time DESC LIMIT 10;" 2>/dev/null
      fi
      echo ""
    } >> "$OUT/20_snapshot_loop.txt"
    sleep "$INTERVAL"
  done
) &
pids+=("$!")

# LVE top snapshot if CloudLinux is present
if command -v lvetop >/dev/null 2>&1; then
  (
    for i in $(seq 1 "$COUNT"); do
      {
        echo "=== lvetop sample $i at $(date -u '+%H:%M:%S UTC') ==="
        echo q | lvetop -n 1 2>/dev/null | head -40
        echo ""
      } >> "$OUT/30_lvetop_loop.txt"
      sleep "$INTERVAL"
    done
  ) &
  pids+=("$!")
fi

echo "Background samplers started (PIDs: ${pids[*]})."
echo "Waiting ${DURATION}s for capture to finish..."
wait

{
  echo "Peak capture finished: $(date -u '+%Y-%m-%d %H:%M:%S UTC')"
} >> "$OUT/00_RUN_INFO.txt"

TARBALL="${OUT}.tar.gz"
tar czf "$TARBALL" -C "$(dirname "$OUT")" "$(basename "$OUT")" \
  && echo "Done. Tarball: $TARBALL ($(du -sh "$TARBALL" | awk '{print $1}'))" \
  || echo "Tar failed; raw dir at $OUT"
