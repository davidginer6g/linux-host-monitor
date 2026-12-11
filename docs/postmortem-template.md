# Postmortem: <short title>

> Blameless format: describe what the *system and process* allowed to happen,
> not who made a mistake. Fill this in after breaking something on purpose
> (see "Failure ideas" at the end) or after a real incident.

| Field | Value |
|---|---|
| Date (UTC) | YYYY-MM-DD |
| Author | |
| Status | Draft / Reviewed |
| Severity | SEV-1 (data loss / outage) · SEV-2 (degraded) · SEV-3 (minor) |
| Duration | from first impact to full recovery |

## 1. Summary
Two or three sentences: what broke, for how long, what the impact was.

## 2. Impact
- Which data or alerts were lost or delayed? (e.g. "no metrics stored for 14 min")
- Who or what noticed? (Telegram alert, Grafana gap, `systemctl --failed`, nobody)

## 3. Timeline (UTC)
| Time | Event |
|---|---|
| hh:mm | Trigger (what changed or failed) |
| hh:mm | First symptom visible (log line, failed unit, missing data) |
| hh:mm | Detected by … |
| hh:mm | Mitigation applied |
| hh:mm | Fully recovered |

## 4. Detection
How was it detected and how long did it take? Should an alert have fired
earlier? Paste the relevant `journalctl` lines or Grafana panel.

## 5. Root cause
Use "5 whys": keep asking *why* until you reach something you can fix.
1. Why did … ?
2. Why … ?
3. …

## 6. Resolution
Exact commands or changes that restored service.

## 7. What went well / what went badly / where we got lucky

## 8. Action items
| Action | Type (prevent / detect / mitigate) | Done |
|---|---|---|
| | | [ ] |

## 9. Lessons learned

---

### Failure ideas for this project
- Stop PostgreSQL (`docker compose stop db`) for a few minutes: what does the
  monitor log, what does systemd show, how big is the gap in Grafana?
- Break the Telegram token: are alerts lost or retried?
- Fill the disk in a test VM past `DISK_THRESHOLD`: timeline from breach to
  alert to resolved message.
- Set `RETENTION_DAYS=1` and `ALERT_COOLDOWN_MINUTES=0`: what changes?
