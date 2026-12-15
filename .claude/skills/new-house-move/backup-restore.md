# Backup & Database Restore (R2 / CloudNativePG)

Companion to `SKILL.md`. Use this when data is missing after a move (apps start with an empty
database and ask you to "create a new user"), or when you need to prove the offsite backups still
exist. **No IPs, no secret values in this file** — everything is read from the cluster at runtime.

## 1. Where the backups live

Cloudflare R2, S3-compatible. The object store is declared per cluster in
`databases/staging/<app>/postgresql-cluster.yaml` under `spec.backup.barmanObjectStore`.
Bucket layout written by CloudNativePG (note the misspelled `wals/` prefix — that is what pgBackRest
actually writes, do not "fix" it):

```
s3://<bucket>/<app>/<cluster-name>/base/<YYYYMMDDTHHMMSS>/backup.info
s3://<bucket>/<app>/<cluster-name>/base/<YYYYMMDDTHHMMSS>/data.tar.gz
s3://<bucket>/<app>/<cluster-name>/wals/<timeline-dir>/<segment>.gz
```

Read the endpoint and keys at runtime instead of hardcoding them (the store is referenced by
`spec.backup.barmanObjectStore.s3Credentials`):

```bash
NS=<app-ns>; CL=<cluster-name>
kubectl -n $NS get secret ${CL}-backup-s3-secret -o jsonpath='{.data}'   # keys live here
BUCKET=$(kubectl -n $NS get clusters.postgresql.cnpg.io $CL -o jsonpath='{.spec.backup.barmanObjectStore.destinationPath}')
```

Run `aws s3` from a throwaway pod (the master has no aws cli):

```bash
kubectl create ns r2tools --dry-run=client -o yaml | kubectl apply -f -
kubectl -n r2tools run r2tool --restart=Never --image=amazon/aws-cli:latest -- sleep 7200 &
kubectl -n r2tools exec -i r2tool -- aws --endpoint-url "$EP" --region auto \
  s3 ls --recursive --summarize s3://$BUCKET/
```

Delete the namespace when done (`kubectl delete ns r2tools`) — it holds secret values in its pod spec.

## 2. Is the backup chain still intact?

```bash
kubectl get clusters.postgresql.cnpg.io -A \
  -o jsonpath='{range .items[*]}{.metadata.namespace}/{.metadata.name}: first={.status.firstRecoverabilityPoint} last={.status.lastSuccessfulBackup}{"\n"}{end}'
kubectl get backups.postgresql.cnpg.io -A
```

- `firstRecoverabilityPoint` = oldest point you can still recover to.
- `lastSuccessfulBackup` = most recent good backup.
- A **failed** backup entry does not break the chain; a **missing WAL segment** does.

**WAL gap check (the important one):** list the `wals/` prefixes and their upload timestamps. If a
segment is only uploaded after the cluster came back, the archive is still complete — the segment just
wasn't finished while the cluster was down, so point-in-time recovery up to that segment works.

## 3. Retention (change it in Git, never with `kubectl patch`)

The field is `spec.backup.retentionPolicy` on the **Cluster** CR — *not* `.spec.retention` (that path
does not exist and silently prints `<none>`). Verify:

```bash
kubectl get clusters.postgresql.cnpg.io -A -o jsonpath='{range .items[*]}{.metadata.namespace}/{.metadata.name}: {.spec.backup.retentionPolicy}{"\n"}{end}'
```

Current policy: **90d** for all four clusters (n8n, linkding, wallabag, forgejo), committed in
`databases/staging/*/postgresql-cluster.yaml`.

**Size budget (R2 free tier = 10 GB).** Measured 2026-12-15: whole bucket = 110 objects / ~52 MB; one
active day across the 4 clusters produced ~23 MiB (base backups ~4-5 MB each + compressed WAL).
Projection: 90 d x 23 MiB ~= **2 GiB worst case**, usually less — comfortable under 10 GB with ~8 GB
headroom. Re-measure before raising it further, and if the projected footprint ever approaches 5 GB,
fall back to 30d and archive old `base/<ts>/` directories to a separate `archive/` prefix that
retention never touches.

> Retention is a *deletion* policy: a 7d policy deletes September backups within a week. That is how
> history was nearly lost. Raise it in Git, then reconcile:
> `flux reconcile source git flux-system && flux reconcile kustomization databases --with-source`.

## 4. Point-in-time recovery with a throwaway CNPG cluster

Never restore into the live cluster, and never `kubectl patch` a Flux-owned CR. Create a recovery
cluster in a namespace Flux does not manage:

```yaml
apiVersion: postgresql.cnpg.io/v1
kind: Cluster
metadata: {name: <app>-restore, namespace: db-restore}
spec:
  instances: 1
  bootstrap:
    recovery:
      source: source
  externalClusters:
    - name: source
      barmanObjectStore:
        destinationPath: s3://<bucket>/<app>
        endpointURL: <endpoint>
        serverName: <cluster-name>          # must equal the ORIGINAL cluster name
        s3Credentials: {...}                # same secret as the source cluster
```

**Gotcha — `recovery_target_time` and the `Z` suffix.** CNPG formats the target as
`YYYY-MM-DD HH:MM:SS.000000+00` and PostgreSQL 17 rejects that form in the GUC, while the admission
webhook forbids setting it via `spec.postgresql.parameters`. Workaround: express the same instant with
a **non-UTC offset**, e.g. `targetTime: "2026-09-14T06:00:00+02:00"` (== 04:00 UTC); Go then emits
`+02` and PostgreSQL accepts it.

If the recovered database still comes up empty, the data was already gone at that instant — pick a
later `targetTime` (the WAL archive allows anything up to the newest segment) or use section 5.

## 5. Manual recovery from an orphan base backup

A `base/<ts>/` directory **without `backup.info`** is not a valid backup set and CNPG will not restore
it (this is what hand-copied backups from an older install look like). Recover it by hand:

```bash
kubectl -n db-restore run apr-rescue --restart=Never --image=postgres:17 -- sleep infinity &
kubectl -n db-restore cp /tmp/backup.tar.gz apr-rescue:/tmp/a.tgz
kubectl -n db-restore exec apr-rescue -- bash -c '
  mkdir -p /data /controller/log
  tar xzf /tmp/a.tgz -C /data
  rm -f /data/backup_label /data/recovery.signal /data/current_logfiles
  chown -R 999:999 /data /controller && chmod 700 /data
  setpriv --reuid=999 --regid=999 --clear-groups postgres -D /data -k /tmp \
    -c listen_addresses= -p 5433 -c ssl=off -c archive_mode=off >/tmp/pg.log 2>&1 &
  sleep 15
  tail -20 /controller/log/*.csv
  setpriv --reuid=999 --regid=999 --clear-groups psql -h /tmp -p 5433 -U postgres -l'
```

Notes learned the hard way:
- The `postgresql.conf` baked into a CNPG backup points at `/controller/certificates/server.crt` and
  `/controller/log/postgres` → pass `-c ssl=off` and create `/controller/log`, or startup fails.
- Without the matching WAL, startup PANICS with *"could not locate a valid checkpoint record"*.
  Fix: `pg_resetwal -f -D /data` (forces a fresh checkpoint from the data files). Safe here because you
  only read from it; never do this on the live cluster.
- Check `PG_VERSION` inside the tarball first and use a matching major-version image.
- `kubectl cp` needs `tar` inside the pod — the `aws-cli` image has none, so use `postgres:*` images for
  anything you copy to/from.

Then dump it: `pg_dump -U postgres -d <db> -Fc -f /tmp/dump` and copy it out to the master.

## 6. Putting the data back into the live database

**Restore into a fresh database, not over the existing one.** `--clean` over a cluster that already ran
newer migrations leaves a hybrid schema, and the app then crashloops with
`relation "IDX_..." already exists` / `must be owner of function ...`.

```bash
kubectl -n <app-ns> scale deploy/<app> --replicas=0
kubectl -n <app-ns> exec <pg-pod> -c postgres -- psql -U postgres -c 'CREATE DATABASE <db>_new OWNER <app-role>'
kubectl -n <app-ns> cp /tmp/dump <pg-pod>:/controller/dump     # /tmp is read-only in CNPG pods
kubectl -n <app-ns> exec -i <pg-pod> -c postgres -- \
  pg_restore -U postgres -d <db>_new --no-owner --no-privileges /controller/dump
# reassign ownership of EVERYTHING (tables, sequences, views, functions, types) - see below
kubectl -n <app-ns> exec <pg-pod> -c postgres -- psql -U postgres \
  -c 'ALTER DATABASE <db> RENAME TO <db>_broken' -c 'ALTER DATABASE <db>_new RENAME TO <db>'
kubectl -n <app-ns> scale deploy/<app> --replicas=1
```

`fix-ownership.sql` — the step everyone forgets: `--no-owner` leaves objects owned by `postgres`, so the
app's migrations fail with "must be owner of function". Replace `<app-role>` and reassign every
`relowner`/`proowner` that is not `<app-role>` in schema `public`, then
`GRANT USAGE, CREATE ON SCHEMA public TO <app-role>;`.

Let the app run its own migrations after the swap (n8n applies every migration newer than the newest
row in its `migrations` table), then verify row counts and the pod logs.

**Before touching anything, always take a safety dump** (`pg_dump -Fc` of the current database into
`/controller/`) and copy it to the master. Keep the renamed `<db>_broken` database until the user has
confirmed the app works.

## 7. Caveats

- **n8n credential rows are encrypted with `N8N_ENCRYPTION_KEY`.** If that value changed during the
  move, restored credentials will not decrypt: workflows come back, credentials must be re-entered.
  Compare the value against the secret the deployment mounts before promising anything.
- Executions/insights older than the backup are gone; that is expected.
- Clean up afterwards: `kubectl delete ns db-restore`, delete the `r2tools` namespace, keep local dumps
  until the user confirms.

## 8. Findings from the 2026-12 move (what actually happened)

| Symptom | Real cause | Resolution |
|---|---|---|
| n8n shows "create new user", 0 workflows | Live DB was re-initialised empty | Recovered from the 2026-04-07 orphan base backup (4 workflows, 4 credentials, 1 user) |
| September restore cluster healthy but empty | Data was already gone by then | Only the April backup held the data |
| April backup not restorable by CNPG | No `backup.info` beside `data.tar.gz` | Manual recovery + `pg_resetwal` (section 5) |
| n8n CrashLoop after restore | Mixed schema + objects owned by `postgres` | Fresh DB + full ownership reassignment (section 6) |
| `recovery_target_time` rejected | CNPG emits `...Z`/`+00`, PG17 GUC rejects it | Use a `+02:00` offset (section 4) |
| Backups nearly purged | `retentionPolicy: 7d` with the cluster offline for months | Raised to 90d in Git (section 3) |
