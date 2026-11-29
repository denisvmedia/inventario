# Disaster recovery runbook

A backup you have never restored is a hypothesis. This runbook is the
procedure that turns it into a fact, plus what to do on the day something is
actually gone.

For *setting up* the backup layers, see [PRODUCTION.md](../PRODUCTION.md) §B11.
This document assumes they exist and covers testing them and using them.
`probes/backup.sh` runs steps 1, 2 and 4a-b of the drill and compares the
restore with the live database; [alpha-exit-probes.md](alpha-exit-probes.md#probe-2-backup)
describes it.

## Objectives

State these in your own terms before an incident, because during one they are
the only thing that settles "restore or forward-fix".

| | Target | What it means |
| --- | --- | --- |
| **RPO** — how much data you can lose | **24 hours** | Nightly logical backups. A failure just before the next one loses a day of edits. Shorten it with more frequent backups or continuous archiving (WAL shipping / PITR). |
| **RTO** — how long you can be down | **4 hours** | Restore the database, confirm the object store, redeploy, verify. Most of it is the database restore; the rest is minutes. |

These are defaults, not promises the software makes. If a day of lost
inventory edits is unacceptable for you, the fix is PITR on the database tier,
not anything in Inventario.

## What has to survive

Four things, with different failure modes. A restore that recovers three of
them is a restore that does not work.

1. **The PostgreSQL database.** Everything except file bytes: items,
   locations, users, groups, audit logs, file *metadata*.
2. **The object store.** The file bytes themselves — photos, invoices,
   manuals. Restoring the database without them leaves rows pointing at
   nothing, and the app will show the item and fail the download.
3. **`INVENTARIO_RUN_JWT_SECRET` and `INVENTARIO_RUN_FILE_SIGNING_KEY`.** Lose
   the JWT secret and every session dies (an inconvenience). Lose the file
   signing key and every already-issued download URL breaks, which is also
   only an inconvenience — but if you *regenerate* rather than restore them,
   say so, because it looks like an outage.
4. **`INVENTARIO_RUN_BACKUP_SIGNING_KEY`, if you use `.inb` archives.** The
   Ed25519 key that signs them. Lose it and every existing archive fails
   verification. It cannot be regenerated into validity —
   `inventario backup resign` exists precisely because a key change
   invalidates archives, and it needs the archives *and* the new key, not the
   old one.

Store 3 and 4 in a secrets manager, not only in a Kubernetes Secret in the
cluster you are planning to lose.

## The drill

Run this **before go-live**, and again after any change to the database tier,
the object store, or the backup schedule. It takes under an hour and it is the
only part of this document that proves anything.

Restore into a **scratch namespace or a scratch database**. Never rehearse
into production; a rehearsal that can hurt you is one you will not run.

### 1. Take stock of what you are restoring from

```bash
# Managed Postgres: list the snapshots the provider kept.
# CloudNativePG:
kubectl -n <ns> get backups.postgresql.cnpg.io
# pg_dump CronJob: list what is in the bucket, or on the chart's PVC:
kubectl -n <ns> run backup-ls --rm -it --restart=Never \
  --image=busybox --overrides='{"spec":{"containers":[{"name":"backup-ls",
  "image":"busybox","command":["ls","-l","/backups"],
  "volumeMounts":[{"name":"b","mountPath":"/backups"}]}],
  "volumes":[{"name":"b","persistentVolumeClaim":{"claimName":"<release>-inventario-backups"}}]}}'
```

Note the timestamp of the most recent one. If it is older than your RPO, stop
here — you have found the problem, and it is not a restore problem.

### 2. Restore the database into a scratch target

```bash
createdb inventario_drill
# The inventario_* roles, the extensions and the grants, which a fresh server
# lacks. Use the inventario binary of the release you will deploy.
inventario db bootstrap apply --db-dsn "postgres://…/inventario_drill"
pg_restore --dbname=inventario_drill --no-owner --clean --if-exists backup.dump
# or, for a plain SQL dump:
psql --dbname=inventario_drill --file=backup.sql
```

`--no-owner` matters: the dump references the roles of the source deployment,
which may not exist in the scratch one. The row security policies name the
`inventario_*` roles too, and `--no-owner` does not remove those. Without the
bootstrap the restore reports `role "inventario_background_worker" does not
exist` and leaves the tables without their policies, so check pg_restore's
exit status rather than only that it finished.

### 3. Point a scratch deployment at it

```bash
helm upgrade --install inventario-drill ./helm/inventario \
  -n inventario-drill --create-namespace \
  -f values-prod.yaml \
  --set-string secrets.dbDsn="postgres://…/inventario_drill?sslmode=require" \
  --set run.all.enabled=false --set run.apiserver.enabled=true \
  --set run.workers.archive.enabled=false --set run.workers.emails.enabled=false \
  --set run.workers.housekeeping.enabled=false --set run.workers.media.enabled=false \
  --set ingress.enabled=false \
  --set email.provider=stub --set email.allowStub=true \
  --set backup.enabled=false \
  --set metrics.serviceMonitor.enabled=false --set metrics.prometheusRule.enabled=false
```

The overrides keep the rehearsal from touching production through the
settings it shares with it:

- **API only, no workers.** The workers act on the restored data: they send
  reminder and digest emails to real users and purge trashed files from the
  object store production still uses.
- **No ingress.** An ingress with production's host competes with production
  for it. Reach the scratch deployment with
  `kubectl -n inventario-drill port-forward svc/inventario-drill-inventario 3333`.
- **Stub email, no backup CronJob, no monitors or alert rules.**
- **The scratch database.** When `values-prod.yaml` sets
  `secrets.existingSecret`, `secrets.dbDsn` has no effect: create a Secret of
  that name in `inventario-drill` whose DSN points at the scratch database.
  Never copy production's Secret there, or the drill migrates and writes to
  the production database.

Two things run against the restored data, and both are safe:

- **`migrate up`** brings a backup older than the current release forward.
  Finding out that the migration chain replays cleanly over your actual
  backup is *part of what the drill is testing* — do not skip it.
- **`migrate data`** creates the default tenant and the admin only when they
  are absent. On a restored database it finds them and leaves the password
  alone. It never moves a user between tenants. When the configured default
  tenant is not in the restored data and the admin email is in another
  tenant, the job fails and names that tenant. So pass the same
  `setupJob.initData.*` values production uses — a *different* tenant id there
  stops the job instead of finding the restored admin.

Leave `setupJob.initData.seedDatabase` at its default of `false`. Seeding demo
data on top of a restore is how a rehearsal turns into a mess.

### 4. Verify what actually matters

Not "the pods are Running". Four checks, in this order, because each one can
pass while the next fails:

```bash
# a. The schema is at the version this image expects.
kubectl -n inventario-drill exec deploy/inventario-drill-inventario-apiserver -- inventario db status

# b. The data is there — counts should match production, not zero.
psql inventario_drill -c "SELECT
  (SELECT count(*) FROM users)       AS users,
  (SELECT count(*) FROM commodities) AS commodities,
  (SELECT count(*) FROM files)       AS files;"
```

- **c. Sign in.** As a real user, with a real password. A restored database
  with an unreachable auth path is not a restored service.
- **d. Download a file.** This is the check people skip and the one that
  catches the real failure: the database restored, the object store did not,
  and every file row points at bytes that are not there. Open an item that has
  a photo and download it.

### 5. Write down what surprised you

Something will. The dump took longer than expected, a role was missing, the
object store was a separate step nobody had documented. Fix the runbook, not
your memory.

### 6. Tear the scratch namespace down

```bash
helm uninstall inventario-drill -n inventario-drill
kubectl delete namespace inventario-drill
dropdb inventario_drill
```

## On the day

### Decide what you are recovering from

| Situation | Action |
| --- | --- |
| Bad release, no schema change | Roll the image back. Do not restore. |
| Bad release with a migration | Roll the image back to the previous release, if it is v0.4.0 or later, without a restore: its `migrate up` applies nothing over the newer schema, and expand-contract keeps the previous image working against it. That covers the previous release only, and not a release whose `### Operators` notes say going back needs the restore; a migration of the bad release that stopped partway is refused as dirty by every release, and `migrate up` exits with status 3. Those cases need the restore of the backup taken before the first upgrade you are reversing or, for the dirty one, a fix by hand. v0.3.0 and earlier refuse a database that records a migration they have no file for, so going back to one of them after a migration added since that release ran, in the bad release or any release between, needs the restore (`PRODUCTION.md`, Appendix D). A v0.2.x image cannot read a table that gained a column either way. |
| Accidental deletion by a user | Restore a scratch copy, extract what was lost, put it back. Do **not** restore over production — you would undo everyone else's work since the backup. |
| Database lost or corrupted | Full restore, below. |
| Cluster lost | Velero restore of the namespace, then the database restore, then §4's verification. |

### Full restore

1. **Stop the writers.** `kubectl -n <ns> scale deploy --replicas=0 --all`.
   Restoring underneath a running app produces a database that disagrees with
   the caches in front of it.
2. **Restore the database** as in §2, into the real target this time.
3. **Confirm the object store.** If the files are gone too, restore them
   before starting the app: a running app with missing bytes generates
   support requests and thumbnail-worker failures for something you are
   already fixing.
4. **Bring the app back.** `helm upgrade --install …` with the normal values.
   The migrate step brings an older backup's schema forward. A migration
   that fails there on a deadlock, a serialization failure or a lock timeout
   rolls back, leaves no row, and is retried. When the step stops without retrying, exit status 3
   means a migration failed and left its row, in the backup or on the
   previous attempt, and 4 means the backup's migration history does not
   match the release you deploy. The error names the migration, and
   `inventario db migrate up --help` lists the statuses. The chart README
   ("When a migration fails") says how to tell a row whose transaction
   rolled back, which you can clear once its cause is fixed, from one that
   stopped partway.
5. **Run §4's four checks** against production. Especially (d).
6. **Tell people what they lost.** Everything between the backup and the
   incident is gone, and the people who wrote it are the only ones who can
   re-enter it. A restore announced as "we're back" without naming the window
   leaves users to discover it one missing item at a time.

## Monitoring the backups themselves

A backup job that has been failing for three weeks is the normal way this goes
wrong — it fails quietly, and nothing asks about it until the day it matters.

Whatever runs your backups, alert on **the age of the most recent successful
backup**, not on job failures. A failure alert misses the job that stopped
being scheduled at all.

- **CloudNativePG** exposes `cnpg_collector_last_available_backup_timestamp`.
- **A `pg_dump` CronJob** — alert on the age of the newest successful Job, and
  on the absence of a recent object in the destination bucket. The chart's own
  CronJob (`backup.enabled`) ships both rules with its PrometheusRule:
  `InventarioBackupStale` for the age, `InventarioBackupNeverRan` for the case
  where there is nothing to measure yet. Both need kube-state-metrics.
- **Managed providers** publish snapshot status in their own console; most
  can forward it to an alerting channel.

Inventario's chart ships alerts for the application
(`metrics.prometheusRule.enabled`), and for its own backup CronJob when you use
it. It cannot know what runs your backups otherwise. Wire an alert anyway; it is
the one most likely to earn its keep.
