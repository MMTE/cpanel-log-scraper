#!/usr/bin/env bash
# cpanel-log-scraper — full one-shot diagnostic collection for a cPanel /
# CloudLinux / Moodle host.
#
# Usage:
#   sudo bash collect.sh                  # collects everything into a timestamped dir
#   sudo bash collect.sh --no-tar         # leaves the directory, doesn't tar it
#   sudo bash collect.sh --skip mysql     # skip a section (system|kernel|sysstat|apache|phpfpm|mysql|cloudlinux|cpanel|moodle|network)
#
# Produces: ./cpanel-snapshot-<host>-<YYYYMMDD-HHMM>.tar.gz
#
# Safe to run on production. Each subcommand is timed out and captured
# best-effort; the script never aborts on a single failure. Sensitive files
# (my.cnf, cpanel.config) are masked for `password=` style lines before
# packaging. **You are still responsible for reviewing the tarball** before
# sharing it.

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
HOST=$(hostname -s 2>/dev/null || hostname)
STAMP=$(date +%Y%m%d-%H%M)
export OUTDIR="${PWD}/cpanel-snapshot-${HOST}-${STAMP}"
export CMD_TIMEOUT=30
TAR=1
SKIP=()

while [ $# -gt 0 ]; do
  case "$1" in
    --no-tar)  TAR=0 ;;
    --skip)    shift; SKIP+=("$1") ;;
    --timeout) shift; CMD_TIMEOUT="$1" ;;
    -h|--help) sed -n '2,18p' "$0"; exit 0 ;;
    *) echo "Unknown arg: $1" >&2; exit 2 ;;
  esac
  shift
done

if [ "$(id -u)" -ne 0 ]; then
  echo "WARNING: not running as root. Many cPanel/CloudLinux paths require root." >&2
fi

mkdir -p "$OUTDIR"

# shellcheck source=lib/common.sh
. "$HERE/lib/common.sh"

log "Collecting into $OUTDIR"
log "Timeout per command: ${CMD_TIMEOUT}s"
log "Host: $HOST  Date: $(date -u '+%Y-%m-%d %H:%M:%S UTC')"

# Manifest header
{
  echo "cpanel-log-scraper run on $(date -u '+%Y-%m-%d %H:%M:%S UTC')"
  echo "Host: $(hostname -f 2>/dev/null || hostname)"
  echo "Kernel: $(uname -r)"
  echo "Working dir: $OUTDIR"
  echo "Skipped sections: ${SKIP[*]:-none}"
  echo ""
} > "$OUTDIR/00_MANIFEST.txt"

skipped() {
  local name="$1"
  for s in "${SKIP[@]:-}"; do
    [ "$s" = "$name" ] && return 0
  done
  return 1
}

run_section() {
  local name="$1" file="$2"
  if skipped "$name"; then
    log "Skipping section: $name (per --skip)"
    return
  fi
  if [ -r "$HERE/lib/$file" ]; then
    # shellcheck disable=SC1090
    . "$HERE/lib/$file"
  else
    err "Missing $HERE/lib/$file"
  fi
}

run_section system     01_system.sh
run_section kernel     02_kernel_oom.sh
run_section sysstat    03_sysstat.sh
run_section apache     04_apache.sh
run_section phpfpm     05_phpfpm.sh
run_section mysql      06_mysql.sh
run_section cloudlinux 07_cloudlinux.sh
run_section cpanel     08_cpanel.sh
run_section moodle     09_moodle.sh
run_section network    10_network.sh

# Finalize manifest
{
  echo ""
  echo "Files produced ($(ls "$OUTDIR" | wc -l) total):"
  cd "$OUTDIR" && ls -la | awk 'NR>1 {printf "  %-60s %s\n", $NF, $5}'
} >> "$OUTDIR/00_MANIFEST.txt"

section "Done"
log "Files written to $OUTDIR ($(du -sh "$OUTDIR" | awk '{print $1}'))"

if [ "$TAR" -eq 1 ]; then
  TARBALL="${OUTDIR}.tar.gz"
  log "Packaging into $TARBALL"
  tar czf "$TARBALL" -C "$(dirname "$OUTDIR")" "$(basename "$OUTDIR")" \
    && ok "Tarball: $TARBALL ($(du -sh "$TARBALL" | awk '{print $1}'))" \
    || err "Tar failed; raw directory is at $OUTDIR"
  log ""
  log "Transfer it off the host with e.g.:"
  log "    scp $TARBALL user@dest:/path/"
fi
