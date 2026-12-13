-- Roles and database for linux-host-monitor. Run as a PostgreSQL superuser.
-- Passwords are psql variables, never stored in this file:
--
--   psql -v monitor_password="$DB_PASSWORD" \
--        -v grafana_password="$GRAFANA_DB_PASSWORD" < sql/roles.sql
--
-- Safe to run again: it creates what is missing and resets the passwords,
-- which is also how you rotate them.

\set ON_ERROR_STOP on

\if :{?monitor_password}
\else
    DO $$ BEGIN RAISE EXCEPTION 'missing psql variable: -v monitor_password=...'; END $$;
\endif
\if :{?grafana_password}
\else
    DO $$ BEGIN RAISE EXCEPTION 'missing psql variable: -v grafana_password=...'; END $$;
\endif

-- host_monitor: used by monitor.sh (writes metrics and alerts).
SELECT 'CREATE ROLE host_monitor LOGIN'
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'host_monitor')\gexec
SELECT format('ALTER ROLE host_monitor PASSWORD %L', :'monitor_password')\gexec

-- grafana_ro: used by Grafana (read-only).
SELECT 'CREATE ROLE grafana_ro LOGIN'
WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'grafana_ro')\gexec
SELECT format('ALTER ROLE grafana_ro PASSWORD %L', :'grafana_password')\gexec

SELECT 'CREATE DATABASE host_monitor'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'host_monitor')\gexec

-- Only these two roles may connect to the database.
REVOKE ALL ON DATABASE host_monitor FROM PUBLIC;
GRANT CONNECT ON DATABASE host_monitor TO host_monitor, grafana_ro;
