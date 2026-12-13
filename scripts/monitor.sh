#!/usr/bin/env bash
# linux-host-monitor: collect CPU, memory and disk usage once, store the
# sample in PostgreSQL and send Telegram alerts when a threshold is crossed.
#
# Runs once per invocation; scheduling is done by a systemd timer (or a
# loop in the demo container). All configuration comes from environment
# variables: see .env.example.
#
# Exit codes: 0 success, 1 a step failed (details in the log).

# -E: functions inherit the ERR trap; -e: stop on errors; -u: unset
# variables are errors; pipefail: a pipeline fails if any command fails.
set -Eeuo pipefail
# Force "." as decimal separator in awk/printf regardless of system locale.
export LC_ALL=C

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=SCRIPTDIR/lib/metrics.sh
source "$SCRIPT_DIR/lib/metrics.sh"
# shellcheck source=SCRIPTDIR/lib/alerting.sh
source "$SCRIPT_DIR/lib/alerting.sh"

log() {
    local level=$1
    shift
    printf '[%s] %s\n' "$level" "$*" >&2
}

die() {
    log ERROR "$*"
    exit 1
}

trap 'log ERROR "unexpected failure at line $LINENO: $BASH_COMMAND"' ERR

require_number() {
    local name=$1 value=$2
    [[ $value =~ ^[0-9]+([.][0-9]+)?$ ]] || die "$name must be a number, got '$value'"
}

load_config() {
    : "${DB_PASSWORD:?DB_PASSWORD is required (see .env.example)}"

    # psql reads its connection settings from these standard variables.
    export PGHOST="${DB_HOST:-localhost}"
    export PGPORT="${DB_PORT:-5432}"
    export PGDATABASE="${DB_NAME:-host_monitor}"
    export PGUSER="${DB_USER:-host_monitor}"
    export PGPASSWORD="$DB_PASSWORD"
    export PGCONNECT_TIMEOUT="${PGCONNECT_TIMEOUT:-5}"

    CPU_THRESHOLD="${CPU_THRESHOLD:-80}"
    MEM_THRESHOLD="${MEM_THRESHOLD:-80}"
    DISK_THRESHOLD="${DISK_THRESHOLD:-80}"
    ALERT_COOLDOWN_MINUTES="${ALERT_COOLDOWN_MINUTES:-30}"
    RETENTION_DAYS="${RETENTION_DAYS:-30}"
    # systemd sets STATE_DIRECTORY when the unit uses StateDirectory=.
    STATE_DIR="${STATE_DIR:-${STATE_DIRECTORY:-/var/lib/linux-host-monitor}}"
    HOST_LABEL="${HOST_LABEL:-$(uname -n)}"

    require_number CPU_THRESHOLD "$CPU_THRESHOLD"
    require_number MEM_THRESHOLD "$MEM_THRESHOLD"
    require_number DISK_THRESHOLD "$DISK_THRESHOLD"
    [[ $ALERT_COOLDOWN_MINUTES =~ ^[0-9]+$ ]] || die "ALERT_COOLDOWN_MINUTES must be an integer"
    [[ $RETENTION_DAYS =~ ^[1-9][0-9]*$ ]] || die "RETENTION_DAYS must be a positive integer"

    mkdir -p -- "$STATE_DIR"
}

# Values are passed as psql variables and expanded with :'name', which
# quotes them as SQL literals: no string concatenation, no SQL injection.
psql_run() {
    psql --no-psqlrc --quiet --set=ON_ERROR_STOP=1 "$@"
}

store_metrics() {
    psql_run -v host="$HOST_LABEL" -v cpu="$1" -v mem="$2" -v disk="$3" <<'SQL'
INSERT INTO metrics (hostname, cpu_pct, mem_pct, disk_pct)
VALUES (:'host', :'cpu', :'mem', :'disk');
SQL
}

store_alert() {
    psql_run -v host="$HOST_LABEL" -v metric="$1" -v state="$2" \
        -v value="$3" -v threshold="$4" -v notified="$5" <<'SQL'
INSERT INTO alerts (hostname, metric, state, value, threshold, notified)
VALUES (:'host', :'metric', :'state', :'value', :'threshold', :'notified');
SQL
}

apply_retention() {
    psql_run -v days="$RETENTION_DAYS" <<'SQL'
DELETE FROM metrics WHERE recorded_at < now() - make_interval(days => :days);
SQL
}

# Evaluate one metric and notify/record if its alert state changes.
# Returns non-zero if the notification or the database write failed.
handle_metric() {
    local metric=$1 value=$2 threshold=$3
    local action state message notified=false

    action=$(evaluate_alert "$metric" "$value" "$threshold")
    case $action in
        none) return 0 ;;
        fire)
            state=firing
            message="[FIRING] ${HOST_LABEL}: ${metric} at ${value}% (threshold ${threshold}%)"
            ;;
        remind)
            state=firing
            message="[STILL FIRING] ${HOST_LABEL}: ${metric} at ${value}% (threshold ${threshold}%)"
            ;;
        resolve)
            state=resolved
            message="[RESOLVED] ${HOST_LABEL}: ${metric} back to ${value}% (threshold ${threshold}%)"
            ;;
        *)
            log ERROR "could not evaluate alert state for ${metric}"
            return 1
            ;;
    esac
    log WARN "$message"

    if telegram_enabled; then
        if send_telegram "$message"; then
            notified=true
        else
            log ERROR "telegram notification for ${metric} failed; it will be retried on the next run"
            store_alert "$metric" "$state" "$value" "$threshold" false || true
            return 1
        fi
    else
        log INFO "telegram not configured; alert only logged and stored"
    fi

    store_alert "$metric" "$state" "$value" "$threshold" "$notified" || return 1
    if [[ $state == firing ]]; then
        mark_firing "$metric"
    else
        mark_resolved "$metric"
    fi
}

main() {
    load_config

    local cpu mem disk failures=0
    cpu=$(cpu_usage_pct)
    mem=$(memory_usage_pct)
    disk=$(disk_usage_pct)
    log INFO "host=${HOST_LABEL} cpu=${cpu}% mem=${mem}% disk=${disk}%"

    store_metrics "$cpu" "$mem" "$disk"

    handle_metric cpu "$cpu" "$CPU_THRESHOLD" || failures=$((failures + 1))
    handle_metric mem "$mem" "$MEM_THRESHOLD" || failures=$((failures + 1))
    handle_metric disk "$disk" "$DISK_THRESHOLD" || failures=$((failures + 1))

    apply_retention

    if (( failures > 0 )); then
        die "${failures} alert(s) could not be delivered or stored"
    fi
}

main "$@"
