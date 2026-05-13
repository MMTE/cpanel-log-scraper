#!/usr/bin/env bash
# Moodle-specific: site discovery, sizes, user/course/session counts.
section "09 — Moodle sites & DB-level usage"

# Discover Moodle installs by scanning public_html for config.php with "moodle" inside.
log "Scanning for Moodle installs..."
mapfile -t MOODLES < <(
  find /home -maxdepth 5 -name config.php -path "*/public_html/*" 2>/dev/null \
    | xargs -I{} grep -l "CFG->wwwroot" {} 2>/dev/null \
    | xargs -I{} grep -lE 'moodle|CFG->dataroot' {} 2>/dev/null
)

if [ "${#MOODLES[@]}" -eq 0 ]; then
  warn "No Moodle installs detected under /home — section 09 will be sparse"
  echo "No Moodle installs detected" > "$OUTDIR/300_moodle_status.txt"
else
  ok "Found ${#MOODLES[@]} Moodle config(s)"
fi

# Per-Moodle metadata
{
  for cfg in "${MOODLES[@]}"; do
    echo "============================================================"
    echo "=== Moodle config: $cfg ==="
    echo "============================================================"
    site_dir=$(dirname "$cfg")
    # Pull connection settings (non-secret) and paths
    grep -E "CFG->(dbtype|dbhost|dbname|prefix|dataroot|wwwroot|directorypermissions|sessiontimeout)" "$cfg" \
      | sed -E "s/(['\"])[^'\"]*(password|pwd)[^'\"]*\1/\1<MASKED>\1/Ig"
    echo
    echo "Code dir: $site_dir"
    du -sh "$site_dir" 2>/dev/null
    # Dataroot
    dataroot=$(grep "CFG->dataroot" "$cfg" | grep -oE "['\"][^'\"]+['\"]" | tr -d "'\"" | head -1)
    if [ -n "$dataroot" ] && [ -d "$dataroot" ]; then
      echo "Dataroot: $dataroot"
      du -sh "$dataroot" 2>/dev/null
      # session count from dataroot (if file sessions, not DB sessions)
      if [ -d "$dataroot/sessions" ]; then
        echo "File sessions: $(find "$dataroot/sessions" -type f 2>/dev/null | wc -l)"
      fi
    fi
    echo
  done
} > "$OUTDIR/301_moodle_sites.txt" 2>&1
[ -s "$OUTDIR/301_moodle_sites.txt" ] && ok "301_moodle_sites.txt"

# Per-Moodle DB stats (users, courses, active sessions, log volume).
# Requires mysql access via /root/.my.cnf.
if have mysql && mysql_exec 'SELECT 1' >/dev/null 2>&1; then
  {
    for cfg in "${MOODLES[@]}"; do
      dbname=$(grep "CFG->dbname" "$cfg" | grep -oE "['\"][^'\"]+['\"]" | tr -d "'\"" | head -1)
      prefix=$(grep "CFG->prefix" "$cfg" | grep -oE "['\"][^'\"]+['\"]" | tr -d "'\"" | head -1)
      [ -z "$dbname" ] && continue
      [ -z "$prefix" ] && prefix="mdl_"
      echo "============================================================"
      echo "=== DB: $dbname  (prefix: $prefix) ==="
      echo "============================================================"
      echo "-- users (active/non-deleted) --"
      mysql_exec "USE \`$dbname\`; SELECT COUNT(*) FROM ${prefix}user WHERE deleted=0 AND suspended=0;"
      echo "-- users total --"
      mysql_exec "USE \`$dbname\`; SELECT COUNT(*) FROM ${prefix}user;"
      echo "-- courses --"
      mysql_exec "USE \`$dbname\`; SELECT COUNT(*) FROM ${prefix}course;"
      echo "-- visible courses --"
      mysql_exec "USE \`$dbname\`; SELECT COUNT(*) FROM ${prefix}course WHERE visible=1;"
      echo "-- active sessions (last 30 min) --"
      mysql_exec "USE \`$dbname\`; SELECT COUNT(*) FROM ${prefix}sessions WHERE timemodified > UNIX_TIMESTAMP()-1800;"
      echo "-- active sessions (last 24h) --"
      mysql_exec "USE \`$dbname\`; SELECT COUNT(*) FROM ${prefix}sessions WHERE timemodified > UNIX_TIMESTAMP()-86400;"
      echo "-- session-table rows (oldest/newest) --"
      mysql_exec "USE \`$dbname\`; SELECT FROM_UNIXTIME(MIN(timecreated)), FROM_UNIXTIME(MAX(timecreated)), COUNT(*) FROM ${prefix}sessions;"
      echo "-- standard log rows last 24h --"
      mysql_exec "USE \`$dbname\`; SELECT COUNT(*) FROM ${prefix}logstore_standard_log WHERE timecreated > UNIX_TIMESTAMP()-86400;" 2>/dev/null
      echo "-- standard log rows last 7d --"
      mysql_exec "USE \`$dbname\`; SELECT COUNT(*) FROM ${prefix}logstore_standard_log WHERE timecreated > UNIX_TIMESTAMP()-604800;" 2>/dev/null
      echo "-- top 10 actions in last 7d --"
      mysql_exec "USE \`$dbname\`; SELECT action, COUNT(*) AS n FROM ${prefix}logstore_standard_log WHERE timecreated > UNIX_TIMESTAMP()-604800 GROUP BY action ORDER BY n DESC LIMIT 10;" 2>/dev/null
      echo "-- cron task health --"
      mysql_exec "USE \`$dbname\`; SELECT classname, lastruntime, faildelay FROM ${prefix}task_scheduled WHERE disabled=0 ORDER BY lastruntime DESC LIMIT 20;" 2>/dev/null
      echo
    done
  } > "$OUTDIR/302_moodle_db_metrics.txt" 2>&1
  [ -s "$OUTDIR/302_moodle_db_metrics.txt" ] && ok "302_moodle_db_metrics.txt"
fi

# Hourly request rate to /login.php and /mod/quiz/ (proxy for class load)
run_sh 303_moodle_request_patterns.txt \
  "for log in /usr/local/apache/domlogs/*; do
     [ -f \"\$log\" ] || continue
     site=\$(basename \"\$log\")
     n=\$(grep -cE 'login\.php|/mod/quiz/' \"\$log\" 2>/dev/null)
     [ \"\$n\" -gt 100 ] && echo \"\$site  quiz/login_hits=\$n\"
   done 2>/dev/null | sort -t= -k2 -rn | head -30"
