#!/usr/bin/env bash
# MySQL / MariaDB state, configuration, and Moodle DB sizes.
section "06 — MySQL / MariaDB"

if ! have mysql; then
  warn "mysql client not installed — skipping section 06"
  echo "mysql not present at $(date)" > "$OUTDIR/80_mysql_status.txt"
  return 0
fi

# Test connectivity first — if /root/.my.cnf is absent, this section may produce
# password prompts; we wrap with timeouts and skip on failure.
if ! mysql_exec 'SELECT 1' >/dev/null 2>&1; then
  warn "Cannot connect to MySQL non-interactively. Ensure /root/.my.cnf exists with [client] user=root password=..."
  echo "MySQL connection failed at $(date). /root/.my.cnf likely missing or wrong credentials." \
    > "$OUTDIR/80_mysql_connection_failed.txt"
  return 0
fi

run_sh    81_mysql_version.txt        'mysql --version'

mysql_table 82_mysql_global_status.txt    'SHOW GLOBAL STATUS'
mysql_table 83_mysql_global_variables.txt 'SHOW GLOBAL VARIABLES'
mysql_table 84_mysql_processlist.txt      'SHOW FULL PROCESSLIST'
mysql_table 85_innodb_status.txt          'SHOW ENGINE INNODB STATUS\G'
mysql_table 86_db_sizes.txt \
  "SELECT table_schema AS db, ROUND(SUM(data_length+index_length)/1024/1024, 1) AS size_MB,
          COUNT(*) AS tables
   FROM information_schema.tables
   GROUP BY table_schema
   ORDER BY size_MB DESC"
mysql_table 87_largest_tables.txt \
  "SELECT table_schema, table_name,
          ROUND((data_length+index_length)/1024/1024, 1) AS size_MB,
          table_rows
   FROM information_schema.tables
   WHERE table_schema NOT IN ('information_schema','performance_schema','mysql','sys')
   ORDER BY (data_length+index_length) DESC LIMIT 50"

# my.cnf — masked copy (we never want to ship root passwords)
if [ -r /etc/my.cnf ]; then
  cp /etc/my.cnf "$OUTDIR/88_my_cnf.txt"
  mask_secrets "$OUTDIR/88_my_cnf.txt"
  ok "88_my_cnf.txt (masked)"
fi
if [ -r /etc/my.cnf.d/server.cnf ]; then
  cp /etc/my.cnf.d/server.cnf "$OUTDIR/89_mariadb_server_cnf.txt"
  mask_secrets "$OUTDIR/89_mariadb_server_cnf.txt"
  ok "89_mariadb_server_cnf.txt (masked)"
fi

# Slow-query log (very useful for Moodle perf tuning)
slow_path=$(mysql_exec "SHOW VARIABLES LIKE 'slow_query_log_file'" | awk '{print $2}')
slow_state=$(mysql_exec "SHOW VARIABLES LIKE 'slow_query_log'" | awk '{print $2}')
{
  echo "slow_query_log = $slow_state"
  echo "slow_query_log_file = $slow_path"
  echo "long_query_time = $(mysql_exec "SHOW VARIABLES LIKE 'long_query_time'" | awk '{print $2}')"
} > "$OUTDIR/90_slowquery_settings.txt"
ok "90_slowquery_settings.txt"
if [ -n "$slow_path" ] && [ -f "$slow_path" ]; then
  tail -n 5000 "$slow_path" > "$OUTDIR/91_slowquery_tail.txt" 2>&1
  ok "91_slowquery_tail.txt"
else
  warn "slow query log not enabled or file missing"
fi

# Error log — pick the path mysqld reports
err_path=$(mysql_exec "SHOW VARIABLES LIKE 'log_error'" | awk '{print $2}')
if [ -n "$err_path" ] && [ -f "$err_path" ]; then
  tail -n 2000 "$err_path" > "$OUTDIR/92_mysql_error_tail.txt" 2>&1
  ok "92_mysql_error_tail.txt ($err_path)"
else
  # fallbacks
  run_sh 92_mysql_error_tail.txt 'tail -n 2000 /var/log/mysqld.log /var/log/mariadb/mariadb.log /var/lib/mysql/*.err 2>/dev/null'
fi

# datadir size, binlog count
run_sh 93_datadir_size.txt        'du -sh /var/lib/mysql 2>/dev/null'
run_sh 94_binlogs.txt             'ls -la /var/lib/mysql/*bin*.0* 2>/dev/null'
