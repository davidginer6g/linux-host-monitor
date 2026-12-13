# Runbook — linux-host-monitor

Operating guide for a real host. For the Docker demo see the README.

## Install on a host

Requirements: Ubuntu/Debian with systemd, PostgreSQL (local or remote),
`postgresql-client`, `curl`.

```bash
# 1. Database (as the PostgreSQL superuser). Passwords come from your shell,
#    never from the SQL files.
read -rs DB_PASSWORD && read -rs GRAFANA_DB_PASSWORD   # type them, not echoed
sudo -u postgres psql -v monitor_password="$DB_PASSWORD" \
     -v grafana_password="$GRAFANA_DB_PASSWORD" < sql/roles.sql
sudo -u postgres psql -d host_monitor < sql/schema.sql

# 2. Files and units
sudo make install
sudoedit /etc/linux-host-monitor/monitor.env   # set DB_PASSWORD, thresholds, Telegram

# 3. Start
sudo systemctl daemon-reload
sudo systemctl enable --now linux-host-monitor.timer
```

## Check that it works

```bash
systemctl list-timers linux-host-monitor.timer        # next/last run
systemctl status linux-host-monitor.service           # result of the last run
journalctl -u linux-host-monitor.service -n 20        # its output
journalctl -u linux-host-monitor.service -p warning   # only alerts and errors
```

Last samples:

```bash
sudo -u postgres psql -d host_monitor -c \
  "SELECT recorded_at, cpu_pct, mem_pct, disk_pct FROM metrics ORDER BY recorded_at DESC LIMIT 5;"
```

## Alert messages

| Message | Meaning | What to do |
|---|---|---|
| `[FIRING] host: disk at 91.00% (threshold 80%)` | First run above the threshold | Investigate now (`df -h`, `du -xh / \| sort -h \| tail`) |
| `[STILL FIRING] …` | Still above after `ALERT_COOLDOWN_MINUTES` | The problem is not solved |
| `[RESOLVED] …` | Back below the threshold | Nothing; write a postmortem if it was serious |

Alert state lives in `/var/lib/linux-host-monitor/<metric>.firing` (one file
per firing metric, containing the epoch of the last notification). Deleting a
file makes the next breach fire again immediately.

## Common operations

| Task | Command |
|---|---|
| Rotate the monitor DB password | re-run `sql/roles.sql` with the new value, update `monitor.env` |
| Change thresholds | edit `monitor.env`; picked up on the next run (no restart needed) |
| Pause monitoring | `sudo systemctl stop linux-host-monitor.timer` |
| Run once now | `sudo systemctl start linux-host-monitor.service` |
| See the sandbox | `systemd-analyze security linux-host-monitor.service` |
| Uninstall | `sudo make uninstall` (keeps config, database and state) |

## Troubleshooting

| Symptom | Likely cause | Check |
|---|---|---|
| Unit `failed`, `DB_PASSWORD is required` | `monitor.env` missing or empty | `sudo ls -l /etc/linux-host-monitor/` |
| `password authentication failed` | Wrong password or role missing | re-run `roles.sql`; `psql -h localhost -U host_monitor host_monitor` |
| `connection refused` / timeout | PostgreSQL down or not on `DB_HOST:DB_PORT` | `systemctl status postgresql`; `ss -ltn` |
| `permission denied for table` | `schema.sql` not applied after `roles.sql` | apply `schema.sql` |
| Exit 1, `telegram notification … failed` | Network, token or chat id | `journalctl -u linux-host-monitor -p err`; test the token with `getMe` |
| No alerts at all | Telegram vars empty (alerting disabled, only logged) | `grep TELEGRAM /etc/linux-host-monitor/monitor.env` |
