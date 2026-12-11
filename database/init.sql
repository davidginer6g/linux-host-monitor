-- ==========================================
-- SysMon DevOps Lab - Database Schema
-- ==========================================
-- Usage (the password is passed in, never stored in this file):
--   psql -v db_password="$DB_PASSWORD" < database/init.sql

-- Abort on the first error (e.g. db_password not provided)
\set ON_ERROR_STOP on

-- 1. Create Application User if it does not exist
SELECT format('CREATE ROLE sysmon_user LOGIN PASSWORD %L', :'db_password')
WHERE NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = 'sysmon_user')\gexec

-- 2. Create Application Database if it does not exist
SELECT 'CREATE DATABASE sysmon_db'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'sysmon_db')\gexec

-- Grant initial database privileges
GRANT ALL PRIVILEGES ON DATABASE sysmon_db TO sysmon_user;

-- Connect to sysmon_db
\c sysmon_db

-- Grant schema privileges to sysmon_user
GRANT ALL ON SCHEMA public TO sysmon_user;

-- 3. Reset & Recreate Tables (Ensures clean schema execution)
DROP TABLE IF EXISTS alerts_log;
DROP TABLE IF EXISTS system_metrics;

-- System Metrics History Table
CREATE TABLE system_metrics (
    id SERIAL PRIMARY KEY,
    recorded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    cpu_usage_pct NUMERIC(5,2) NOT NULL,
    ram_usage_pct NUMERIC(5,2) NOT NULL,
    disk_usage_pct NUMERIC(5,2) NOT NULL,
    status VARCHAR(10) NOT NULL CHECK (status IN ('HEALTHY', 'WARNING'))
);

-- Triggered Alerts Log Table
CREATE TABLE alerts_log (
    id SERIAL PRIMARY KEY,
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    metric_name VARCHAR(20) NOT NULL,
    metric_value NUMERIC(5,2) NOT NULL,
    message TEXT NOT NULL
);

-- Grant permissions on newly created tables and sequences
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO sysmon_user;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO sysmon_user;