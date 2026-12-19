# Inventario dev preview-env — architecture

> One-stop document for the Phase 1 PR-preview infrastructure landed
> under epic [#1852](https://github.com/denisvmedia/inventario/issues/1852).
> Reading order at the bottom — pick "I want a working preview in five
> minutes" or "I want to know how it works" depending on what you need.

---

## TL;DR

| Question | Answer |
|---|---|
| **What does it give a contributor?** | Label a PR `preview` → within ~5 min the PR comment posts a hostname `inv-vcl01-prN`. Any tailnet member opens `https://inv-vcl01-prN.<tailnet>.ts.net/` and gets a fully-functional Inventario with that PR's code, demo Postgres/Redis/MinIO, and seeded sample data. Unlabel or close the PR → preview disappears within a poll cycle. |
| **What is the cluster?** | A single-VM Kubernetes cluster on Proxmox (VM 101 @ host `your-proxmox-host`, Ubuntu 26.04) running single-node [k3s](https://k3s.io) with [ArgoCD](https://argo-cd.readthedocs.io) on top and the [Tailscale Kubernetes Operator](https://tailscale.com/kb/1236/kubernetes-operator) for tailnet-bound Ingresses. |
| **How does a PR turn into a preview?** | ArgoCD's [ApplicationSet](https://argo-cd.readthedocs.io/en/stable/operator-manual/applicationset/) PR generator polls GitHub every 60 s, sees PRs labeled `preview`, spawns an `Application` per PR that templates the helm chart at the PR's head commit. ArgoCD syncs the chart into a per-PR namespace. The Tailscale Operator notices the chart's Ingress, provisions a tailnet proxy node with a `tailscale.com/hostname` annotation, and the URL becomes reachable. |
| **What's NOT in scope (yet)?** | Production-grade admin password from sops ([#1883](https://github.com/denisvmedia/inventario/issues/1883)); in-place migrations under ArgoCD upgrade ([#1884](https://github.com/denisvmedia/inventario/issues/1884)); chart-side `tls[].secretName` polish ([#1882](https://github.com/denisvmedia/inventario/issues/1882)); direct tailnet exposure of the ArgoCD UI and Kubernetes API ([#1892](https://github.com/denisvmedia/inventario/issues/1892)). |

---

## Big picture

```mermaid
flowchart LR
    dev["Contributor<br/>(GitHub web UI)"]
    gh[(GitHub repo<br/>denisvmedia/inventario)]
    ghcr[(GHCR<br/>ghcr.io/.../inventario)]
    appset["ApplicationSet<br/>PR generator<br/>poll 60s"]
    argo["ArgoCD<br/>application-controller"]
    ts["Tailscale<br/>Operator"]
    tsadmin[(Tailscale<br/>coordination<br/>server)]
    chart["Helm chart<br/>helm/inventario"]
    ns["Namespace<br/>inv-vcl01-prN"]
    user["Tailnet member<br/>(browser)"]

    dev -->|"add label 'preview'"| gh
    dev -->|"push commit"| gh
    gh -->|"docker.yml builds<br/>image sha-&lt;7&gt;"| ghcr
    gh -->|"PR generator<br/>polls labels"| appset
    appset -->|"creates Application<br/>per PR"| argo
    argo -->|"renders chart<br/>at PR head SHA"| chart
    chart -->|"applied to"| ns
    ghcr -->|"image pulled<br/>by Deployment"| ns
    ns -->|"Ingress watched"| ts
    ts -->|"register proxy<br/>device, mint cert"| tsadmin
    user -->|"DNS via tailnet"| tsadmin
    tsadmin -->|"routes to<br/>proxy in cluster"| ns
```

The dev flow has three independent loops:

1. **Image loop** — `docker.yml` on GitHub Actions: every push to a PR that touches `image_inputs` (Dockerfile, `go/`, `frontend/`, `helm/`, `infra/argocd/`, etc.) builds a multi-arch image and tags it `pr-N` + `sha-<7>`. PR-preview Applications pin the immutable `sha-<7>` tag.
2. **Sync loop** — ArgoCD's ApplicationSet PR generator polls GitHub (`appSecretName: github-app-creds` — see [#1854](https://github.com/denisvmedia/inventario/issues/1854) for the GitHub App). On seeing a PR with the `preview` label, it spawns/updates an Application; ArgoCD reconciles the rendered chart against the cluster.
3. **Tailnet loop** — the chart's Ingress (`ingressClassName: tailscale`) is picked up by the [Tailscale Operator](https://tailscale.com/kb/1236/kubernetes-operator-cluster-ingress), which provisions a per-Ingress proxy pod that joins the tailnet under the requested hostname, exchanges TLS via the coordination server, and proxies HTTPS traffic to the backing Service.

Three ancillary loops keep the system healthy:

4. **PR comment loop** — `.github/workflows/pr-preview-status.yml`: on each PR event (`labeled` / `synchronize` / `unlabeled` / `closed`) updates a sticky comment with the deployed hostname.
5. **Tailnet-device GC loop** — `infra/vm/cluster-extras/ts-orphan-cleanup.yaml`: hourly CronJob inside the cluster that lists tailnet devices, finds orphan records matching the PR-preview naming convention that have been offline > 1 hour, and `DELETE`s them via the TS API. Without this, every closed PR (or snapshot-rolled-back cluster) would leave a stale device record holding the original hostname slot, and the next deploy of the same PR number would get a `-1`/`-2` suffix.
6. **Preview health loop** — `infra/vm/cluster-extras/preview-health-check.yaml` ([#1946](https://github.com/denisvmedia/inventario/issues/1946)): CronJob every 5 minutes that finds PR previews still not healthy 15 minutes after it first saw them unhealthy at the head commit, reads their pods and events, and comments on the PR with the cause, most importantly pods the scheduler cannot place for lack of memory or CPU. There is no cap on the number of previews; the scheduler decides what fits. It runs in the cluster because GitHub Actions has no route to it, and it reads Pods and Events because ArgoCD Notifications only sees the Application. It comments through a GitHub App of its own (`argocd/preview-health-github-app`), so ArgoCD's App keeps no write access.

---

## Physical layout

```
+---------------------------------------------------------------------+
| Contributor laptop                                                  |
|                                                                     |
|   /Users/buster/Work/denis/inventario                               |
|     infra/vm/bootstrap.sh    (orchestrator — run from laptop)       |
|     infra/vm/vm-install.sh   (runs ON the VM, scp'd by bootstrap)   |
|     infra/vm/secrets/        (sops-encrypted bundle, age key)       |
|     infra/argocd/            (AppProjects + ApplicationSets)        |
|     infra/vm/cluster-extras/ (CronJobs, admission policies)         |
|     ~/.kube/inv-vcl01.config (kubeconfig, populated by bootstrap)   |
|                                                                     |
+--------------------------------+------------------------------------+
                                 |
                                 |  ssh + Tailscale (laptop is also a tailnet member)
                                 v
+---------------------------------------------------------------------+
| Proxmox host  your-proxmox-host                                       |
|                                                                     |
|   +-----------------------------------------------------------+     |
|   | VM 101  (Ubuntu 26.04, 4 vCPU, 8 GiB RAM)                 |     |
|   |   Tailscale hostname: inv-vcl01                           |     |
|   |   Snapshot: pre1853deploy202605241651 (pre-install state) |     |
|   |                                                           |     |
|   |   +------------------------------------------+            |     |
|   |   | k3s v1.35.10+k3s1 (k3s.service)          |            |     |
|   |   |   one node: server + agent               |            |     |
|   |   |   kubeconfig: /etc/rancher/k3s/          |            |     |
|   |   |              k3s.yaml                    |            |     |
|   |   |                                          |            |     |
|   |   | Namespaces:                              |            |     |
|   |   |   argocd/      ArgoCD core               |            |     |
|   |   |   tailscale/   TS Operator + proxy STSs  |            |     |
|   |   |   inv-system/  shared admin secret       |            |     |
|   |   |   inv-vcl01-pr<N>/  per-PR preview ns    |            |     |
|   |   |   inv-vcl01-master/ master preview ns    |            |     |
|   |   +------------------------------------------+            |     |
|   +-----------------------------------------------------------+     |
|                                                                     |
+--------------------------------+------------------------------------+
                                 |
                                 |  Tailscale (operator proxies <-> coordination server)
                                 v
+---------------------------------------------------------------------+
| Tailscale tailnet  (MagicDNS suffix: <tailnet>.ts.net)              |
|                                                                     |
|   Devices (tag:k8s, ephemeral life-cycle):                          |
|     inv-vcl01-prN.<tailnet>.ts.net    PR preview proxy              |
|     inv-vcl01-master.<tailnet>.ts.net master preview proxy          |
|     inv-vcl01.<tailnet>.ts.net        VM itself                     |
|                                                                     |
|   Operator devices (tag:k8s-operator):                              |
|     tailscale-operator.<tailnet>.ts.net  operator pod's identity    |
|                                                                     |
|   Contributor laptops, CI runners, other developer machines, ...    |
|                                                                     |
+---------------------------------------------------------------------+
```

Nothing in this layout is exposed to the public internet:
- The VM's tailscaled is the only inbound; SSH is gated by Tailscale ACL.
- The TS Operator's Ingresses serve `*.<tailnet>.ts.net` only — MagicDNS resolves only inside the tailnet.
- ArgoCD UI and Kubernetes API are also tailnet-internal ([#1892](https://github.com/denisvmedia/inventario/issues/1892) will surface them as proper hostnames; today reached via `kubectl port-forward` + the kubeconfig).

---

## Logical layout: ArgoCD topology

```mermaid
flowchart TD
    appproj["AppProject 'previews'<br/>inv-vcl01-pr* only, PR preview kinds<br/>(infra/argocd/appproject.yaml)"]
    appprojmaster["AppProject 'master-previews'<br/>inv-vcl01-master + inv-vcl01-longevity<br/>(infra/argocd/appproject-master.yaml)"]
    appset["ApplicationSet 'inventario-pr-previews'<br/>PR generator + GH App auth<br/>(infra/argocd/applicationset-pr.yaml)"]
    appsetmaster["ApplicationSet 'inventario-master-preview'<br/>git generator, SHA-pinned ({{ .sha }})<br/>(infra/argocd/applicationset-master.yaml)"]
    appsetlongevity["ApplicationSet 'inventario-longevity-preview'<br/>same pin file, PVC-backed demo stores<br/>(infra/argocd/applicationset-longevity.yaml)"]
    appmaster["Application 'inv-vcl01-master'<br/>generated from the master pin file<br/>(spawned by ApplicationSet)"]
    applongevity["Application 'inv-vcl01-longevity'<br/>generated from the master pin file<br/>(spawned by ApplicationSet)"]
    appprN["Application 'inv-vcl01-prN'<br/>generated per PR with label 'preview'<br/>(spawned by ApplicationSet)"]

    appprojmaster --> appsetmaster
    appprojmaster --> appsetlongevity
    appproj --> appset
    appsetmaster --> appmaster
    appsetlongevity --> applongevity
    appset --> appprN

    appmaster -->|"sources: chart at master pin SHA<br/>image.tag: sha-&lt;7&gt;"| chartmaster["helm/inventario chart"]
    applongevity -->|"same, plus<br/>longevity-base.values.yaml"| chartmaster
    appprN -->|"sources: chart at PR head SHA<br/>image.tag: sha-&lt;7&gt;"| chartpr["helm/inventario chart"]

    chartmaster --> overlay["preview-base.values.yaml<br/>(shared overlay via $values multi-source)"]
    chartpr --> overlay
```

Five ArgoCD resources land at bootstrap time (applied by `bootstrap.sh` via `kubectl apply`, the AppProjects first):

| Resource | File | Purpose |
|---|---|---|
| `AppProject previews` | `infra/argocd/appproject.yaml` | Project of the PR previews. Sources from `denisvmedia/inventario` only; destinations `inv-vcl01-pr*` only; the only cluster-scoped kind is a Namespace named `inv-vcl01-pr*`; the namespaced kinds are exactly what the chart renders with the PR preview values (ConfigMap, LimitRange, ResourceQuota, Secret, Service, ServiceAccount, Deployment, Job, Ingress). A PR chart cannot reach `argocd`, `tailscale`, `inv-system`, the master and longevity namespaces, or any kind outside that list. See [§5](#5-argocd-appprojects-applicationsets-and-preview-isolation). |
| `AppProject master-previews` | `infra/argocd/appproject-master.yaml` | Project of the master and longevity environments. Destinations `inv-vcl01-master` and `inv-vcl01-longevity`, the same kinds plus PersistentVolumeClaim. Kept apart from `previews` because those namespaces hold the `inventario-admin` Secret from the sops bundle and their chart comes from master commits only. |
| `ApplicationSet inventario-master-preview` | `infra/argocd/applicationset-master.yaml` | Continuously deploys master to namespace `inv-vcl01-master`. A **git generator** reads the pin file `infra/argocd/master-image.json` (`{ "sha": ..., "imageTag": "sha-<7>" }`) off the dedicated CI-maintained orphan branch `argocd/master-pin` (`revision: argocd/master-pin`, **not** master), exposing `{{ .sha }}` / `{{ .imageTag }}`. Chart + `$values` are pinned to `{{ .sha }}` and the image to the immutable `{{ .imageTag }}` (`pullPolicy: IfNotPresent`) — a master push triggers `docker.yml`, which force-pushes the updated pin file to `argocd/master-pin`, moving the SHA the generator reads and triggering a sync ([#1885](https://github.com/denisvmedia/inventario/issues/1885)). |
| `ApplicationSet inventario-longevity-preview` | `infra/argocd/applicationset-longevity.yaml` | The persistent `inv-vcl01-longevity` environment ([#1865](https://github.com/denisvmedia/inventario/issues/1865)). Reads the same `argocd/master-pin` file as the master ApplicationSet and layers `infra/helm-overlays/longevity-base.values.yaml` over the shared overlay for PVC-backed demo Postgres and MinIO, which Velero backs up. |
| `ApplicationSet inventario-pr-previews` | `infra/argocd/applicationset-pr.yaml` | Per-PR previews. `goTemplate: true` + `goTemplateOptions: [missingkey=error]`. Generates one Application per open PR labeled `preview`; image pinned to the PR's `sha-<7>` (immutable). |

All three ApplicationSets layer the **shared overlay** `infra/helm-overlays/preview-base.values.yaml` via ArgoCD's multi-source `$values` mechanism — same demo deps (Postgres/Redis/MinIO), same `argocdMode: true` for the setup Job. Per-Application bits (image tag, ingress hostname, FQDN, admin credentials) layer on top via inline `helm.values`: master and longevity read the admin password from the `inventario-admin` Secret, and PR previews use the inlined `PreviewAdmin123`.

---

## Component-by-component

### 1. `bootstrap.sh` (laptop) and `vm-install.sh` (VM)

```mermaid
sequenceDiagram
    autonumber
    participant L as Laptop
    participant V as VM (Ubuntu 26.04)
    participant K as kube-apiserver
    participant T as Tailscale coord

    L->>L: sops -d secrets.enc.yaml
    L->>V: ssh + scp installer + helm-values + secrets.plain.json
    L->>V: ssh sudo bash vm-install.sh /tmp/upload
    V->>V: NTP resync (snapshot-rollback guard)
    V->>V: wait for dpkg lock (unattended-upgrades)
    V->>V: apt install curl jq conntrack socat
    V->>T: tailscale up --hostname=inv-vcl01 --authkey=...
    V->>V: install k3s (Kubernetes v1.35) + helm CLI
    V->>K: helm install tailscale-operator
    V->>K: helm install argocd
    L->>V: apply-secrets.sh (operator-oauth, github-app-creds, inv-admin)
    L->>V: kubectl apply cluster-extras manifests (CronJobs, ArgoCD Ingress, admission policies)
    L->>V: kubectl apply ArgoCD manifests (AppProjects, then ApplicationSets)
    L->>L: copy kubeconfig back, rewrite server to tailnet IP
    Note over L,V: Bootstrap complete (ArgoCD polls GitHub in the next minute)
```

The script is **idempotent** — re-running it is the upgrade path. Notable defensive bits:

- **NTP resync before apt.** Snapshot rollback restores the kernel clock to T0; without re-stepping NTP, `apt-get update` rejects the archive InRelease ("not valid yet") and JWT exchanges (GitHub App, ArgoCD auth) fail with "iat in the past". The script polls `timedatectl show -p NTPSynchronized` up to 30 s and hard-exits with a `timedatectl status` dump if NTP never converges.
- **dpkg-lock wait before apt.** Ubuntu cloud images run `unattended-upgrades` on first boot; racing it produces `Could not get lock /var/lib/dpkg/lock-frontend`. The script waits up to 10 min with a 30 s progress heartbeat.
- **Single bash literal substitution** (`${var//search/replace}`) for the `<TAILNET>` placeholder in ArgoCD manifests — avoids `sed`'s `&`/backslash gotchas.
- **No skip on missing secrets.** If sops bundle isn't present, the script still brings k3s + ArgoCD up but warns loudly; downstream Applications will fail until the operator credentials land.

### 2. Sops bundle (`infra/vm/secrets/`) + `apply-secrets.sh`

Single source of truth for every credential. Schema at `infra/vm/secrets/secrets.example.yaml`:

```yaml
admin:
  email: ""
  password: ""        # NOT used in Phase 1 chart overlay (see follow-up #1883)

tailscale:
  auth_key: ""                # one-shot, only for tailscale up
  oauth_client_id: ""         # operator + cleanup CronJob (auth_keys + devices:core)
  oauth_client_secret: ""
  tailnet_name: ""            # MagicDNS suffix, e.g. "giraffa-duck"

github:
  app_id: ""                  # ArgoCD repo-server + ApplicationSet PR generator
  app_installation_id: ""
  app_private_key: ""
  url: "https://github.com/denisvmedia"
```

`apply-secrets.sh` reads the decrypted JSON and creates Kubernetes Secrets:

| Secret | Namespace | Consumed by |
|---|---|---|
| `inv-system/inventario-admin` | `inv-system` | Shared admin credentials (not yet wired into chart; #1883) |
| `argocd/github-app-creds` | `argocd` | ArgoCD repo-creds + ApplicationSet PR generator (`appSecretName`) |
| `argocd/preview-health-github-app` | `argocd` | `preview-health-check` CronJob only: a separate GitHub App with Pull requests write, so ArgoCD's App stays read-only (#1946). Optional. |
| `tailscale/operator-oauth` | `tailscale` | TS Operator (mint proxy auth keys) AND `ts-orphan-cleanup` CronJob (LIST + DELETE device records). The single OAuth client carries both `auth_keys` and `devices:core` scopes on `tag:k8s`. |

The **same** OAuth client serves the operator and the cleanup CronJob — verified empirically (the `devices:core` scope name is mandatory; bare `devices` is rejected by the TS token endpoint).

### 3. k3s

Single-node [k3s](https://k3s.io), installed by the k3s installer from the pinned release tag (`K3S_VERSION` in `vm-install.sh`) as `k3s.service`. Every server option lives in `/etc/rancher/k3s/config.yaml`, which `vm-install.sh` writes:

```yaml
write-kubeconfig-mode: "0600"
tls-san:
  - inv-vcl01.<tailnet>.ts.net
```

The VM is both server and agent (no taint, no separate node). k3s keeps its bundled CoreDNS, local-path provisioner (the default StorageClass, data under `/var/lib/rancher/k3s/storage`), metrics-server, Traefik and ServiceLB; every Ingress here uses the `tailscale` class, so Traefik routes nothing. The kubeconfig is at `/etc/rancher/k3s/k3s.yaml`; `bootstrap.sh` copies it to `~/.kube/inv-vcl01.config` on the laptop with the server rewritten to `https://inv-vcl01.<tailnet>.ts.net:6443`, which the `tls-san` entry makes verifiable. k3s adds a new `tls-san` entry to its serving cert on restart, and `vm-install.sh` restarts k3s when the config changes.

### 4. Tailscale Operator

Installed by `vm-install.sh` via `helm install tailscale/tailscale-operator` with:

- Static values from `infra/vm/helm-values/tailscale-operator.yaml` (`tag:k8s-operator`, `tag:k8s`, resource requests/limits).
- Dynamic OAuth from a temp values file rendered from the sops bundle (`oauth.clientId`, `oauth.clientSecret`).

The operator runs as a Deployment in namespace `tailscale`, watches `Ingress` and `Service` resources cluster-wide for `ingressClassName: tailscale` or `loadBalancerClass: tailscale`, and for each one:

1. Mints an auth key via the OAuth client.
2. Creates a `StatefulSet` (`ts-<resource-name>-<random>`) running `tailscale/tailscale:vX.Y.Z` (containerboot).
3. The proxy pod joins the tailnet using the auth key and requested hostname annotation.
4. The proxy serves traffic from the cluster Service to the tailnet (HTTPS termination for Ingress, raw TCP for LB Service).

```mermaid
flowchart LR
    ing["Ingress<br/>className: tailscale<br/>tailscale.com/hostname: inv-vcl01-prN"]
    op[Tailscale Operator]
    sts["StatefulSet ts-..."]
    pod["tailscaled proxy pod"]
    coord[(TS coordination server)]
    svc[Inventario Service]
    deploy[Inventario Deployment]
    user[Tailnet user browser]

    ing -.->|watched| op
    op -->|create| sts
    sts -->|spawn| pod
    pod -->|register w/ hostname| coord
    pod -->|tailscale cert FQDN| coord
    user -->|HTTPS inv-vcl01-prN.&lt;tailnet&gt;.ts.net| coord
    coord -->|tailscale routing| pod
    pod -->|HTTP| svc
    svc --> deploy
```

### 5. ArgoCD AppProjects, ApplicationSets and preview isolation

**AppProjects.** `previews` (`infra/argocd/appproject.yaml`) serves the PR previews: destinations `inv-vcl01-pr*`, a Namespace named `inv-vcl01-pr*` as the only cluster-scoped kind, and the namespaced kinds the chart renders with the PR preview values. `master-previews` (`infra/argocd/appproject-master.yaml`) serves `inv-vcl01-master` and `inv-vcl01-longevity` with the same kinds plus PersistentVolumeClaim. Both take sources from `denisvmedia/inventario` only. They are split because a chart can hard-code `metadata.namespace` on any object and ArgoCD applies it to any namespace its project allows: with one project, a PR chart could put a Deployment into `inv-vcl01-master` that reads the sops-sourced `inventario-admin` Secret.

**ApplicationSet `inventario-master-preview`** deploys master. It is a **git generator** that reads the pin file `infra/argocd/master-image.json` off the dedicated CI-maintained orphan branch `argocd/master-pin` (`revision: argocd/master-pin` — the file does **not** live on `master`) and templates one `inv-vcl01-master` Application, pinned to the pinned SHA (chart + `$values` at `{{ .sha }}`, image at the immutable `{{ .imageTag }}`). A master push triggers `docker.yml`, which force-pushes the new `{ sha, imageTag }` pin file to `argocd/master-pin`; the SHA change on that branch is what ArgoCD diffs on and syncs ([#1885](https://github.com/denisvmedia/inventario/issues/1885)).

```yaml
spec:
  goTemplate: true
  goTemplateOptions: [missingkey=error]
  generators:
    - git:
        repoURL: https://github.com/denisvmedia/inventario
        revision: argocd/master-pin              # CI-maintained orphan branch (NOT master)
        files:
          - path: infra/argocd/master-image.json   # { "sha": ..., "imageTag": "sha-<7>" }
  template:
    metadata:
      name: inv-vcl01-master
    spec:
      project: master-previews
      sources:
        - repoURL: https://github.com/denisvmedia/inventario
          targetRevision: '{{ .sha }}'
          path: helm/inventario
          helm:
            valueFiles: [$values/infra/helm-overlays/preview-base.values.yaml]
            values: |
              image:
                tag: '{{ .imageTag }}'   # immutable sha-<7>, pullPolicy: IfNotPresent
              ingress:
                annotations: { tailscale.com/hostname: inv-vcl01-master }
                ...
        - repoURL: https://github.com/denisvmedia/inventario
          targetRevision: '{{ .sha }}'
          ref: values        # exposes the repo for $values lookups
```

**ApplicationSet `inventario-pr-previews`** is the live one for PR previews. Critical config:

```yaml
spec:
  goTemplate: true                       # else {{.number}} doesn't substitute
  goTemplateOptions: [missingkey=error]  # fail loud on typos
  generators:
    - pullRequest:
        github:
          owner: denisvmedia
          repo: inventario
          labels: [preview]
          appSecretName: github-app-creds
        requeueAfterSeconds: 60
  template:
    metadata:
      name: 'inv-vcl01-pr{{.number}}'
    spec:
      project: previews
      sources:
        - repoURL: https://github.com/denisvmedia/inventario
          targetRevision: '{{.head_sha}}'
          path: helm/inventario
          helm:
            valueFiles: [$values/infra/helm-overlays/preview-base.values.yaml]
            values: |
              image:
                tag: 'sha-{{ .head_short_sha_7 }}'   # immutable, per-commit
              ingress:
                annotations: { tailscale.com/hostname: 'inv-vcl01-pr{{.number}}' }
                hosts: [{ host: 'inv-vcl01-pr{{.number}}.<TAILNET>.ts.net', ... }]
                ...
        - repoURL: ...
          ref: values
      syncPolicy:
        automated:
          prune: true       # unlabel/close → resources go away
          selfHeal: true    # any drift in the cluster → reconciled
        managedNamespaceMetadata:
          labels:           # checked by preview-namespace-pod-security
            pod-security.kubernetes.io/enforce: baseline
            pod-security.kubernetes.io/warn: restricted
            pod-security.kubernetes.io/audit: restricted
            inventario-preview: pull-request
        syncOptions:
          - CreateNamespace=true
          - ServerSideApply=true
```

The `<TAILNET>` placeholder is substituted at apply time (in `bootstrap.sh`) from the sops bundle's `tailscale.tailnet_name`. Keeping this out of the file ArgoCD reads from git makes the file tailnet-agnostic — the same `applicationset-pr.yaml` could run against a different tailnet by changing the sops value.

**Preview isolation.** A PR preview runs the chart and the overlay from the PR's head commit, fork PRs included; the `preview` label (triage access) is the only gate. Beyond the `previews` project, three things hold such a chart in place:

- **Pod Security labels.** All three ApplicationSets label their namespaces `enforce: baseline`, `warn: restricted`, `audit: restricted` through `managedNamespaceMetadata`; the PR one adds `inventario-preview: pull-request`. A chart that renders its own Namespace object would replace them, so the ValidatingAdmissionPolicy in `infra/vm/cluster-extras/preview-namespace-pod-security.yaml` refuses an `inv-vcl01-*` namespace from an `argocd` service account unless `enforce` is `baseline` or `restricted` (with `enforce-version` unset or `latest`), and an `inv-vcl01-pr*` namespace without `inventario-preview: pull-request`. The cluster admin, `apply-secrets.sh` and Velero restores are not matched.
- **Caps.** `infra/vm/cluster-extras/preview-namespace-limits.yaml` holds four policies for the PR namespaces:

  | Policy | Rule |
  |---|---|
  | `preview-resource-quota` | A ResourceQuota from ArgoCD sets `requests.cpu` ≤ 2, `requests.memory` ≤ 2Gi, `limits.cpu` ≤ 4, `limits.memory` ≤ 4Gi, `requests.storage` ≤ 20Gi, `persistentvolumeclaims` ≤ 5 and `pods` ≤ 30 (the values of `preview-base.values.yaml`), with no scopes. |
  | `preview-pod-resources` | A pod needs a ResourceQuota in its namespace (a policy parameter with `parameterNotFoundAction: Deny`), and each container and init container a CPU limit ≤ 2 and a memory limit ≤ 2Gi, checked after the LimitRange has filled in its defaults. |
  | `preview-service-exposure` | A Service from ArgoCD is `ClusterIP`, without `externalIPs` and without `tailscale.com/funnel`. ServiceLB would otherwise publish a LoadBalancer on the VM's own ports. |
  | `preview-ingress-exposure` | An Ingress from ArgoCD has `ingressClassName: tailscale` and no `tailscale.com/funnel`, so Traefik (the k3s default class) serves none of them. |

  The quota, Service and Ingress policies match `inv-vcl01-pr*` by name and requests from the `argocd` service accounts. The pod policy matches pods from any requester, since the Deployment and Job controllers create them, and selects namespaces with a `namespaceSelector` on `inventario-preview: pull-request`. The API server looks up the quota parameter before it evaluates `matchConditions`, so a name condition there would refuse every pod in a namespace without a quota, `kube-system` included.
- **CI.** Helm Lint runs `.github/scripts/preview-manifests.py kinds` (each AppProject allows exactly the kinds its Applications render) and `limits` (the PR render stays within the caps read from the policy file, every container has an effective CPU and memory limit, and the label is set and guarded). The Helm Kind lane of `docker.yml` installs the chart into kind in a namespace labeled by `preview-manifests.py labels`, which fails unless the three ApplicationSets carry the same Pod Security labels, and in its `argocd` arrangement dry-runs each preview render against Pod Security at the `enforce` level. CI Lint runs `scripts/test-preview-limits.sh`.

`bootstrap.sh` applies the AppProjects, the ApplicationSets and cluster-extras; ArgoCD does not sync them, so a change takes effect on the next bootstrap. cluster-extras is applied only when the Tailscale operator is installed.

### 6. Helm chart + preview-base overlay

The chart at `helm/inventario` is the same one shipped to production users (it's what the project deploys). The preview-env work adds **one shared overlay** at `infra/helm-overlays/preview-base.values.yaml`:

| Value | Why |
|---|---|
| `image.repository: ghcr.io/denisvmedia/inventario` | Pin registry. `image.tag` is layered per-Application — the immutable `sha-<7>` in both cases (the PR's head SHA for previews, the pinned master SHA from `master-image.json` for the master preview). |
| `run.all.enabled: true`, `replicaCount: 1` | Combined-mode Deployment (apiserver + workers in one pod). Single replica is right for ephemeral state. |
| `demo.{postgresql,redis,minio}.enabled: true` | In-cluster sidecars instead of external databases. No persistence — preview wipes on rebuild by design. |
| `setupJob.argocdMode: true` | See "argocdMode" below. |
| `setupJob.initData.adminPassword: PreviewAdmin123` | The chart has no default admin password, and the binary refuses one that breaks the password rule (`models.ValidatePassword`). Tailnet-gated so this isn't a public credential. |
| `setupJob.initData.seedDatabase: true` | Seed demo locations/areas/commodities so the preview is interesting to click through. |
| `service.type: ClusterIP`, port 3333; `ingress.enabled: true`, `className: tailscale`, `http-redirect: true` | Exposed via the Tailscale Ingress, not LoadBalancer. |

#### Why `setupJob.argocdMode`

The chart's `setupJob` (DB bootstrap + migrate + admin user creation + seed) is annotated by default with `helm.sh/hook: post-install,pre-upgrade`. That works for `helm install`/`helm upgrade` consumers: Helm applies the main resources first, then runs the post-install hook against an already-Healthy cluster.

ArgoCD interprets Helm hooks **differently**:

- `pre-install`/`pre-upgrade` → ArgoCD **PreSync** phase: hook resources are applied alone, BEFORE the non-hook resources. The setup Job hangs on `pg_isready` (Postgres Service doesn't exist yet — it's a non-hook resource in the Sync phase). Sync stalls forever.
- `post-install`/`post-upgrade` → ArgoCD **PostSync** phase: hook resources are applied AFTER non-hook resources are Healthy. But the main Deployment can't go Healthy until the schema is migrated — and the migration is in the PostSync hook that hasn't run yet. Deadlock.

`argocdMode: true` (chart-level toggle introduced in [#1858](https://github.com/denisvmedia/inventario/issues/1858)):

- Drops the `helm.sh/hook` annotation entirely.
- Adds `argocd.argoproj.io/sync-options: "Force=true,Replace=true"` (Jobs are immutable in K8s — Replace=true makes ArgoCD delete-then-create on each sync rather than fail the apply).
- Drops `ttlSecondsAfterFinished` (selfHeal would otherwise re-fire migrations every 24 h when the cluster GC's the completed Job).

The Job ends up applied **in the default sync wave alongside everything else**. Its existing `pg_isready` loop in the bootstrap init container handles the timing — pg comes up, Job runs migrations, exits. The main app pod CrashLoops 1-2 times on the `bootstrap.go` schema-version guard until migrations land, then succeeds. Same handoff a non-ArgoCD `helm install` would experience.

### 7. GitHub workflows

| Workflow | Trigger | What it does |
|---|---|---|
| `.github/workflows/docker.yml` | PR push, master push, tag push | Builds multi-arch image. PRs get `pr-N` + `sha-<7>` tags; master gets `edge` + `master` + `sha-<7>`. Build is gated by `image_inputs` filter in `.github/filters.yml` — includes `helm/**`, `infra/argocd/**`, `infra/helm-overlays/**` so chart-only PRs still get an image. The lanes that test the image are jobs of the same workflow behind the manifest job: the e2e lanes, the kind smoke test, and the Helm Kind lane (`helm-kind-smoke-test.yml`). The Helm Kind lane runs on every master push and on PRs that touch the chart, the preview manifests, the app's sources or CI; it installs the chart into kind with the preview Pod Security labels and dry-runs the preview renders against them. |
| `.github/workflows/helm-lint.yml` | Master push; PRs that touch the chart, the monitoring rules, the preview manifests or CI | Lints and renders the chart. For the previews it runs `preview-manifests.py kinds` (the AppProjects allow exactly the kinds the chart renders) and `limits` (the PR render stays within the caps of `preview-namespace-limits.yaml`). See [§5](#5-argocd-appprojects-applicationsets-and-preview-isolation). |
| `.github/workflows/pr-preview-status.yml` | PR `labeled` / `unlabeled` / `synchronize` / `closed` | Updates a single sticky comment on the PR (via `marocchino/sticky-pull-request-comment`) showing the deployed hostname, head SHA, admin credentials, status. |

The sticky comment displays the hostname as **plain text**, not a clickable link. Two reasons:

1. The TS-issued cert covers only the FQDN (`<short>.<tailnet>.ts.net`), so a short HTTP link gets bounced by the TS Operator's same-host HTTP→HTTPS redirect into a cert-mismatch dead-end.
2. Tailnet members already know how to append their tailnet's MagicDNS suffix; non-tailnet readers couldn't reach the URL anyway, so a clickable link would be misleading.

A future "preview catalog" service ([#1892](https://github.com/denisvmedia/inventario/issues/1892) sets the stage) can turn this into a proper redirector.

### 8. `ts-orphan-cleanup` CronJob

`infra/vm/cluster-extras/ts-orphan-cleanup.yaml` — ConfigMap with a cleanup shell script + CronJob in `tailscale` namespace, schedule `0 * * * *`.

```mermaid
flowchart TD
    cron[CronJob fires hourly]
    pod[Job pod: alpine + curl + jq]
    sec[(operator-oauth Secret)]
    api1[POST oauth/token<br/>scope=devices:core]
    api2[GET tailnet/-/devices]
    filter["jq filter:<br/>tag:k8s ∈ tags<br/>AND hostname matches inv-vcl01-(prN|master)(-N)?<br/>AND lastSeen > 1h ago"]
    api3[DELETE device/&lt;nodeId&gt;]

    cron --> pod
    sec -.->|env| pod
    pod --> api1
    api1 -->|bearer token| api2
    api2 --> filter
    filter --> api3
```

Two safety guards keep the script from doing damage:

- **`tag:k8s` requirement** — won't touch the operator's own device (`tag:k8s-operator`) or the VM itself (no tag), only proxy nodes.
- **`lastSeen > 1h ago`** — won't touch in-flight reschedules (pod restart < 1 min; flapping proxies up to a few minutes).

If TS API returns 4xx/5xx for an individual DELETE, the script logs a warning and continues with the next device — single-device failures don't abort the whole run.

---

## PR lifecycle (end-to-end timeline)

```mermaid
sequenceDiagram
    autonumber
    participant C as Contributor
    participant GH as GitHub
    participant CI as docker.yml
    participant AS as ApplicationSet
    participant AC as ArgoCD
    participant K as Cluster
    participant TS as Tailscale
    participant U as Tailnet user

    C->>GH: add label "preview" to PR #N
    GH->>CI: push event (or label triggers re-eval)
    CI->>CI: build image, push to GHCR<br/>(tags: sha-7chars and pr-N)
    Note over AS: poll loop every 60s
    AS->>GH: list open PRs filtered by labels=[preview]
    GH->>AS: PR #N with head_sha
    AS->>AC: create/update Application inv-vcl01-prN<br/>(targetRevision=head_sha)
    AC->>K: render chart, apply to namespace inv-vcl01-prN
    K->>K: setup Job runs (migrate + admin + seed)
    K->>K: main pod starts (CrashLoop until schema ready, then Running)
    K->>TS: Tailscale Operator sees Ingress<br/>provisions proxy device
    TS->>TS: mint LE cert for FQDN<br/>register device on tailnet
    Note over AC: status: Synced + Healthy
    C->>GH: workflow updates sticky comment with hostname
    U->>TS: open https://inv-vcl01-prN tailnet FQDN
    TS->>K: route HTTPS to proxy → Service → Pod
    K->>U: 200 OK

    Note over C,K: ... contributor works on the PR ...

    C->>GH: git push (new commit on PR branch)
    GH->>CI: build new sha-7chars image
    AS->>GH: poll, sees new head_sha
    AS->>AC: update Application targetRevision
    AC->>K: re-sync chart (Job delete-then-create via Force+Replace)
    Note over K: brief downtime: ~30s while pod recreates

    Note over C,K: ... PR is closed or "preview" label removed ...

    C->>GH: close PR (or unlabel)
    AS->>GH: poll, PR no longer matches filter
    AS->>AC: delete Application inv-vcl01-prN
    AC->>K: prune all resources in namespace (selfHeal+prune)
    K->>TS: Ingress gone, TS Operator deletes proxy StatefulSet
    Note over TS: device record on tailnet stays (orphan)
    Note over K: hourly CronJob<br/>kicks in
    K->>TS: list tailnet devices, find orphan inv-vcl01-prN<br/>(lastSeen > 1h ago)
    K->>TS: DELETE device — tailnet now clean
```

---

## Network path of a single request

```
+--------+                                                       +-----------+
| user   |   1. DNS lookup inv-vcl01-prN.<tailnet>.ts.net        |  TS coord |
| laptop +---------------------------------------------------->  |  server   |
+---+----+   2. resolved to tailnet IP (100.x.y.z)               +-----+-----+
    |                                                                  |
    |   3. TLS handshake with hostname (SNI inv-vcl01-prN.<tailnet>...) |
    |   4. Cert from Let's Encrypt via tailscale cert, valid for FQDN  |
    |                                                                  |
    v                                                                  v
+--------+  WireGuard (Tailscale) tunnel  +--------------+   k8s Service  +------+
|        | ----------------------------> | TS proxy pod  | -------------> | App  |
|        |                                | (ts-...-0)    |  port 3333    | Pod  |
| Browser|  HTTP/2 over TLS               | namespace:    |                +------+
|        |                                | tailscale     |                  ^
+--------+                                +--------------+                   |
                                                                             |
                                                                  k8s   ServiceAccount
                                                                  Service: inv-vcl01-prN-inventario
```

The cert is **only** valid for the FQDN (`inv-vcl01-prN.<tailnet>.ts.net`). Hitting the short hostname `inv-vcl01-prN` via HTTP gets a 301 to the same-host HTTPS, which fails TLS validation in the browser. This is the reason the PR comment shows the hostname as plain text — see [the comment workflow rationale above](#7-github-workflows).

---

## Failure modes + recovery (mini-runbook)

| Symptom | Likely cause | Remedy |
|---|---|---|
| `make bootstrap` fails on `apt-get update` with "Release file ... is not valid yet" | VM snapshot rollback restored kernel clock; NTP didn't converge in 30 s. | Check `timedatectl status` on VM — likely NTP firewall block. Fix network/NTP, re-run bootstrap. |
| `make bootstrap` fails with `Could not get lock /var/lib/dpkg/lock-frontend` | `unattended-upgrades` is running first-boot refresh; lock wait timed out (default 10 min). | Wait 5-10 more min, re-run. If consistently slow, edit `vm-install.sh` to extend `dpkg_timeout`. |
| ApplicationSet never spawns Application for the PR | PR doesn't have `preview` label, OR GitHub App credentials missing in sops bundle. | `kubectl -n argocd describe appset inventario-pr-previews` — check `.status.conditions`. `kubectl -n argocd logs deploy/argocd-applicationset-controller`. |
| Application stuck `Progressing` with `ImagePullBackOff` on the app pod | docker.yml hasn't published `sha-<7>` for this commit yet (chart-only PR + a missing filter entry, OR the build is still running). | Wait 3-5 min. If still failing: check the docker.yml run in GH Actions; verify `.github/filters.yml` `image_inputs` matches the PR's paths. |
| Application `Healthy` but app pod CrashLoop with "database schema lags the binary's embedded migrations" | Setup Job didn't run yet, OR Postgres came up late. | `kubectl -n inv-vcl01-prN logs job/inv-vcl01-prN-inventario-setup --all-containers` to see migration progress. Force re-sync: `kubectl annotate application inv-vcl01-prN argocd.argoproj.io/refresh=hard --overwrite`. |
| Setup logs `schema_migrations records migrations newer than the binary's embedded migrations` and goes on | The database ran a migration this build does not have, newer than all of its own: one a later push to the PR removed, or one reverted on master. | Expected: the build applies nothing and runs on that schema, and the migration's changes stay in the database. For a clean schema, unlabel `preview`, wait ~60 s, re-label. A missing migration older than the build's newest still fails the setup (`is recorded as applied and this directory has no file for it`). |
| Sync fails with "resource ... is not permitted in project previews", or a ReplicaSet/Job shows `FailedCreate` with `ValidatingAdmissionPolicy '<name>' ... denied request` | The PR's chart renders a kind the `previews` project does not list, or breaks a cap in `preview-namespace-limits.yaml` (the message names it). | Helm Lint's `kinds` step fails on the same PR for a missing kind, and `limits` for the quota or a container limit; a Service or Ingress refusal shows only on the cluster. Fix the chart, or add the kind to `infra/argocd/appproject.yaml`; raising a cap means changing the policy together with the overlay or the chart. See [§5](#5-argocd-appprojects-applicationsets-and-preview-isolation). |
| Preview reachable at `inv-vcl01-prN-1.<tailnet>.ts.net` instead of `inv-vcl01-prN` | Stale orphan device record holding the original hostname (most often from snapshot rollback before the hourly CronJob has fired). | Wait < 1 h for `ts-orphan-cleanup` CronJob to fire. To force immediately: `kubectl -n tailscale create job --from=cronjob/ts-orphan-cleanup ts-cleanup-now`. After cleanup, force proxy re-registration: `kubectl -n tailscale delete sts -l tailscale.com/parent-resource-ns=inv-vcl01-prN`. |
| Browser shows cert mismatch on `https://inv-vcl01-prN/` (short hostname) | Expected — TS cert covers the FQDN only. | Use the FQDN: `https://inv-vcl01-prN.<tailnet>.ts.net/`. |
| Stale Tailscale device records accumulating despite the CronJob | OAuth client missing `devices:core` scope, or wrong scope name in the script. | `kubectl -n tailscale logs job/ts-orphan-cleanup-XXXXX` — look for "OAuth client cannot grant scopes" (wrong scope name — must be `devices:core`, not `devices`) or "tag:k8s-operator" responses (client lacks `tag:k8s` scope — fix in TS admin). |
| Want to wipe and redeploy at the same commit | Same as the [redeploy explainer](#how-to-redeploy-the-same-commit) below. | Unlabel `preview`, wait ~60 s, re-label. Full destroy + recreate. |

### How to redeploy the same commit

| You want | Use |
|---|---|
| Fully fresh state (fresh DB, re-seed, re-migrate) | **Unlabel `preview`, wait ~60 s, re-label.** ApplicationSet pulls the Application, ArgoCD prunes everything in the namespace (including Postgres data), then ApplicationSet recreates from scratch. ~3-5 min total. Most predictable. |
| Just restart the app pod (Postgres + data preserved) | `kubectl -n inv-vcl01-prN rollout restart deploy/inv-vcl01-prN-inventario` |
| Re-apply chart manifests at same commit (Postgres data preserved, Job re-runs) | ArgoCD UI → application → Sync with Force + Replace checked. |

selfHeal handles cluster-side drift continuously — `kubectl delete` anything ArgoCD knows about, and it gets recreated within seconds. So "I broke a pod with kubectl" is self-correcting; no manual re-sync needed.

---

## Design decisions (the "why")

| Decision | Why this and not the other thing |
|---|---|
| ArgoCD ApplicationSet PR generator vs a custom Go controller / labels bot | Out-of-the-box, declarative, well-documented, multi-tenant by design (AppProject scopes). Custom controller would have to re-implement PR-list polling, GH auth, sync-on-change, prune-on-removal. Trade-off accepted: harder to do non-standard things like sticky comments (now done in a separate GH Actions workflow) or per-PR feature gating. See #1867 spike for the alternatives considered. |
| Single VM (k3s) vs a managed k8s | Phase 1 is one-developer + occasional contributors. Managed k8s costs money continuously; a Hetzner-ish single VM is < €15/mo with snapshots for DR. k3s gives a real k8s without the operational overhead of kubeadm, and it is the distribution `PRODUCTION.md` uses for its worked example, so previews run on the documented production target ([#2433](https://github.com/denisvmedia/inventario/issues/2433)). |
| Tailscale Operator Ingress vs cert-manager + public DNS | No public exposure of preview environments was a hard requirement (PRs touch real data shapes). Tailscale gives us tailnet-only HTTPS with automatic cert provisioning for free. cert-manager + public DNS would still need a tailnet-gated reverse proxy in front; more moving parts. |
| Git-generator pin file for master vs a moving `image.tag: master` | Master needs continuous deployment, but with a moving tag the rendered chart doesn't change between commits → ArgoCD sees no diff → no sync. The fix ([#1885](https://github.com/denisvmedia/inventario/issues/1885)) is the `inventario-master-preview` git-generator ApplicationSet: a master push triggers `docker.yml`, which force-pushes `infra/argocd/master-image.json` with the new `{ sha, imageTag }` to the dedicated orphan branch `argocd/master-pin` (the file is **not** on master); the generator reads it from there, ArgoCD diffs on the changed SHA and syncs the immutable `sha-<7>` image. PR Applications pin `sha-<7>` for the same per-commit reproducibility reviewers want. |
| `argocdMode: true` (drop helm hook) for setup Job vs sync-wave -5 | First attempt (a4800814) used `sync-wave: -5` so the Job ran before the rest. That created a chicken-and-egg with the ServiceAccount + Secret + ConfigMap (also wave 0) — Job tried to spawn its pod before its own SA existed and FailedCreate. Dropping the wave lets the Job run alongside everything else; its existing `pg_isready` loop in the bootstrap init container handles the ordering against Postgres. |
| Cleanup CronJob in cluster vs GH Actions step on PR-close | First attempt (3d44bff1) was a GH Actions step. Replaced with in-cluster CronJob (b31617e7) because: (1) single source of OAuth credentials (sops bundle, not duplicated into GH Actions secrets); (2) catches orphans from non-PR-event paths (snapshot rollback, `kubectl delete namespace`, operator restart); (3) survives GH Actions outages. Trade-off: up to 1 h delay vs immediate cleanup — acceptable since only the next deploy of the same PR number is gated on cleanup. |
| `ttlSecondsAfterFinished` dropped on setup Job in argocdMode | Without dropping it: K8s GC's the completed Job after 24 h, ArgoCD selfHeal sees it missing in cluster + present in git, re-creates → migrations re-run every 24 h. Migrations are idempotent so it's harmless but noisy. Dropping TTL leaves the Completed Job in place; ArgoCD's Force=true,Replace=true delete-then-creates it on the next genuine sync triggered by a commit. |

---

## Glossary

| Term | What it means here |
|---|---|
| **Tailnet** | Your private Tailscale network. MagicDNS suffix `<tailnet-name>.ts.net`. |
| **MagicDNS** | Tailscale's automatic DNS for tailnet hostnames. Devices register a short hostname; tailnet members resolve `<short>.<tailnet>.ts.net` (and often just `<short>`) without manual config. |
| **k3s** | A Kubernetes distribution packaged as one binary and one systemd unit, with containerd, flannel, CoreDNS and a local-path provisioner built in. Same API as upstream k8s; lighter footprint. |
| **AppProject** (ArgoCD) | A boundary inside ArgoCD: which repos can sources come from, which namespaces can resources land in, which cluster (we have one). |
| **Application** (ArgoCD) | A single deployable unit: source(s) + destination + sync policy. Reconciled by ArgoCD continuously. |
| **ApplicationSet** | An ArgoCD CRD that **generates** Applications from a template + a generator (PR generator, git generator, cluster generator, …). |
| **`$values` multi-source** | ArgoCD pattern where the chart and a values file come from different "sources" (or the same repo declared twice). Lets us layer a shared overlay (`preview-base.values.yaml`) on top of any number of chart instances without duplicating values. |
| **sync wave** | ArgoCD ordering primitive: resources with smaller `argocd.argoproj.io/sync-wave` apply first. We currently use the default wave for everything (see argocdMode discussion). |
| **Sync hook** | ArgoCD's translation of Helm hooks (or its own `argocd.argoproj.io/hook` annotation) into phased apply. Hook resources are isolated from non-hook resources in their phase — why naïve `helm.sh/hook: pre-install` on the setup Job breaks under ArgoCD. |
| **TS Operator** | The Tailscale Kubernetes Operator. Watches `Ingress`/`Service` with the `tailscale` className/loadBalancerClass and provisions per-resource tailnet proxy pods. |
| **Containerboot** | The Tailscale binary the operator's proxy pods run. Reads `TS_HOSTNAME`, `TS_AUTHKEY`, etc. from env. |

---

## Reading order

### "I just want a working preview as fast as possible"

1. [`infra/README.md`](../../../infra/README.md) once #1863 lands. For now: ask in chat for the sops age key, then `make -C infra bootstrap VM=user@vm-ip`. Label your PR `preview`. Wait ~5 min. The sticky comment posts the hostname.
2. If anything looks wrong: [Failure modes section](#failure-modes--recovery-mini-runbook).

### "I want to understand the system before changing anything"

1. [Big picture](#big-picture) — three-loop overview.
2. [Logical layout: ArgoCD topology](#logical-layout-argocd-topology) — what files declare what.
3. [PR lifecycle](#pr-lifecycle-end-to-end-timeline) — what happens between "label" and "Healthy".
4. [Component-by-component](#component-by-component) — pick whichever you're touching.
5. [Design decisions](#design-decisions-the-why) — the trade-offs that aren't obvious from the code.

### "I'm onboarding to ops"

1. [Physical layout](#physical-layout) — what runs where.
2. [Failure modes](#failure-modes--recovery-mini-runbook).
3. [PR lifecycle](#pr-lifecycle-end-to-end-timeline).
4. [Glossary](#glossary).
5. Then read the runbook in `infra/README.md` when #1863 lands.

---

## References

| Where | What |
|---|---|
| Epic | [#1852](https://github.com/denisvmedia/inventario/issues/1852) — preview-env infrastructure |
| Issues that landed | [#1853](https://github.com/denisvmedia/inventario/issues/1853), [#1854](https://github.com/denisvmedia/inventario/issues/1854), [#1855](https://github.com/denisvmedia/inventario/issues/1855), [#1856](https://github.com/denisvmedia/inventario/issues/1856), [#1858](https://github.com/denisvmedia/inventario/issues/1858), [#1890](https://github.com/denisvmedia/inventario/issues/1890) |
| Spikes / decision threads | [#1867](https://github.com/denisvmedia/inventario/issues/1867) — vcluster + ArgoCD pivot discussion |
| Open follow-ups | [#1882](https://github.com/denisvmedia/inventario/issues/1882) (chart TLS secretName), [#1883](https://github.com/denisvmedia/inventario/issues/1883) (admin password from sops), [#1884](https://github.com/denisvmedia/inventario/issues/1884) (in-place ArgoCD migrations), [#1892](https://github.com/denisvmedia/inventario/issues/1892) (expose ArgoCD UI + Kubernetes API as tailnet services) |
| Shipped follow-ups | [#1885](https://github.com/denisvmedia/inventario/issues/1885) (master auto-rollout via the git-generator `inventario-master-preview` ApplicationSet) |
| User-facing README | [#1863](https://github.com/denisvmedia/inventario/issues/1863) (in flight) |
| PR that landed everything described here | [#1881](https://github.com/denisvmedia/inventario/pull/1881) |
