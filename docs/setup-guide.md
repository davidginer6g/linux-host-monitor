# SysMon Setup & Deployment Guide

Detailed step-by-step installation instructions for setting up the SysMon DevOps Lab environment.

## 1. Prerequisites
- Linux OS (Ubuntu / Debian based)
- PostgreSQL Database Server
- `bc`, `curl`, `top`, `free`, and `df` CLI utilities

## 2. PostgreSQL Configuration
Execute the database initialization script:
```bash
sudo -u postgres psql -f database/init.sql