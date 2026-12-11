# linux-host-monitor

[![CI](https://github.com/davidginer6g/linux-host-monitor/actions/workflows/ci.yml/badge.svg)](https://github.com/davidginer6g/linux-host-monitor/actions/workflows/ci.yml)

A small host monitor written in Bash: every minute a systemd timer samples
CPU, memory and disk usage, stores them in PostgreSQL and sends Telegram
alerts when a threshold is crossed — with a cooldown so you are not spammed,
and a "resolved" message when things recover. A Docker Compose demo adds
Grafana and a fake Telegram API so you can see everything with one command.

It is a learning lab, not a replacement for Prometheus: the point is to show
how the pieces (kernel interfaces, a scheduler, a database, alerting,
sandboxing, tests, CI) fit together when you build them yourself.

## Architecture

```mermaid
flowchart LR
    timer["systemd timer<br/>every 60 s"] --> monitor["monitor.sh<br/>(oneshot, sandboxed)"]
    proc["/proc/stat<br/>/proc/meminfo<br/>df"] --> monitor
    monitor -- "INSERT via psql variables" --> db[("PostgreSQL<br/>metrics, alerts")]
    monitor -- "state per metric" --> state["/var/lib/linux-host-monitor"]
    monitor -- "FIRING / STILL FIRING / RESOLVED" --> tg["Telegram Bot API"]
    grafana["Grafana<br/>(read-only role)"] --> db
```

Alert life cycle (one state machine per metric):

```mermaid
stateDiagram-v2
    [*] --> OK
    OK --> FIRING: value > threshold / send FIRING
    FIRING --> FIRING: still above, cooldown elapsed / send STILL FIRING
    FIRING --> OK: value <= threshold / send RESOLVED
```

## Quick start (Docker demo)

Requirements: Docker with Compose v2, GNU make.

```bash
cp .env.example .env        # then replace every "change-me" value
make demo                   # PostgreSQL + monitor + fake Telegram + Grafana
```

- Grafana: <http://localhost:3000> (user `admin`, password `GRAFANA_ADMIN_PASSWORD`)
- Alerts received by the fake Telegram: <http://localhost:8081/messages>
- Logs: `make logs` · stop: `make down` · delete data: `make clean`

Trigger an alert on purpose (every threshold at 0 %):

```bash
docker compose run --rm -e CPU_THRESHOLD=0 -e MEM_THRESHOLD=0 -e DISK_THRESHOLD=0 \
  monitor /opt/linux-host-monitor/scripts/monitor.sh
curl -s http://localhost:8081/messages
```

To receive real messages, set `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID` and
`TELEGRAM_API_URL=https://api.telegram.org` in `.env`.

## Install on a real host

See [docs/runbook.md](docs/runbook.md). In short: apply `sql/roles.sql` and
`sql/schema.sql`, `sudo make install`, edit
`/etc/linux-host-monitor/monitor.env`, enable `linux-host-monitor.timer`.

## Configuration

All settings are environment variables (template: [.env.example](.env.example)).

| Variable | Default | Purpose |
|---|---|---|
| `DB_HOST`, `DB_PORT`, `DB_NAME`, `DB_USER` | `localhost`, `5432`, `host_monitor`, `host_monitor` | PostgreSQL connection |
| `DB_PASSWORD` | — (required) | Password of the `host_monitor` role |
| `CPU_THRESHOLD`, `MEM_THRESHOLD`, `DISK_THRESHOLD` | `80` | Alert thresholds in % |
| `ALERT_COOLDOWN_MINUTES` | `30` | Minimum time between reminders while firing |
| `RETENTION_DAYS` | `30` | Older samples are deleted on every run |
| `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID` | empty | Alerting is disabled (logged only) if unset |
| `TELEGRAM_API_URL` | `https://api.telegram.org` | Points at the fake API in the demo |
| `HOST_LABEL` | `uname -n` | Name stored with each sample |

## How it works

1. **CPU** — two reads of `/proc/stat` one second apart; usage is busy time
   divided by elapsed time. **Memory** — `MemTotal - MemAvailable` from
   `/proc/meminfo`. **Disk** — `df --output=pcent`.
2. **Storage** — one row per run in `metrics`; every value is passed as a
   psql variable (`:'name'`), never concatenated into SQL.
3. **Alerting** — the state machine above; state files are written only after
   a notification succeeds, so a failed delivery is retried next run.
4. **Retention** — samples older than `RETENTION_DAYS` are deleted.
5. **Exit status** — non-zero if the database write or a notification
   failed, so systemd marks the run as `failed`.

## Security

- Secrets only in `.env` / `/etc/linux-host-monitor/monitor.env` (mode 600),
  never in the repository; `make secrets` scans the git history with gitleaks.
- Least-privilege database roles: `host_monitor` can insert and read (and
  delete old metrics), `grafana_ro` can only read.
- The bot token reaches `curl` through stdin, so it is not visible in `ps`.
- The service runs with `DynamicUser=yes`, no capabilities and a read-only
  filesystem: `systemd-analyze security` exposure **1.4 (OK)**.

## Testing

| Command | What it checks |
|---|---|
| `make lint` | shellcheck (scripts and tests) + actionlint (workflow) |
| `make secrets` | gitleaks over every commit |
| `make test` | bats unit tests: metric parsing with fake `/proc`, alert state machine with a fake clock, config validation |
| `make test-integration` | Docker Compose end to end: firing → cooldown → resolved → Telegram outage → Grafana |
| `make verify-units` | `systemd-analyze verify` and a maximum exposure score |
| `make check` | all of the above (what CI runs) |

## Design decisions

| Decision | Why | Alternatives considered |
|---|---|---|
| Bash + psql | Shows shell and SQL skills; few dependencies | Python with psycopg (cleaner, but this portfolio already has a Python project) |
| systemd timer + oneshot | Logs in journald, sandboxing, `failed` state, no daemon to keep alive | cron (no sandbox, no status); long-running loop (one more process to supervise) |
| PostgreSQL | Real SQL, roles and grants to practise | Prometheus + node_exporter (the right tool in production; see Limitations) |
| Alert state in files | Survives restarts, trivial to inspect and reset | A table in PostgreSQL (alerts would stop if the DB is down) |
| Fake Telegram in the demo | Test alerts without a bot or network | Calling the real API in tests (flaky, needs secrets in CI) |

## Limitations

- One host, one sample per minute; short CPU spikes between samples are missed.
- PostgreSQL is not a time-series database; fine for one host and 30 days.
- Inside the demo container `/proc/stat` and `/proc/meminfo` show the host's
  totals, and `df /` shows Docker's storage, so values are approximate.
- Alerts go only to Telegram, with no escalation or silencing.

## Troubleshooting

See the table in [docs/runbook.md](docs/runbook.md#troubleshooting). For the
demo: `make logs`, `docker compose ps`, and `make clean` to start from an
empty database (the SQL init scripts only run on an empty volume).

## Postmortem

After breaking something on purpose, fill in
[docs/postmortem-template.md](docs/postmortem-template.md).

## Repository layout

```text
scripts/monitor.sh          entry point (one run)
scripts/lib/metrics.sh      /proc and df readers (pure, testable)
scripts/lib/alerting.sh     alert state machine + Telegram
sql/roles.sql, schema.sql   roles, database, tables, grants (idempotent)
systemd/                    hardened service + timer
compose.yaml, Dockerfile    demo stack and test image
docker/                     initdb, loop, fake Telegram, Grafana provisioning
tests/                      bats unit tests, integration test, unit checks
docs/                       runbook, postmortem template
```

## License

[MIT](LICENSE)
