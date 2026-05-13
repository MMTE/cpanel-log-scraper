# cpanel-log-scraper

Collection scripts for getting a complete diagnostic snapshot off a **cPanel + CloudLinux + Moodle** host, plus a companion script for **BigBlueButton** servers. Designed to feed a sizing / right-sizing analysis: how much RAM, vCPU, PHP-FPM children, MySQL buffer pool, Apache workers, and LVE quota each VM actually needs.

Safe to run on production. Every command is timeout-guarded, the script never aborts on a single failure, and sensitive lines (`password=…`) in `my.cnf` and `cpanel.config` are masked before tarballing.

---

## What it captures

- **System state** — `free`, `top`, `ps`, `vmstat`, `iostat`, load, swap.
- **Kernel / OOM history** — `dmesg`, journal errors, OOM-killer events over the last 60 days.
- **`sysstat` / `sar` archive** — up to ~30 days of per-minute CPU / memory / IO / network / load history. *This is the single highest-value artifact for sizing.* If not installed, the script will tell you how to enable it.
- **Apache / LiteSpeed / nginx** — version, vhost dump, MPM tuning, EA4 profile, top domain logs by request volume, hourly request rate of the busiest site, error-log tails.
- **PHP-FPM** — per-version pool configs, `memory_limit`, `pm.max_children`, per-user overrides, live process count and average RSS per child.
- **MySQL / MariaDB** — `SHOW GLOBAL STATUS` / `VARIABLES`, processlist, `SHOW ENGINE INNODB STATUS`, DB sizes, largest tables, slow-query-log tail, error-log tail, masked `my.cnf`.
- **CloudLinux** — LVE configs, `lvectl list-all`, `lveinfo` top-30 users by CPU / memory / IO over 1 / 7 / 30 / 60 days, LVE fault counts (who hit their limits), MySQL Governor (`dbctl`) limits and stats, CageFS state, PHP Selector usage, KernelCare/Imunify status. *Bundles the raw `lveinfo` database too so the analysis side can re-query it.*
- **cPanel / WHM** — version, accounts, per-account home-dir sizes, chkservd log tail, error/access log tails, tweak settings, mail queue, crons.
- **Moodle** — auto-discovers installs under `/home/*/public_html`, dumps code/dataroot sizes, queries each Moodle DB for user / course / active-session / log-volume counts and cron-task health.
- **Network** — `ss -s`, TCP state counts, connections per local port, top remote IPs, NIC byte counters, listening sockets, firewall summary.

---

## Quick start

```bash
# On the cPanel VM, as root
git clone https://github.com/MMTE/cpanel-log-scraper.git
cd cpanel-log-scraper
bash collect.sh
```

Output:

```
./cpanel-snapshot-<host>-YYYYMMDD-HHMM.tar.gz
```

Transfer it off the VM:

```bash
scp cpanel-snapshot-*.tar.gz user@analysis-host:/path/
```

---

## Scripts

### `collect.sh` — one-shot full snapshot

Runs through all 10 sections (`lib/01_system.sh` … `lib/10_network.sh`) and tars the result.

```bash
sudo bash collect.sh                       # full collection
sudo bash collect.sh --no-tar              # leave the raw directory, don't tar
sudo bash collect.sh --skip mysql          # skip a section
sudo bash collect.sh --skip moodle --skip cloudlinux
sudo bash collect.sh --timeout 60          # raise per-command timeout (default 30s)
```

Sections you can skip: `system | kernel | sysstat | apache | phpfpm | mysql | cloudlinux | cpanel | moodle | network`.

**Typical wall time:** 2–5 minutes. Bulk of that is the 30-second `vmstat` and 10× 2-second `iostat` samples.

### `peak-capture.sh` — time-bounded sampling during a live exam class

This is the script to start **just before a busy exam class begins**. It samples continuously for the duration you give it.

```bash
sudo bash peak-capture.sh                       # 1 hour, 10-second interval (default)
sudo bash peak-capture.sh --duration 1800       # 30 minutes
sudo bash peak-capture.sh --interval 5          # 5-second samples
sudo bash peak-capture.sh --duration 7200 --interval 30
```

Produces `./peak-capture-<host>-<stamp>.tar.gz` containing:

- `vmstat`, `mpstat -P ALL`, `sar -r`, `sar -W`, `sar -n DEV`, `iostat -xz`, `pidstat -r -u` all sampled at your interval.
- A per-interval snapshot loop dumping `free -m`, top-15-by-RSS, PHP-FPM child count + total RSS, TCP state counts, MySQL processlist (top 10 by query time).
- `lvetop` per-interval snapshots if CloudLinux is present.

Pair one `collect.sh` (baseline) with one `peak-capture.sh` (during the busiest class you can find). That two-sample comparison is the most useful single dataset for tuning.

### `bbb-collect.sh` — for BigBlueButton VMs

Run on **each BBB server**, not on the cPanel host.

```bash
sudo bash bbb-collect.sh                          # immediate snapshot
sudo bash bbb-collect.sh --duration 1800 --interval 30   # also sample fs_cli channel counts for 30 min
```

Captures: `bbb-conf --status/--check`, BBB config files, FreeSWITCH channel/call counts, Kurento/Java/Node process memory, BBB log tails (last 3000 lines each), nginx config, systemd unit state, network state, and (optionally) a time-bounded `fs_cli` channel-count sampling loop for live-class measurement.

---

## What I'll do with the output

Once you send the tarball, I'll produce a per-VM tuning plan with concrete numbers (RAM target, vCPU count, `pm.max_children`, `MaxRequestWorkers`, `innodb_buffer_pool_size`, LVE limits per user). The current `investigation/USAGE-ANALYSIS.md` recommendations are based only on the hypervisor's view; this dataset will let me tighten them to the actual guest-side reality.

---

## Layout

```
cpanel-log-scraper/
├── collect.sh             — main entry point for cPanel host
├── peak-capture.sh        — live-load sampling
├── bbb-collect.sh         — companion script for BBB hosts
├── lib/
│   ├── common.sh          — shared helpers (run_cmd, run_sh, mask_secrets…)
│   ├── 01_system.sh
│   ├── 02_kernel_oom.sh
│   ├── 03_sysstat.sh
│   ├── 04_apache.sh
│   ├── 05_phpfpm.sh
│   ├── 06_mysql.sh
│   ├── 07_cloudlinux.sh
│   ├── 08_cpanel.sh
│   ├── 09_moodle.sh
│   └── 10_network.sh
└── README.md
```

---

## Safety notes

- **Root required** for most paths (`/var/cpanel/`, `/var/lve/`, `/var/log/sa/`, `/root/.my.cnf`).
- The script does **not** copy `/etc/shadow`, SSH host keys, SSL private keys, or `/root/.ssh/`.
- `mask_secrets()` redacts `password=`, `pass=`, `DBPASS=`, `secret=` patterns in `my.cnf` and `cpanel.config` **inside the output directory** (originals are untouched).
- The Moodle DB queries are **read-only** (`SELECT COUNT(*)` style).
- Per-command timeout defaults to 30 s — a hanging `mysql` or stuck NFS mount won't freeze the run.
- **Review the tarball before sharing it** if you're concerned about disclosure. The `00_MANIFEST.txt` lists every file.

---

## Enabling sysstat (one-time)

If `lib/03_sysstat.sh` reports that sysstat is missing, run on the VM:

```bash
# CloudLinux / CentOS / RHEL
dnf install -y sysstat || yum install -y sysstat
systemctl enable --now sysstat

# Optional: change collection interval from 10 min (default) to 5 min
sed -i 's|*/10|*/5|' /etc/cron.d/sysstat
```

Then re-run `collect.sh` in ~24 hours to capture a first day of history.
