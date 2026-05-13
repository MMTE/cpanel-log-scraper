#!/usr/bin/env bash
# Shared helpers for the cpanel-log-scraper collection scripts.
# Sourced by collect.sh / peak-capture.sh / bbb-collect.sh.

# Don't `set -e` — we want best-effort capture even if a tool errors.
set -u

# OUTDIR is set by the caller (collect.sh). Bail if not.
: "${OUTDIR:?common.sh requires OUTDIR to be set}"

# Cap any single command at this many seconds (safety net against hangs).
: "${CMD_TIMEOUT:=30}"

# ANSI helpers (skip if not a tty)
if [ -t 1 ]; then
  C_OK=$'\033[32m'; C_WARN=$'\033[33m'; C_ERR=$'\033[31m'; C_DIM=$'\033[90m'; C_RST=$'\033[0m'
else
  C_OK=''; C_WARN=''; C_ERR=''; C_DIM=''; C_RST=''
fi

log()   { printf '%s[%s]%s %s\n' "$C_DIM" "$(date +%H:%M:%S)" "$C_RST" "$*"; }
ok()    { printf '%s  ✓%s %s\n' "$C_OK"   "$C_RST" "$*"; }
warn()  { printf '%s  !%s %s\n' "$C_WARN" "$C_RST" "$*"; }
err()   { printf '%s  ✗%s %s\n' "$C_ERR"  "$C_RST" "$*"; }
section() { printf '\n%s== %s ==%s\n' "$C_OK" "$*" "$C_RST"; }

# run_cmd <out-filename> <command...>
# Runs the command with a timeout, captures stdout+stderr into $OUTDIR/<out-filename>,
# and reports success/failure. Does NOT abort the script on failure.
run_cmd() {
  local out="$1"; shift
  local path="$OUTDIR/$out"
  if timeout "${CMD_TIMEOUT}s" "$@" >"$path" 2>&1; then
    if [ -s "$path" ]; then
      ok "$out"
    else
      warn "$out (empty)"
    fi
  else
    local rc=$?
    if [ "$rc" -eq 124 ]; then
      err "$out (timeout after ${CMD_TIMEOUT}s)"
    else
      err "$out (exit $rc)"
    fi
  fi
}

# run_sh <out-filename> "shell pipeline string"
# Same as run_cmd but evaluates a shell string (for pipes / redirects).
run_sh() {
  local out="$1"; shift
  local path="$OUTDIR/$out"
  if timeout "${CMD_TIMEOUT}s" bash -c "$*" >"$path" 2>&1; then
    if [ -s "$path" ]; then
      ok "$out"
    else
      warn "$out (empty)"
    fi
  else
    local rc=$?
    if [ "$rc" -eq 124 ]; then
      err "$out (timeout)"
    else
      err "$out (exit $rc)"
    fi
  fi
}

# have <cmd> — returns 0 if command exists.
have() { command -v "$1" >/dev/null 2>&1; }

# copy_file <src> <out-filename> — best-effort file copy, never aborts.
copy_file() {
  local src="$1" out="$2"
  if [ -r "$src" ]; then
    cp -p "$src" "$OUTDIR/$out" 2>/dev/null && ok "$out (copied from $src)" || warn "$out (cp failed)"
  else
    warn "$out (source $src missing)"
  fi
}

# Mask common secret patterns in-place inside a file. Best-effort.
mask_secrets() {
  local f="$1"
  [ -r "$f" ] && [ -w "$f" ] || return 0
  sed -i -E \
    -e 's/(password[[:space:]]*=[[:space:]]*).+/\1<MASKED>/Ig' \
    -e 's/(pass[[:space:]]*=[[:space:]]*).+/\1<MASKED>/Ig' \
    -e 's/(DBPASS[[:space:]]*=[[:space:]]*).+/\1<MASKED>/Ig' \
    -e 's/(secret[[:space:]]*=[[:space:]]*).+/\1<MASKED>/Ig' \
    "$f"
}

# mysql_exec <sql>  — run a SQL statement using cPanel's root creds if available.
# cPanel stores the MySQL root pw in /root/.my.cnf typically; falls back to plain mysql.
mysql_exec() {
  if [ -r /root/.my.cnf ]; then
    timeout "${CMD_TIMEOUT}s" mysql --defaults-file=/root/.my.cnf -BNe "$1" 2>/dev/null
  else
    timeout "${CMD_TIMEOUT}s" mysql -BNe "$1" 2>/dev/null
  fi
}

# mysql_table <out-filename> <sql>  — capture a tabular query result.
mysql_table() {
  local out="$1"; local sql="$2"; local path="$OUTDIR/$out"
  local cmd="mysql"
  [ -r /root/.my.cnf ] && cmd="mysql --defaults-file=/root/.my.cnf"
  if timeout "${CMD_TIMEOUT}s" $cmd -e "$sql" >"$path" 2>&1; then
    if [ -s "$path" ]; then ok "$out"; else warn "$out (empty)"; fi
  else
    err "$out (mysql failed — check /root/.my.cnf)"
  fi
}
