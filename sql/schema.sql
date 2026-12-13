-- Tables and privileges for linux-host-monitor. Run as a superuser while
-- connected to the host_monitor database, after roles.sql:
--
--   psql -d host_monitor < sql/schema.sql
--
-- Idempotent: it never drops tables, so running it again keeps your data.

\set ON_ERROR_STOP on

-- One row per monitor run.
CREATE TABLE IF NOT EXISTS metrics (
    id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    recorded_at timestamptz  NOT NULL DEFAULT now(),
    hostname    text         NOT NULL,
    cpu_pct     numeric(5,2) NOT NULL CHECK (cpu_pct  BETWEEN 0 AND 100),
    mem_pct     numeric(5,2) NOT NULL CHECK (mem_pct  BETWEEN 0 AND 100),
    disk_pct    numeric(5,2) NOT NULL CHECK (disk_pct BETWEEN 0 AND 100)
);
-- Grafana and the retention DELETE both filter by time.
CREATE INDEX IF NOT EXISTS metrics_recorded_at_idx ON metrics (recorded_at);

-- One row per alert notification (firing, reminder or resolved).
CREATE TABLE IF NOT EXISTS alerts (
    id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    created_at timestamptz  NOT NULL DEFAULT now(),
    hostname   text         NOT NULL,
    metric     text         NOT NULL CHECK (metric IN ('cpu', 'mem', 'disk')),
    state      text         NOT NULL CHECK (state IN ('firing', 'resolved')),
    value      numeric(5,2) NOT NULL,
    threshold  numeric(5,2) NOT NULL,
    notified   boolean      NOT NULL
);
CREATE INDEX IF NOT EXISTS alerts_created_at_idx ON alerts (created_at);

-- Least privilege: each role gets exactly what it needs.
GRANT USAGE ON SCHEMA public TO host_monitor, grafana_ro;
GRANT SELECT, INSERT, DELETE ON metrics TO host_monitor;  -- DELETE for retention
GRANT SELECT, INSERT ON alerts TO host_monitor;
GRANT SELECT ON metrics, alerts TO grafana_ro;
