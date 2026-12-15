# Phase 03 — Homelab ops (verified state, 2026-12-15)

Done and verified
- Restore drill PASSED. `n8n-restore-drill` recovered from R2 via `bootstrap.recovery` +
  `externalClusters` (serverName `n8n-postgresql-cluster`, `s3://homelab-postgres-backup/n8n`).
  Restored DB matched production baseline exactly: tables=207, credentials=4, users=2, size=23 MB.
  Drill cluster deleted afterwards.
- Lesson recorded: `.spec.backup` alone does NOT restore. CNPG 1.24.1 needs an explicit
  `bootstrap.recovery` stanza. A backup config present is not a backup you can restore.
- Scheduled backup FIXED. Root cause: the `n8n-backup` ScheduledBackup's `status.nextScheduleTime`
  was stuck, and the 2026-09-15 run had failed with `can't execute backup ... proxy error ...
  192.168.68.108:10250, code 502` (kubelet exec proxy). Recreating the ScheduledBackup cleared the
  status; it fired immediately (`n8n-backup-20261215201622`, completed) and `lastScheduleTime` now
  reads 2026-12-15T20:16:22Z, next 2026-12-16T03:00:00Z with cron `0 0 3 * * *`.
- Manual backup `n8n-manual-20261215`: completed.
- Docker workflow green: `santiagobermudezparra/xmplaylist` run 49622836087 = success (38s),
  images `ghcr.io/santiagobermudezparra/xmplaylist-backend:latest` + `-frontend:latest`,
  deployment uses both, pod 2/2 Running, 0 restarts. No credentials committed.

Open items
- Prod still carries leftover junk DBs `n8n_broken_20261215` and `drill_restore_test` — deleted only
  with your explicit go-ahead.
- `gh` is NOT authenticated on this Windows machine (`gh auth status` -> not logged in); all GitHub
  work runs through the node (192.168.0.42).
- `r2ls.py` in the working directory holds R2 key/secret in plaintext — delete or move it.
- Watch tomorrow 03:00Z: confirm `n8n-backup-20261216030000` appears and completes.
