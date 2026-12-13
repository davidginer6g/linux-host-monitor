#!/usr/bin/env bash
# Executed once by the official postgres image on an empty data volume
# (files in /docker-entrypoint-initdb.d/). Applies the same SQL used on a
# real host, so the demo and production share one schema.
set -euo pipefail

psql -v monitor_password="$MONITOR_DB_PASSWORD" \
     -v grafana_password="$GRAFANA_DB_PASSWORD" < /sql/roles.sql
psql -d host_monitor < /sql/schema.sql
