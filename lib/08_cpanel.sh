#!/usr/bin/env bash
# cPanel-specific configuration, accounts, service health, and recent log activity.
section "08 — cPanel / WHM"

# Version + edition
if have /usr/local/cpanel/cpanel; then
  run_cmd 200_cpanel_version.txt    /usr/local/cpanel/cpanel -V
fi
copy_file /etc/cpupdate.conf                 201_cpupdate.conf
copy_file /var/cpanel/cpanel.config          202_cpanel_config.txt
mask_secrets "$OUTDIR/202_cpanel_config.txt"

# Accounts
run_sh 203_cpanel_user_count.txt  'ls /var/cpanel/users/ 2>/dev/null | wc -l'
run_sh 204_cpanel_users_list.txt  'ls /var/cpanel/users/ 2>/dev/null | sort'
run_sh 205_cpanel_users_with_quota.txt \
  "for u in /var/cpanel/users/*; do
     [ -f \"\$u\" ] || continue
     un=\$(basename \"\$u\")
     dq=\$(grep -E '^DISK_BLOCK_LIMIT|^DISK_QUOTA' \"\$u\" 2>/dev/null | head -1)
     printf '%-20s  %s\n' \"\$un\" \"\$dq\"
   done | head -100"

# Disk usage per cPanel account home
run_sh 206_home_dir_sizes.txt \
  "du -sm /home/*/ 2>/dev/null | sort -rn | head -50"

# WHM service health
run_sh 207_chkservd_tail.txt      'tail -n 1000 /var/log/chkservd.log 2>/dev/null'
run_sh 208_cpanel_error_log.txt   'tail -n 1000 /usr/local/cpanel/logs/error_log 2>/dev/null'
run_sh 209_cpanel_access_log.txt  'tail -n 1000 /usr/local/cpanel/logs/access_log 2>/dev/null'

# Service summary (which services WHM is monitoring)
run_sh 210_enabled_services.txt   'ls /etc/chkserv.d/ 2>/dev/null'

# Tweak settings (relevant ones)
run_sh 211_tweak_settings.txt \
  "grep -E 'php|fpm|apache|mysql|memory|max|min' /var/cpanel/cpanel.config 2>/dev/null"

# Bandwidth totals per account
run_sh 212_bandwidth_summary.txt \
  "ls /var/cpanel/bandwidth/*.rrd 2>/dev/null | wc -l; ls /var/cpanel/bandwidth/ 2>/dev/null | head -20"

# Crons (top of system + each user)
run_sh 213_root_crontab.txt       'crontab -l 2>/dev/null'
run_sh 214_user_crontabs.txt \
  "for u in /var/spool/cron/*; do [ -r \"\$u\" ] && echo \"=== \$(basename \$u) ===\" && cat \"\$u\"; done 2>/dev/null"
run_sh 215_etc_crontab.txt        'cat /etc/crontab /etc/cron.d/* 2>/dev/null'

# cPanel backup config (backups can be a huge IO contributor)
copy_file /var/cpanel/backups/config         216_backup_config.txt 2>/dev/null
run_sh 217_recent_backup_log.txt  'ls -lt /usr/local/cpanel/logs/cpbackup/ 2>/dev/null | head -20'

# Mail queue (huge mail queue = stuck mail = CPU/IO drain)
run_sh 218_mail_queue_size.txt    'exim -bpc 2>/dev/null; exim -bp 2>/dev/null | tail -5'

# Recent EXIM mainlog tail
run_sh 219_exim_mainlog_tail.txt  'tail -n 500 /var/log/exim_mainlog 2>/dev/null'

# Recent cpanel-dovecot/IMAP
run_sh 220_dovecot_log_tail.txt   'tail -n 300 /var/log/maillog 2>/dev/null'
