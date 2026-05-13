#!/usr/bin/env bash
# PHP-FPM: pool configs and live process memory footprint.
# This is usually the #1 RAM consumer on a Moodle host.
section "05 — PHP-FPM pools and process memory"

# PHP versions installed via EA4
run_sh 60_php_versions.txt        'ls -d /opt/cpanel/ea-php*/ 2>/dev/null | sort'

# Per-version pool configuration (memory_limit, pm.max_children, etc.)
{
  for php in /opt/cpanel/ea-php*/; do
    v=$(basename "$php")
    echo "============================================================"
    echo "=== $v ==="
    echo "============================================================"
    echo
    echo "--- php-fpm.conf ---"
    cat "$php/root/etc/php-fpm.conf" 2>/dev/null
    echo
    echo "--- pools (php-fpm.d/*.conf) ---"
    ls "$php/root/etc/php-fpm.d/" 2>/dev/null
    echo
    cat "$php/root/etc/php-fpm.d/"*.conf 2>/dev/null
    echo
    echo "--- php.ini memory_limit / opcache settings ---"
    grep -E '^(memory_limit|max_execution_time|opcache\.)' \
      "$php/root/etc/php.ini" 2>/dev/null
    echo
  done
} > "$OUTDIR/61_phpfpm_configs.txt" 2>&1
[ -s "$OUTDIR/61_phpfpm_configs.txt" ] && ok "61_phpfpm_configs.txt" || warn "61_phpfpm_configs.txt (empty)"

# Live PHP-FPM process footprint
run_sh 62_phpfpm_memory_total.txt \
  "ps -eo rss,comm 2>/dev/null | awk '/php-fpm|php_fpm|lsphp/{n++; sum+=\$1} END{ if(n){ printf \"php-fpm/lsphp processes=%d  total_rss_MB=%.0f  avg_per_child_MB=%.1f\\n\", n, sum/1024, (sum/1024)/n } else print \"no php-fpm/lsphp processes\" }'"

run_sh 63_top_phpfpm_processes.txt \
  "ps -eo pid,user,rss,vsz,pcpu,comm,args --sort=-rss | grep -E 'php-fpm|lsphp' | head -40"

# Per-user PHP-FPM custom settings (cPanel writes these to /var/cpanel/userdata)
run_sh 64_userdata_listing.txt    'ls /var/cpanel/userdata/ 2>/dev/null'
run_sh 65_per_user_phpfpm.txt \
  "grep -rE 'memory_limit|pm.max_children|pm.start_servers|pm.max_requests' /var/cpanel/userdata/ 2>/dev/null | head -200"

# cPanel-wide PHP-FPM pool defaults
copy_file /var/cpanel/ApachePHPFPM/system.yaml          66_phpfpm_system.yaml
copy_file /var/cpanel/ApachePHPFPM/system_pool_defaults.yaml 67_phpfpm_pool_defaults.yaml
run_sh 68_userdata_phpfpm_yamls.txt 'find /var/cpanel/userdata -maxdepth 3 -name "php-fpm.yaml" 2>/dev/null | head -100 | while read f; do echo "=== $f ==="; cat "$f"; done'

# PHP-FPM slowlog tails (if enabled)
run_sh 69_phpfpm_slowlogs.txt \
  "find /opt/cpanel/ea-php*/root/var/log -name 'php-fpm*slow*' -mtime -30 2>/dev/null | while read f; do echo '=== '\$f' ==='; tail -n 200 \"\$f\"; done"

# PHP-FPM error log tails
run_sh 70_phpfpm_errorlogs.txt \
  "find /opt/cpanel/ea-php*/root/var/log -name 'php-fpm*log' -mtime -7 2>/dev/null | while read f; do echo '=== '\$f' ==='; tail -n 300 \"\$f\"; done"
