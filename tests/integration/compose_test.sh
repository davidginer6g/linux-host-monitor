#!/usr/bin/env bash
# End-to-end test: real PostgreSQL, fake Telegram and Grafana in Docker
# Compose. Walks one alert through its whole life cycle:
#
#   1. thresholds 0   -> 3 metrics fire, 3 messages
#   2. same again     -> inside the cooldown, no new messages
#   3. thresholds 100 -> 3 resolved messages
#   4. Telegram down  -> metrics still stored, run exits 1, alert kept unsent
#   5. Grafana        -> data source can reach PostgreSQL as grafana_ro
#
# Uses its own compose project, ports and throwaway passwords, and removes
# everything (including volumes) on exit.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PROJECT=lhm-integration
ENV_FILE="$(mktemp)"
FAILURES=0

cat > "$ENV_FILE" <<'EOF'
DB_PASSWORD=it-monitor-pw
POSTGRES_ADMIN_PASSWORD=it-admin-pw
GRAFANA_DB_PASSWORD=it-grafana-pw
GRAFANA_ADMIN_PASSWORD=it-grafana-admin
DB_PUBLISH_PORT=15433
TELEGRAM_MOCK_PORT=18081
GRAFANA_PORT=13000
EOF

compose() { docker compose -p "$PROJECT" --env-file "$ENV_FILE" -f "$ROOT/compose.yaml" "$@"; }

cleanup() {
    compose down -v --remove-orphans >/dev/null 2>&1 || true
    rm -f "$ENV_FILE"
}
trap cleanup EXIT

sql() { compose exec -T db psql -U postgres -d host_monitor -tAc "$1"; }

sent_messages() {
    compose exec -T telegram-mock python -c \
        "import json, urllib.request; print(len(json.load(urllib.request.urlopen('http://localhost:8080/messages'))))"
}

# Run monitor.sh once with the given thresholds for cpu, mem and disk.
run_monitor() {
    compose run --rm --no-deps -e CPU_THRESHOLD="$1" -e MEM_THRESHOLD="$1" -e DISK_THRESHOLD="$1" \
        monitor /opt/linux-host-monitor/scripts/monitor.sh
}

check() {
    local description=$1 expected=$2 actual=$3
    if [[ $expected == "$actual" ]]; then
        echo "ok   - $description"
    else
        echo "FAIL - $description (expected '$expected', got '$actual')"
        FAILURES=$((FAILURES + 1))
    fi
}

echo "# starting stack"
compose up -d --build --wait db telegram-mock grafana >/dev/null

echo "# 1. every metric above threshold"
run_monitor 0
check "one metrics row stored" 1 "$(sql 'SELECT count(*) FROM metrics')"
check "three firing alerts stored" 3 "$(sql "SELECT count(*) FROM alerts WHERE state='firing' AND notified")"
check "three telegram messages sent" 3 "$(sent_messages)"

echo "# 2. still above threshold, inside the cooldown"
run_monitor 0
check "second metrics row stored" 2 "$(sql 'SELECT count(*) FROM metrics')"
check "no new telegram messages" 3 "$(sent_messages)"

echo "# 3. everything back to normal"
run_monitor 100
check "three resolved alerts stored" 3 "$(sql "SELECT count(*) FROM alerts WHERE state='resolved'")"
check "three resolved messages sent" 6 "$(sent_messages)"

echo "# 4. telegram unreachable"
compose stop telegram-mock >/dev/null
status=0
run_monitor 0 || status=$?
check "run exits with status 1" 1 "$status"
check "metrics still stored" 4 "$(sql 'SELECT count(*) FROM metrics')"
check "undelivered alerts recorded as not notified" 3 "$(sql 'SELECT count(*) FROM alerts WHERE NOT notified')"

echo "# 5. grafana data source"
health=""
for _ in $(seq 1 30); do
    health=$(compose exec -T grafana wget -qO- \
        "http://admin:it-grafana-admin@localhost:3000/api/datasources/uid/host-monitor-pg/health" 2>/dev/null || true)
    [[ $health == *'"status":"OK"'* ]] && break
    sleep 2
done
check "grafana can query postgres" OK "$(sed -n 's/.*"status":"\([A-Z]*\)".*/\1/p' <<<"$health")"

if (( FAILURES > 0 )); then
    echo "# ${FAILURES} check(s) failed"
    exit 1
fi
echo "# all checks passed"
