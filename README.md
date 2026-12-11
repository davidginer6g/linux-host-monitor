# SysMon DevOps Lab | Bare-Metal Observability & Alerting Pipeline

An enterprise-grade, lightweight infrastructure monitoring engine built natively on Linux. Designed to demonstrate core Reliability Engineering (SRE) and Systems Administration principles, this solution collects host telemetries, persists time-series state in PostgreSQL, and delivers real-time incidents to Telegram via systemd event loops.

---

## System Architecture & Data Flow

```text
[ Linux Kernel / Host Metrics ]
              │
              ▼
   [ scripts/monitor.sh ] ──(Pushes Metrics)──► [ PostgreSQL Database ]
              │                                      (system_metrics)
              │
              ├──(Evaluates Thresholds)
              │
              ▼ (Exceeds Limits)
   [ Telegram Bot API ] ──────────────────────► [ Incident Notifications ]

Architectural Decisions & Trade-Offs

    Native Systemd Scheduling vs. Cron: Switched from traditional cron to systemd.timer and systemd.service units. This provides strict dependency management (After=postgresql.service), isolated process sandboxing, structured journalctl logging, and precise microsecond-level execution triggers.

    Idempotent Database Schema: SQL initialization scripts use strict IF NOT EXISTS constructs to guarantee deterministic deployments without manual schema intervention.

    Zero-External-Dependency Telemetry: Uses native POSIX tools (free, df, top, /proc) to minimize agent footprint and eliminate third-party binary vulnerabilities.

    Resilient Alerting System: Implemented alerting with automatic fallback mechanisms to prevent cascading failures if target endpoints or network interfaces experience transient downtime.

# Project Directory Structure
.
├── database/
│   └── init.sql         # Idempotent PostgreSQL DDL schema & table definitions
├── docs/
│   ├── setup-guide.md   # Detailed deployment & configuration manual
│   └── sysmon.log       # Application-level audit & debug log
├── monitor.log          # Direct STDOUT/STDERR capture stream
├── README.md            # Technical specification & architectural overview
├── screenshots/         # Visual telemetry and operational execution proofs
├── scripts/
│   └── monitor.sh       # POSIX-compliant metric collection & alerting engine
└── systemd/
    ├── sysmon.service   # Systemd process service unit specification
    └── sysmon.timer     # Precision systemd event scheduler

# Core Technical Capabilities

    High-Precision Telemetry: Collects CPU load averages, RAM allocation, and mount-point disk saturation.

    Relational Time-Series Persistence: Stores granular metric snapshots with temporal indexing in PostgreSQL.

    Dynamic Incident Escalation: Triggers automated outbound webhooks to Telegram when resource thresholds cross safety limits.

    Declarative Service Lifecycle: Fully managed by systemd for high availability, automatic process recovery, and centralized journal logging.

## Quickstart & Deployment Guide
1. Database Provisioning

Initialize the database role and schema isolation layer:

    cp scripts/.env.example scripts/.env   # then set DB_PASSWORD and the Telegram values
    set -a; . scripts/.env; set +a
    sudo -u postgres psql -v db_password="$DB_PASSWORD" < database/init.sql

2. Environment Setup & Permissions

    Ensure proper execution bits are assigned:

    chmod +x scripts/monitor.sh

3. Production Systemd Service Activation

Link the declarative unit files to the system configuration path and enable the daemon:

# Provision unit files
    sudo cp systemd/sysmon.service systemd/sysmon.timer /etc/systemd/system/

# Reload systemd manager state
    sudo systemctl daemon-reload

# Enable & start timer trigger
    sudo systemctl enable --now sysmon.timer

## Operations, Inspection & Troubleshooting

    Verify Systemd Timer Queue:

    systemctl list-timers | grep sysmon

    Stream Real-Time Process Logs (journalctl):

    sudo journalctl -u sysmon.service -f --output=short-precise

    Query Telemetry Database Records:

    set -a; . scripts/.env; set +a; PGPASSWORD="$DB_PASSWORD" psql -h "$DB_HOST" -U "$DB_USER" -d "$DB_NAME" -c "SELECT recorded_at, cpu_usage, ram_usage, disk_usage FROM system_metrics ORDER BY recorded_at DESC LIMIT 5;"

