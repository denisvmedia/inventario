# Inventario — Production Release & Deployment Runbook

This is a **runbook**: a top-to-bottom checklist you can execute yourself to ship
Inventario to production on Kubernetes. It has two parts:

- **Part A — Cut the release**: turn a green `master` commit into an immutable,
  published container image.
- **Part B — Deploy to Kubernetes**: stand the release up on a cluster.

It is written to be **distribution-agnostic**. The default worked example targets
**k3s**, and every step that differs between distributions calls out **k3s / GKE /
DigitalOcean DOKS** explicitly. Nothing here is specific to the maintainer's private
ArgoCD/k3s preview infrastructure under `infra/` — that is a separate, personal setup.

> For a single-box / systemd install (no Kubernetes) see [`DEPLOYMENT.md`](DEPLOYMENT.md).
> For local evaluation see [`QUICKSTART.md`](QUICKSTART.md) and [`DOCKER.md`](DOCKER.md).

## Conventions

Placeholders you substitute (no angle brackets in the final command):

| Placeholder | Meaning | Example |
| --- | --- | --- |
| `<VERSION>` | release tag you are cutting/deploying | `v0.12.0` |
| `<DOMAIN>` | public hostname | `inventario.example.com` |
| `<NAMESPACE>` | target namespace | `inventario` |
| `<R2_ACCOUNT_ID>` | Cloudflare account id | `a1b2c3…` |
| `<R2_BUCKET>` | R2 bucket name | `inventario-prod` |

Each `- [ ]` is a step to tick off. ⚠️ marks a footgun.

## Architecture at a glance

Inventario is a single Go binary that embeds the React frontend and serves the API +
SPA on **port 3333**. In Kubernetes the Helm chart (`helm/inventario/`) runs it either
**combined** (`run all`, the default — API + all background workers in one Deployment)
or **split** (`run apiserver` + per-group worker Deployments). This runbook uses
combined mode; see `helm/inventario/README.md` → "Split deployment mode" to scale tiers
independently.

Runtime dependencies:

| Dependency | Required? | Notes |
| --- | --- | --- |
| **PostgreSQL** | **Yes** | 12+. `memory://` is dev-only (data lost on restart). |
| **Object storage** | Recommended | `file://` (single replica + PVC) **or** S3/R2/GCS/Azure (any replica count). |
| **Redis** | Recommended | Token blacklist, auth/global rate limit, CSRF, email queue. In-memory fallback warns and is single-instance only. |
| **SMTP / email provider** | For real email | `stub` (default) only logs. Registration, password reset, invites, magic-link need a real provider. |
| **AI vision provider** | Optional | `none` (default), `mock`, `anthropic`, `openai`. Fails-loud if a real provider is selected without its API key. |
| **Prometheus + Grafana** | **Go-live gate** | The chart ships the monitors, rules and dashboard; you pick the stack and wire Alertmanager. See Part B §B10. |

The chart's source of truth for every value and secret key is
[`helm/inventario/values.yaml`](helm/inventario/values.yaml) and
[`helm/inventario/README.md`](helm/inventario/README.md); this runbook references them
rather than duplicating the full surface.

## Pre-flight decisions

Fill these in before you start; they parameterize the rest of the runbook.

| Decision | This runbook's worked example |
| --- | --- |
| Release version | `v0.12.0` |
| Kubernetes distro | k3s (GKE / DOKS notes inline) |
| PostgreSQL | **External** — managed or in-cluster operator (your choice; see §B3) |
| Object storage | **Cloudflare R2** (S3-compatible) |
| Email provider | **SMTP2GO** (HTTP API) |
| AI vision | **Anthropic** |
| Redis | **In-cluster** (chart's bundled Redis) |
| Public scan endpoint | Off (enable deliberately — see §B7) |

---

## Part A — Cut the release

Pushing a `vX.Y.Z` tag is what publishes the production image. Until you do this,
`ghcr.io/denisvmedia/inventario:<VERSION>` and `:latest` **do not exist** (only
`edge` / `master` / `sha-<commit>` from master pushes), and a default `helm install`
would have nothing to pull.

- [ ] **Confirm `master` CI is green.** ⚠️ Tagging does **not** wait for CI — verify
  first. The gates: `go-test`, `go-test-postgres`, `go-lint`, `go-swagger-docs`,
  `frontend-lint`, `frontend-test`, `frontend-codegen`, `frontend-i18n`, `docker`,
  `e2e-tests`, `helm-lint`, and `release` (goreleaser dry-run).
- [ ] **Pick the version.** Before 1.0 there is no SemVer API-stability promise: a
  release that adds features or changes something an operator must act on bumps the
  minor version (`v0.2.2` → `v0.3.0`), and a release of fixes alone bumps the patch
  version. Use annotated tags.
- [ ] **Merge the release pull request first.** It builds the CHANGELOG section from
  the fragments in `changelog.d/` with `.github/scripts/changelog-assemble.sh` and sets
  `version` and `appVersion` in `helm/inventario/Chart.yaml` and the image pins in
  `k8s/prod`; see "Cutting a release" in
  [CONTRIBUTING.md](CONTRIBUTING.md#cutting-a-release). `release.yml` refuses a tag
  whose chart or `k8s/prod` pins do not match it.
- [ ] **Tag the exact `master` commit and push:**

  ```bash
  git checkout master && git pull --ff-only
  git tag -a <VERSION> -m "Inventario <VERSION>"
  git push origin <VERSION>
  ```

- [ ] **Let CI build the release.** The tag push fires two workflows:
  - `release.yml` → goreleaser publishes the GitHub Release (multi-platform binaries,
    archives, checksums, changelog).
  - `docker.yml` → native amd64 **and** arm64 builds merged into a multi-arch manifest,
    pushed to GHCR as `:vX.Y.Z`, `:vX.Y`, `:vX`, and `:latest`.
- [ ] **Verify the image landed (multi-arch):**

  ```bash
  docker buildx imagetools inspect ghcr.io/denisvmedia/inventario:<VERSION>
  ```

  You should see both `linux/amd64` and `linux/arm64`.
- [ ] **Verify the GitHub Release** is published with binaries + `checksums.txt`.
- [ ] **Record the immutable tag** you will deploy: `ghcr.io/denisvmedia/inventario:<VERSION>`.
  ⚠️ Always deploy a concrete `:vX.Y.Z`, never `:latest` (the chart `appVersion` is
  the released version, so a stock install resolves it without `--set`).

---

## Part B — Deploy to Kubernetes

### B1. Cluster prerequisites

You need a cluster, an ingress controller, a default StorageClass, and (for HTTPS)
cert-manager.

| Concern | k3s | GKE | DigitalOcean DOKS |
| --- | --- | --- | --- |
| Ingress controller | Traefik built-in → `ingressClassName: traefik` (or install ingress-nginx) | GCE ingress (`gce`) or install ingress-nginx | install ingress-nginx (1-click) |
| External IP / LB | ServiceLB (Klipper) → node IP, or MetalLB | cloud LB auto-provisioned | DO LB auto-provisioned |
| Default StorageClass | `local-path` (RWO, node-bound) | `standard-rwo` / `premium-rwo` | `do-block-storage` |
| TLS | cert-manager + Let's Encrypt `ClusterIssuer` (HTTP-01) | same | same |

- [ ] Confirm `kubectl get nodes` is healthy and `kubectl get storageclass` shows a
  default.
- [ ] **Install cert-manager** (universal) and a `ClusterIssuer`:

  ```bash
  helm repo add jetstack https://charts.jetstack.io && helm repo update
  helm upgrade --install cert-manager jetstack/cert-manager \
    --namespace cert-manager --create-namespace --set crds.enabled=true
  ```

  ```yaml
  # clusterissuer.yaml — apply with: kubectl apply -f clusterissuer.yaml
  apiVersion: cert-manager.io/v1
  kind: ClusterIssuer
  metadata:
    name: letsencrypt-prod
  spec:
    acme:
      server: https://acme-v02.api.letsencrypt.org/directory
      email: you@example.com
      privateKeySecretRef:
        name: letsencrypt-prod
      solvers:
        - http01:
            ingress:
              ingressClassName: traefik   # GKE: gce or nginx · DOKS: nginx
  ```

- [ ] **Point DNS** for `<DOMAIN>` (A/AAAA) at the ingress external IP
  (`kubectl get svc -A | grep -i ingress`; on k3s ServiceLB this is a node IP).
- [ ] **Get the chart.** Since v0.2.0 each release publishes it as an OCI chart,
  `oci://ghcr.io/denisvmedia/charts/inventario`. The chart version is the
  release version without the "v": release v0.2.0 is chart 0.2.0. Use that
  reference wherever this guide says `./helm/inventario`, with
  `--version <X.Y.Z>`. For v0.1.0, or to read the templates, use a git
  checkout at the release tag:

  ```bash
  git clone https://github.com/denisvmedia/inventario.git
  cd inventario && git checkout <VERSION>   # chart pinned to the same release
  ```

### B2. Generate and store secrets

- [ ] Generate three **stable** signing keys:

  ```bash
  openssl rand -hex 32   # → JWT secret
  openssl rand -hex 32   # → file signing key
  openssl rand -hex 32   # → backup signing key
  ```

  ⚠️ **Keep these constant forever.** Rotating the JWT secret invalidates **all
  sessions and every MFA enrollment** (MFA secrets are HKDF-derived from it; see
  `DEPLOYMENT.md` → MFA). A rotating file signing key breaks every outstanding signed
  download URL. The app imports or restores only a backup that its backup signing key
  verifies, so a new backup key leaves every earlier backup unimportable; store a copy
  of it next to your backups. If any is left empty, the app auto-generates an
  ephemeral one at boot and logs it — never rely on that in production.
- [ ] Decide how secrets reach the cluster. This runbook uses an **existing Secret**
  (`secrets.existingSecret`) you create out-of-band — clean for GitOps and for a
  secrets manager (sops / sealed-secrets / external-secrets). The full key list is in
  `helm/inventario/README.md` → "Secret handling". The concrete command is in
  [Appendix B](#appendix-b-create-the-runtime-secret).

### B3. PostgreSQL (external, required)

⚠️ The chart's `demo.postgresql` is **not** production-grade (trivial password, no
persistence/HA) — never use it in production.

- [ ] Provision PostgreSQL 13+. Options (your call — TBD):
  - **Managed**: Neon, Supabase, Google Cloud SQL (GKE), DO Managed PostgreSQL (DOKS).
  - **In-cluster operator**: [CloudNativePG](https://cloudnative-pg.io/) gives a proper
    HA Postgres with backups on a PVC — a good fit for self-hosted k3s.
- [ ] Create the database and an **app** user, plus a **migrator** user — or provide a
  superuser DSN and let the chart's bootstrap step create the migrator role for you
  (`setupJob.bootstrap.superuserDsn`). Use `sslmode=require`.
- [ ] Ensure the **`pg_trgm`** extension is installed in that database. It backs the
  trigram indexes. Bootstrap creates it when it runs, and the migrator role cannot: it
  holds `CREATE` on the schema, not on the database. `inventario db migrate up` checks
  for it up front and names it, so the failure is legible — but it is still a failure.
  Managed providers usually expose `pg_trgm`; some require enabling it per database.
- [ ] Record two DSNs for the Secret:
  - `INVENTARIO_DB_DSN` — app user: `postgres://inventario:…@<host>:5432/inventario?sslmode=require`
  - `MIGRATOR_DB_DSN` — migrator user (falls back to the app DSN if omitted).
- [ ] Point `INVENTARIO_DB_DSN` at PostgreSQL itself, or at a pooler in session mode. The
  app keeps each query prepared, by name, on the database connection that first ran it,
  and a prepared statement exists only on the backend that prepared it. A pooler in
  transaction mode, such as PgBouncer with `pool_mode = transaction`, can run the next
  transaction on another backend, where the statement does not exist, and the query fails.
  PgBouncer 1.21 and later can carry prepared statements across backends in transaction
  mode (`max_prepared_statements` above 0, the default from 1.24 on), but Inventario is
  not tested behind such a pooler.
- [ ] ⚠️ **The app user must not own the tables.** Tenant isolation is enforced in the
  database by row-level security, and PostgreSQL does not apply a table's policies to
  that table's owner. Point both DSNs at the same user and every tenant policy becomes
  a no-op: the application would be free to read any tenant's rows, and only the
  application's own filtering would stand between them. `inventario db bootstrap`
  produces the two-role split for you; a single-role install is not a supported shape.
  (`FORCE ROW LEVEL SECURITY`, which would make policies apply to the owner too, is
  deliberately not set — see #2633.)

### B4. Object storage — Cloudflare R2

Using external object storage means uploads survive pod restarts and you can run more
than one replica (set `persistence.enabled=false`).

- [ ] In the Cloudflare dashboard: create an **R2 bucket** `<R2_BUCKET>` and an **R2 API
  token** (Object Read & Write). Note the **access key id**, **secret access key**, and
  your **S3 endpoint** `https://<R2_ACCOUNT_ID>.r2.cloudflarestorage.com`.
- [ ] Upload location (goes in `app.uploadLocation`; mirrors the proven `k8s/dev` MinIO
  form, which `gocloud.dev/s3blob` v0.45 parses for `endpoint`/`region`/`prefix`):

  ```text
  s3://<R2_BUCKET>?prefix=uploads/&region=auto&endpoint=https://<R2_ACCOUNT_ID>.r2.cloudflarestorage.com&use_path_style=true
  ```

  `use_path_style=true` addresses the bucket as `<endpoint>/<bucket>/<key>`.
  R2 accepts the virtual-hosted form too, so this is about keeping one form
  that works everywhere: the same URL against MinIO without it resolves
  `<bucket>.<endpoint>`, which has no DNS.

- [ ] Put the R2 credentials in the Secret as `AWS_ACCESS_KEY_ID` /
  `AWS_SECRET_ACCESS_KEY`.
- [ ] ⚠️ **R2 checksum caveat.** `aws-sdk-go-v2` (v1.42.0) defaults to sending request
  checksums (CRC32) that R2 has historically rejected (uploads fail with HTTP 501 /
  signature errors). If you hit that, set these two env vars — the chart loads the whole
  Secret as env, so just add them as keys in the runtime Secret (or via a ConfigMap in
  `extraEnvFrom`):

  ```text
  AWS_REQUEST_CHECKSUM_CALCULATION=when_required
  AWS_RESPONSE_CHECKSUM_VALIDATION=when_required
  ```

  Try without them first; add if uploads fail.

- [ ] Nothing to do for signed downloads. Inventario's signed URL is its own —
  an HMAC over the path, file id, user and expiry that points back at
  `/api/v1/files/download/...` — and the handler streams the object out of the
  bucket with an ordinary read. The bucket is never reachable from the browser
  and the provider never has to support presigned URLs.

### B5. Email — SMTP2GO

- [ ] In SMTP2GO, create an **API key** (Settings → API Keys) and verify a sender
  domain / address. Set:
  - `email.provider=smtp2go`.
  - `email.from=<verified sender>` (must be a non-empty address on a domain you verified
    in SMTP2GO).
  - `app.publicUrl=https://<DOMAIN>` so links inside emails resolve. A tenant with
    its own domain gets its links on that domain instead, with the scheme of
    `app.publicUrl`, and with a base domain a tenant without one gets them on its
    subdomain ([Hostnames and tenants](#hostnames-and-tenants)).
  - API key → Secret key `INVENTARIO_RUN_SMTP2GO_API_KEY` (Helm `secrets.smtp2goApiKey`).
- [ ] (Optional) `email.replyTo`. Leave `email.logUrls=false` in production (tokens in
  logs).
- [ ] **Make the mail land.** Publish SPF, DKIM and DMARC for the `email.from`
  domain and send yourself a verification mail before inviting anyone — a
  verification or reset mail in a spam folder is a user who quietly gives up,
  and nothing in the app reports it. Step by step, including how to read the
  headers and what each failure mode looks like:
  [devdocs/email-deliverability.md](devdocs/email-deliverability.md).
- [ ] `email.supportEmail=<inbox you read>`. This is the destination for the in-app
  "Contact support" form, and it is the only help channel the app offers. Left empty,
  `POST /api/v1/feedback` answers with a typed `feedback.not_configured` 503 and the
  dialog tells the user feedback is not set up — so a confused first user has nowhere
  to go.
- [ ] **Alternative — SMTP relay:** if you prefer SMTP over the HTTP API, set
  `email.provider=smtp`, `email.smtp.host=mail.smtp2go.com`, `email.smtp.port=587`
  (or `2525`), `email.smtp.useTls=true` (our provider uses STARTTLS — do NOT use the
  `465`/`443` implicit-TLS ports), `email.smtp.username=<SMTP user>`, and the SMTP
  password → Secret key `INVENTARIO_RUN_SMTP_PASSWORD`.

### B6. Redis — in-cluster

- [ ] Quick path: set `demo.redis.enabled=true`. The chart wires **all** Redis-backed
  features (token blacklist, auth + global rate limit, CSRF, email queue) to the bundled
  Redis automatically and clears the in-memory "not suitable for multi-instance"
  warnings.
- [ ] ⚠️ The bundled Redis is `emptyDir`, single-instance, no auth — on restart it loses
  the token blacklist, queued emails, and rate-limit counters. Acceptable for a homelab.
  For durability, deploy a standalone Redis (Bitnami chart or a StatefulSet + PVC),
  leave `demo.redis.enabled=false`, and set the five `secrets.*RedisUrl` values
  (`redis://:password@host:6379/0` …) instead.

### B7. AI vision — Anthropic

- [ ] Set `aivision.provider=anthropic` and put the key in the Secret as
  `INVENTARIO_RUN_AI_VISION_ANTHROPIC_API_KEY`. Model defaults to `claude-sonnet-4-6`
  (`aivision.anthropicModel`). ⚠️ The apiserver **fails to boot** if the provider is
  `anthropic` but the key is empty.
- [ ] Decide on the **public** scan endpoint. `aivision.publicScanEnabled=false`
  (default) keeps the landing-page "Add your first item" scan behind auth. Set it `true`
  only if you want the unauthenticated CTA — every call then spends Anthropic tokens with
  no login wall (bounded by per-IP + daily caps and `maxPhotos`/`maxPhotoBytes`).
- [ ] Decide whether tenants may have their own providers (#3169,
  `aivision.tenantProviders`, on by default). A platform admin sets them on the
  tenant's **AI** tab in the back office: providers in fallback order, each with its
  key, model and optional endpoint. They replace the server's provider for that
  tenant; without them the tenant uses the server's provider; with neither, AI
  scanning is off for the tenant and the item form says so up front. The keys are
  encrypted with a key derived from the JWT secret: set `secrets.jwtSecret`, or a
  restart makes them unreadable. A tenant endpoint must be a public https URL unless
  `aivision.allowPrivateEndpoints=true`.

### B8. Ingress + TLS

- [ ] Enable ingress in your values: `ingress.enabled=true`, `className` per distro,
  host `<DOMAIN>`, and a cert-manager-issued TLS secret:

  ```yaml
  ingress:
    enabled: true
    className: traefik   # GKE: gce/nginx · DOKS: nginx
    annotations:
      cert-manager.io/cluster-issuer: letsencrypt-prod
    hosts:
      - host: inventario.example.com
        paths:
          - path: /
            pathType: Prefix
    tls:
      - secretName: inventario-tls
        hosts:
          - inventario.example.com
  ```

- [ ] ⚠️ Ensure the controller forwards `X-Forwarded-Proto: https` (Traefik, ingress-nginx,
  GCE, and DO all do by default). Auth cookies are marked `Secure`, and responses carry
  HSTS, based on `r.TLS` **or** that header — without it, cookies over a TLS-terminating
  proxy would not get `Secure`. The app reads `X-Forwarded-Proto` and `X-Forwarded-Host`
  only from the proxies in `app.trustedProxies` (next item), so **a list that is set must
  cover the controller that terminates TLS**, or the cookies lose `Secure` and HSTS is not
  sent. With the list empty, `X-Forwarded-Proto: https` from any peer still counts: it can
  only add protections to the response to the request that carries it.
- [ ] nginx only: add `nginx.ingress.kubernetes.io/proxy-body-size: "100m"` so large file
  uploads aren't rejected.
- [ ] ⚠️ **Tell the app which proxy to trust** (`app.trustedProxies`). Behind the ingress,
  the TCP peer of every request is the ingress controller. The app keys every per-IP rate
  limit on the client address and reads `X-Forwarded-For` / `X-Real-IP`,
  `X-Forwarded-Proto` and `X-Forwarded-Host` only from the peers in this list. Left empty,
  all users share one sign-in budget of 5 per 15 minutes (successful sign-ins count, so
  the sixth person to sign in gets 429), and the audit log, the session list and the
  sign-in history record the controller's address. An IPv6 client is counted by its /64
  network rather than its full address, because one subscriber usually holds a whole /64;
  the records keep the full address.

  **k3s with Traefik** needs two changes. First, Traefik itself must see the client
  address. k3s ServiceLB rewrites the source address unless the Traefik Service has
  `externalTrafficPolicy: Local`:

  ```yaml
  # traefik-config.yaml — apply with: kubectl apply -f traefik-config.yaml
  apiVersion: helm.cattle.io/v1
  kind: HelmChartConfig
  metadata:
    name: traefik
    namespace: kube-system
  spec:
    valuesContent: |-
      service:
        spec:
          externalTrafficPolicy: Local
  ```

  With `Local`, ServiceLB answers only on nodes that run a Traefik pod. A single-node k3s
  always does; on several nodes, point DNS at the addresses
  `kubectl -n kube-system get svc traefik` lists. When the nodes sit behind NAT, as on a
  cloud VM whose public address is not on its network interface, do not set
  `node-external-ip` on any node: k3s documents that `externalTrafficPolicy: Local` does
  not preserve the client address then. Check `/etc/rancher/k3s/config.yaml` and the
  `k3s server` / `k3s agent` flags on every node. Second, trust the pod network Traefik
  runs in, the default k3s cluster CIDR (use your `--cluster-cidr` if you changed it, and
  add the IPv6 one on a dual-stack cluster):

  ```yaml
  app:
    trustedProxies: "10.42.0.0/16"
  ```

  **ingress-nginx and other in-cluster controllers** (DOKS included): set
  `app.trustedProxies` to the cluster's pod CIDR, or to the controller's node addresses
  when it runs with `hostNetwork: true`. The controller must see the client address too:
  on a `LoadBalancer` Service that usually means `externalTrafficPolicy: Local` or the
  PROXY protocol, as the controller's documentation describes.

  **GKE Ingress** (`className: gce`) with container-native load balancing, which GKE turns
  on by itself for a VPC-native cluster without Shared VPC or GKE Network Policy: the app's
  peers are Google Front Ends in `130.211.0.0/22` and `35.191.0.0/16`, and Google appends
  `<client>,<load balancer address>` to `X-Forwarded-For`. Trust both ranges and the
  Ingress's own address (the `ADDRESS` column of `kubectl -n <NAMESPACE> get ingress`),
  or the app takes the load balancer address for the client:

  ```yaml
  app:
    trustedProxies: "130.211.0.0/22,35.191.0.0/16,<INGRESS_ADDRESS>"
  ```

  With instance-group backends instead, requests reach the pod through a node port and
  kube-proxy, so the peer is not a Google Front End and these values do not apply; turn on
  container-native load balancing.

  The app walks `X-Forwarded-For` from the right and takes the first address not in the
  list, so an address a client writes into the header itself is never used, as long as
  each listed proxy appends the address it received the request from (every ingress
  controller does). Every peer in the list can name any client, though: with a pod CIDR,
  any pod in the cluster that reaches the app directly can pick its own rate-limit key
  and the address the audit log records. That is why the chart has no default here.

  ⚠️ **When you trust the pod CIDR, keep the app Service `ClusterIP`** (the chart
  default, `service.type`) and let traffic in only through the ingress. A `NodePort` or
  `LoadBalancer` app Service uses `externalTrafficPolicy: Cluster`, and it delivers
  Internet traffic from inside the pod CIDR after source NAT: on k3s with flannel, from
  the ServiceLB pod, from `10.42.N.1` (`cni0`) or from `10.42.N.0` (`flannel.1`). Any
  Internet client could then pick its rate-limit key and the address the audit log and
  the session list record, by sending its own `X-Forwarded-For`. The install notes warn
  when `service.type` is not `ClusterIP` and a trusted list is set.

  **Check it** once the app is up (§B9). Run
  `curl -s -o /dev/null -D - https://<DOMAIN>/api/v1/currencies | grep -i x-ratelimit-remaining`
  twice from one network and once from another (a phone on mobile data will do). The
  second network must start again from the top. If both share one count, find the address
  the app records instead of the client's: the IP on **Active sessions**, or `ip` on the
  app's `Login rate limit exceeded` log lines. Then find out what owns it with
  `kubectl get pods -A -o wide | grep -wF <IP>` (no match on a pod: compare it with
  `kubectl get nodes -o wide`).

  - `kubectl -n <NAMESPACE> logs deploy/inventario | grep 'Forwarding headers ignored'`
    names each peer that sent forwarding headers without being in the list, in `ip`
    (without the port), and the headers it ignored, in `headers` (the first request of
    each peer, up to 16 peers per process). Any pod that reaches the app and sends those
    headers lands here too, and a peer in the list can name any client. Add an address,
    or its range, only after the `kubectl`
    lookup above shows it is the ingress controller pod, or the node it runs on with
    `hostNetwork: true` (on GKE Ingress, an address in the Google Front End ranges above).
  - If the recorded address is the controller pod and no warning names it, the
    controller is trusted but sent no `X-Forwarded-For` or `X-Real-IP`, or sent an entry
    that is not an IP address (`unknown`, an obfuscated name). The app then uses the peer
    and logs nothing. Fix the controller's forwarding-header settings;
    `externalTrafficPolicy` does not change this.
  - If the recorded address is a node, the ServiceLB pod or another address inside the
    cluster, the controller itself sees a NAT address instead of the client's: fix
    `externalTrafficPolicy` as above, and on k3s check `node-external-ip`.

#### Hostnames and tenants

The server resolves the tenant from the request `Host`. Three shapes, in
increasing order of setup:

- **One hostname, one tenant** — the default. Nothing to configure: every host is
  served the tenant marked default.
- **A subdomain per tenant** — put `INVENTARIO_RUN_TENANT_BASE_DOMAIN` in the
  runtime Secret (the chart loads it as env; there is no chart value for it, the
  same as the catch-all), and `acme.<domain>` resolves the tenant whose slug is
  `acme`. The ingress then needs a wildcard host and a wildcard certificate,
  which cert-manager issues over DNS-01 only. A host outside the domain is
  refused unless `INVENTARIO_RUN_TENANT_CATCH_ALL_SLUG` names a tenant to fall
  back to.
- **A tenant's own domain** — set the tenant's `domain`
  (`inventario tenants update <slug> --domain=inventory.acme.com`), point that
  name at the same ingress, and add it to `ingress.hosts` and `ingress.tls`.
  This works whether or not a base domain is configured. Where both are, a
  request arriving on the slug host is answered with a 302 to the tenant's own
  domain, keeping the path and query; the API keeps answering on both, so a
  client already pointed at the slug host is unaffected.

Links in the mail sent for a tenant point at the host that serves the tenant:
verification, password reset and sign-in links, group invites, reminders, the
weekly digest and the personal data export email.

- A tenant with its own domain gets that domain. The link takes the scheme of
  `app.publicUrl` and nothing else from it: no port and no path, the same host
  the 302 above sends a browser to.
- With a base domain, a tenant without its own domain gets its subdomain,
  `acme.<domain>`, with the scheme and the port of `app.publicUrl` and no path.
  The server ignores the port when it resolves a subdomain, so the subdomains
  answer on the port `app.publicUrl` names. When `app.publicUrl` already serves
  the tenant it is used as it is: the default tenant keeps an `app.publicUrl` on
  the base domain or on `www.<domain>`. The catch-all tenant does not: an
  `app.publicUrl` outside the base domain that reaches it only through the
  catch-all still gives it links on its subdomain. A slug that gives no
  subdomain serving the tenant keeps `app.publicUrl` and logs a warning: `www`
  on a tenant that is not the default one, because `www.<domain>` serves the
  default tenant, and a slug that is not a valid hostname label, such as one
  that starts or ends with a hyphen.
- Every other tenant gets its links on `app.publicUrl`.

The link host comes from the tenant row, the base domain and `app.publicUrl`
alone, never from the request, so a forged `Host` or `X-Forwarded-Host` cannot
change it. With `app.publicUrl` empty no tenant domain or subdomain is used
either. Links already sent keep the host they were built with, so after a slug
change the open invites, password reset and sign-in links of that tenant still
name the old subdomain. Clear a tenant's `domain`
(`inventario tenants update <slug> --domain=`) before its DNS moves or lapses:
sign-in, password reset and invite links carry tokens, and they keep going to
that name for as long as the column holds it.

The `domain` column is matched against the request host exactly, so it must be a
lowercase hostname with no scheme and no port — `inventory.acme.com`, not
`https://Inventory.Acme.com:443`. The CLI refuses anything else rather than
storing a tenant nobody can reach.

### B9. Install and verify

- [ ] Assemble your `values-prod.yaml` ([Appendix A](#appendix-a-worked-values-prodyaml-k3s))
  and create the runtime Secret ([Appendix B](#appendix-b-create-the-runtime-secret)).
- [ ] **Dry-run render** and eyeball it (no secrets are printed — they come from the
  existing Secret):

  ```bash
  helm template inventario ./helm/inventario -n <NAMESPACE> \
    -f values-prod.yaml --set image.tag=<VERSION> | less
  ```

- [ ] **Install / upgrade:**

  ```bash
  helm upgrade --install inventario ./helm/inventario \
    -n <NAMESPACE> --create-namespace \
    -f values-prod.yaml --set image.tag=<VERSION>
  ```

  The setup hook runs `bootstrap → migrate → init-data` (idempotent). It creates the
  default tenant + admin from `setupJob.initData.*`.
  > **ArgoCD users:** set `setupJob.argocdMode=true` instead, which moves migrations into
  > an init container coupled to the app image revision (sync-wave layout — see the chart
  > README → "ArgoCD-managed migrations").
- [ ] **Wait for rollout and health:**

  ```bash
  kubectl -n <NAMESPACE> rollout status deploy/inventario --timeout=10m
  kubectl -n <NAMESPACE> port-forward deploy/inventario 3333:3333 &
  curl -fsS localhost:3333/healthz   # process alive
  curl -fsS localhost:3333/readyz    # DB + Redis reachable
  ```

- [ ] **Log in** at `https://<DOMAIN>` with the `setupJob.initData.adminEmail` /
  admin password.
- [ ] **Create the back-office (platform-operator) account — manually in production.**
  Do **not** enable `backofficeUser` in prod (that writes a password into a Secret). Run
  the CLI inside the running pod, which already has the DB DSN in its env:

  ```bash
  kubectl -n <NAMESPACE> exec -it deploy/inventario -- \
    inventario backoffice bootstrap --email ops@example.com --name "Operations"
  kubectl -n <NAMESPACE> exec -it deploy/inventario -- \
    inventario backoffice mfa setup --email ops@example.com   # enroll TOTP
  ```

- [ ] **Confirm the unauthenticated seed endpoint stays off.** `POST /api/v1/seed` runs a
  privileged, RLS-bypassing seed (an anonymous caller could pollute your tenant and lock
  your main currency — #201). As of [#2039](https://github.com/denisvmedia/inventario/issues/2039)
  the route is **only mounted when `INVENTARIO_RUN_ENABLE_SEED_ENDPOINT=true`** (default
  `false`), so a production install that leaves the flag unset never exposes it — verify
  `curl -X POST https://<DOMAIN>/api/v1/seed` returns `404`.
- [ ] (Optional) **Defense-in-depth: also deny the path at the ingress.** No longer required
  now that the route is unmounted by default, but a belt-and-braces block keeps the path
  404 even if someone later flips the flag by mistake:

  ```yaml
  # ingress-nginx: add to the Inventario Ingress annotations
  nginx.ingress.kubernetes.io/server-snippet: |
    location = /api/v1/seed { return 404; }
  ```

  (Traefik: attach a middleware that blocks the `/api/v1/seed` path; GCE: an equivalent
  URL-map rule or an upstream WAF.)

### B10. Monitoring & alerting — required go-live gate

⚠️ **Do not call the deployment "done" until alerts fire to a real channel.** The chart
ships the scrape hooks, the alert rules and the dashboard, but they are all OFF by
default — a chart cannot know which monitoring stack you run — and Alertmanager routing
is yours to configure.

- [ ] **Deploy a monitoring stack** (Prometheus + Grafana + Alertmanager). The simplest
  universal path is `kube-prometheus-stack`:

  ```bash
  helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
  helm upgrade --install kps prometheus-community/kube-prometheus-stack \
    -n monitoring --create-namespace
  ```

  (GKE: Google Cloud Managed Service for Prometheus is an alternative. DOKS: the same
  Helm chart, or DO's monitoring add-on for node metrics.)
- [ ] **Turn the monitoring resources on in the Inventario release** (add to
  `values-prod.yaml`, then `helm upgrade`). Every block below renders only when the
  Prometheus Operator CRDs are present, so enabling them on a cluster without the
  operator is a no-op rather than a failed install. The `release:` label is how the
  operator decides which monitors and rules belong to it — set it to your
  kube-prometheus-stack release name:

  ```yaml
  metrics:
    serviceMonitor:              # scrapes the API
      enabled: true
      labels:
        release: kps
    podMonitor:                  # scrapes each worker pod (split mode)
      enabled: true
      labels:
        release: kps
    prometheusRule:              # recording rules + the three alerts
      enabled: true
      labels:
        release: kps
    grafanaDashboard:            # "Inventario / Overview" via the Grafana sidecar
      enabled: true
  ```

  In **combined mode** (`run all`) the ServiceMonitor covers everything and the
  PodMonitor renders nothing. In **split mode** you need both: the worker Service is
  headless, so a ServiceMonitor cannot reach its per-pod endpoints, and without the
  PodMonitor the installation-wide business gauges and the email-queue depth are never
  collected — the API target reports them as 0.

  The dashboard ConfigMap is picked up by Grafana's dashboard sidecar, which watches for
  the `grafana_dashboard: "1"` label. If your Grafana is configured with a different
  label, or restricts the sidecar to certain namespaces, adjust
  `metrics.grafanaDashboard.label` / `.labelValue` or set
  `grafana.sidecar.dashboards.searchNamespace` accordingly. No sidecar at all: import
  `helm/inventario/files/grafana-dashboards/inventario-overview.json` by hand.

- [ ] **Point Alertmanager at a real receiver** (email/Slack/PagerDuty) and confirm a
  test alert arrives. The chart ships the rules that fire — `InventarioTargetDown`
  (critical, 2m), `InventarioHighErrorRate` (5xx > 5% for 10m),
  `InventarioHighLatencyP95` (p95 > 1s for 10m) and, when `backup.enabled=true`,
  `InventarioBackupStale` and `InventarioBackupNeverRan` — but routing them is
  deployment-specific and is the step that actually makes monitoring useful. Thresholds
  are tunable under `metrics.prometheusRule.*`.

  `deploy/monitoring/alertmanager/alertmanager.yml` is a starting point rather than a
  blank page: it carries the routing and the inhibition and leaves only the receivers
  for you to fill. Copy it into your Alertmanager. It groups and inhibits on
  `namespace`, which the chart stamps on every alert, so it applies unchanged to a
  cluster running more than one release.

  Then confirm the path rather than assuming it. Post an alert straight into
  Alertmanager, skipping Prometheus — this tests the half that the rule unit tests
  cannot reach:

  ```bash
  kubectl -n monitoring port-forward svc/alertmanager-operated 9093:9093 &
  curl -s -XPOST http://localhost:9093/api/v2/alerts -H 'Content-Type: application/json' -d '[
    {"labels":{"alertname":"InventarioBackupNeverRan","namespace":"inventario","severity":"critical"},
     "annotations":{"summary":"delivery test, ignore"}}
  ]'
  ```

  It should reach the receiver within `group_wait`. If it does not, the failure is in
  routing or the receiver, not in the rules — `amtool config routes test
  alertname=InventarioBackupNeverRan severity=critical` tells you which.
- [ ] **Verify end to end**, not just that the resources exist:

  ```bash
  kubectl -n monitoring get prometheusrule,servicemonitor,podmonitor -l release=kps
  # Prometheus UI -> Status -> Targets: every inventario target must be UP
  # Prometheus UI -> Alerts: the three Inventario alerts must be listed (inactive)
  ```
- [ ] **Watch the public address from outside the cluster.** The in-cluster Prometheus
  goes down with the cluster and cannot see the ingress, DNS or the certificate. Point
  an external monitor (Upptime, UptimeRobot, Healthchecks.io or similar) at
  `https://<DOMAIN>/readyz`, and set `app.statusPageUrl` to its status page so the
  sign-in screens link to it. See
  [Self-hosting, "Monitoring your instance"](https://denisvmedia.github.io/inventario/edge/self-hosting/#monitoring-your-instance).
- [ ] ⚠️ **Protect `/metrics` with the bearer token and keep it off the public internet.**
  It exposes installation-wide aggregate gauges (tenant/user/commodity counts, storage
  bytes). Configure the token per **§B10a** below, scrape it only from the in-cluster
  Prometheus, and never route it through the public ingress.

### B10a. Metrics authentication — required security hardening (#2102)

⚠️ **`/metrics` (the probe port `:3334` of the API and of each worker) leaks installation-wide gauges**
(`inventario_tenants`, `inventario_users`, `inventario_commodities`,
`inventario_file_storage_bytes`). When no token is configured the endpoint is **open** and
the app logs a one-time startup warning. Gate it with a bearer token:

- [ ] **Generate a metrics token** (strong random, ≥ 32 bytes):

  ```bash
  openssl rand -hex 32   # → INVENTARIO_RUN_METRICS_TOKEN
  ```

- [ ] **Store it in the runtime Secret** (alongside `INVENTARIO_RUN_JWT_SECRET`,
  `INVENTARIO_RUN_FILE_SIGNING_KEY`, …) under the key `INVENTARIO_RUN_METRICS_TOKEN`
  (see Appendix B). The chart loads the whole Secret as env vars, so every workload
  (`run.all` / `run.apiserver` / workers) receives the token and enforces
  `Authorization: Bearer <token>` on `/metrics`, rejecting mismatches with HTTP 401.

- [ ] **Or set it inline** with `metrics.token` (mirrored into the chart-managed Secret as
  `INVENTARIO_RUN_METRICS_TOKEN`). Use the Secret key when `secrets.existingSecret` is set —
  `metrics.token` is ignored in that mode.

- [ ] **Wire the Prometheus Operator to send the token.** With
  `metrics.serviceMonitor.enabled=true` and a token configured (inline **or** the
  `INVENTARIO_RUN_METRICS_TOKEN` key in `secrets.existingSecret`), the chart automatically adds
  an `authorization` stanza to the ServiceMonitor pointing at the runtime Secret:

  ```yaml
  metrics:
    token: ""                  # leave empty when using secrets.existingSecret;
                               # supply INVENTARIO_RUN_METRICS_TOKEN in that Secret
    serviceMonitor:
      enabled: true
      labels:
        release: kps           # match your Prometheus Operator instance
  ```

  The Secret must live in the **same namespace** as the ServiceMonitor.

- [ ] **Vanilla (operator-less) Prometheus** discovers pods via
  `metrics.podAnnotations.enabled=true`, but pod annotations cannot carry a token — add the
  header in your scrape job's `scrape_config`:

  ```yaml
  authorization:
    type: Bearer
    credentials_file: /etc/prometheus/secrets/inventario-runtime/INVENTARIO_RUN_METRICS_TOKEN
  ```

- [ ] **Defense-in-depth: also block `/metrics` at the ingress controller.** The chart does
  NOT route it through its own ingress, but the default rule is `path: /` — block the path
  explicitly. ingress-nginx:
  `nginx.ingress.kubernetes.io/server-snippet: |` then `location = /metrics { return 401; }`.
  Traefik: attach a Middleware rejecting `/metrics`.

- [ ] **Verify** Prometheus scrapes successfully with the token — check the Prometheus UI
  `Targets` tab for the inventario ServiceMonitor endpoint showing **UP**, and confirm an
  unauthenticated `curl` to `/metrics` returns `401`.

### B10b. Disable the API docs UI in production (#2102)

- [ ] ⚠️ **Keep the interactive Swagger/OpenAPI docs off in production.** The chart defaults
  `app.enableApiDocs=false`, which sets `INVENTARIO_RUN_ENABLE_API_DOCS=false` and removes the
  `/swagger` UI so the full API surface is not advertised to anonymous callers. Leave it at
  the default for prod; only flip `app.enableApiDocs=true` on dev/preview overlays if you
  want the docs UI. Confirm `GET /swagger` returns 404 after deploy.

### B10c. Sentry error tracking — optional (#844, PR #2183)

Inventario can report panics + captured errors to [Sentry](https://sentry.io). **OFF by
default**: with no DSN the app logs `Sentry disabled (SENTRY_DSN not set)` and every capture
path is a no-op. Wire it only if you run a Sentry project.

⚠️ **Bare env names — the one divergence from every other setting.** The three Sentry vars are
read by the app via `cleanenv.ReadEnv` with **no prefix**, so they are the **bare** names
`SENTRY_DSN` / `SENTRY_ENVIRONMENT` / `SENTRY_TRACES_SAMPLE_RATE` — **NOT** under the
`INVENTARIO_RUN_` prefix that wraps every other `run` setting. The chart emits them verbatim
(like `AWS_*` / `TZ`). Do not add a prefix.

- [ ] **Enable it** by setting the DSN. The DSN is a **credential** → it goes in the Secret
  (or `secrets.existingSecret`) under the **bare key `SENTRY_DSN`**, never the ConfigMap.
  Inline alternative: `--set-string sentry.dsn='https://<public-key>@<host>/<project-id>'`
  (the chart then renders the `SENTRY_DSN` Secret key only because the value is non-empty —
  an empty DSN renders no key, so Sentry stays disabled and no empty credential is created).
- [ ] **Tag the environment** with `sentry.environment=production` (bare `SENTRY_ENVIRONMENT`,
  ConfigMap, emitted only when set).
- [ ] **(Optional) tune tracing** with `sentry.tracesSampleRate` (bare
  `SENTRY_TRACES_SAMPLE_RATE`, ConfigMap, default `0.2`; `0` disables tracing).
- [ ] Both the apiserver and worker Deployments load the shared ConfigMap + Secret, so all
  pods pick up Sentry automatically. Confirm a deliberate test error surfaces in the Sentry
  project, or check pod logs for `Sentry error tracking enabled` instead of the disabled
  message.

### B11. Backups & disaster recovery

Use independent layers — at least the first two are required:

- [ ] **PostgreSQL (logical)**: enable automated backups (managed snapshots, CloudNativePG
  scheduled backups, or a `pg_dump` CronJob). This is your primary data backup. If your
  database tier has no backup story you can name, the chart ships one: `backup.enabled=true`
  runs a nightly `pg_dump`, verifies it, and prunes past `backup.retentionDays`
  (see [helm/inventario/README.md](helm/inventario/README.md#database-backups-opt-in)).
  Leave it off next to a managed provider's snapshots — a second copy of the same data is
  a second thing to watch.
- [ ] **Run the restore drill before go-live.** A backup you have never restored is a
  hypothesis. The procedure — restore into a scratch namespace, bring the schema forward,
  and check the four things that can each pass while the next fails — is in
  [devdocs/disaster-recovery.md](devdocs/disaster-recovery.md), along with the RPO/RTO
  defaults, what to do on the day, and why the alert to wire is on backup *age* rather
  than job failure. `probes/backup.sh` restores a dump into a scratch database and diffs
  its schema and data against the live one; see
  [devdocs/alpha-exit-probes.md](devdocs/alpha-exit-probes.md#probe-2-backup).
- [ ] **Object storage (R2)**: enable bucket versioning / lifecycle rules so uploaded files
  survive accidental deletion/overwrite.
- [ ] **Cluster-level (Velero)**: for whole-namespace disaster recovery — Kubernetes
  resource manifests **and** PersistentVolume data — install [Velero](https://velero.io)
  with an object-store backup location (S3, **Cloudflare R2**, GCS, or DO Spaces) and a
  scheduled backup of `<NAMESPACE>`. This is the layer that rebuilds the entire release
  (PVCs, Secrets, ConfigMaps, workloads) after a node or cluster loss, complementing the
  Postgres logical backup and R2 versioning above. ⚠️ R2: set `checksumAlgorithm: ""` on the
  `BackupStorageLocation` (Velero/kopia's S3 path otherwise trips R2's checksum handling).
  ⚠️ **Set a stable repository encryption key** (the kopia password, e.g.
  `velero install --secret-file ...` / a pre-created `velero-repo-credentials` Secret) and
  store it in your secrets manager. If you let Velero auto-generate it, the password lives
  only in an in-cluster Secret — a from-scratch restore on a fresh cluster then **cannot
  decrypt** the backups, defeating the purpose. Always test `velero restore` into a scratch
  namespace before relying on it.
  > Per-distro note: managed Postgres + managed object storage already cover most DR, so
  > Velero matters most when you self-host the data tier in-cluster (e.g. CloudNativePG +
  > MinIO on PVCs). On GKE/DOKS you can lean on Cloud SQL / DO Managed DB snapshots instead.
- [ ] **App-level backups (optional)**: the signed `.inb` backup/export feature (#534) lets
  an operator export the full dataset. A backup imports only under the key that signed
  it: keep `INVENTARIO_RUN_BACKUP_SIGNING_KEY` in the runtime Secret (Appendix B), or
  `secrets.backupSigningKey`, stable, and store a copy next to the backups.

### B12. Post-go-live smoke test

Before inviting users to a private alpha, also run the six exit probes in
[devdocs/alpha-exit-probes.md](devdocs/alpha-exit-probes.md). They script most of this
list and print measured results.

- [ ] Register or log in; create an item.
- [ ] Confirm two networks get separate rate-limit counts (the check at the end of §B8).
- [ ] Upload a file/photo → confirm it lands in R2 (and renders back).
- [ ] Run an AI scan (Anthropic) on the add-item form.
- [ ] Trigger a password reset → confirm the email arrives via SMTP2GO.
- [ ] Confirm the Grafana dashboard shows live traffic and a test alert routes to your
  channel.

---

## Appendix A — Worked `values-prod.yaml` (k3s)

External Postgres + Cloudflare R2 + SMTP2GO + Anthropic + in-cluster Redis, combined
mode, no uploads PVC. Sensitive values come from the existing Secret in Appendix B; this
file holds only non-secret configuration.

```yaml
image:
  repository: ghcr.io/denisvmedia/inventario
  # tag defaults to the chart's appVersion; override only to deploy something else

run:
  all:
    enabled: true
    replicaCount: 1            # R2 storage allows >1 if you want HA

app:
  addr: ":3333"
  publicUrl: "https://inventario.example.com"
  uploadLocation: "s3://inventario-prod?prefix=uploads/&region=auto&endpoint=https://<R2_ACCOUNT_ID>.r2.cloudflarestorage.com"
  allowedOrigins: ""           # SPA is same-origin; leave empty to deny cross-origin
  trustedProxies: "10.42.0.0/16" # k3s pod network, where Traefik runs; keep service.type
                               # ClusterIP (the default) with it, see §B8
  enableApiDocs: false         # keep /swagger off in prod (chart default; shown for clarity)

email:
  provider: smtp2go
  from: "no-reply@example.com"
  # API key → Secret key INVENTARIO_RUN_SMTP2GO_API_KEY (Appendix B).

aivision:
  provider: anthropic
  anthropicModel: claude-sonnet-4-6
  publicScanEnabled: false     # set true only to enable the unauthenticated landing CTA

demo:
  redis:
    enabled: true              # in-cluster Redis; wires all 5 Redis URLs

persistence:
  enabled: false               # uploads live in R2, not a PVC

ingress:
  enabled: true
  className: traefik
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt-prod
  hosts:
    - host: inventario.example.com
      paths:
        - path: /
          pathType: Prefix
  tls:
    - secretName: inventario-tls
      hosts:
        - inventario.example.com

secrets:
  existingSecret: inventario-runtime

setupJob:
  initData:
    defaultTenantName: "My Organization"
    defaultTenantSlug: "main"
    adminEmail: "admin@example.com"
    adminName: "Administrator"
    # adminPassword comes from the Secret key SETUP_ADMIN_PASSWORD

metrics:
  # token: ""                  # leave empty here; INVENTARIO_RUN_METRICS_TOKEN comes
                               # from the runtime Secret (Appendix B). See §B10a.
  serviceMonitor:
    enabled: true              # turn on once kube-prometheus-stack is installed
    labels:
      release: kps
  podAnnotations:
    enabled: true

sentry:
  # dsn: ""                    # leave empty to keep Sentry OFF; or set the BARE
                               # SENTRY_DSN key in the runtime Secret (Appendix B).
                               # See §B10c. ⚠️ BARE name — no INVENTARIO_RUN_ prefix.
  environment: production      # bare SENTRY_ENVIRONMENT (ConfigMap)
  tracesSampleRate: "0.2"      # bare SENTRY_TRACES_SAMPLE_RATE (ConfigMap)
```

## Appendix B — Create the runtime Secret

The chart loads this whole Secret as environment variables, so any key here becomes a
runtime env var. Generate the signing keys with `openssl rand -hex 32`.

```bash
kubectl create namespace inventario   # if not already created

kubectl -n inventario create secret generic inventario-runtime \
  --from-literal=INVENTARIO_DB_DSN='postgres://inventario:PASS@PGHOST:5432/inventario?sslmode=require' \
  --from-literal=MIGRATOR_DB_DSN='postgres://inventario_migrator:PASS@PGHOST:5432/inventario?sslmode=require' \
  --from-literal=INVENTARIO_RUN_JWT_SECRET='<openssl rand -hex 32>' \
  --from-literal=INVENTARIO_RUN_FILE_SIGNING_KEY='<openssl rand -hex 32>' \
  --from-literal=INVENTARIO_RUN_BACKUP_SIGNING_KEY='<openssl rand -hex 32>' \
  --from-literal=INVENTARIO_RUN_METRICS_TOKEN='<openssl rand -hex 32>' \
  --from-literal=SETUP_ADMIN_PASSWORD='<initial admin password>' \
  --from-literal=INVENTARIO_RUN_SMTP2GO_API_KEY='<smtp2go api key>' \
  --from-literal=INVENTARIO_RUN_AI_VISION_ANTHROPIC_API_KEY='<anthropic api key>' \
  --from-literal=AWS_ACCESS_KEY_ID='<r2 access key id>' \
  --from-literal=AWS_SECRET_ACCESS_KEY='<r2 secret access key>'
  # If R2 uploads fail with HTTP 501, add:
  #   --from-literal=AWS_REQUEST_CHECKSUM_CALCULATION='when_required' \
  #   --from-literal=AWS_RESPONSE_CHECKSUM_VALIDATION='when_required'
  # To enable Sentry (§B10c), add the BARE-named key (NO INVENTARIO_RUN_ prefix):
  #   --from-literal=SENTRY_DSN='https://<public-key>@<host>/<project-id>' \
```

If your Postgres roles are created out-of-band, also add `SETUP_SUPERUSER_DSN` (or set
`setupJob.bootstrap.enabled=false`). Turning bootstrap off also skips the
`CREATE EXTENSION` it would have run, so `pg_trgm` becomes your responsibility too — see the provisioning checklist above. For production, prefer a secrets manager
(sops / sealed-secrets / external-secrets) over a raw `kubectl create secret`.

## Appendix C — Upgrades

- [ ] Cut a new release (Part A) → new immutable tag `vX.Y.(Z+1)`.
- [ ] `helm upgrade --install inventario ./helm/inventario -n <NAMESPACE> -f values-prod.yaml --set image.tag=vX.Y.Z`.
- [ ] **Look at the pending migrations before you upgrade.** Helm hooks do not render in
  `helm diff`, so a diff will not tell you a release carries schema changes. Ask the new
  image directly:

  ```bash
  kubectl -n <NAMESPACE> run migrate-preview --rm -it --restart=Never \
    --image=ghcr.io/denisvmedia/inventario:vX.Y.Z \
    --env=INVENTARIO_DB_DSN="$MIGRATOR_DSN" -- inventario db status
  ```

  The same pod with `inventario db migrate up --dry-run` runs the checks `migrate up`
  makes before it applies anything: that the extensions the migrations need are
  installed, that no two tenants share a domain, and that no file still keeps its
  attachment in the columns of `files` that v0.3.0 moves it out of. Each failure names
  what to fix. It refuses what the real run refuses too, with the same exit status: a
  migration left dirty (3), and a gap in the applied migrations, an applied migration
  whose file changed, one the image has no file for that is older than the image's
  newest migration, and a pending migration older than the newest applied one (4).
  Applied migrations
  the image has no file for that are all newer than its own, what a newer release
  leaves, it accepts with a warning, as the real run does (Appendix D). It writes
  nothing and logs the statements it would run.

- [ ] The setup hook re-runs migrations idempotently. ⚠️ **Migrations must be
  backward-compatible** (expand-contract): during the rolling update, old-image pods
  serve traffic against the newly migrated schema. This holds in `argocdMode` too — it
  shortens the window, it does not remove it. See the chart README, "Database
  migrations". The same rule is what lets you go back to the previous release after the
  migrations ran (Appendix D).
  An old pod keeps working when the migration adds a table, an index, or a
  column that is nullable or has a default: it ignores columns it does not know, and its
  inserts name their columns, so the database fills in the default. It fails when the
  migration drops or renames a table it uses or a column its models map or its queries
  name, changes a column's type, adds a `NOT NULL` column without a default, or adds a
  constraint its writes break. Spread those across releases. Releases from v0.4.1 on keep
  each query prepared on the database connection that ran it, and PostgreSQL refuses to
  run a prepared query whose result columns changed. These releases name the columns of
  every query, so a column the migration adds, or drops while the old release neither
  maps it nor names it in a query, changes no result, and the old pods keep working. A
  changed length, precision or collation counts as a changed type here: widening a
  `VARCHAR(n)` or a `DECIMAL(p,s)` column fails each of the old pods' prepared queries
  that read it, once per connection, as described for v0.3.0 below. A v0.4.0 pod keeps
  no query prepared, so it survives added and dropped columns and changed lengths too,
  except that a query it runs outside a transaction fails when the migration commits
  between the two round trips of that query; that is rare, and it fails one request per
  race. v0.3.0 and earlier pods
  prepare queries that select `*` or return `*`, and any column the migration adds or
  drops changes their results.
  PostgreSQL refuses each of these prepared statements once after the change
  (`cached plan must not change result type`, SQLSTATE 0A000), and the driver prepares it
  again for the next request. So right after such a migration a v0.3.0 pod can fail a
  few requests, at most once per statement and connection, and then recovers; no stored
  data is lost. v0.2.x pods do not ignore unknown columns; see "Upgrading from v0.2.x"
  below.
  The repository's `Migrations Lint` check refuses a table or column rename and an
  in-place column type change, including a longer `VARCHAR(n)`, a new `DECIMAL(p,s)`
  precision and a new collation, unless `go/schema/migrations/_sqldata/.ptah-lint.yaml`
  lists the migration as an exception; the pull request that adds one also takes the
  `breaks-previous-release` label and an `### Operators` changelog entry, which says what
  the old pods do during the upgrade and whether going back needs the backup restored.
- [ ] A failed migration fails the setup Job, and `--wait --wait-for-jobs` fails with it,
  so the Deployment is never touched and the old release keeps serving. Read the Job logs,
  fix forward, re-run. Do not roll the schema back in production — see Appendix D.
  A migration runs in one transaction, so a failed one rolls back and leaves the schema
  as it was, but its row stays in `schema_migrations` as dirty: the attempt exits with
  status 1, and the Job's next attempt stops with status 3 instead of running it again.
  An error in the migration or the data, such as a unique index over duplicate rows or a
  statement that reaches the migration's `statement_timeout`, fails the same way on
  every attempt; the chart README ("When a migration fails") says how to clear the row
  once the cause is fixed. The exception is a conflict with another session: a deadlock,
  a serialization failure, or a lock the migration waited for longer than its
  `lock_timeout`. Then `migrate up` removes the row, logs a warning that says so, and
  exits with status 1, so the Job's next attempt (`dbRetry.attempts`,
  `dbRetry.intervalSeconds`) runs the migration again. While a lock holder stays, every
  attempt waits up to the `lock_timeout` and the serving release's queries on that table
  wait behind it; ending the holder, or the Job, stops it. A migration that runs without a
  transaction (its file starts with `-- +ptah no_transaction` or `-- atlas:txmode none`)
  keeps its row on any failure.
- [ ] **Upgrade release by release.** Do not skip a release on the way to a later one: a
  release can finish moving data that the next one deletes. From v0.2.x, upgrade to
  v0.3.x first and follow "Upgrading from v0.2.x" below; from v0.3.x, follow
  "Upgrading from v0.3.x".
- [ ] Watch the rollout and the Grafana dashboard for error-rate / latency regressions.

### Upgrading from v0.2.x

v0.3.0 is the release after v0.2.2. Its upgrade applies 30 migrations, and v0.2.x pods
cannot run against the result. The `### Operators` part of the 0.3.0 section in
[CHANGELOG.md](CHANGELOG.md) has the details behind each step.

Before `helm upgrade`:

- [ ] **Take a database backup** (§B11) and keep it until the upgrade has settled.
  Rolling the image back to v0.2.x after the migrations ran is not supported; this backup
  is the way back (Appendix D).
- [ ] **Check the database URLs.** v0.3.0 refuses a `postgres://` or `postgresql://` DSN
  with an `@` after the host, in the path, the query or the fragment, before it connects
  or logs anything, so the setup Job, the `migrate` init container or the app pod that
  was given it fails to start. This covers `secrets.dbDsn` and `secrets.migratorDbDsn`
  (`INVENTARIO_DB_DSN` and `MIGRATOR_DB_DSN` in `secrets.existingSecret`) and the superuser
  DSN of `setupJob.bootstrap`. Such a DSN usually comes from a `/`, `?` or `#` in the
  password, which ends the host part early, so it did not connect on v0.2.x either:
  percent-encode those characters as `%2F`, `%3F` and `%23`. Encoding only the `@` does
  not fix it. A DSN that works on v0.2.x is refused only when its database name or a
  query value holds a literal `@`; write it as `%40`.
- [ ] **Check that no two tenants share a domain.** The upgrade makes `tenants.domain`
  unique, and `migrate up` stops before it applies anything when two tenants share one.
  `inventario db migrate up --dry-run` with the new image (see "Look at the pending
  migrations" above) names each shared domain. Leave each domain with one tenant, with
  `inventario tenants update <slug> --domain=<domain>` (`--domain=` removes it).
- [ ] **Decide how long to keep finished currency migrations.** The currency migration
  worker now deletes completed and failed currency migrations, with their per-item audit
  rows, 90 days after they ended, and its first check after the upgrade deletes the older
  ones. To keep them longer, set `INVENTARIO_RUN_CURRENCY_MIGRATION_RETENTION` (for
  example `8760h`) before the upgrade. The chart has no value for it: put it in a
  ConfigMap or Secret and name that in `extraEnvFrom`.
- [ ] **Subscription plans are hidden by default.** Set `features.plans=true` to keep the
  plan badge, the Upgrade links, the `/plans` page and the plan on the admin tenant pages.
  No plan limit is enforced either way.
- [ ] **Scale the Deployments to zero.** v0.2.x refuses a row that has a column it does
  not know, and v0.3.0 adds columns to items, files, groups and other tables. v0.3.0 also
  stores an unknown price as NULL, and v0.2.x cannot read one. The chart rolls pods over
  one at a time (`maxUnavailable: 0`, `maxSurge: 1`), so old and new pods overlap. While
  they do, an old pod fails every request that reads a table the migration added a column
  to, it fails on every item the new pods' startup backfill has given an unknown price,
  and an old pod that saves an item writes 0 into a price the backfill has already
  cleared, which the new version then shows as a known zero. Avoid the overlap: scale the
  chart's Deployments to zero, then run `helm upgrade`:

  ```bash
  kubectl -n <NAMESPACE> scale deploy -l app.kubernetes.io/instance=inventario --replicas=0
  ```

  If a few minutes of errors on item, file and group pages are acceptable, a plain
  rolling upgrade works too, but an item saved on an old pod during the rollout may keep
  a zero price that should be unknown.

After `helm upgrade`:

- [ ] **Let the file link move finish, and stay on v0.3.x until it has.** v0.2.x keeps a
  file's attachment in the `linked_entity_type`, `linked_entity_id` and
  `linked_entity_meta` columns of `files`. Every v0.3.x pod moves these to the new
  `file_links` table when it starts and logs `legacy file links moved` with the number of
  files. v0.4.0 drops the old columns, and its `migrate up` refuses to run while a file
  still has a value in them (see "Upgrading from v0.3.x"). The move has finished when this
  returns 0. Run it as the migration role (the `MIGRATOR_DB_DSN` user, which owns the
  tables): the application role sees only the rows of its own tenant and group, so it can
  return 0 while other tenants still have links to move.

  ```sql
  SELECT count(*) FROM files WHERE COALESCE(linked_entity_type, '') <> '';
  ```

- [ ] **Expect a slower first start.** Before it answers its probes, each pod moves the
  file links and rewrites the prices that v0.2.x stored as zero for "not entered", each
  pass for up to two minutes before it goes on in the background. On a small database
  this takes seconds. On a large one the liveness probe (10 s initial delay, three
  failures 15 s apart) can restart a pod before it listens; each pass goes on where the
  last one stopped, so the pods settle, and raising
  `run.<role>.livenessProbe.initialDelaySeconds` for this upgrade avoids the restarts. Asset
  IDs, the item types of existing groups, file checksums and upright thumbnails of
  portrait photos are filled in the background by the worker groups.
- [ ] **Clear the failed jobs from before the upgrade.** The new
  `inventario_jobs_dead_letter_depth` gauge counts them from its first collection, so an
  alert on a depth above zero fires on day one. After a `--dry-run`, discard them with
  `inventario jobs failed discard --failed-before <the upgrade date>`.
- [ ] **Exports, imports and restores that were stuck in progress before the upgrade**
  fail or run again once their job is a day old: a run v0.2.x started has no heartbeat.
  See §10 of `devdocs/admin-runbook.md`.
- [ ] **Bucket lifecycle rules.** New profile photos are stored under
  `t/<tenant>/avatars/<user>/` instead of `avatars/<user>/`; a rule that matches
  `avatars/` needs the new prefix too.
- [ ] **Purge the logs that hold secrets, and rotate what they hold.** Every release
  before v0.3.0 wrote secrets to its logs in these cases:
  - `inventario db migrate up` printed the database DSN, password included, on every
    run. With the chart that is the `migrate` init container of the setup Job, or of the
    app pods when the migrations run in the pod. Rotate the password of the DSN it ran
    with: `secrets.migratorDbDsn`, or `secrets.dbDsn` without one.
  - A database DSN or a Redis URL that did not parse put its password, or part of it,
    into the error, the log line or the panic that reported it. A `/`, `?` or `#` in the
    password made that likely. Rotate those passwords too.
  - The API logged the `sig` of refused signed URLs, and up to 200 bytes of a request
    body refused for a tenant field, which can hold a user's password.

  Purge those logs or restrict who can read them. The Security part of the 0.3.0
  section in [CHANGELOG.md](CHANGELOG.md) lists the exact cases.

### Upgrading from v0.3.x

v0.4.0 follows v0.3.0. Its upgrade applies one migration, which drops the
`linked_entity_type`, `linked_entity_id` and `linked_entity_meta` columns of `files`, with
their indexes. v0.2.x kept each file's attachment in them, and v0.3.0 moves these
attachments to the `file_links` table when it starts. Upgrade to v0.4.0 only from a
v0.3.0 that has finished the move; from v0.2.x, upgrade to v0.3.0 first ("Upgrading from
v0.2.x" above). The `### Operators` part of the 0.4.0 section in
[CHANGELOG.md](CHANGELOG.md) has the details behind each step.

Before `helm upgrade`:

- [ ] **Take a database backup** (§B11) and keep it until the upgrade has settled. Once
  the migration has run, going back to v0.3.0 needs it: v0.3.0's `migrate up` refuses a
  database that records a migration it has no file for (Appendix D).
- [ ] **Check that v0.3.0 has moved every file attachment.** Run this as the migration
  role (the `MIGRATOR_DB_DSN` user, which owns the tables and sees every row; the
  application role sees only its own tenant's rows). It must return 0:

  ```sql
  SELECT count(*) FROM files WHERE COALESCE(linked_entity_type, '') <> '';
  ```

  If it does not, let v0.3.0 run until it does. Each v0.3.0 pod runs the move when it
  starts, and retries it every minute after a failure (`legacy file link move failed` in
  its log). Only the count says the move is done: a pod that finds nothing to move logs
  nothing. `inventario db migrate up --dry-run` with the new image (see "Look at the
  pending migrations" above) makes the same check.
- [ ] **Know what a refusal looks like.** `inventario db migrate up` refuses to run while
  the query returns more than 0, the dry run included, and says how many files it found.
  It fails like any other migration (chart README, "When a migration fails"): the
  `migrate` container retries `dbRetry.attempts` times (60 by default), then gives up,
  and nothing has been migrated. With the migration in the setup Job, the Job fails and
  `helm upgrade --wait --wait-for-jobs` fails with it, so the Deployment is never
  touched. With the migration in the pod (`migrateInInitContainer=true` or
  `argocdMode`), the new pod's init container fails, the rollout stalls at
  `progressDeadlineSeconds`, and the old pods keep serving.
- [ ] **Set the trusted proxies.** Behind an ingress or another reverse proxy, set
  `app.trustedProxies` (`--trusted-proxies`, `INVENTARIO_RUN_TRUSTED_PROXIES`) to the
  proxy's addresses, for example `10.42.0.0/16` on k3s with Traefik; §B8 has the values
  for each controller and a check. v0.4.0 reads `X-Forwarded-For`, `X-Real-IP`,
  `X-Forwarded-Proto` and `X-Forwarded-Host` only from these peers, and the client
  address it resolves keys every per-address rate limit and is the address the audit
  log, the session list and the sign-in history record. Left empty, all users share the
  controller's sign-in budget of 5 per 15 minutes, as on v0.3.0, and the records show the
  controller's address where v0.3.0 recorded whatever a client wrote into
  `X-Forwarded-For`. Only `X-Forwarded-Proto: https` is still read from any peer then.
  A list that is set must cover the proxy that terminates TLS, or the auth cookies lose
  `Secure` and HSTS is not sent. When it covers the pod CIDR, keep `service.type`
  `ClusterIP`. Rate limits now count an IPv6 client by its /64 network, so devices on
  one home or office network share them; the records keep the full address.
- [ ] **Re-check `app.globalRateTrustedProxies`** (`--global-rate-trusted-proxies`,
  `INVENTARIO_RUN_GLOBAL_RATE_TRUSTED_PROXIES`) if you set it for v0.3.0. It is the older
  name of `app.trustedProxies`, and the two lists are merged. In v0.3.0 it decided only
  the global and API token limits; it now decides the sign-in, refresh, registration and
  photo scan limits and the recorded address too. A wide list chosen for the global
  limit alone, such as `10.0.0.0/8` or `0.0.0.0/0`, lets any client inside it pick its
  sign-in rate-limit key and its recorded address. Narrow it to the proxy's range.
- [ ] **Connect to PostgreSQL directly or through a session-mode pooler.** v0.4.0 keeps
  no statement prepared: PostgreSQL describes each statement and then runs it, in two
  round trips that must reach the same backend. PgBouncer in transaction mode can switch
  backends between them and breaks the statements that run outside a transaction. If
  `secrets.dbDsn` (`INVENTARIO_DB_DSN`) goes through such a pooler, point it at
  PostgreSQL or switch the pooler to session mode before the upgrade.
- [ ] **Check the tenant domains.** Mail sent for a tenant with its own domain now links
  to that domain, with the scheme of `app.publicUrl` (`--public-url`) and no port or
  path: email verification, password reset, sign-in links, group invites, reminders,
  the weekly digest and the data export email. With `INVENTARIO_RUN_TENANT_BASE_DOMAIN`
  set, a tenant without a domain now links to its subdomain, with the scheme and port of
  `app.publicUrl`; the wildcard host and certificate that the subdomains need already
  cover it. Any other tenant without a domain keeps its links on `app.publicUrl`, and
  without `app.publicUrl` no tenant domain or subdomain is used.
  `inventario tenants list` shows the domains. Each one must reach this installation
  over the scheme of `app.publicUrl`, with a valid certificate for `https`. Fix or
  remove a domain that does not, with `inventario tenants update <slug> --domain=<domain>`
  (`--domain=` removes it).
- [ ] **Scripts that call `inventario db migrate down`.** The command is removed. It never
  ran a down migration: on v0.3.0 it always failed. What changes is that
  `inventario db migrate` with a subcommand it does not have now fails, where v0.3.0
  printed the help and exited 0.

The rollout needs no scale to zero. v0.3.0 pods do not name the dropped columns in their
writes, so they keep serving until they are replaced. Like any change to a table's columns,
the drop makes PostgreSQL refuse each `files` query a v0.3.0 pod has prepared, once per
database connection (see "Migrations must be backward-compatible" above): right after the
migration each v0.3.0 pod can fail a few file requests, then recovers, and no stored data
is lost. If those errors are not acceptable, scale the Deployments to zero first, as for
v0.2.x. A v0.3.0 pod that starts after the migration logs `legacy file link move failed`
every minute until it is replaced; that is expected. v0.4.0 pods neither run the move nor
log `legacy file links moved`.

After `helm upgrade`:

- [ ] **Expect database latency to step up.** Most statements take one more round trip to
  PostgreSQL, and PostgreSQL plans each one when it runs.
  `inventario_db_query_duration_seconds` times both round trips, so it rises by about one
  round trip per statement once the new pods serve traffic. Move latency alerts that sit
  close to the v0.3.0 values.
- [ ] **Shutdown closes the database connections.** At exit the server refuses new
  statements and waits up to 5 seconds for the running ones and the open transactions.
  Work still running then, such as the status write of an export, import or restore, or
  a thumbnail job, may log `sql: database is closed`. A process that still has a
  transaction open after 5 seconds exits anyway and logs
  `Database connections still in use at exit; exiting without waiting for them`. A
  tenant deletion started from the back office that a shutdown interrupts must be sent
  again, as before. `run all` and `run workers` also
  no longer wait up to 30 seconds for a batch of thumbnail jobs before they stop.
- [ ] **Background repairs.** The `housekeeping` worker group of `inventario run workers`
  now runs the file-size backfill that only `inventario run all` ran, so a deployment
  with separate API and worker processes records the size of exports stored with size
  0, and their groups' storage usage goes up. The thumbnail worker's cleanup settles
  thumbnail jobs that a stopped or crashed process left in progress, once they have been
  in progress for twice `--detached-thumbnail-job-timeout` (4 minutes by default): it
  frees the job's concurrency slot, counts the run as a failed attempt and puts the job
  back in the queue, or fails it after its third attempt. A run that reaches the timeout
  records its failed attempt and frees its slot itself.

## Appendix D — Rollback

What going back needs depends on which release you go back to, how many releases back it
is, and whether a migration added after it ran, fully or in part. "The first upgrade you
are reversing" below is the upgrade from the release you go back to onto the next one.

From v0.4.0 on, `inventario db migrate up` accepts a database a newer release migrated.
When every migration of its own is applied, and every migration the database records that
it does not have is newer than all of its own, it logs a warning (`schema_migrations
records migrations newer than the binary's embedded migrations`), applies nothing and
exits 0. The setup Job and the `migrate` init container succeed, and the release runs on
the newer schema. That is safe because of the expand-contract rule in Appendix C
("Migrations must be backward-compatible"): each release's migrations must keep working
with the previous release's code.

The rule has limits, and `migrate up` checks none of them:

- It covers the previous release only. `migrate up` accepts a database two or more
  releases ahead just the same, since it cannot tell one release back from two, but no
  rule keeps the older code working against that schema. Going back two releases or more
  needs the restore of the backup taken before the first upgrade you are reversing.
- A release can break the rule when keeping the previous release working costs too much.
  Its migrations then do something the previous release cannot run against: drop or
  rename a column or table the previous release still reads or writes, add a `NOT NULL`
  column without a default, add a `CHECK`, foreign key or unique constraint the previous
  release's writes can break, or change a row security policy or SQL function the
  previous release relies on. A drop of something the previous release no longer uses
  does not count. Such a release says so in the `### Operators` part of its section in
  [CHANGELOG.md](CHANGELOG.md), and going back from it after its migrations ran needs the
  restore. Read the Operators notes of the release you are leaving before you go back
  without a restore.
- It covers the schema, not the data. Rows the newer release wrote can hold values the
  previous release does not know, such as a new status or type, and the previous release
  can fail on those rows or show them wrongly. A release that writes such values says so
  in its Operators notes too.

v0.3.0 and earlier do not accept such a database. Their `inventario db migrate up`
refuses a database that records a migration they have no file for: `migration <version>
is recorded as applied and this directory has no file for it`.

A migration that ran leaves its row in `schema_migrations`. An upgrade refused before any
migration ran (by a preflight check, such as the legacy file link check or a missing
extension) leaves none, and neither does a migration whose transaction rolled back on a
deadlock, a serialization failure or a lock timeout. A migration whose transaction rolled
back on any other error, and on v0.4.0 and earlier on every error, keeps its row in state
`failed`, and every release refuses it as dirty (chart README, "When a migration fails",
says how to clear it). To tell whether a migration added after the release you go back to
ran, list the migrations added between that release (`<TARGET_TAG>`) and the one you
upgraded to last (`<CURRENT_TAG>`). Across several releases this covers each of them, not
only the bad one. The number a file name starts with is its version:

```bash
git diff --name-only --diff-filter=A <TARGET_TAG> <CURRENT_TAG> -- go/schema/migrations/_sqldata/
```

Then look for those versions in the database, with the migration DSN:

```bash
psql "$MIGRATOR_DSN" -c "SELECT version, description, state FROM schema_migrations WHERE version IN (<NEW_VERSIONS>)"
```

A row in any state means a migration ran: `applied` fully, any other state in part. The
exception is the `failed` row of a migration whose transaction rolled back: `applied` is
0, `error_stmt` names the statement that failed, and the migration's file has no
`-- +ptah no_transaction` or `-- atlas:txmode none` directive. Nothing of that migration
ran. If you have already tried to go back to v0.3.0 or earlier, its refusal names a
migration that ran.

- [ ] **Going back one release, to v0.4.0 or a later one.** Go
  back without a restore, whether a migration of the bad release ran or not, unless the
  bad release's Operators notes say that going back needs the restore:
  `helm rollback inventario <PREVIOUS_REVISION> -n <NAMESPACE>`
  (`helm history inventario -n <NAMESPACE>` to find it), or re-pin the previous image tag
  and `helm upgrade`. Restoring the backup here would discard every write accepted since
  it was taken. The exception is a migration of the bad release that stopped partway, a
  row in a state other than `applied`: every release refuses that database as dirty, the
  previous one included, and `inventario db migrate up` exits with status 3. Reconcile
  the schema and the revision row by hand (chart README, "When a migration fails"), or
  restore the backup taken before the upgrade.
- [ ] ⚠️ **Going back two releases or more, or from a release whose Operators notes say
  going back needs the restore, once a migration of a release you leave ran.** Restore
  the Postgres backup taken before the first upgrade you are reversing, then deploy the
  release.
  `inventario db migrate up` does not stop you: it accepts the database with the same
  warning.
- [ ] **Going back to v0.3.0 or earlier, and no migration added after it ran** (no row,
  or the releases since added none). Go back without a restore, as above.
- [ ] ⚠️ **Going back to v0.3.0 or earlier after a migration added after it ran, fully
  or in part, in the bad release or in any release between.** Restore the Postgres
  backup taken before the first upgrade you are reversing, then deploy the release you
  go back to. An upgrade that ran no migration needs no undoing, so the backup taken
  before the first upgrade that ran one of those migrations is enough. Going back
  without the restore does not work: that release's `inventario db migrate up` refuses
  the database. A re-pinned `helm upgrade` fails in the setup Job, and with
  `migrateInInitContainer=true` or in ArgoCD mode its pods never become Ready. A plain
  `helm rollback` in Job mode runs no setup Job, so it does start its pods, but every
  later `helm upgrade` that keeps its image fails in the setup Job.
- [ ] The schema is never rolled back in production. The embedded migrator does not
  downgrade, `inventario db migrate` has no `down` command, a down migration that drops
  a column drops the data in it, and the down migrations of a release ship only in that
  release, so the image you roll back to could not run them anyway. To run them on a
  development database, use the Ptah CLI at the version `go/go.mod` pins, from a
  checkout of the release that applied them and with the migration DSN. Run it with
  `--dry-run` first, which shows the migrations it would revert and changes nothing,
  then without it, which lists them again and asks before it reverts them:

  ```bash
  cd go
  ptah="ptah.run/cmd/ptah@$(go list -m -f '{{.Version}}' ptah.run)"
  go run "$ptah" migrations down --db-url "$MIGRATOR_DSN" \
    --migrations-dir schema/migrations/_sqldata --target <version-to-keep> --dry-run
  go run "$ptah" migrations down --db-url "$MIGRATOR_DSN" \
    --migrations-dir schema/migrations/_sqldata --target <version-to-keep>
  ```

- [ ] Going back to v0.3.0 from v0.4.0, which drops the legacy file link columns of
  `files`, follows the v0.3.0 rule above. v0.4.0 refuses to upgrade while files
  still keep attachments in those columns (`files still have attachments in the legacy
  link columns`). The refusal comes before any migration runs, so v0.3.0 needs no restore
  then. Once v0.4.0's migration has run, going back to v0.3.0 needs the restore.
- [ ] ⚠️ Rolling the image back to v0.2.x after the upgrade has migrated is not
  supported: v0.2.x cannot read a table that gained a column, nor an item with an unknown
  price. Restore the Postgres backup taken before the upgrade instead.

## Appendix E — Troubleshooting

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| Pods `ImagePullBackOff` | the chart's `appVersion` names a release that was never published | check `helm/inventario/Chart.yaml` against the GitHub releases, or pass `--set image.tag=vX.Y.Z` |
| File upload fails with HTTP 501 / checksum error | R2 rejecting `aws-sdk-go-v2` default request checksums | Add the two `AWS_*_CHECKSUM_*=when_required` keys (§B4) |
| Logged out immediately / cookies not `Secure` | ingress not forwarding `X-Forwarded-Proto: https`, or `app.trustedProxies` set without the controller | enable the header on the controller; add the controller to the list (§B8) |
| Sign-in answers 429 after a few people signed in; every session shows the same IP | `app.trustedProxies` empty or missing the ingress controller, or the controller sees a NAT address instead of the client's | set the list and the controller's `externalTrafficPolicy` (§B8) |
| Log warns "in-memory … not suitable for multi-instance" | no Redis configured | enable `demo.redis` or set the five `secrets.*RedisUrl` (§B6) |
| Verification / reset / invite mail never arrives | `email.provider` is still the `stub` that drops mail | set a real provider (§B5) |
| Mail arrives but lands in spam | SPF / DKIM / DMARC missing or misaligned for the `email.from` domain | [devdocs/email-deliverability.md](devdocs/email-deliverability.md) |
| apiserver crashes on boot | `aivision.provider` real but API key empty | set the key, or `aivision.provider=none` (§B7) |
| Setup Job hangs / sync wedged | image tag missing from registry | fix the tag; `setupJob.activeDeadlineSeconds` caps the hang |
| `migrate` stops without retrying, exit status 3: "a migration is recorded as dirty" | an earlier attempt failed in a migration and left its row: its transaction rolled back on an error a retry repeats (the data, the SQL, a statement timeout), a migration that runs without a transaction stopped partway, or a failure left its outcome unknown; on v0.4.0 and earlier, also a deadlock, a serialization failure or a lock timeout | read the earlier attempt's error, fix the cause, then clear or reconcile the revision row by hand (chart README, "When a migration fails"), or restore the backup taken before the upgrade |
| `migrate` fails on every attempt until they run out: "Schema migrations failed after N attempts" | the database stayed unreachable, or every attempt met the same conflict with another session (a lock held past the migration's `lock_timeout`, a deadlock, a serialization failure); `migrate up` removes the migration's row after each such conflict, and the serving release's queries on the locked table wait behind each attempt | find the session holding the lock (`pg_stat_activity`, `pg_locks`), let it finish or end it, then re-run |
| `migrate` stops without retrying, exit status 4: "the database's migration history does not match this release" | the database records newer migrations but lacks one of the image's, an applied migration's file changed, an applied migration older than the image's newest has no file in it, or a pending migration is older than the newest applied one; the error names it | deploy the release whose migrations the database records, or restore the backup taken before the upgrade (Appendix D) |
| Emails never arrive | `email.provider=stub` (default) | set a real provider + `email.from` (§B5) |
| Backend refuses to start: "verification/reset/invite emails would be silently dropped" | `email.provider=stub` while `app.publicUrl` is set (#2093) | set a real provider + `email.from` (§B5), or `email.allowStub=true` for eval-only |

## Appendix F — Per-distro quick reference

| Concern | k3s | GKE | DigitalOcean DOKS |
| --- | --- | --- | --- |
| Ingress class | `traefik` (built-in) | `gce` or `nginx` | `nginx` |
| StorageClass (if using `file://` uploads) | `local-path` | `standard-rwo` | `do-block-storage` |
| Object storage equivalent | Cloudflare R2 / MinIO (`s3://…endpoint=…`) | GCS (`gs://bucket`) | Spaces (`s3://…endpoint=…`) |
| Managed Postgres option | external / CloudNativePG | Cloud SQL | DO Managed PostgreSQL |
| TLS | cert-manager (universal) | cert-manager or Google-managed certs | cert-manager |

Object storage other than R2 keeps the same shape: GCS uses `gs://<bucket>`, Azure
`azblob://<container>`, AWS S3 `s3://<bucket>?region=<region>`. Any S3-compatible service
(R2, Spaces, MinIO) uses the `s3://<bucket>?...&endpoint=<url>` form shown in §B4.
