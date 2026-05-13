#!/usr/bin/env bash
# Apache / LiteSpeed / nginx configuration and recent log activity.
section "04 — Web server (Apache/LiteSpeed/nginx)"

# Detect what's actually running
run_sh 40_webserver_processes.txt  "ps -eo pid,rss,comm | grep -iE 'httpd|apache|nginx|lsphp|litespeed' | head -50"

# cPanel's restartsrv reports service status
if have /scripts/restartsrv_httpd; then
  run_cmd 41_httpd_status.txt /scripts/restartsrv_httpd --status
fi

# Apache binary present?
if have /usr/local/apache/bin/apachectl; then
  run_cmd 42_apache_version.txt   /usr/local/apache/bin/apachectl -V
  run_cmd 43_apache_vhosts.txt    /usr/local/apache/bin/apachectl -S
  run_cmd 44_apache_modules.txt   /usr/local/apache/bin/apachectl -M
elif have apachectl; then
  run_cmd 42_apache_version.txt   apachectl -V
  run_cmd 43_apache_vhosts.txt    apachectl -S
  run_cmd 44_apache_modules.txt   apachectl -M
fi

# Apache configs (cPanel-style paths first, then generic)
copy_file /etc/apache2/conf/httpd.conf 45_httpd_conf.txt
copy_file /etc/httpd/conf/httpd.conf   45b_httpd_conf_generic.txt

run_sh 46_httpd_includes.txt       'find /etc/apache2/conf.d /etc/apache2/conf.modules.d /etc/httpd/conf.d /etc/httpd/conf.modules.d -maxdepth 2 -type f 2>/dev/null'

# MPM tuning is the critical sizing knob
run_sh 47_mpm_tuning.txt \
  "grep -rEh 'MaxRequestWorkers|ServerLimit|StartServers|MaxConnectionsPerChild|ThreadsPerChild|MaxClients|MinSpareServers|MaxSpareServers|KeepAlive' /etc/apache2/ /etc/httpd/ 2>/dev/null | sort -u"

# EasyApache / EA4 metadata
run_sh 48_ea4_profile.txt          'ls /etc/cpanel/ea4/ 2>/dev/null; cat /etc/cpanel/ea4/ea4.conf 2>/dev/null'

# Per-domain request volumes from cPanel domain logs (last 7 days = current files)
run_sh 49_top_domlogs_by_requests.txt \
  "for f in /usr/local/apache/domlogs/* /etc/apache2/logs/domlogs/*; do
     [ -f \"\$f\" ] && printf '%-12s %s\n' \"\$(wc -l < \"\$f\")\" \"\$f\"
   done 2>/dev/null | sort -rn | head -40"

# Recent error log tails
run_sh 50_httpd_error_tail.txt     'tail -n 3000 /usr/local/apache/logs/error_log /var/log/httpd/error_log 2>/dev/null'
run_sh 51_httpd_suexec.txt         'tail -n 500 /usr/local/apache/logs/suexec_log /var/log/httpd/suexec.log 2>/dev/null'

# Hourly request rate from one busy access log (helps identify peak hours)
run_sh 52_request_rate_by_hour.txt \
  "find /usr/local/apache/domlogs -type f -size +1M -printf '%s %p\n' 2>/dev/null | sort -rn | head -1 | awk '{print \$2}' | xargs -I{} -r awk '{
     # Extract [dd/Mon/YYYY:HH from common log format
     match(\$0, /\[[0-9]+\/[A-Za-z]+\/[0-9]+:[0-9]+/);
     if (RSTART>0) {
       h=substr(\$0, RSTART+1, RLENGTH-1); print h
     }
   }' {} | sort | uniq -c | tail -50"

# LiteSpeed (if installed instead of Apache)
if [ -d /usr/local/lsws ]; then
  run_sh 55_litespeed_status.txt   '/usr/local/lsws/bin/lswsctrl status 2>/dev/null; ls /usr/local/lsws/conf/ 2>/dev/null'
  copy_file /usr/local/lsws/conf/httpd_config.conf 56_lsws_config.txt
fi

# nginx (if installed)
if have nginx; then
  run_cmd 57_nginx_test.txt        nginx -T
fi
