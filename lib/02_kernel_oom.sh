#!/usr/bin/env bash
# Kernel ring buffer, OOM killer events, journal errors.
section "02 — Kernel / OOM history"

run_sh  20_dmesg_tail.txt             'dmesg -T | tail -500'

if have journalctl; then
  run_sh  21_journal_errors_60d.txt   "journalctl --since '60 days ago' --priority=err --no-pager"
  run_sh  22_oom_kernel_60d.txt       "journalctl -k --since '60 days ago' --no-pager | grep -iE 'oom|killed process|out of memory|panic' | head -500"
else
  warn "journalctl unavailable — skipping journal queries"
fi

run_sh  23_oom_messages.txt           "grep -iE 'oom|killed process|out of memory' /var/log/messages* 2>/dev/null | tail -500"
run_sh  24_secure_failed_logins.txt   "grep -i 'failed password' /var/log/secure* 2>/dev/null | tail -200"
