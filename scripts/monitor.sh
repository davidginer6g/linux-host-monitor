#!/usr/bin/env bash
# ==========================================
# SysMon DevOps Lab - System Resource Monitor
# ==========================================

# 1. Load environment variables safely
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -f "$SCRIPT_DIR/.env" ]; then
    source "$SCRIPT_DIR/.env"
else
    echo "Error: .env configuration file not found in $SCRIPT_DIR"
    exit 1
fi

# Configuration Thresholds (%)
CPU_THRESHOLD=80.0
RAM_THRESHOLD=80.0
DISK_THRESHOLD=80.0

# Database connection (values come from .env; see .env.example)
DB_HOST="${DB_HOST:-localhost}"
DB_NAME="${DB_NAME:-sysmon_db}"
DB_USER="${DB_USER:-sysmon_user}"
: "${DB_PASSWORD:?DB_PASSWORD is not set in $SCRIPT_DIR/.env (see .env.example)}"
export PGPASSWORD="$DB_PASSWORD"

# 2. Gather System Metrics
# CPU Usage (%)
CPU_USAGE=$(top -bn1 | grep "Cpu(s)" | sed "s/.*, *\([0-9.]*\)%* id.*/\1/" | awk '{print 100 - $1}')

# RAM Usage (%)
RAM_USAGE=$(free | awk '/Mem:/ {printf("%.2f", $3/$2 * 100)}')

# Disk Usage (%) on root '/'
DISK_USAGE=$(df -h / | awk 'NR==2 {print $5}' | sed 's/%//')

# Set initial system status
STATUS="HEALTHY"
ALERTS=()

# Check Thresholds
if (( $(echo "$CPU_USAGE > $CPU_THRESHOLD" | bc -l) )); then
    STATUS="WARNING"
    ALERTS+=("CPU usage high: ${CPU_USAGE}%")
fi

if (( $(echo "$RAM_USAGE > $RAM_THRESHOLD" | bc -l) )); then
    STATUS="WARNING"
    ALERTS+=("RAM usage high: ${RAM_USAGE}%")
fi

if (( $(echo "$DISK_USAGE > $DISK_THRESHOLD" | bc -l) )); then
    STATUS="WARNING"
    ALERTS+=("Disk usage high: ${DISK_USAGE}%")
fi

# 3. Insert Metrics into PostgreSQL
psql -h "$DB_HOST" -U "$DB_USER" -d "$DB_NAME" -c \
"INSERT INTO system_metrics (cpu_usage_pct, ram_usage_pct, disk_usage_pct, status) \
 VALUES ($CPU_USAGE, $RAM_USAGE, $DISK_USAGE, '$STATUS');" > /dev/null 2>&1

 # 4. Trigger Telegram Alerts if threshold is exceeded
if [ ${#ALERTS[@]} -gt 0 ]; then
    for ALERT_MSG in "${ALERTS[@]}"; do
        # Log alert to database
        psql -h "$DB_HOST" -U "$DB_USER" -d "$DB_NAME" -c \
        "INSERT INTO alerts_log (metric_name, metric_value, message) \
         VALUES ('RESOURCE_EXCEEDED', 80.0, '$ALERT_MSG');" > /dev/null 2>&1

        # Send Telegram notification
        curl -s -X POST "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
             -d chat_id="${TELEGRAM_CHAT_ID}" \
             -d text="SysMon Alert: ${ALERT_MSG}" > /dev/null
    done
fi

echo "Metrics recorded successfully: CPU: ${CPU_USAGE}%, RAM: ${RAM_USAGE}%, Disk: ${DISK_USAGE}% [Status: ${STATUS}]"