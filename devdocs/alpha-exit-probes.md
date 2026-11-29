# Alpha exit probes

The private alpha in [#2458](https://github.com/denisvmedia/inventario/issues/2458)
ends with six probes against the alpha instance. This runbook makes each one a
procedure that one operator can run in an afternoon. The scripts are in
[`probes/`](../probes). Each one ends with a single result line on stdout:

```text
PASS probe=auth limit=5 first_429_after=5 retry_after=899s burst_requests=2722 ...
FAIL probe=backup failures=1 ... drift=1 ...
PENDING probe=ai-scan scans=5 ok=5 p95=3.1s max=3.1s reasonable=unjudged
```

The exit code matches: 0 PASS, 1 FAIL, 2 the probe could not run (a missing
tool, setting or account), 3 PENDING (the automated checks passed and a person
still has to judge something). Everything else goes to stderr.

Run the probes **before you invite anyone**. Several of them spend a sign-in
budget, which every user of the instance shares when the server does not trust
the ingress (see the next section), and Probe 4 takes the database down.

## What you need

- bash 3.2 or later, `curl`, `jq`, `awk`. The scripts run on macOS and Linux.
- `psql` and `pg_restore` of the same major version as the backup CronJob's
  image (`backup.image.tag`, `17-alpine` by default) or newer, for Probe 2 and
  for the optional audit check in Probe 1.
- Node.js (the version in `e2e/package.json`) and npm for Probe 3:
  `cd e2e && npm ci && npx playwright install chromium`.
- `kubectl` with access to the alpha namespace, for the port-forwards and the
  CLI. `hey` is optional; Probe 1 uses parallel `curl` loops without it.
- A way to run the `inventario` CLI against the alpha database, the same way
  you run `inventario tenants list`. The examples use
  `kubectl -n <ns> exec deploy/<fullname> -- inventario`, where `<fullname>` is
  `<release>-inventario`: the Deployment's name in combined mode
  (`<fullname>-apiserver` in split mode; `kubectl -n <ns> get deploy` lists them).
- An inbox you can read, for Probe 6, and a second network (a phone hotspot is
  enough), for Probe 1.
- An ordinary account in the alpha tenant for Probe 5.

Every script reads its settings from environment variables and never from its
arguments, so no password lands in the shell history by accident. Passwords
and tokens reach curl through files in a private temporary directory, so they
do not show in the process list either. Set `PROBE_CURL_OPTS` to add curl
options to every request, for example `-k` for a self-signed certificate.
`PROBE_CURL_TIMEOUT` caps each request (120 seconds).

## Order and the sign-in budget

The server limits sign-ins to **5 per 15 minutes per client address**, and it
counts every request to `/api/v1/auth/login`, including the ones that succeed.
Registration and resending the verification email share a limit of 3 per hour,
and token refresh one of 60 per 15 minutes. The address is the TCP peer of the
connection, unless the peer is in `app.trustedProxies`: then it is the client
the proxy names in `X-Forwarded-For`. An IPv6 client is counted by its /64, so
run `--peek` from a network that is not in the same /64. Behind an ingress controller that is not
in the list, the peer is the controller, so **every user and every probe draws
on the same budget**. Set the list and check it as
[PRODUCTION.md §B8](../PRODUCTION.md#b8-ingress--tls) describes before you run
the probes; Probe 1 measures the result.

Run the probes in this order, so the ones that spend the budget come last:

| # | Probe | Script | Sign-ins | Time | Manual part |
| --- | --- | --- | --- | --- | --- |
| 2 | Backup | `probes/backup.sh` | 0 | 30 min | copy the dump, sign in and download a file on a scratch deployment |
| 4 | Alerting | `probes/alerting.sh` | 0 | 30 min | port-forwards, confirm the notification arrived, stop Postgres |
| 5 | AI | `probes/ai-scan.sh` | 1 | 5 min | judge the prefills |
| 6 | Onboarding | `probes/onboarding.sh` | 3, and 1 registration | 10 min | a DNS name for the tenant, paste the emailed link |
| 3 | Frontend smoke | `probes/frontend-smoke.sh` | 14 | 40 min, mostly waiting | create and deactivate the e2e account |
| 1 | Auth | `probes/auth.sh` | 6 and a burst | 5 min | run `--peek` from a second network |

After Probe 1 nobody can sign in from the probing address for 15 minutes, and
nobody at all if the server does not trust the ingress.

## Probe 2: Backup

The probe restores a backup into a new database on a scratch server and
compares it with the live database. It automates steps 1, 2 and 4a-b of
[the drill](disaster-recovery.md#the-drill); steps 3 and 4c-d stay manual.
Velero is not part of it: the probe uses the instance's own Postgres backup.

It checks:

1. The dump's age, from the UTC time stamp in the CronJob's file name
   (`inventario-YYYYmmddTHHMMSSZ.dump`, so keep the name when you copy it), or
   else from the creation time in the archive, read as UTC. It fails past
   `PROBE_MAX_BACKUP_AGE_HOURS` (36, matching `backup.alert.maxAgeHours`).
2. That the dump restores with `pg_restore --exit-on-error`.
3. That `inventario db migrate up` brings an older dump to the live schema
   version, when the versions differ.
4. The schema: every column, index, constraint, row security policy and flag,
   function, trigger, extension, and the table privileges of the
   `inventario_*` roles. Any difference fails.
5. The data: the row count and a checksum of the rows of every table. The
   checksums leave out `updated_at`, `last_login_at`, `last_used_at` and
   `last_seen_at`. Tables that sign-ins and the workers write to on their own
   (`audit_logs`, `login_events`, `refresh_tokens`, `worker_control` and a few
   more, see `PROBE_VOLATILE_TABLES` in the script) are reported, not failed.

It only reads the live database, in read-only transactions. It creates a
database named `inventario_drill_<timestamp>` on the scratch server and drops it
at the end; `--keep` leaves it for the manual steps. It never drops a database
it did not create.

A scratch server is any Postgres you can throw away, never the production
server; the probe stops when the scratch DSN reaches the same server as the
live one. In the cluster:

```sh
kubectl create namespace inventario-drill
kubectl -n inventario-drill run drill-pg --image=postgres:17-alpine \
  --env=POSTGRES_PASSWORD=drill --port=5432
kubectl -n inventario-drill port-forward pod/drill-pg 5433:5432 &
```

The scratch server has no `inventario_*` roles, and the schema's row security
policies name them, so the restore needs `inventario db bootstrap apply` first.
Point `PROBE_INVENTARIO_BIN` at an `inventario` binary of the deployed release
and the probe runs it on the scratch database before the restore.

For the live side, use the DSN the backup CronJob dumps with (the Secret key
named by `backup.dsnSecretKey`, the app's `INVENTARIO_DB_DSN` by default),
through a port-forward to the database if it runs in the cluster. Its login is
a member of `inventario_admin`, and the probe assumes that role as pg_dump
does, so row security hides nothing (`PROBE_SOURCE_ROLE` changes the role).

### Run it twice

The first run takes the newest nightly dump. Users have edited data since it
was taken, so the data differences are expected and only reported:

```sh
# Copy the newest dump off the chart's PVC (step 1 of the drill lists them).
kubectl -n <ns> run backup-copy --restart=Never --image=busybox \
  --overrides='{"spec":{"containers":[{"name":"backup-copy","image":"busybox",
  "command":["sleep","600"],"volumeMounts":[{"name":"b","mountPath":"/backups"}]}],
  "volumes":[{"name":"b","persistentVolumeClaim":{"claimName":"<fullname>-backups"}}]}}'
kubectl -n <ns> cp backup-copy:/backups/inventario-<stamp>.dump ./inventario-<stamp>.dump
kubectl -n <ns> delete pod backup-copy

export PROBE_SOURCE_DSN='postgres://<app-user>:<password>@localhost:5432/inventario'
export PROBE_SCRATCH_DSN='postgres://postgres:drill@localhost:5433/postgres?sslmode=disable'
export PROBE_INVENTARIO_BIN=./inventario
PROBE_BACKUP_FILE=./inventario-<stamp>.dump probes/backup.sh --allow-drift
```

The second run takes a dump made a minute ago, while nobody edits, and expects
the data to match:

```sh
kubectl -n <ns> create job --from=cronjob/<fullname>-backup alpha-probe-backup
kubectl -n <ns> wait --for=condition=complete job/alpha-probe-backup --timeout=15m
kubectl -n <ns> logs job/alpha-probe-backup        # "wrote /backups/inventario-<stamp>.dump"
# copy it off the PVC as above, then:
PROBE_BACKUP_FILE=./inventario-<new stamp>.dump probes/backup.sh --keep
kubectl -n <ns> delete job alpha-probe-backup
```

A managed database with snapshots instead of the CronJob: restore the newest
snapshot into a new instance in the provider's console, then compare it with
`PROBE_RESTORED_DSN` in place of `PROBE_BACKUP_FILE` and `PROBE_SCRATCH_DSN`.
The probe then reads both databases the same way, as `inventario_admin` in
read-only sessions, and changes nothing in either.

### Manual part

With the database kept by `--keep`, run steps 3 and 4c-d of
[the drill](disaster-recovery.md#3-point-a-scratch-deployment-at-it): a scratch
deployment that serves the API only, then sign in as a real user and download a
file. Drop the scratch database and the namespace afterwards
(`kubectl delete namespace inventario-drill`).

**Pass when** both runs print PASS and the file downloads on the scratch
deployment.

## Probe 4: Alerting

Prometheus and Alertmanager are reached through port-forwards:

```sh
kubectl -n monitoring port-forward svc/prometheus-operated 9090 &
kubectl -n monitoring port-forward svc/alertmanager-operated 9093 &
export PROBE_NAMESPACE=<ns>     # the alpha namespace
```

`PROBE_PROMETHEUS_URL` and `PROBE_ALERTMANAGER_URL` default to these two
addresses.

1. **The rules.** `probes/alerting.sh rules` checks that Prometheus has loaded
   the chart's alerts for the namespace with the default timings:
   `InventarioTargetDown` 2m, `InventarioHighErrorRate` 10m,
   `InventarioHighLatencyP95` 10m, `InventarioBackupStale` 30m and
   `InventarioBackupNeverRan` 26h (the last two only with `backup.enabled=true`;
   set `PROBE_EXPECTED_ALERTS` when your values differ). It also checks that
   every target in the namespace is up and that kube-state-metrics reports the
   namespace's jobs: without it `InventarioBackupStale` never fires, and
   `InventarioBackupNeverRan` fires only once its 26 hours have passed. It
   prints how long a target outage takes to reach a receiver.
2. **The receivers.** `probes/alerting.sh receivers` fails for every
   Alertmanager receiver without an integration (`email_configs`,
   `telegram_configs`, `webhook_configs` and so on), except the ones named in
   `PROBE_IGNORE_RECEIVERS` (`null` by default, kube-prometheus-stack's
   receiver for its Watchdog alert). The receivers in
   `deploy/monitoring/alertmanager/alertmanager.yml` have none until you fill
   them in.
3. **Delivery.** `probes/alerting.sh deliver --confirm` posts two critical
   test alerts straight into Alertmanager, one for the backup route and one for
   the critical route. It fails when either reaches a receiver without an
   integration, and otherwise asks whether both notifications arrived. Answer
   on the terminal; without one the run ends PENDING and prints the command
   that records your answer for those two alerts. The alerts resolve by
   themselves after 10 minutes.
4. **The whole path.** `probes/alerting.sh manifest > probe-rule.yaml` prints a
   PrometheusRule whose alert fires at once. Set `PROBE_RULE_LABELS` to the
   labels your Prometheus selects rules by (`release=kps` by default, as in
   PRODUCTION.md §B10). Apply it, follow it, delete it:

   ```sh
   kubectl -n <ns> apply -f probe-rule.yaml
   probes/alerting.sh watch InventarioProbeAlwaysFiring
   kubectl -n <ns> delete -f probe-rule.yaml
   ```

5. **Stop Postgres.** Only for a database in the cluster, and only before
   anyone uses the instance: scale its StatefulSet to zero, follow
   `PROBE_ALERT_DEADLINE_SECONDS=600 probes/alerting.sh watch InventarioTargetDown`,
   and scale it back. Record what fired and when.

What to expect from step 5 with the shipped rules: **nothing fires**. No rule
watches the database. The readiness probe checks the database, so the pods turn
NotReady after about 30 seconds and the ingress answers 503 on its own. The
application then sees no requests and counts no 5xx, so
`InventarioHighErrorRate` stays quiet, and `/metrics` does not need the
database, so `InventarioTargetDown` stays quiet too. Scaling the application to
zero fires nothing either: the targets disappear instead of reporting
`up == 0`. The alert closest to an outage, `InventarioTargetDown`, reaches a
receiver no sooner than its 2 minutes plus `group_wait` (30 seconds), and up to
one scrape and two evaluation intervals later; `probes/alerting.sh rules`
prints the range for your intervals. In a test with 15-second intervals it
fired 126 seconds after the target went away.

**Pass when** `rules`, `receivers` and `deliver` print PASS and the
always-firing alert arrives. A notification within 2 minutes of stopping
Postgres needs a new rule; the probe records that it is missing.

## Probe 5: AI

```sh
export PROBE_BASE_URL=https://alpha.example.com
export PROBE_EMAIL=<an ordinary account in the alpha tenant>
export PROBE_PASSWORD=...
probes/ai-scan.sh
```

The script signs in once and sends five photos to the photo scan, one request
each, the way the add-item form does. It prints every prefilled field with its
confidence, the warnings, the provider's own latency and the tokens used, then
the client-side latency of each request and their p95. A scan stores nothing
but a row in `commodity_scan_audits`. It spends provider tokens and counts
against the per-user limit of 30 scans an hour.

The photos default to the six seeded ones in `go/debug/seeddata/_files`, of
which the script takes the first five. They are 400x300 room scenes, not single
products, so they are a hard case for a scan made for one item. Point
`PROBE_PHOTOS_DIR` at five photos of single items as well, to judge the
feature as users will meet it.

The script fails when the p95 is over `PROBE_AI_P95_MAX_SECONDS` (8) or fewer
than four scans prefill a name. It warns when every scan returns the same name,
which is what the mock provider does. Whether a prefill is reasonable stays
your call: the script asks on a terminal, and otherwise ends PENDING.
`PROBE_AI_REASONABLE` gives the count without a terminal; it applies to the
prefills of the run it is set for, so read those. With five samples the p95 is
the slowest request.

**Pass when** the result line is PASS with `reasonable=4/5` or better.

## Probe 6: Tenant onboarding

`inventario tenants create` sends no email. The emailed link in this flow is
the verification email of a self-registration. A tenant is addressed by its
own host (`--domain`), or by `<slug>.<base domain>` when the instance runs with
a base domain. A tenant without its own host never receives a request, so the
probe needs one:

1. Add a DNS name for the probe tenant, for example
   `probe.alpha.example.com`, pointing at the ingress, and add it to the
   ingress hosts and the TLS certificate.
2. Run the probe:

   ```sh
   export PROBE_BASE_URL=https://alpha.example.com          # the address users reach
   export PROBE_TENANT_URL=https://probe.alpha.example.com
   export PROBE_EMAIL=you+probe@example.com
   export PROBE_INVENTARIO='kubectl -n <ns> exec -i deploy/<fullname> -- inventario'
   probes/onboarding.sh
   ```

The script creates the tenant with open registration and the domain of
`PROBE_TENANT_URL` (`PROBE_TENANT_DOMAIN` overrides it; set it empty for a
base-domain instance). A tenant's domain wins over every other way of picking
a tenant, so the script refuses a domain equal to the host of
`PROBE_BASE_URL`: on the users' host the probe tenant would take over their
sign-in. Then it registers `PROBE_EMAIL` on the tenant's host,
checks that sign-in is refused until the email is verified, and waits for the
link: paste it from the email when asked, or set `PROBE_VERIFY_LINK_CMD` to a
command that prints the email. After verifying it signs in, creates a group, a
location, an area and an item, edits the item, signs out, checks that the old
access token is refused, signs in again, checks the edit, deletes the item, and
deletes the tenant with `inventario tenants delete`, which also deletes the
user. `--keep` leaves the tenant, closes its registration and removes its
domain instead. None of it uses `psql`.

The verification link points at the tenant's domain, with the scheme of the
instance's public URL (`app.publicUrl`). On a base-domain instance, where the
tenant gets no domain, it points at the public URL instead: verifying works
from there, but the page then offers to sign in on the public URL, which serves
another tenant, so a new user has to be told their tenant's address. The script
logs the link's host so the run records it.

**Pass when** the result line is PASS. Remove the DNS name and the ingress host
afterwards.

## Probe 3: Frontend smoke

The Playwright specs sign in as `admin@test-org.com` with the password
`TestPassword123`; both are fixed in `e2e/tests/includes/auth.ts`. Running them
against the alpha is safe only because that account sees nothing but its own
group: create it right before the run, deactivate it right after, and never
add it to a group of a real user. The password is public, so the account must
not stay active.

```sh
kubectl -n <ns> exec deploy/<fullname> -- inventario users create --no-interactive \
  --email admin@test-org.com --password TestPassword123 --name 'E2E smoke' --tenant <slug>
export PROBE_BASE_URL=https://alpha.example.com
export PROBE_INVENTARIO='kubectl -n <ns> exec -i deploy/<fullname> -- inventario'
probes/frontend-smoke.sh --plan
probes/frontend-smoke.sh --confirm
```

Before any spec runs, the script signs in through the API, creates a group
"E2E smoke" in CZK if the account has none (the specs expect CZK), and stops
unless the account is the only member of its only group. With
`PROBE_INVENTARIO` set it deactivates the account however the run ends, also
when a check stops it or you press Ctrl-C; otherwise run
`inventario users update admin@test-org.com --active=false` yourself.

The subset is the narrowest one that covers the list in #2458:

| Covers | Spec |
| --- | --- |
| add an item by hand | `commodity-simple-crud.spec.ts`, "full CRUD operations" |
| add an item from a photo | `ai-scan.spec.ts`, `ai-scan-file-suggestions.spec.ts` |
| places CRUD | `locations-crud.spec.ts` |
| a paginated list | `item-photo-cards.spec.ts`, "switches layouts and page sizes" |
| session revoke | `sessions-and-login-history.spec.ts`, both tests |

The photo specs stub the scan endpoint in the browser, so they test the form
and spend no provider tokens; Probe 5 covers the provider. The whole suite is
not an option: it has about 270 tests, each signs in at least once, which at 5
sign-ins per 15 minutes is more than 13 hours, and several specs need fixture
accounts that only the seed endpoint creates.

Each test signs in once through the UI, and the two session tests sign in more
often. The script packs the specs into windows of 5 sign-ins and waits 15
minutes between windows: three windows, about 30 minutes of waiting. While it
runs, nobody else can sign in from the same address, nor from behind an
ingress the server does not trust. Set
`PROBE_E2E_LOGINS_PER_WINDOW=0` only against an instance without the limit.

**Pass when** the result line is PASS with every run passed.

## Probe 1: Auth

```sh
kubectl -n <ns> port-forward deploy/<fullname> 3334 &   # the probe port serves /metrics
export PROBE_BASE_URL=https://alpha.example.com
export PROBE_METRICS_URL=http://localhost:3334/metrics
export PROBE_METRICS_TOKEN=...                 # the metrics token, PRODUCTION.md §B10a
export PROBE_LOGS_CMD='kubectl -n <ns> logs deploy/<fullname> --since=30m'
export PROBE_AUDIT_DSN='postgres://<app-user>:<password>@localhost:5432/inventario'  # optional
probes/auth.sh --confirm
```

The script signs in with a wrong password as a random `@example.invalid`
address until the first 429. `PROBE_AUTH_EMAIL` changes the address; the five
failures lock it for 15 minutes, so never use a real account. It checks that the first 5 attempts answer 401
with `X-RateLimit-*` headers and the sixth 429 with a `Retry-After` of up to
900 seconds. Then it sends a burst (`PROBE_AUTH_CONCURRENCY` 20 clients for
`PROBE_AUTH_BURST_SECONDS` 60 seconds, with `hey` when installed) and checks
that every request of it answers 429. With the optional settings it also checks:

- `inventario_auth_login_attempts_total{outcome="bad_password"}` grows by the
  number of 401s. A refused request never reaches the handler and counts in no
  metric. `inventario_rate_limit_rejections_total{scope="auth"}` counts sign-ins
  refused by an account lockout; it stays at zero, because the per-address limit
  answers before the locked account is checked.
- The server log has a `Failed login attempt` line for each 401 and a
  `Login rate limit exceeded` line, with `ip` and `retry_after_seconds`, for
  each 429. Both are slog records; they are JSON lines when the pods run with
  `INVENTARIO_LOG_FORMAT=json`, and key=value text otherwise.
- `audit_logs` gains a row with `action = 'login'` and `success = false` for
  each 401. Refused requests write none.

Within 15 minutes, run `probes/auth.sh --peek` from a second network. It sends
one bad sign-in and fails when that is refused with 429 too, which means every
client shares one budget. On the machine of the full run it refuses to run
once the 15 minutes are over, when a PASS would prove nothing. **It fails
behind an ingress that `app.trustedProxies` does not cover** (see "Order and
the sign-in budget").

Sentry: the pod log at startup says `Sentry error tracking enabled` when
`SENTRY_DSN` is set. Sentry receives 5xx errors and panics only; a failed
sign-in is a 401 and never reaches it.

**Pass when** `--confirm` and `--peek` both print PASS.

## Where #2458 and the code differ

The probes follow the code. The issue text says otherwise in these places:

- **Auth.** The limit is 5 sign-ins per 15 minutes per client address, not
  about 10 per minute per IP, and successful sign-ins count. Behind an ingress
  that `app.trustedProxies` does not cover, the client address is the
  controller's, and all users share this limit, the registration limit (3 per
  hour) and the refresh limit (60 per 15 minutes). A refused request writes a log line only:
  no audit row, no metric. Sentry never receives `kind=auth.login.failed`; it
  receives 5xx errors and panics.
- **Backup.** Restoring the chart's dump into a fresh server needs
  `inventario db bootstrap apply` first, or the restore stops at the first
  policy that names an `inventario_*` role. A scratch deployment made from the
  production values runs the workers and sends email; see
  [the drill](disaster-recovery.md#3-point-a-scratch-deployment-at-it).
- **Frontend smoke.** The suite signs in with fixed credentials and cannot run
  whole against a live instance; the subset above covers the issue's list.
- **Alerting.** No shipped rule fires when Postgres stops, and none can reach a
  receiver within 2 minutes.
- **AI.** The seeded photos are room scenes, not items.
- **Onboarding.** `inventario tenants create` sends no email; the link comes
  from registration, and the new tenant needs its own host. The link points at
  that host only when the tenant has a domain; a tenant reached by its
  subdomain under the base domain gets a link to the public URL.

## Recording the results

Paste each result line into the alpha tracking issue, with the manual verdicts:

| Probe | Result line | Manual part |
| --- | --- | --- |
| 1 Auth | | `--peek` from: |
| 2 Backup | | file downloaded on the scratch deployment: |
| 3 Frontend smoke | | e2e account deactivated: |
| 4 Alerting | | notification arrived via: ; Postgres stop fired: |
| 5 AI | | prefills judged reasonable: |
| 6 Onboarding | | link host: |
