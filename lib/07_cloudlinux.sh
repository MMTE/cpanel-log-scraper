#!/usr/bin/env bash
# CloudLinux: LVE limits, LVE usage stats, MySQL Governor, CageFS, selectorctl.
# This is gold for sizing — LVE statistics give per-user actual CPU/memory/IO
# history (typically 30+ days), which translates directly into per-Moodle-tenant
# resource shape.
section "07 — CloudLinux (LVE, MySQL Governor, CageFS)"

# Detect CloudLinux
if [ -f /etc/redhat-release ] && grep -qi cloudlinux /etc/redhat-release; then
  ok "CloudLinux detected: $(cat /etc/redhat-release)"
elif [ -f /etc/cloudlinux-release ]; then
  ok "CloudLinux detected: $(cat /etc/cloudlinux-release)"
else
  warn "CloudLinux not detected — section 07 will mostly be empty. Skipping."
  echo "Not a CloudLinux system" > "$OUTDIR/100_cloudlinux_status.txt"
  return 0
fi

copy_file /etc/cloudlinux-release             100_cloudlinux_release.txt

# --- LVE: per-user lightweight virtual environment limits ---
# Defaults + per-user overrides
copy_file /etc/container/ve.cfg               101_lve_ve_cfg.txt
run_cmd   102_lvectl_list.txt                 lvectl list
run_cmd   103_lvectl_list_all.txt             lvectl list-all
run_sh    104_lveinfo_help.txt                'lveinfo --help 2>&1 | head -80'

# Historical LVE usage statistics — the single most valuable artifact.
# `lveinfo` reads from /var/lve/lveinfo.db-* and shows top resource users.
# We pull several time windows so we can see the trend into exam season.
if have lveinfo; then
  for span in "1 day" "7 days" "30 days" "60 days"; do
    label=$(echo "$span" | tr ' ' '_')
    run_sh "105_lveinfo_top_${label}.txt" \
      "lveinfo --period='$span' --by=cpu --order=desc --limit=30 2>&1; echo; echo '--- by memory ---'; lveinfo --period='$span' --by=mep --order=desc --limit=30 2>&1; echo; echo '--- by IO ---'; lveinfo --period='$span' --by=io --order=desc --limit=30 2>&1"
  done
  # Per-user fault/limit-hit counts — tells us who's hitting LVE ceilings
  run_sh 106_lveinfo_faults_30d.txt \
    "lveinfo --period='30 days' --by=mep_fault --order=desc --limit=30 2>&1; echo; echo '--- io faults ---'; lveinfo --period='30 days' --by=io_fault --order=desc --limit=30 2>&1; echo; echo '--- cpu faults ---'; lveinfo --period='30 days' --by=cpu_fault --order=desc --limit=30 2>&1"
fi

# Current real-time LVE usage per user (lvetop)
if have lvetop; then
  run_sh 107_lvetop.txt \
    'echo q | lvetop -n 1 2>/dev/null | head -80'
fi

# Bundle the raw lveinfo database so we can run our own queries later.
if [ -d /var/lve ]; then
  tar czf "$OUTDIR/108_lveinfo_db.tar.gz" -C /var lve/ 2>/dev/null \
    && ok "108_lveinfo_db.tar.gz" \
    || warn "108_lveinfo_db.tar.gz (tar failed)"
fi

# --- MySQL Governor: per-DB-user CPU/IO limits and history ---
if have dbctl; then
  run_cmd 110_dbctl_list.txt        dbctl list
  run_cmd 111_dbctl_list_restricted.txt dbctl list-restricted
fi
if have dbtop; then
  run_sh 112_dbtop_snapshot.txt     'echo q | dbtop -n 1 2>/dev/null | head -80'
fi
copy_file /etc/container/mysql-governor.xml  113_mysql_governor_config.txt
# Governor stats DB
if [ -d /var/lve/dbgovernor* ] 2>/dev/null || compgen -G "/var/lve/dbgovernor*" >/dev/null; then
  tar czf "$OUTDIR/114_dbgovernor_db.tar.gz" -C /var/lve dbgovernor-store/ dbgovernor.db 2>/dev/null \
    && ok "114_dbgovernor_db.tar.gz" \
    || warn "114_dbgovernor_db.tar.gz (skipped)"
fi
copy_file /var/log/dbgovernor-error.log      115_dbgovernor_error.log

# --- CageFS ---
if have cagefsctl; then
  run_cmd 120_cagefs_stat.txt       cagefsctl --stat
  run_sh  121_cagefs_users.txt      'cagefsctl --user-status 2>/dev/null | head -100'
fi

# --- Selectors (PHP/Python/Node selector) ---
if have selectorctl; then
  run_cmd 130_selectorctl_php.txt       selectorctl --interpreter=php --list
  run_sh  131_selectorctl_php_users.txt 'selectorctl --interpreter=php --summary 2>/dev/null'
fi

# --- LSAPI / mod_lsapi (CloudLinux's Apache PHP handler) ---
run_sh 140_lsapi_config.txt \
  "grep -rEh 'lsapi_|lsphp|mod_lsapi' /etc/apache2/conf.d 2>/dev/null | head -100"
copy_file /etc/cl-selector/defaults.cfg     141_cl_selector_defaults.txt

# --- KernelCare ---
if have kcarectl; then
  run_cmd 150_kcarectl_info.txt     kcarectl --info
fi

# --- Imunify AV / 360 (if installed) ---
if have imunify-antivirus; then
  run_cmd 160_imunifyav_version.txt imunify-antivirus version
fi
if have imunify360-agent; then
  run_cmd 161_imunify360_version.txt imunify360-agent version
  run_sh  162_imunify360_status.txt 'imunify360-agent doctor 2>&1 | head -40'
fi
