#!/usr/bin/env bash
# Container stand-in for the systemd timer: run monitor.sh every
# INTERVAL_SECONDS. A failed run is logged and the loop continues, like a
# timer would trigger the next run.
set -euo pipefail

interval="${INTERVAL_SECONDS:-60}"
# Exit promptly on "docker compose stop" (SIGTERM) instead of waiting
# for the 10-second kill timeout.
trap 'exit 0' TERM INT

while true; do
    /opt/linux-host-monitor/scripts/monitor.sh || echo "[WARN] run failed, retrying in ${interval}s" >&2
    sleep "$interval" &
    wait $!
done
