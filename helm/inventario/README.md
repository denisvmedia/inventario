# Inventario Helm Chart

This chart lives at `helm/inventario/` and deploys Inventario in two supported modes:

- **Production-style**: connect the app to external PostgreSQL, Redis, and object storage.
- **Demo mode**: optionally run in-cluster PostgreSQL, Redis, and MinIO for evaluation.

Each mode additionally supports two **run topologies**:

- **Combined** (default): one Deployment runs `inventario run all`, serving both the HTTP API and every background worker (`run.all.enabled=true`).
- **Split**: one Deployment per worker group (`run.apiserver` + zero or more `run.workers.<group>`) so each subsystem can be sized and scaled independently. See [Split deployment mode](#split-deployment-mode).

The chart source of truth is `helm/inventario/values.yaml` plus the templates in `helm/inventario/templates/`. `values.yaml` contains the complete default surface with inline comments; this README focuses on the install paths and the values you normally need to change.

## Prerequisites

- Helm 3.x
- Kubernetes API reachable from `kubectl`
- A namespace to install into (or use `--create-namespace`)

## Production-style install

Production-style installs are expected to use external services and real secrets.

Minimum required production inputs:

- `secrets.dbDsn` **or** `secrets.existingSecret`
- `secrets.jwtSecret` **or** `secrets.existingSecret`
- `secrets.fileSigningKey` **or** `secrets.existingSecret`
- `secrets.backupSigningKey` **or** `INVENTARIO_RUN_BACKUP_SIGNING_KEY` in `secrets.existingSecret`, before anyone relies on backups (see [Backup signing key](#backup-signing-key))
- `setupJob.initData.adminPassword` on first install **or** `SETUP_ADMIN_PASSWORD` in `secrets.existingSecret`
- `setupJob.bootstrap.superuserSecret` (or `setupJob.bootstrap.superuserDsn`) if the setup hook must create/update DB roles for you

Get the chart from a release: each one since v0.2.0 publishes it to
`oci://ghcr.io/denisvmedia/charts/inventario`. The chart version is the
release version without the "v": release v0.2.0 is chart 0.2.0.
The examples below use a git checkout (`./helm/inventario`); the OCI
reference works in its place, with `--version`:

```bash
helm upgrade --install inventario oci://ghcr.io/denisvmedia/charts/inventario \
  --version 0.2.0 --namespace inventario --create-namespace -f values.yaml
```

Example:

```bash
helm upgrade --install inventario ./helm/inventario \
  --namespace inventario --create-namespace \
  --set-string secrets.dbDsn='postgres://inventario:password@postgres.example:5432/inventario?sslmode=require' \
  --set-string secrets.jwtSecret='replace-with-at-least-32-characters' \
  --set-string secrets.fileSigningKey='replace-with-at-least-32-characters' \
  --set-string secrets.backupSigningKey='<64 hex characters from openssl rand -hex 32>' \
  --set-string setupJob.initData.adminPassword='replace-me' \
  --set-string app.publicUrl='https://inventario.example.com'
```

Production notes:

- Keep `replicaCount: 1` when using `file://` uploads. For multiple replicas, switch `app.uploadLocation` to shared object storage such as S3/MinIO/Azure/GCS.
- If your database users are managed outside the chart, set `setupJob.bootstrap.enabled=false`.
- On upgrade the setup Job runs as a `pre-upgrade` Helm hook, so it finishes before the rollout starts. On a fresh install, and always with `demo.postgresql.enabled=true`, it is an ordinary release object instead, applied alongside the Deployment and covered by `--wait-for-jobs` (see [What runs when](#what-runs-when)).
- With `ingress.enabled=true`, set `app.trustedProxies` (see [Behind an ingress: trusted proxies](#behind-an-ingress-trusted-proxies)).

### Backup signing key

The app signs each backup it makes with its backup signing key, and it imports or restores only a backup that this key verifies. Set `secrets.backupSigningKey` to 64 hex characters (`openssl rand -hex 32`) once, keep it, and store a copy next to your backups: a backup imports only on a server with the same key. The chart refuses a value the app would refuse. Pass the value with `--set-string` or from a values file you keep out of git; never with `$(openssl rand -hex 32)` on the `helm upgrade` command line, which makes a new key at every upgrade. With `secrets.existingSecret`, put the key in that Secret as `INVENTARIO_RUN_BACKUP_SIGNING_KEY` instead: the chart renders no Secret of its own then, so it refuses `secrets.backupSigningKey` rather than drop it.

When the value is empty, the chart's Secret has no such key, so a key that reaches the pods through `extraEnvFrom` or `secrets.existingSecret` stays in effect. When both the value and `extraEnvFrom` carry a key, the one from `extraEnvFrom` wins: it comes after the chart's Secret in the pods' `envFrom`. With no key at all, every pod makes its own at each start and prints it to its log as `INVENTARIO_RUN_BACKUP_SIGNING_KEY=...`: a backup made before a restart no longer imports, and with more than one pod running the archive workers, neither does a backup another pod made. To keep the backups made since the last start, set the key that the pod which made them printed (the combined Deployment, or the `archive` worker in split mode):

```bash
kubectl -n inventario logs deploy/inventario-inventario -c inventario | grep INVENTARIO_RUN_BACKUP_SIGNING_KEY=
```

A changed Secret does not restart the pods: after the `helm upgrade` that sets the key, restart the app's Deployments (`kubectl -n inventario rollout restart deploy/inventario-inventario` for a combined install). A backup signed with another key imports after `inventario backup resign <file>` signs it again under the current key; use it only on a file you trust.

### Behind an ingress: trusted proxies

The app keys every per-IP rate limit on the client address: sign-in (5 per
15 minutes, successful sign-ins included), registration and resending the
verification email (3 per hour), token refresh (60 per 15 minutes), the public
photo scan, the global limit on public routes (`app.globalRateLimit`) and the
per-address limit on API tokens. The same address is the IP the audit log, the
session list and the sign-in history record. An IPv6 client is counted by its
/64 network, because one subscriber usually holds a whole /64 and could
otherwise take a fresh budget from every address in it; the records keep the
full address.

Behind an ingress the TCP peer of every request is the ingress controller. The
app reads `X-Forwarded-For` and `X-Real-IP` only from the peers listed in
`app.trustedProxies`, so with the default empty list every user shares the
controller's budget: the sixth sign-in within 15 minutes, by anyone, gets 429,
and the records show the controller's address. Set the list:

| Ingress | `app.trustedProxies` | Also needed |
| --- | --- | --- |
| k3s with its bundled Traefik | `"10.42.0.0/16"`, the default k3s cluster CIDR (your `--cluster-cidr` if you changed it; add the IPv6 cluster CIDR on a dual-stack cluster) | `externalTrafficPolicy: Local` on the Traefik Service, or Traefik sees ServiceLB's address instead of the client's. See `PRODUCTION.md` §B8 for the `HelmChartConfig`. On nodes behind NAT (a cloud VM whose public address is not on its interface), `node-external-ip` must not be set on any node, or `Local` does not preserve the client address. |
| GKE Ingress (`gce`) with container-native load balancing, the GKE default on a VPC-native cluster without Shared VPC or GKE Network Policy | `"130.211.0.0/22,35.191.0.0/16,<INGRESS_ADDRESS>"`: the Google Front End ranges the requests come from, and the Ingress's own address (`ADDRESS` in `kubectl get ingress`) | Google appends `<client>,<load balancer address>` to `X-Forwarded-For`, so without the Ingress address in the list the app takes it for the client. With instance-group backends the requests pass a node port and kube-proxy first, so these values do not apply; turn on container-native load balancing. |
| ingress-nginx and other in-cluster controllers | the cluster's pod CIDR, or the controller's node addresses when it runs with `hostNetwork: true` | The controller must see the client address itself: on a `LoadBalancer` Service that usually means `externalTrafficPolicy: Local` or the PROXY protocol, per the controller's documentation. |

The app walks `X-Forwarded-For` from the right and takes the first address that
is not in the list, so a value a client writes into the header itself is never
used, as long as each listed proxy appends the address it received the request
from (every ingress controller does; a hand-written nginx needs
`proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;`). Each listed
network is trusted to name any client, though: with a pod CIDR, any pod in the
cluster that reaches the app directly can pick its own rate-limit key and the
address the audit log records. List the narrowest range that covers the
controller. The chart sets no default because the wide choice, all private
ranges, would also trust a `NodePort` or `LoadBalancer` Service that rewrites a
public client's address to a private one, which would let anyone on the Internet
choose their key.

The list also decides whose `X-Forwarded-Proto` and `X-Forwarded-Host` the app
reads. `X-Forwarded-Proto: https` marks the auth cookies `Secure` and turns on
the HSTS header behind a proxy that terminated TLS, and both headers give the
scheme and host of links the app builds from the request. Once the list is
set, these headers count only from the peers in it, so **the list must cover
the controller that terminates TLS**, or the cookies lose `Secure` and HSTS is
not sent. With the list empty, `X-Forwarded-Proto: https` from any peer still
counts, because it can only add protections to the response to the request
that carries it; `X-Forwarded-Proto: http` and `X-Forwarded-Host` do not.

**When you trust the pod CIDR, keep `service.type` at `ClusterIP`** (the
default) and let traffic in only through the ingress. The chart renders a
`NodePort` or `LoadBalancer` Service with the default
`externalTrafficPolicy: Cluster`, which delivers Internet traffic from inside
the pod CIDR after source NAT: on k3s with flannel, from the ServiceLB pod, from
`10.42.N.1` (`cni0`) or from `10.42.N.0` (`flannel.1`). Any Internet client
could then pick its rate-limit key and the address the audit log and the
session list record, by sending its own `X-Forwarded-For`. The install notes
warn when `service.type` is not `ClusterIP` and a trusted list is set.

To find the address to trust, look at the app log. The first request from each
peer outside the list that carries forwarding headers is logged as
`Forwarding headers ignored because the peer is not a trusted proxy`, with the
peer's address, without the port, in `ip` and the headers the app ignored in
`headers` (up to 16 peers per process). Any pod
that reaches the app and sends those headers is logged too, so before you add an
address, confirm with `kubectl get pods -A -o wide | grep -wF <IP>` that it is
the ingress controller pod, or its node with `hostNetwork: true`. To check the
setting works, run
`curl -s -o /dev/null -D - https://<host>/api/v1/currencies | grep -i x-ratelimit-remaining`
twice from one network and once from another (a phone on mobile data will do):
the first network counts down, and the second starts again from the top. Or sign
in from two networks and compare the IPs on **Active sessions**; the app's
`Login rate limit exceeded` log lines carry the client in `ip`. When the
recorded address is the controller pod and no warning names it, the controller
is trusted but sends no `X-Forwarded-For` or `X-Real-IP`, or an entry that is
not an IP address, and the app uses the peer without logging anything. When it
is a node or the ServiceLB pod, the controller sees a NAT address; see
`PRODUCTION.md` §B8.

`app.globalRateTrustedProxies` is the older name of the same setting. Values
written for v0.3.0 keep working; when both are set, the two lists are merged.
In v0.3.0 the older name affected only the global and API token limits; it now
decides the sign-in, refresh, registration and photo scan limits and the
recorded client address as well, so re-check a list you set for the global
limit alone (see the upgrade notes). The app logs a warning at startup when the
list contains `0.0.0.0/0` or `::/0`, which trusts every peer.

## Demo install

Demo mode enables in-cluster PostgreSQL, Redis, and MinIO and automatically wires the app to them.

Example:

```bash
helm upgrade --install inventario ./helm/inventario \
  --namespace inventario-demo --create-namespace \
  --set demo.postgresql.enabled=true \
  --set demo.redis.enabled=true \
  --set demo.minio.enabled=true \
  --set-string secrets.jwtSecret='replace-with-at-least-32-characters' \
  --set-string secrets.fileSigningKey='replace-with-at-least-32-characters' \
  --set-string setupJob.initData.adminPassword='demo-admin-password'
```

Demo notes:

- Demo PostgreSQL, Redis, and MinIO are **not production-ready**.
- Demo persistence is disabled by default; data is lost on pod restart unless you enable the demo PVCs.
- Demo MinIO overrides `app.uploadLocation` to an in-cluster S3-compatible endpoint.
- Demo Redis wires all Redis-backed features to a single demo Redis instance.
- `setupJob.initData.seedDatabase=true` is available for a seeded demo install and is skipped automatically on upgrades to avoid duplicate demo data.

## Split deployment mode

Split mode renders one Deployment per worker group so the API server and each group can scale, schedule, and auto-scale independently. Worker groups consolidate individual families that share an operational profile:

| Group | Members | Scales on |
| --- | --- | --- |
| `archive` | exports, imports, restores | archive-queue depth |
| `emails` | email delivery lifecycle | SMTP / provider rate |
| `housekeeping` | refresh-token GC (and future periodic cleanup loops) | n/a — periodic |
| `media` | thumbnails (future resize / OCR) | media-queue depth / CPU |

Enable split mode by turning off the combined Deployment and turning on the groups you need:

```yaml
run:
  all:
    enabled: false
  apiserver:
    enabled: true
  workers:
    archive:
      enabled: true
    emails:
      enabled: true
    housekeeping:
      enabled: true
    media:
      enabled: true
```

Each enabled worker group renders:

- a `Deployment` named `<release>-<chart>-worker-<group>` running `run workers --workers-only=<group> --probe-addr=:<probePort>`;
- a headless `Service` on the probe port so Prometheus (or a `ServiceMonitor`) can discover the pods and scrape `/metrics`.

`run.all.enabled` and any split role are **mutually exclusive**. The chart fails the render with a clear error if both are enabled, or if neither is.

Per-group values deep-merge over `run.workers.common`. Typical overrides are `replicaCount`, `resources`, `nodeSelector`, `tolerations`, and `autoscaling`.

Split mode notes:

- **Shared uploads**: when `app.uploadLocation` stays on `file://` and `persistence.enabled=true`, every role pod mounts the same uploads PVC. This requires an `accessMode` that allows multi-pod use (for example `ReadWriteMany`). For single-node clusters, ReadWriteOnce works only if every pod is scheduled on the same node. Object storage (`s3://`, `azblob://`, `gs://`) avoids the multi-pod PVC constraint entirely.
- **Backup signing key**: set `secrets.backupSigningKey` (see [Backup signing key](#backup-signing-key)). Without it each archive replica signs and verifies backups with a key of its own.
- **Archive scaling**: each `run.workers.archive` replica enforces its own `app.maxConcurrentRestores` (and export/import) limits, so cluster-wide concurrency equals `replicaCount × maxConcurrent` per family. Database-level job locking prevents duplicate work, but keep `replicaCount=1` unless your DB can sustain the multiplied load.
- **CLI identifiers**: group keys match the `--workers-only` flag value exactly. Legacy per-family names (`exports`, `imports`, `restores`, `thumbnails`, `token-cleanup`) remain accepted on the CLI for one release with a deprecation warning; the Helm values surface only the group keys.
- **Autoscaling**: set `<group>.autoscaling.enabled=true` to render a `HorizontalPodAutoscaler` targeting the matching Deployment. CPU utilization is the default metric; extend via `<group>.autoscaling.metrics` and `<group>.autoscaling.behavior`.

Example split install using external services:

```bash
helm upgrade --install inventario ./helm/inventario \
  --namespace inventario --create-namespace \
  --set-string secrets.dbDsn='postgres://inventario:password@postgres.example:5432/inventario?sslmode=require' \
  --set-string secrets.jwtSecret='replace-with-at-least-32-characters' \
  --set-string secrets.fileSigningKey='replace-with-at-least-32-characters' \
  --set-string setupJob.initData.adminPassword='replace-me' \
  --set run.all.enabled=false \
  --set run.apiserver.enabled=true \
  --set run.workers.archive.enabled=true \
  --set run.workers.emails.enabled=true \
  --set run.workers.housekeeping.enabled=true \
  --set run.workers.media.enabled=true
```

## Secret handling

By default the chart renders its own Secret (`templates/secret.yaml`) from `values.yaml` and `--set-string` values.

If you set `secrets.existingSecret`, the chart **does not render its own Secret** and instead points the Deployment and setup Job at your existing Secret name.

Expected secret keys when using `secrets.existingSecret`:

- `INVENTARIO_DB_DSN` (required unless `demo.postgresql.enabled=true`)
- `MIGRATOR_DB_DSN` (optional; falls back to `INVENTARIO_DB_DSN`)
- `INVENTARIO_RUN_JWT_SECRET` (required)
- `INVENTARIO_RUN_FILE_SIGNING_KEY` (required)
- `INVENTARIO_RUN_BACKUP_SIGNING_KEY` (recommended; 64 hex characters. Without it a backup made before a restart no longer imports, see [Backup signing key](#backup-signing-key))
- `SETUP_ADMIN_PASSWORD` (required when `setupJob.enabled=true`)
- `SETUP_ADMIN_EMAIL` (optional; overrides `setupJob.initData.adminEmail`, so a real address need not be in the values)
- `SETUP_SUPERUSER_DSN` (optional). The app pods load this whole Secret with `envFrom`, so a superuser DSN here reaches every app pod. Keep it in a Secret of its own and name that one in `setupJob.bootstrap.superuserSecret`, which only the setup Job reads.
- `INVENTARIO_RUN_TOKEN_BLACKLIST_REDIS_URL`, `INVENTARIO_RUN_AUTH_RATE_LIMIT_REDIS_URL`, `INVENTARIO_RUN_GLOBAL_RATE_LIMIT_REDIS_URL`, `INVENTARIO_RUN_CSRF_REDIS_URL`, `INVENTARIO_RUN_EMAIL_QUEUE_REDIS_URL` (optional)
- `INVENTARIO_RUN_SMTP_PASSWORD`, `INVENTARIO_RUN_SENDGRID_API_KEY`, `INVENTARIO_RUN_MANDRILL_API_KEY` (provider-specific)
- `INVENTARIO_RUN_AI_VISION_ANTHROPIC_API_KEY` (required when `aivision.provider=anthropic`), `INVENTARIO_RUN_AI_VISION_OPENAI_API_KEY` (required when `aivision.provider=openai`)
- `INVENTARIO_RUN_METRICS_TOKEN` (optional; bearer token for `GET /metrics` — strongly recommended in production. When present, the ServiceMonitor `authorization` stanza is wired automatically.)
- `SENTRY_DSN` (optional; enables Sentry error tracking when present. ⚠️ **BARE name** — unlike every other key here it has **no `INVENTARIO_RUN_` prefix**, because the app reads it via `cleanenv.ReadEnv` with no prefix. Absent → Sentry stays disabled.)
- `INVENTARIO_RUN_OAUTH_STATE_KEY` (optional; at least 32 characters. Set it when more than one pod serves the API: without it each pod signs sign-in state with its own key)
- `INVENTARIO_RUN_OAUTH_GOOGLE_CLIENT_ID` / `INVENTARIO_RUN_OAUTH_GOOGLE_CLIENT_SECRET`, `INVENTARIO_RUN_OAUTH_GITHUB_CLIENT_ID` / `INVENTARIO_RUN_OAUTH_GITHUB_CLIENT_SECRET`, `INVENTARIO_RUN_OAUTH_OIDC_CLIENT_ID` / `INVENTARIO_RUN_OAUTH_OIDC_CLIENT_SECRET` (optional; each pair turns on that sign-in provider, and the OpenID Connect one also needs `oauth.oidc.issuerUrl`. See [Sign-in providers](https://denisvmedia.github.io/inventario/sign-in-providers/))
- `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` (required for `s3://` upload targets)

Example existing Secret install:

```bash
kubectl create secret generic inventario-runtime \
  --from-literal=INVENTARIO_DB_DSN='postgres://inventario:password@postgres.example:5432/inventario?sslmode=require' \
  --from-literal=INVENTARIO_RUN_JWT_SECRET='replace-with-at-least-32-characters' \
  --from-literal=INVENTARIO_RUN_FILE_SIGNING_KEY='replace-with-at-least-32-characters' \
  --from-literal=INVENTARIO_RUN_BACKUP_SIGNING_KEY='<64 hex characters from openssl rand -hex 32>' \
  --from-literal=SETUP_ADMIN_PASSWORD='replace-me'

helm upgrade --install inventario ./helm/inventario \
  --namespace inventario --create-namespace \
  --set-string secrets.existingSecret='inventario-runtime'
```

## Database migrations

Two things move the database forward, and they are not the same:

- **Schema migrations** — `inventario db migrate up`. Generated files, applied in order, tracked in the revision table.
- **Data migrations** — `inventario db migrate data`. Idempotent: creates the default tenant and the initial admin if they are missing. It never moves a user between tenants. When the admin email exists only in another tenant and the default tenant was already there, which is the case after an operator moved the admin with `inventario users update --tenant`, the job logs a warning naming that tenant and succeeds without creating an admin. When the default tenant did not exist before the run, as on a database restored under another tenant id, the job fails and names the tenant the admin is in.

Both need the DB roles that `inventario db bootstrap` creates, and the `pg_trgm` extension it installs. `migrate up` checks for the extension up front and names it, rather than failing partway through the chain on `gin_trgm_ops`.

### What runs when

Three arrangements, chosen by two values. `setupJob.argocdMode` picks the deployment engine; `setupJob.migrateInInitContainer` picks where the schema migration runs and defaults to whatever `argocdMode` says.

| | Helm, migration in the Job (default) | Helm, `migrateInInitContainer=true` | `argocdMode=true` |
| --- | --- | --- | --- |
| Bootstrap | setup Job: an ordinary object on a fresh install, a `pre-upgrade` hook on upgrade | setup Job, the same, bootstrap only | setup Job, sync-wave `-5` |
| Schema migration | same setup Job, after bootstrap | `migrate` init container on every app Deployment | `migrate` init container on every app Deployment |
| Data migration + seed | same setup Job, after migration | separate init-data Job, `post-install,post-upgrade` hook | separate init-data Job, sync-wave `+5` |
| Ordering guarantee | on upgrade, the whole sequence completes before the Deployment is touched | migration is pinned to the pod image that will run it | migration is pinned to the pod image that will run it |

The default is the simpler story when Helm is the deployment engine: one Job, one pod, three steps in order, and `helm upgrade --wait --wait-for-jobs` does not return until it finished.

The middle column is what #2086 added. The in-pod ordering — the one with no window where an old-image pod talks to a newer schema — used to be reachable only through `argocdMode`, which meant plain-Helm and Helmfile installs silently got the weaker guarantee. Setting `setupJob.migrateInInitContainer=true` gets the same ordering without ArgoCD.

Two caveats in that middle column, and together they are the reason it is not the default.

The init-data Job becomes a `post-upgrade` hook, and **without `helm upgrade --wait` Helm runs post-phase hooks as soon as the manifests are applied** — before the new pods have finished migrating. The Job's retry loop (`dbRetry.attempts` × `dbRetry.intervalSeconds`, 5 minutes by default) is what covers that window. `--wait` removes it, and Helmfile passes `--wait` when `wait: true` is set on the release.

And a **fresh install cannot combine it with `demo.postgresql.enabled`**. With the chart's own database the setup Job is applied alongside it rather than as a hook (see below), and the app pod's `migrate` init container still needs the migrator user that Job creates; the two converge on their own retries, but `helm install --wait` gives the Deployment no room to do so. Install with `migrateInInitContainer=false` and upgrade into it, or use an external database, which is the case this mode exists for. There the database is already up, so bootstrap finishes within seconds of the install, and a `migrate` init container that starts before it simply fails and runs again.

One thing the first column does differently, and it is worth knowing before
reading the templates: on a fresh install, and with `demo.postgresql.enabled=true`
on every release, the setup Job is **not** a Helm hook.

On a fresh install Helm runs hooks before it creates the release's own objects,
and the Job runs under the chart's ServiceAccount with its ConfigMap and Secret.
As a `pre-install` hook its pod was refused (`serviceaccount ... not found`) and
the install timed out. Applied alongside the Deployment, everything it needs
exists. No pods of an older image are running yet, so this opens no
old-image/new-schema window; the app pod restarts until the schema is there,
and `--wait --wait-for-jobs` returns once both are done. Upgrades keep the
`pre-upgrade` hook, since by then those objects exist.

With the demo database the Job is not a hook on upgrades either. It cannot be a `pre-install` one, because the database it
connects to is a main resource that does not exist yet; and as a `post-install`
one it deadlocked `helm install --wait`, since Helm runs post-phase hooks only
after the main resources are ready while the app pod was waiting for that very
Job ([#2540](https://github.com/denisvmedia/inventario/issues/2540)). So the
chart applies it alongside the database and lets `--wait-for-jobs` cover it,
which is what `argocdMode` has always done with sync waves. Jobs are immutable,
so its name carries the release revision. Setting `setupJob.hookOverride`
explicitly opts back into a hook.

The ArgoCD column exists because Helm hooks do not map onto ArgoCD's sync phases — see [ArgoCD-managed migrations](#argocd-managed-migrations) below.


### Migrations must be backward-compatible in every mode

This is the part worth being blunt about, because it is easy to read the ArgoCD section and conclude otherwise.

When the migration runs in the setup Job, the `pre-upgrade` hook migrates to completion **before** the rolling update starts, so old-revision pods serve traffic against the new schema for the whole rollout. When it runs in the pod — `migrateInInitContainer=true` or ArgoCD mode — the migration happens as the first new pod starts, which shortens that window to the rollout itself. Old pods are still up, and still talking to the migrated schema, until the last one is replaced.

Neither mode removes the requirement. Expand and contract over releases: add a column, deploy code that writes both, backfill, deploy code that reads the new one, drop the old one in a later release. The chart cannot enforce this and does not try. The repository's `Migrations Lint` check enforces one part of it: it refuses a table or column rename and an in-place column type change, including a longer `VARCHAR(n)`, a new `DECIMAL(p,s)` precision and a new collation, unless `go/schema/migrations/_sqldata/.ptah-lint.yaml` lists the migration as an exception. The pull request that adds an exception also takes the `breaks-previous-release` label and an `### Operators` changelog entry that says what the old pods do during the upgrade.

What an old pod survives: a new table, a new index, and a new column that is nullable or has a default. The app ignores columns it does not know, and its inserts and updates name their columns, so the database fills in the default and keeps what the new version wrote. What it does not survive: a dropped or renamed table it uses or column its models map or its queries name, a changed column type, a new `NOT NULL` column without a default, or a new constraint its writes break. A pod of v0.4.1 or a later release keeps each query prepared on the database connection that ran it, and PostgreSQL refuses to run a prepared query whose result columns changed. Every query of these releases names its columns, so a column the migration adds, or drops while the old release neither maps it nor names it in a query, changes no result. A changed length, precision or collation counts as a changed type here: widening a `VARCHAR(n)` or a `DECIMAL(p,s)` column fails each of the old pod's prepared queries that read it, once per connection, as for v0.3.0 below. A v0.4.0 pod keeps no query prepared, so it survives added and dropped columns and changed lengths too, except that a query it runs outside a transaction fails when the migration commits between the two round trips of that query; that is rare, and it fails one request per race. A v0.3.0 or earlier pod keeps queries that select `*` or return `*` prepared on each database connection, and any added or dropped column changes their results: PostgreSQL refuses each of them once after the change (`cached plan must not change result type`), the driver prepares it again, and the next request works. So a v0.3.0 pod can fail a few requests right after such a migration, at most once per statement and connection; no stored data is lost. v0.2.x does not ignore unknown columns, so an upgrade from v0.2.x fails reads on the old pods for the whole rollout; `PRODUCTION.md` (Appendix C) says to scale the Deployments to zero first.

### Concurrency is safe

Whenever the migration runs in the pod, every app pod — apiserver and each worker — runs `migrate up` on start, so several can run at once during a rollout. That is fine: the migrator takes a PostgreSQL advisory lock (`ptah_migrate`) for the duration, so concurrent runners serialize rather than racing. A pod that finds the schema already current returns after a single round trip.

### Preview before you sync

Helm hooks do not render in `helm diff` or `helmfile diff`, so a diff will not show you that a release carries pending migrations. Ask the binary instead, from anywhere that can reach the database:

```bash
# What the database is at, and what this binary expects.
kubectl -n <ns> exec deploy/<release>-inventario -- inventario db status

# The full list of migration files this image carries.
kubectl -n <ns> exec deploy/<release>-inventario -- inventario db migrate list

# Fail loudly if the schema is behind the binary (useful as a gate).
kubectl -n <ns> exec deploy/<release>-inventario -- inventario db migrate verify
```

Against the *new* image before deploying it, run the same commands in a throwaway pod:

```bash
kubectl -n <ns> run migrate-preview --rm -it --restart=Never \
  --image=ghcr.io/denisvmedia/inventario:<new-tag> \
  --env=INVENTARIO_DB_DSN="$MIGRATOR_DSN" -- inventario db status
```

`inventario db migrate up --dry-run` reports what it would apply without touching the database.

### When a migration fails

**Migration in the setup Job (default).** The Job fails, `helm upgrade --wait --wait-for-jobs` fails with it, and the Deployment is never touched — the old release keeps serving. Read the Job's logs, fix forward, re-run the upgrade.

**Migration in the pod** (`migrateInInitContainer=true`, or ArgoCD mode). The new pod's init container fails, the surge replica never becomes Ready, the rollout stalls at `progressDeadlineSeconds`, and the old pods keep serving. Under Helm the upgrade fails at `--wait`; under ArgoCD the Application reports `Degraded`. Before you roll the image tag back, check whether the failed migration left the database dirty: the `migrate` container then logs `Schema migrations stopped: a migration is recorded as dirty.` and exits with status 3, and `SELECT version, state FROM schema_migrations WHERE state <> 'applied'`, run with the migration DSN, returns its row. Every release refuses a dirty database, the previous one included, so clear or reconcile it first as "A migration whose transaction rolled back" or "A migration that half-applied" below describes, or restore the backup taken before the upgrade. Otherwise roll the image tag back: the failed migration did not commit, and what the previous release needs when an earlier migration of the same release did is under "Rolling the schema back" below.

**A migration whose transaction rolled back.** A migration runs in one transaction unless its file starts with `-- +ptah no_transaction` or `-- atlas:txmode none`. When a statement of it fails, the transaction rolls back and the schema keeps none of it. What happens next depends on the error. A conflict with another session (a deadlock, a serialization failure, or a lock held longer than the migration's `lock_timeout`) ends with that session's transaction: `inventario db migrate up` removes the migration's row from `schema_migrations`, logs `removed the revision row of a migration whose transaction rolled back, so a retry applies it again` at warning level, and exits with status 1, so the next of the `dbRetry.attempts` attempts runs the migration again. A conflict that lasts through every attempt, such as a transaction of the old release left open, fails the setup Job or the `migrate` container once the attempts run out. Each of those attempts waits up to the migration's `lock_timeout` for its lock, and the serving release's queries on that table wait behind it each time; ending the session that holds the lock, or the Job, stops it.

Any other error fails the same way on every attempt: duplicate rows under a new unique index, a value a column type change cannot convert, a statement that reaches the migration's `statement_timeout`, a mistake in the SQL. The migration's row stays in state `failed`, the attempt exits with status 1, and the next attempt stops with status 3. Read the error and fix its cause, the data or, through a release, the migration. Nothing of the migration was committed when its row is in state `failed` with `applied` 0, its `error_stmt` names the statement that failed, and the migration's file has neither directive above: delete the row (`DELETE FROM schema_migrations WHERE version = <VERSION> AND state = 'failed' AND applied = 0`, with the migration DSN) and let the retry through. v0.4.0 and earlier leave such a row after a deadlock, a serialization failure or a lock timeout too; clear it the same way.

**A migration that half-applied.** A body that is not transactional — `CREATE INDEX CONCURRENTLY` is the usual case — can leave the schema between two states. So can a failure whose outcome Ptah cannot know, such as a lost connection at commit, and a process killed in the middle of a migration, which leaves its row in state `pending`. The migrator records that and refuses to retry, because re-running an unknown-state migration is how you turn one problem into two. Reconcile by hand against the migration file, then let the retry through.

**A history the release cannot account for.** The `migrate` container stops without retrying, logs `Schema migrations stopped: the database's migration history does not match this release.` and exits with status 4 when the database records newer migrations but lacks one of the release's, when an applied migration's file differs from the release's, when an applied migration older than the release's newest has no file in the release, or when a pending migration is older than the newest applied one. The error above that line names the migration. No retry changes the history: deploy the release whose migrations the database records, or restore the backup taken before the upgrade. Every other failure, an unreachable database or a held migration lock for example, exits with status 1 and is retried `dbRetry.attempts` times.

**Rolling the schema back.** `helm rollback` and `helmfile` revert manifests, not schemas. `inventario db migrate` has no `down` command; on a development database, run the down migrations with the Ptah CLI as `PRODUCTION.md` (Appendix D) shows. In production prefer forward-fix: a down migration that drops a column drops the data in it. Rolling the image back to v0.4.0 or a later one works without touching the database, even after the bad release's migrations ran: that release's `inventario db migrate up` finds migrations it does not have, all newer than its own, logs a warning and applies nothing, so the setup Job of a re-pinned `helm upgrade` and the `migrate` init container both succeed. That relies on the expand-contract rule above: each release's migrations must keep working with the previous release's code. A migration of the bad release that stopped partway is the exception: every release refuses that database as dirty. The rule has limits that `migrate up` cannot check, and each needs the restore of the backup taken before the first upgrade you are reversing. It covers one release back: going back two releases or more is accepted with the same warning, since `migrate up` cannot tell one release from two, but nothing keeps the older code working on that schema. A release whose migrations the previous release cannot run against (a drop or rename of a column it still uses, a `NOT NULL` column without a default, a new constraint its writes can break, a changed row security policy or SQL function) says so in the `### Operators` part of its `CHANGELOG.md` section, and so does a release that writes values the previous release does not know, such as a new status; read those notes for the release you are leaving before rolling back. Rolling the image back to v0.3.0 or earlier without touching the database works only when no migration added after that release ran, in the bad release or in any release between: an upgrade refused before its migrations, or a migration whose transaction rolled back, leaves the schema as it was. Once one has run, fully or in part, the `inventario db migrate up` of v0.3.0 and earlier refuses the database, because it records a migration that release has no file for: a re-pinned `helm upgrade` fails in the setup Job, and in the pod modes the release's pods never become Ready. Then restore the database backup taken before the first upgrade you are reversing. Appendix D of `PRODUCTION.md` shows how to tell the two cases apart.

### Helmfile

Nothing special is required — Helmfile drives `helm upgrade --install`, which is the default path above. Two things are worth setting explicitly:

```yaml
releases:
  - name: inventario
    chart: ./helm/inventario
    wait: true
    waitForJobs: true    # without this, a failed migration Job does not fail the sync
    timeout: 900
```

`waitForJobs` is the one that matters: without it Helmfile reports success as soon as the manifests are applied, and a failed setup Job is something you find out about later.

## ArgoCD-managed migrations

When the chart is deployed via ArgoCD (rather than `helm install` directly), Helm hooks don't map cleanly to ArgoCD's PreSync / Sync / PostSync phases — a `pre-install` hook fires before the Postgres demo Deployment exists, and a `post-install` hook fires only after the main app Deployment is Healthy (which can't happen if the schema isn't migrated yet). Setting `setupJob.argocdMode=true` switches the chart to an ArgoCD-native layout that supports in-place upgrades across new migrations.

### Sync-wave layout

| Wave | Resource | Step |
| --- | --- | --- |
| `-5` | `<release>-setup` Job | Bootstrap only — creates the `inventario_migrator` DB role. Carries `argocd.argoproj.io/sync-options: Force=true,Replace=true` so each sync delete-then-creates the immutable Job pod. |
| `0` (default) | App `Deployment` (combined and/or apiserver + workers) | Adds a `migrate` init container that runs `inventario db migrate up` against `MIGRATOR_DB_DSN`. Migrations are pinned to the same image revision that runs the new pod. |
| `+5` | `<release>-init-data` Job | Runs `inventario db migrate data` (idempotent default-tenant + admin) and, when `setupJob.initData.seedDatabase=true`, seeds demo data via a temporary in-Job `inventario run` server. |

This is approach **A** from #1884: schema upgrades are coupled to the Deployment revision, so an in-place ArgoCD sync never leaves old-image pods talking to a newer schema for longer than the rolling-update window.

### What this fixes

- **No standalone migration window.** In the previous argocdMode (single Job at wave 0 alongside everything else), a re-sync with new migrations would re-create the Job with the new image and apply the migration while old-image app pods were still serving. Now the migration runs as part of starting a new-image pod; the surge replica brings up the new schema, then the rolling-update terminates one old pod at a time.
- **No `Replace=true` label collisions for the migrate step.** ArgoCD's `Replace=true` performs a `kubectl replace` on the Job, which delete-then-creates the resource. Moving migrations off the Job removes the label-collision flake observed during local testing — the bootstrap Job that remains at wave -5 only ever runs short, idempotent role-creation.
- **Cleaner failure mode.** A bad migration now fails the new pod's init container, the surge replica never becomes Ready, the Deployment rollout stalls at `progressDeadlineSeconds`, and the old pods keep serving. ArgoCD reports `Degraded`; the operator can roll the image tag back without manual schema intervention.

### Caveats

- **Migrations must be backward-compatible.** During the rolling update there is a window where old-image pods serve traffic against the newly migrated schema. ArgoCD mode shortens that window; it does not remove it, and neither does the default path — see [Database migrations](#database-migrations) above.
- **Idempotent per-pod cost.** Every new app pod re-runs `inventario db migrate up`. The ptah migrator returns immediately when `schema_migrations.version` already equals the embedded max, so the steady-state cost is a single round-trip to Postgres per pod start.
- **External Postgres still requires bootstrap.** With `demo.postgresql.enabled=false`, the bootstrap Job at wave -5 connects to the external Postgres using `setupJob.bootstrap.superuserSecret` (a Secret that only this Job reads), `setupJob.bootstrap.superuserDsn`, or the `SETUP_SUPERUSER_DSN` key in `secrets.existingSecret`. If your platform creates DB roles out-of-band, set `setupJob.bootstrap.enabled=false` — the chart will skip the bootstrap container; the operator is responsible for ensuring `inventario_migrator` exists before the Deployment starts, **and that the `pg_trgm` extension is installed**. It backs the trigram indexes. Bootstrap is the step that creates it, and the migrator role cannot: it has `CREATE` on the schema, not on the database. `inventario db migrate up` checks for it up front and names it, rather than failing on `gin_trgm_ops` partway through the chain.

### Enabling

```yaml
setupJob:
  argocdMode: true
  initData:
    adminPassword: "<set-via-overlay-or-existingSecret>"
```

The shared preview overlay `infra/helm-overlays/preview-base.values.yaml` already sets `setupJob.argocdMode=true` for both the per-PR preview Applications and the static master Application.

### When to leave it off

For direct `helm install` / `helm upgrade --install` workflows, keep `setupJob.argocdMode=false` (the default). The existing setup Job runs as a Helm hook in the usual way — bootstrap → migrate → init-data sequentially in a single pod — which is the simpler story when Helm is the deployment engine.

## Namespace quotas (opt-in)

Set `quota.enabled=true` to render a namespace-scoped `ResourceQuota` plus an opt-out `LimitRange` (#1866). The pair is off by default because direct `helm install` against a production namespace usually shouldn't drop chart-managed quotas in silently; turn it on for installs that share a namespace boundary with other tenants — the canonical case is the per-PR preview namespaces driven by `infra/argocd/applicationset-pr.yaml`.

When enabled, the chart emits:

- a `ResourceQuota` covering `requests.cpu`, `requests.memory`, `limits.cpu`, `limits.memory`, `requests.storage`, `persistentvolumeclaims`, and a hard `pods` ceiling, with values straight from `quota.hard.*`;
- a `LimitRange` of type `Container` carrying `defaultRequest` / `default` / `max`, so an ad-hoc pod (`kubectl debug`, an operator-applied tool) that omits resources still inherits a request/limit pair and isn't rejected by the `ResourceQuota`'s `limits.*` admission check. Disable with `quota.limitRange.enabled=false` if your cluster already has an equivalent LimitRange in place.

Both resources land at ArgoCD `sync-wave: "-10"`, before the bootstrap Job at wave `-5`, so the quota is enforced from the first scheduled pod. Helm's built-in kind-sort apply order places `ResourceQuota` / `LimitRange` before workloads, so the same template works for `helm install` without an explicit hook.

Chart defaults are sized for a single combined-mode install (apiserver pod only) with external Postgres/Redis/object-storage — `1500m / 2Gi` requests, `3 / 3Gi` limits, `10Gi` storage. Installs that enable `demo.*` sidecars or split mode should raise the caps. The shared overlay `infra/helm-overlays/preview-base.values.yaml` already overrides `quota.hard.*` to fit the preview demo bundle (postgres + redis + minio + apiserver + transient setup / init-data Jobs).

Operational notes:

- A pod that would push the namespace over a hard cap fails admission with a `Forbidden: exceeded quota` event — the failure is fast and the message names the offending dimension, satisfying the "fails fast with a clear message" acceptance criterion from #1866.
- The `pods` ceiling counts only pods in a non-terminal state (Pending / Running). Succeeded and Failed Job pods do not consume the quota — they are pruned in the background by `kube-controller-manager`'s PodGC once `terminated-pod-gc-threshold` is exceeded. The ceiling therefore caps *in-flight* pods (active workloads + transient Job pods overlapping a sync), not the historical record. See [kubernetes/kubernetes#51150](https://github.com/kubernetes/kubernetes/issues/51150) for the upstream design discussion. To defensively cap accumulated Job objects too, add an explicit `count/jobs.batch` line to `quota.hard`.
- When `persistence.enabled=true` and `persistence.size` ≥ `quota.hard.requests.storage`, the single uploads PVC consumes the entire storage quota and any additional PVC will be rejected. Raise `quota.hard.requests.storage` (or trim `persistence.size`) for installs that need both.
- Overriding `quota.hard.*` via `--set` requires escaping the dots: `--set 'quota.hard.requests\.cpu=2'`. Without the escape, Helm parses the path as a nested map (`{requests: {cpu: 2}}`) and the ResourceQuota renders an unrecognized resource that kubectl rejects. Prefer `--values` (or a values file) for non-trivial overrides.
- The pivot away from a queue bot (per the [2026-05-24 issue update](https://github.com/denisvmedia/inventario/issues/1866#issuecomment-4528708945)) makes the per-namespace quota itself the concurrency cap for PR previews: when the cluster runs out of capacity, the next ArgoCD `Application` stays `Pending` until an older preview is `/destroy`-ed.

## Important values reference

For the complete default surface, see `helm/inventario/values.yaml`.

| Value | Default | When to change it |
| --- | --- | --- |
| `image.repository` | `ghcr.io/denisvmedia/inventario` | Use your own registry/image mirror. |
| `image.tag` | `""` | Pin a specific app version instead of `Chart.appVersion`. |
| `run.all.enabled` | `true` | Disable to switch from the combined Deployment to split mode. Mutually exclusive with `run.apiserver`/`run.workers.*`. |
| `run.all.replicaCount` | `1` | Increase only with shared object storage; do not scale `file://` uploads. |
| `run.all.autoscaling.enabled` | `false` | Enable to emit an HPA for the combined Deployment. |
| `run.apiserver.enabled` | `false` | Enable to render the standalone API-server Deployment in split mode. |
| `run.apiserver.replicaCount` | `1` | Scale the API tier independently of workers. |
| `run.apiserver.autoscaling.enabled` | `false` | Enable to emit an HPA for the API-server Deployment. |
| `run.workers.common.*` | see `values.yaml` | Shared defaults deep-merged into each per-group worker block. |
| `run.workers.<group>.enabled` | `false` | Turn on a worker Deployment for the given group (`archive`, `emails`, `housekeeping`, `media`). |
| `run.workers.<group>.replicaCount` | `1` | Scale the worker pool for the given group. Review caveats for `archive`. |
| `run.workers.<group>.autoscaling.enabled` | `false` | Enable to emit an HPA for the given worker group. |
| `service.type` | `ClusterIP` | Change for NodePort/LoadBalancer exposure. |
| `ingress.enabled` | `false` | Enable public ingress routing. |
| `ingress.hosts` / `ingress.tls` | example host / empty | Set your real hostname and TLS secret(s). |
| `app.publicUrl` | `""` | Set the public base URL for email links and external access. A tenant with its own domain gets its email links on that domain, with the scheme of this URL and no port or path, and with a tenant base domain a tenant without one gets them on its subdomain; see [PRODUCTION.md, "Hostnames and tenants"](../../PRODUCTION.md#hostnames-and-tenants). |
| `app.statusPageUrl` | `""` | Set to the address of a status page for this instance, such as an Upptime or UptimeRobot page that watches `/readyz`. The sign-in screens then show a **Service status** link to it. Must be an absolute `http` or `https` URL; the server refuses to start with anything else. See [Monitoring your instance](https://denisvmedia.github.io/inventario/edge/self-hosting/#monitoring-your-instance). |
| `app.trustedProxies` | `""` | Set behind an ingress or another reverse proxy, to the proxy's pod CIDR or addresses (`"10.42.0.0/16"` on k3s). Empty → every user shares the proxy's rate limits. See [Behind an ingress: trusted proxies](#behind-an-ingress-trusted-proxies). |
| `app.globalRateTrustedProxies` | `""` | Older name of `app.trustedProxies`; both lists are merged. |
| `app.uploadLocation` | `file:///app/uploads?create_dir=1` | Use shared object storage for HA or external blob storage. |
| `persistence.enabled` | `true` | Disable only when you intentionally want ephemeral local uploads. |
| `persistence.size` | `10Gi` | Resize the uploads PVC for local file storage. |
| `email.provider` | `stub` | Switch to `smtp`, `sendgrid`, `ses`, `mandrill`, or `mailchimp` for real email. |
| `email.from` | `""` | Required for real email delivery. |
| `email.supportEmail` | `""` | Destination for the in-app "Contact support" form — the only help channel the app offers. Empty leaves `POST /api/v1/feedback` answering with a typed `feedback.not_configured` 503 and the dialog saying feedback is not set up. |
| `aivision.provider` | `none` | AI photo-scan provider: `none` (off, 503), `mock` (canned), `anthropic`, or `openai`. A real provider **requires** the matching `secrets.aiVision*ApiKey`, or the apiserver fails to boot. |
| `aivision.anthropicModel` / `aivision.openaiModel` | `claude-sonnet-4-6` / `gpt-4o` | Model id used for the selected provider. |
| `secrets.aiVisionAnthropicApiKey` / `secrets.aiVisionOpenaiApiKey` | `""` | Provider API key; required for the matching `aivision.provider` unless supplied via `secrets.existingSecret`. |
| `sentry.dsn` | `""` | Sentry DSN. Empty → Sentry **disabled** (app no-ops). When set, the chart adds the `SENTRY_DSN` **Secret** key (it's a credential). ⚠️ **BARE env name** — emitted as `SENTRY_DSN`, NOT `INVENTARIO_RUN_SENTRY_DSN`. With `secrets.existingSecret`, supply `SENTRY_DSN` in that Secret instead. |
| `sentry.environment` | `""` | Logical environment tag on Sentry events (e.g. `production`). Non-secret → ConfigMap; emitted as bare `SENTRY_ENVIRONMENT` only when set. |
| `sentry.tracesSampleRate` | `"0.2"` | Performance-tracing sample rate (`0.0`–`1.0`; `0` disables tracing). Non-secret → ConfigMap, always emitted as bare `SENTRY_TRACES_SAMPLE_RATE`. |
| `oauth.redirectBaseUrl` | `""` | Public address the sign-in providers' redirect URIs are built from. Empty → the same as `app.publicUrl`. |
| `oauth.oidc.issuerUrl` | `""` | Issuer of your own OpenID Connect provider (Authelia, Keycloak, Authentik, …). With `secrets.oauthOidcClientId` and `secrets.oauthOidcClientSecret` (or the matching keys in `secrets.existingSecret`), it turns on single sign-on. |
| `oauth.oidc.displayName` | `""` | Label of the single sign-on button, e.g. `Authelia`. Empty → "Single sign-on". |
| `oauth.oidc.backchannelUrl` | `""` | The issuer's address as the pods reach it, when `issuerUrl` works only in the browser. Discovery, token and userinfo requests go there. |
| `secrets.oauth*ClientId` / `secrets.oauth*ClientSecret` | `""` | Client id and secret for `Google`, `Github` or `Oidc` sign-in; each pair turns its provider on. Written to the Secret only when set. |
| `secrets.oauthStateKey` | `""` | Key that signs sign-in state (32+ characters). Set it when more than one pod serves the API. |
| `secrets.existingSecret` | `""` | Use an externally managed Secret instead of chart-managed secret data. |
| `secrets.dbDsn` | `""` | Required for production-style installs unless `secrets.existingSecret` is used. |
| `secrets.migratorDbDsn` | `""` | Set when schema migrations need a different DB user than the app runtime. |
| `secrets.jwtSecret` | `""` | Required unless supplied through `secrets.existingSecret`. |
| `secrets.fileSigningKey` | `""` | Required unless supplied through `secrets.existingSecret`. |
| `secrets.backupSigningKey` | `""` | Key that signs backups, 64 hex characters. Written to the Secret only when set; empty → every pod makes its own key at each start. Refused together with `secrets.existingSecret`. See [Backup signing key](#backup-signing-key). |
| `metrics.serviceMonitor.enabled` | `false` | Scrape the API via a Prometheus Operator `ServiceMonitor`. CRD-guarded, so enabling it without the operator is a no-op. |
| `metrics.podMonitor.enabled` | `false` | Scrape each worker pod via a `PodMonitor`. Needed in split mode — the worker Service is headless, so a ServiceMonitor cannot reach its endpoints and the business/email gauges are never collected. Renders nothing in combined mode. |
| `metrics.prometheusRule.enabled` | `false` | Ship the recording rules and the three alerts (`InventarioTargetDown`, `InventarioHighErrorRate`, `InventarioHighLatencyP95`) as a `PrometheusRule`. Thresholds under `metrics.prometheusRule.*`. |
| `metrics.grafanaDashboard.enabled` | `false` | Publish the "Inventario / Overview" dashboard as a ConfigMap for Grafana's dashboard sidecar. Adjust `.label` / `.labelValue` if your sidecar selects a different label. |
| `dbRetry.attempts` / `dbRetry.intervalSeconds` | `60` / `5` | Shared retry envelope for everything that waits on the database before the app can serve: the `migrate` init container and the init-data Job. Raise on a platform whose database takes longer to accept connections (a managed instance electing a primary, a Service whose endpoints are slow to propagate). The Jobs' own `activeDeadlineSeconds` still caps the wall clock. |
| `setupJob.argocdMode` | `false` | Enable for ArgoCD-managed installs to use the sync-wave layout that supports in-place upgrades with new migrations. See [ArgoCD-managed migrations](#argocd-managed-migrations). |
| `setupJob.bootstrap.enabled` | `true` | Disable if DB bootstrap/role management is handled outside Helm. |
| `setupJob.bootstrap.superuserDsn` | `""` | Provide when bootstrap needs elevated DB privileges. The DSN is part of the setup Job's spec and of the Helm release, so prefer `superuserSecret`. |
| `setupJob.bootstrap.superuserSecret.name` | `""` | A Secret of your own with the superuser DSN, read only by the setup Job. `superuserDsn` wins when both are set. |
| `setupJob.bootstrap.superuserSecret.key` | `SETUP_SUPERUSER_DSN` | The key in that Secret. |
| `setupJob.initData.adminEmail` | `admin@example.com` | Set the initial admin login name. |
| `setupJob.initData.adminPassword` | `""` | Required on first install unless provided by `secrets.existingSecret`. When the setup Job creates the admin, the password must meet the password rule: 8 to 256 characters, not a common password, not "inventario", the admin's email or name, and not a simple pattern such as `aaaaaaaa`, `abcdefgh` or `qwertyui`. An admin that already exists keeps its password. |
| `setupJob.initData.seedDatabase` | `false` | Enable only for demo/sample data seeding. |
| `demo.recreateOnDeploy` | `false` | Wipe the emptyDir-backed demo Postgres/MinIO/Redis on every deploy by keying a pod-template annotation to the resolved app image tag (so a changing `sha-<7>` tag rolls the pod → fresh DB/bucket → setup + init-data Jobs re-seed). For the disposable master env ONLY. **Hard render error if combined with demo persistence** — it can never roll-wipe a PVC-backed (longevity) store. NEVER enable in production; PR previews leave it `false`. |
| `demo.postgresql.enabled` | `false` | Turn on in-cluster demo PostgreSQL. |
| `demo.redis.enabled` | `false` | Turn on in-cluster demo Redis. |
| `demo.minio.enabled` | `false` | Turn on the in-cluster demo object store and S3-style uploads. Silo, a maintained MinIO fork, since MinIO withdrew anonymous image pulls; the values keys keep the `minio` name because they name the role. |
| `quota.enabled` | `false` | Render a namespace-scoped `ResourceQuota` + `LimitRange` (#1866). Enable on multi-tenant namespaces such as PR previews; raise `quota.hard.*` when enabling `demo.*` or split mode. See [Namespace quotas](#namespace-quotas-opt-in). |
| `quota.hard` | see `values.yaml` | Map passed straight into `ResourceQuota.spec.hard`. |
| `quota.limitRange.enabled` | `true` | Set to `false` to skip the chart's `LimitRange` (e.g. when a cluster-wide LimitRange is already in place). |

## Upgrade notes

- Use `helm upgrade --install` for both first install and upgrades.
- The setup hook re-runs on upgrades to keep bootstrap/migrations safe and idempotent.
- Demo bucket creation is a `post-install,post-upgrade` hook.
- Demo database seeding is skipped on upgrades even if `setupJob.initData.seedDatabase=true`.
- Behind an ingress, set `app.trustedProxies` (see [Behind an ingress: trusted proxies](#behind-an-ingress-trusted-proxies)). Every per-IP rate limit, the audit log, the session list and the sign-in history use the address it resolves; without it they all see the ingress controller.
- **Worker roles consolidated (breaking values change)**: `run.workers.{thumbnails,exports,imports,restores,emails,tokenCleanup}` have been replaced by the four groups `run.workers.{archive,emails,housekeeping,media}`. Rename values before upgrading:
  - `run.workers.thumbnails` → `run.workers.media`
  - `run.workers.{exports,imports,restores}` → single `run.workers.archive`
  - `run.workers.tokenCleanup` → `run.workers.housekeeping`
  - `run.workers.emails` unchanged

  The CLI `--workers-only` / `--workers-exclude` flags still accept the old family names (`exports`, `imports`, `restores`, `thumbnails`, `token-cleanup`) for one release and log a deprecation warning; Helm values surface only the group keys.

### Upgrading to chart 0.8.0 (release v0.8.0)

No values need to change. Complete the rollout before turning on scanning of
delivered documents or moving or purging items with linked documents. After
v0.8.0 creates document references, going back to v0.7.0 with all cleanup
operations supported requires restoring the pre-upgrade backup. That restore
discards later database changes, including new document links. See the
Operators section of the [v0.8.0 changelog](../../CHANGELOG.md#080---2026-12-21).

### Upgrading to chart 0.7.0 (release v0.7.0)

Set a backup signing key before you upgrade: `secrets.backupSigningKey` (generate one with `openssl rand -hex 32`), or `INVENTARIO_RUN_BACKUP_SIGNING_KEY` in `secrets.existingSecret`. Without a key, every pod makes its own at each start, and a backup made before a restart, or by another pod, does not import. If the app ran without a key, take the line `INVENTARIO_RUN_BACKUP_SIGNING_KEY=<key>` it printed at its last start from `kubectl logs` of the combined Deployment, or of the `archive` worker in split mode, and set that key, so the backups made since then still import. A `helm upgrade` that changes only the Secret does not restart the app's pods: restart them (`kubectl rollout restart`).

`app.thumbnailSlotDuration` is removed and the server ignores it; delete it from your values. `app.statusPageUrl` (default empty) links the sign-in, sign-up and password reset screens to your status page. A new install refuses a `setupJob.initData.adminPassword` that the new password rule refuses, such as the old documented `Admin123`; an existing admin keeps its password.

v0.7.0 adds one migration, `users.pending_email_verification` (a new column with a default), which v0.6.0 keeps working against, so going back to v0.6.0 needs no restore. A password set or changed on v0.7.0 is stored in a form v0.6.0 cannot check, though: after going back, those users sign in again only after a password reset, and during the rolling upgrade a sign-in that reaches an old pod fails for them the same way.

### Upgrading to chart 0.5.0 (release v0.5.0)

No values need to change. v0.5.0 adds one migration, `location_groups.settings` (a new column with a default), which v0.4.2 keeps working against, so going back to v0.4.2 needs no restore. Three values are new: `aivision.tenantProviders` (default `true`) lets a platform admin give a tenant its own AI providers on the back office's AI tab, and its groups their own once the tenant allows it; `aivision.allowPrivateEndpoints` (default `false`) lets such a provider use a private or http endpoint; `aivision.effort` (default empty, the model's default) sets the effort of the server's provider. Tenant and group providers keep their API keys encrypted with a key derived from the JWT secret, so set `secrets.jwtSecret` (or `INVENTARIO_RUN_JWT_SECRET`) to a fixed value of at least 32 bytes before anyone saves one. A `helm upgrade` that changes only the secret does not restart the app's pods: restart them (`kubectl rollout restart`), and wait for the rollout before anyone saves a provider key. Change a fixed secret only when you must: the stored keys, every session and every back-office MFA enrollment depend on it.

### Upgrading to chart 0.4.2 (release v0.4.2)

No values need to change, and v0.4.2 adds no migration; going back to v0.4.1 needs no restore. From v0.3.x, follow the steps for chart 0.4.0 below. `aivision.anthropicModel` may now name the newest Claude models, such as `claude-sonnet-5-5`; the default stays `claude-sonnet-4-6`. The demo Mailpit image is `axllent/mailpit:v1.35`.

### Upgrading to chart 0.4.1 (release v0.4.1)

No values need to change, and v0.4.1 adds no migration. From v0.3.x, follow the steps for chart 0.4.0 below; from v0.2.x, upgrade to chart 0.3.0 first. Going back to v0.4.0 needs no restore. `secrets.dbDsn` must still reach PostgreSQL directly or through a pooler in session mode: the app keeps each statement prepared on its connection again, and PgBouncer in transaction mode before 1.21, or with `max_prepared_statements` set to 0, breaks it. What is different in the chart:

- The `migrate` init container stops at once on exit status 4, as it does on status 3. `inventario db migrate up` now exits with 4 when the database's migration history does not match the release, which a retry cannot fix.
- `app.publicUrl` documents that, with a tenant base domain, a tenant without its own domain gets its mail links on its subdomain, with the scheme and the port of this URL.

### Upgrading to chart 0.4.0 (release v0.4.0)

No values need to change, but the upgrade from v0.3.x needs the steps in `PRODUCTION.md` (Appendix C, "Upgrading from v0.3.x"). v0.4.0 drops the legacy file link columns of `files`, and its migration refuses to run until v0.3.0 has moved every file attachment out of them, so check the count given there before `helm upgrade`. The upgrade needs no scale to zero: right after the migration each v0.3.0 pod can fail a few file requests, once per database connection, and then recovers. Going back to v0.3.0 once the migration has run needs the backup taken before the upgrade. `secrets.dbDsn` must reach PostgreSQL directly or through a pooler in session mode, because PgBouncer in transaction mode breaks the statements v0.4.0 runs outside a transaction. Mail for a tenant with its own domain now links to that domain, with the scheme of `app.publicUrl`. What is different in the chart:

- `app.trustedProxies` (`INVENTARIO_RUN_TRUSTED_PROXIES`) lists the reverse proxies whose `X-Forwarded-For`, `X-Real-IP`, `X-Forwarded-Proto` and `X-Forwarded-Host` the app reads. Behind an ingress, set it to the controller's range (see [Behind an ingress: trusted proxies](#behind-an-ingress-trusted-proxies)). Left empty, every user shares the controller's sign-in budget, as on v0.3.0, and the audit log, the session list and the sign-in history record the controller's address instead of an address a client wrote into `X-Forwarded-For`. `app.globalRateTrustedProxies`, the older name, still works, and the two lists are merged.
- ⚠️ If you set `app.globalRateTrustedProxies` (or `INVENTARIO_RUN_GLOBAL_RATE_TRUSTED_PROXIES`) for v0.3.0, re-check it before upgrading. In v0.3.0 it affected only the global and API token limits; now it also decides the sign-in, refresh, registration and photo scan limits and the IP the audit log, sessions and sign-in history record. A wide list chosen for the global limit alone, such as `10.0.0.0/8` or `0.0.0.0/0`, lets any client inside it pick its sign-in rate-limit key and its recorded address. Narrow it to the ingress controller's range.
- With `app.trustedProxies` set, the app reads `X-Forwarded-Proto` and `X-Forwarded-Host` only from the proxies in it. Make sure the list covers the controller that terminates TLS, or the auth cookies lose `Secure` and HSTS is not sent (see [Behind an ingress: trusted proxies](#behind-an-ingress-trusted-proxies)). An empty list keeps counting `X-Forwarded-Proto: https` from any peer.
- The install notes warn when the ingress is enabled and no trusted proxy list is set, and when `service.type` is not `ClusterIP` while one is set.

### Upgrading to chart 0.3.0 (release v0.3.0)

No values need to change, but the upgrade from v0.2.x needs the steps in `PRODUCTION.md` (Appendix C, "Upgrading from v0.2.x"): v0.2.x pods fail against the migrated schema, so scale the Deployments to zero before `helm upgrade`, and v0.3.0 refuses a database URL with an `@` after the host, which is what a `/`, `?` or `#` left unencoded in the password of `secrets.dbDsn`, `secrets.migratorDbDsn` or the bootstrap superuser DSN produces; percent-encode them. Upgrade release by release: v0.3.x moves file attachments out of columns that a later release drops. What is different in the chart:

- `features.plans` (default `false`) hides the subscription plan screens. Set it to `true` to keep showing them.
- `oauth.*` and `secrets.oauth*` configure sign-in with Google, GitHub or a self-hosted OpenID Connect provider. Nothing is on until a provider's client id and secret are set. With more than one API pod, set `secrets.oauthStateKey` too. See [Sign-in providers](https://denisvmedia.github.io/inventario/sign-in-providers/).
- The Grafana dashboard's "Scrape target up" panel works under the Prometheus Operator, and the install notes name the `SETUP_ADMIN_EMAIL` and `SETUP_ADMIN_PASSWORD` keys when `secrets.existingSecret` is set.

### Upgrading to chart 0.2.2 (release v0.2.2)

No values need to change. With `setupJob.bootstrap.superuserDsn`, the runtime Secret no longer carries `SETUP_SUPERUSER_DSN`; the setup Job still reads the value from its own spec. If you keep `SETUP_SUPERUSER_DSN` in `secrets.existingSecret`, every app pod gets it too: move it to a Secret of its own and name that one in `setupJob.bootstrap.superuserSecret`. The first admin's email can now come from a `SETUP_ADMIN_EMAIL` key in that Secret; keep it the same address as before, because the setup step finds the admin by its email.

### Upgrading to chart 0.2.0 (release v0.2.0)

From this release on, the chart version is the release version. Before, the
chart had its own numbers, up to 0.6.0, which were never published. So the
number goes down once, from 0.6.0 to 0.2.0; `helm upgrade` does not compare
chart versions and works as usual. The headings below this one use the old
chart numbers.

No values need to change. What is different:

- `podSecurityContext` sets the `RuntimeDefault` seccomp profile, so the chart's own pods pass Pod Security `restricted`. If you set `podSecurityContext` yourself, add `seccompProfile` to it. The demo Redis (`demo.redis.enabled`) and the demo MinIO bucket Job (`demo.minio.enabled`) run as root, so a release with either one needs a namespace that enforces `baseline`.
- `extraVolumes` and `extraVolumeMounts` are new, for example for the database server's CA.
- A fresh install applies the setup Job as an ordinary release object; upgrades still run it as the `pre-upgrade` hook. See [What runs when](#what-runs-when).
- From this release on, the chart is published to `oci://ghcr.io/denisvmedia/charts/inventario`.

### Upgrading from chart 0.2.0 → 0.3.x (old chart numbers, before release v0.2.0)

This section uses the chart's old numbers, which were never published: its 0.3.0 is not the chart of release v0.3.0. That chart 0.3.0 reshaped the run-topology surface from a flat set of pod-shape keys at the chart root into the `run.*` hierarchy that supports both combined (`run all`) and split (`run apiserver` + `run workers`) deployments. The following top-level keys were **removed**; if your existing `values.yaml` (or `--set` arguments) still sets them, the chart silently falls back to its new defaults and your overrides are lost. Move each one under the matching `run.*` block before upgrading.

| 0.2.0 (top-level) | 0.3.x (combined mode) | 0.3.x (split mode — API server) | 0.3.x (split mode — worker group) |
| --- | --- | --- | --- |
| `replicaCount` | `run.all.replicaCount` | `run.apiserver.replicaCount` | `run.workers.<group>.replicaCount` |
| `resources` | `run.all.resources` | `run.apiserver.resources` | `run.workers.common.resources` (or `run.workers.<group>.resources` to override) |
| `livenessProbe` | `run.all.livenessProbe` | `run.apiserver.livenessProbe` | `run.workers.common.livenessProbe` (worker probe port defaults to `probe`, not `3333`) |
| `readinessProbe` | `run.all.readinessProbe` | `run.apiserver.readinessProbe` | `run.workers.common.readinessProbe` |
| `podAnnotations` | `run.all.podAnnotations` | `run.apiserver.podAnnotations` | `run.workers.common.podAnnotations` (or per-group) |
| `nodeSelector` | `run.all.nodeSelector` | `run.apiserver.nodeSelector` | `run.workers.common.nodeSelector` (or per-group) |
| `tolerations` | `run.all.tolerations` | `run.apiserver.tolerations` | `run.workers.common.tolerations` (or per-group) |
| `affinity` | `run.all.affinity` | `run.apiserver.affinity` | `run.workers.common.affinity` (or per-group) |
| `priorityClassName` | `run.all.priorityClassName` | `run.apiserver.priorityClassName` | `run.workers.common.priorityClassName` (or per-group) |

Other surfaces are unchanged: `image.*`, `service.*`, `ingress.*`, `serviceAccount.*`, `app.*`, `features.*`, `email.*`, `secrets.*`, `setupJob.*`, `persistence.*`, `podSecurityContext`, `containerSecurityContext`, and `demo.*` keep the same shape and meaning as in 0.2.0.

If you previously enabled `autoscaling.*` at the chart root, that block was never wired in 0.2.0; 0.3.x introduces it as `run.<role>.autoscaling.*`.

A typical upgrade looks like:

```diff
-replicaCount: 2
-resources:
-  requests:
-    cpu: 200m
-    memory: 384Mi
-nodeSelector:
-  workload: inventario
+run:
+  all:
+    enabled: true
+    replicaCount: 2
+    resources:
+      requests:
+        cpu: 200m
+        memory: 384Mi
+    nodeSelector:
+      workload: inventario
```

Run `helm template ... --debug | grep -E 'replicas|resources|nodeSelector|tolerations|affinity'` after rewriting your values to confirm the new render still reflects your overrides.

## Sentry error tracking

Inventario can report panics and captured errors to [Sentry](https://sentry.io) (#844, PR #2183). It is **OFF by default**: with an empty `sentry.dsn` the app logs `Sentry disabled (SENTRY_DSN not set)` at startup and every capture path is a no-op. Set a real DSN to turn it on.

⚠️ **Bare-name gotcha.** Unlike every other `run` setting (which the chart emits under the `INVENTARIO_RUN_` prefix), the three Sentry settings are read by the app with **bare env names** — `SENTRY_DSN`, `SENTRY_ENVIRONMENT`, `SENTRY_TRACES_SAMPLE_RATE`. The Go config reads them via `cleanenv.ReadEnv` with no prefix, so the chart emits them verbatim, the same way it emits `AWS_*` / `TZ`. Do **not** prefix them.

The DSN is treated as a **credential**: it flows through the chart-managed Secret (`templates/secret.yaml`) and the `SENTRY_DSN` Secret key is rendered **only** when `sentry.dsn` is non-empty — so disabled-by-default holds and no empty credential is created. The non-secret knobs (`environment`, `tracesSampleRate`) go in the ConfigMap; `SENTRY_ENVIRONMENT` is emitted only when set, `SENTRY_TRACES_SAMPLE_RATE` always (defaulting to `0.2`).

| Value | Default | Effect |
| --- | --- | --- |
| `sentry.dsn` | `""` | Sentry DSN. Empty → disabled. Non-empty → rendered as the bare `SENTRY_DSN` key in the chart-managed Secret. With `secrets.existingSecret`, supply `SENTRY_DSN` in that Secret instead. |
| `sentry.environment` | `""` | Bare `SENTRY_ENVIRONMENT` ConfigMap entry; emitted only when set. |
| `sentry.tracesSampleRate` | `"0.2"` | Bare `SENTRY_TRACES_SAMPLE_RATE` ConfigMap entry; `0` disables tracing. |

```bash
# Enable Sentry on a combined install.
helm upgrade --install inventario ./helm/inventario \
  --namespace inventario \
  --set-string sentry.dsn='https://<public-key>@<host>/<project-id>' \
  --set-string sentry.environment=production
```

Both the apiserver and every worker Deployment `envFrom` the shared ConfigMap **and** Secret, so all pods receive the Sentry configuration automatically.

## Metrics & scraping

Inventario serves Prometheus metrics at `/metrics` on the probe port (`:3334`, alongside `/healthz` and `/readyz`) for every `run` mode. It is deliberately not on the API HTTP port: the default ingress rule is `path: /`, which would publish installation-wide gauges to the Internet (#2244). The endpoint is unconditional; the `metrics.*` discovery values only control how an external Prometheus *discovers* the pods. Everything below is **OFF by default** and does not change rendered output unless explicitly enabled.

⚠️ **`/metrics` leaks installation-wide gauges** (tenant/user/commodity counts, storage bytes). Gate it with `metrics.token` (#2102) and do not route it through the public ingress — see [PRODUCTION.md §B10a](../../PRODUCTION.md). When the token is unset the endpoint is **open** and the app logs a one-time startup warning.

| Value | Default | Effect |
| ----- | ------- | ------ |
| `metrics.token` | `""` | Bearer token for `GET /metrics`. When set, the app requires `Authorization: Bearer <token>` (HTTP 401 on mismatch). Injected as `INVENTARIO_RUN_METRICS_TOKEN` via the chart-managed Secret on every workload, and — when `serviceMonitor.enabled` — wired into the ServiceMonitor's `authorization` stanza automatically. With `secrets.existingSecret`, leave this empty and supply the `INVENTARIO_RUN_METRICS_TOKEN` key in that Secret instead. Generate: `openssl rand -hex 32`. |
| `metrics.podAnnotations.enabled` | `false` | Adds `prometheus.io/scrape`, `prometheus.io/port`, and `prometheus.io/path=/metrics` annotations to the API and worker pods. Use this for a vanilla, **operator-less** Prometheus running a `kubernetes_sd_configs` (role: pod) discovery job. The port is role-aware: `3333` on API/combined pods, the worker's probe port (`3334`) on worker pods. Pod annotations cannot carry the bearer token — add `authorization` to the scrape job out of band when `metrics.token` is set. |
| `metrics.serviceMonitor.enabled` | `false` | Renders a `monitoring.coreos.com/v1` ServiceMonitor selecting the API Service's `http` port at `/metrics`. **Requires the Prometheus Operator** — the template is additionally guarded by a CRD-capability check (`.Capabilities.APIVersions.Has "monitoring.coreos.com/v1"`), so enabling it on a cluster without the operator is a no-op rather than a render error. Tune `interval`, `scrapeTimeout`, and `labels` (e.g. `release: kube-prometheus-stack` so the operator selects it). When a metrics token is configured, an `authorization` stanza referencing the runtime Secret is added so the operator sends the token. |

```bash
# Operator-less discovery: annotate API + worker pods.
helm template inventario helm/inventario/ \
  --set-string secrets.dbDsn='postgres://u:p@h:5432/inv?sslmode=require' \
  --set-string secrets.jwtSecret='testtesttesttesttesttesttesttest' \
  --set-string secrets.fileSigningKey='testtesttesttesttesttesttesttest' \
  --set setupJob.initData.adminPassword=test \
  --set metrics.podAnnotations.enabled=true

# Prometheus Operator: render a ServiceMonitor (no-op without the CRD).
helm template inventario helm/inventario/ \
  --set-string secrets.dbDsn='postgres://u:p@h:5432/inv?sslmode=require' \
  --set-string secrets.jwtSecret='testtesttesttesttesttesttesttest' \
  --set-string secrets.fileSigningKey='testtesttesttesttesttesttesttest' \
  --set setupJob.initData.adminPassword=test \
  --set metrics.serviceMonitor.enabled=true \
  --set metrics.serviceMonitor.labels.release=kube-prometheus-stack
```

The ServiceMonitor only covers the API Service. In split mode each worker group runs a **headless** Service (`clusterIP: None`, port name `probe`), which a ServiceMonitor cannot reliably target per-pod; scrape workers with `metrics.podAnnotations.enabled=true` (pod discovery) or add a PodMonitor (a commented example ships in `templates/servicemonitor.yaml`).

Horizontal Pod Autoscaling on one of these custom metrics (e.g. `inventario_email_queue_depth`) is **not** wired up by enabling scraping: HPA reads custom/external metrics through the metrics API, which needs a metrics adapter such as [prometheus-adapter](https://github.com/kubernetes-sigs/prometheus-adapter). This chart does not install one — see the commented `run.*.autoscaling.metrics` example in `values.yaml`.

A ready-to-run developer monitoring stack (Prometheus + Grafana via docker-compose) lives at [`deploy/monitoring/`](../../deploy/monitoring/README.md).

## Database backups (opt-in)

`backup.enabled=true` adds a CronJob that runs `pg_dump` on a schedule, verifies the dump it just wrote, and prunes copies older than `backup.retentionDays`. It is **off by default**, and that is the right default for most installs: a managed Postgres already takes snapshots, and CloudNativePG has scheduled backups of its own. Turn it on when the database tier has no backup story you can name — a Postgres you run yourself, or the chart's own `demo.postgresql`.

Read [devdocs/disaster-recovery.md](../../devdocs/disaster-recovery.md) before relying on it, and run the drill there. A dump on a PVC in the cluster it came from survives a bad migration or a deleted row; it does not survive losing the cluster.

| Value | Default | Effect |
| ----- | ------- | ------ |
| `backup.enabled` | `false` | Renders the CronJob, its PVC, and (with `metrics.prometheusRule.enabled`) two alerts about backup age. |
| `backup.schedule` | `"0 2 * * *"` | Cron expression. `backup.timeZone` takes an IANA name on Kubernetes 1.27+. |
| `backup.retentionDays` | `30` | Dumps older than this are deleted **after** a successful run, so a failing job never removes the copy it could not replace. |
| `backup.image.tag` | `17-alpine` | `pg_dump`'s major version must be at least the server's. Bump it when you upgrade Postgres. |
| `backup.role` | `inventario_admin` | The role `pg_dump` assumes with `SET ROLE`. See below. |
| `backup.dsnSecretKey` | `INVENTARIO_DB_DSN` | Which Secret key holds the connection string. |
| `backup.persistence.existingClaim` | `""` | Point the dumps at a volume that already exists — the way to put them somewhere replicated. |
| `backup.alert.maxAgeHours` | `36` | Age of the newest successful dump that counts as stale. Tolerates one missed nightly run. |

**Why `backup.role` matters.** `pg_dump` reads every table with `row_security = off`, which PostgreSQL allows only for a role that owns the table or holds `BYPASSRLS`. `inventario_admin` is the one role with that attribute, and the app login is a member of it. Without the role, `pg_dump` stops at the first RLS table with `query would be affected by row-level security policy` — loud, but a failed backup. Leave `backup.role` empty only when the DSN is a superuser or the table owner.

**The alerts need kube-state-metrics.** Both rules read `kube_job_status_completion_time` and `kube_job_owner`. Without kube-state-metrics installed they evaluate against nothing and never fire, which is worse than no alert at all. Confirm those series exist before trusting them. `InventarioBackupStale` covers "the last dump is too old"; `InventarioBackupNeverRan` covers the case the first cannot — a CronJob that has never completed produces no data to compare against, and no failures either.

```bash
helm template inventario helm/inventario/ \
  --set-string secrets.dbDsn='postgres://u:p@h:5432/inv?sslmode=require' \
  --set-string secrets.jwtSecret='testtesttesttesttesttesttesttest' \
  --set-string secrets.fileSigningKey='testtesttesttesttesttesttesttest' \
  --set setupJob.initData.adminPassword=test \
  --set backup.enabled=true
```

## Validation

The chart is covered by the `helm-lint.yml` CI workflow across combined, split, demo, and misconfiguration scenarios. The commands below reproduce those scenarios locally:

```bash
# Combined (run.all) render with explicit secrets.
helm template inventario helm/inventario/ \
  --set-string secrets.dbDsn='postgres://user:pass@pg-host:5432/inventario?sslmode=require' \
  --set-string secrets.jwtSecret='testtesttesttesttesttesttesttest' \
  --set-string secrets.fileSigningKey='testtesttesttesttesttesttesttest' \
  --set setupJob.initData.adminPassword=test

# Combined render with an existing Secret.
helm template inventario helm/inventario/ \
  --set-string secrets.existingSecret='inventario-runtime'

# Demo render.
helm template inventario helm/inventario/ \
  --set demo.postgresql.enabled=true \
  --set demo.redis.enabled=true \
  --set demo.minio.enabled=true \
  --set setupJob.initData.adminPassword=demo-secret

# Split mode render (apiserver + all worker groups).
helm template inventario helm/inventario/ \
  --set-string secrets.dbDsn='postgres://user:pass@pg-host:5432/inventario?sslmode=require' \
  --set-string secrets.jwtSecret='testtesttesttesttesttesttesttest' \
  --set-string secrets.fileSigningKey='testtesttesttesttesttesttesttest' \
  --set setupJob.initData.adminPassword=test \
  --set run.all.enabled=false \
  --set run.apiserver.enabled=true \
  --set run.workers.archive.enabled=true \
  --set run.workers.emails.enabled=true \
  --set run.workers.housekeeping.enabled=true \
  --set run.workers.media.enabled=true

# Mutual exclusion guard (expected to fail).
if helm template inventario helm/inventario/ \
  --set-string secrets.dbDsn='postgres://u:p@h/d' \
  --set-string secrets.jwtSecret='testtesttesttesttesttesttesttest' \
  --set-string secrets.fileSigningKey='testtesttesttesttesttesttesttest' \
  --set setupJob.initData.adminPassword=test \
  --set run.apiserver.enabled=true; then
  echo "expected combined+split render to fail" >&2
  exit 1
fi

# Missing-DSN guard (expected to fail).
if helm template inventario helm/inventario/; then
  echo "expected missing-DSN render to fail" >&2
  exit 1
fi
```
