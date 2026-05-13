#!/usr/bin/env bash
# Network state and concurrent connection counts.
section "10 — Network & concurrent connections"

run_cmd 400_ip_addr.txt           ip -br addr
run_cmd 401_ip_route.txt          ip route
run_sh  402_resolv_conf.txt       'cat /etc/resolv.conf'

# Connection state summary — best run during a real exam class
run_cmd 410_ss_summary.txt        ss -s
run_sh  411_tcp_states.txt        "ss -tan | awk 'NR>1{print \$1}' | sort | uniq -c | sort -rn"
run_sh  412_http_conn_states.txt  "ss -tan '( sport = :80 or sport = :443 )' | awk 'NR>1{print \$1}' | sort | uniq -c | sort -rn"
run_sh  413_mysql_conn_count.txt  "ss -tan '( sport = :3306 or dport = :3306 )' | wc -l"
run_sh  414_top_remote_ips.txt    "ss -tan 'state established' | awk 'NR>1{print \$5}' | awk -F: '{print \$1}' | sort | uniq -c | sort -rn | head -20"

# Per-NIC byte counters (snapshot — diff against next run for rates)
run_cmd 415_nic_stats.txt         ip -s link

# Firewall summary
if have csf; then
  run_cmd 420_csf_status.txt      csf -l
fi
if have iptables; then
  run_sh  421_iptables_rule_count.txt 'iptables -L -n | wc -l; iptables -L -n -v | head -50'
fi

# Listening services
run_cmd 430_listening_sockets.txt ss -tlnp
