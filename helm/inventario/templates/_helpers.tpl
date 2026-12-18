{{- define "inventario.name" -}}
{{- .Chart.Name | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "inventario.fullname" -}}
{{- printf "%s-%s" .Release.Name (include "inventario.name" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "inventario.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "inventario.labels" -}}
helm.sh/chart: {{ include "inventario.chart" . }}
app.kubernetes.io/name: {{ include "inventario.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- with .Chart.AppVersion }}
app.kubernetes.io/version: {{ . | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}

{{- define "inventario.selectorLabels" -}}
app.kubernetes.io/name: {{ include "inventario.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "inventario.appSelectorLabels" -}}
{{- include "inventario.selectorLabels" . }}
app.kubernetes.io/component: web
{{- end -}}

{{/*
Canonical, stable-ordered list of worker group keys. Each entry must
match both a run.workers.<key> values block and exactly one worker-group
identifier accepted by `run workers --workers-only=<cli-id>`. Groups
consolidate individual worker families sharing an operational profile;
see go/cmd/inventario/run/workers/selector.go for composition.
*/}}
{{- define "inventario.workerRoles" -}}
archive emails housekeeping media
{{- end -}}

{{/*
Translate a worker-group key (as it appears in values.run.workers.*)
to the CLI identifier accepted by `--workers-only`. Group ids are
already CLI-shaped, so this is an identity mapping kept as a helper
in case future aliases are needed.
Usage: include "inventario.workerCliId" "housekeeping"
*/}}
{{- define "inventario.workerCliId" -}}
{{ . }}
{{- end -}}

{{/*
Compute whether any worker role is enabled. Emits "true" or empty.
*/}}
{{- define "inventario.anyWorkerEnabled" -}}
{{- $any := false -}}
{{- range $role := splitList " " (include "inventario.workerRoles" .) -}}
  {{- $cfg := index $.Values.run.workers $role -}}
  {{- if and $cfg $cfg.enabled -}}{{- $any = true -}}{{- end -}}
{{- end -}}
{{- if $any -}}true{{- end -}}
{{- end -}}

{{/*
Compute whether split mode is active. Split mode is gated on the
API-server: run.apiserver.enabled=true. Workers without an apiserver
are rejected by validateRunMode.
*/}}
{{- define "inventario.splitEnabled" -}}
{{- if .Values.run.apiserver.enabled -}}true{{- end -}}
{{- end -}}

{{/*
Validate the run topology. Fails the render when:
- run.all and any split role (apiserver or worker) are both enabled
  (mutually exclusive), or
- any worker is enabled while run.apiserver.enabled=false
  (workers-only mode is not supported — there is nobody to serve
  the HTTP API and the chart-managed Service / Ingress / NOTES
  would dangle), or
- no topology is active.
*/}}
{{- define "inventario.validateRunMode" -}}
{{- $all := .Values.run.all.enabled -}}
{{- $apiserver := .Values.run.apiserver.enabled -}}
{{- $anyWorker := eq (include "inventario.anyWorkerEnabled" .) "true" -}}
{{- if and $all (or $apiserver $anyWorker) -}}
{{- fail "run.all.enabled and split roles (run.apiserver or run.workers.<group>) are mutually exclusive. Set run.all.enabled=false when using split Deployments." -}}
{{- end -}}
{{- if and $anyWorker (not $apiserver) -}}
{{- fail "run.apiserver.enabled=true is required when any run.workers.<group>.enabled=true. Workers-only mode is not supported by this chart — enable run.apiserver alongside the workers." -}}
{{- end -}}
{{- if not (or $all $apiserver) -}}
{{- fail "No run topology is active. Enable run.all (combined) or run.apiserver (split; workers optional)." -}}
{{- end -}}
{{- end -}}

{{/*
Base name used to derive split-mode resource names. The base is
truncated short enough to leave room for the longest known suffix
(`-worker-housekeeping`, 20 chars) so concatenated names never
collapse onto each other or onto inventario.fullname after the
trailing trunc 63 in printf-then-trunc patterns. Resulting names
remain unique per release because both inventario.fullname and
this base are derived from .Release.Name + chart name.
*/}}
{{- define "inventario.splitBaseName" -}}
{{- printf "%s-%s" .Release.Name (include "inventario.name" .) | trunc 43 | trimSuffix "-" -}}
{{- end -}}

{{/*
Resource name for the API-server split Deployment. The base is
pre-truncated by inventario.splitBaseName so the `-apiserver`
suffix is never lost to `trunc 63`.
*/}}
{{- define "inventario.apiserverName" -}}
{{- printf "%s-apiserver" (include "inventario.splitBaseName" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Resource name for a per-worker-group Deployment. The base is
pre-truncated by inventario.splitBaseName so the `-worker-<role>`
suffix is never lost to `trunc 63`.
Usage: include "inventario.workerName" (dict "root" . "role" "media")
*/}}
{{- define "inventario.workerName" -}}
{{- $cli := include "inventario.workerCliId" .role -}}
{{- printf "%s-worker-%s" (include "inventario.splitBaseName" .root) $cli | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
Prometheus scrape annotations for a pod, emitted ONLY when
.Values.metrics.podAnnotations.enabled is true. The app always serves
/metrics; these annotations just let an operator-less Prometheus
(kubernetes_sd_configs role: pod) discover the pod. The port differs by
role — the API pods pass "3333", workers pass their probe port — so it is
taken as an argument rather than hard-coded.
Usage (drop under spec.template.metadata.annotations):
  {{- include "inventario.metricsPodAnnotations" (dict "root" . "port" "3333") | nindent 8 }}
Renders nothing when disabled, so callers must still guard the parent
`annotations:` key so it is never emitted empty.
*/}}
{{- define "inventario.metricsPodAnnotations" -}}
{{- if .root.Values.metrics.podAnnotations.enabled -}}
prometheus.io/scrape: "true"
prometheus.io/port: {{ .port | quote }}
prometheus.io/path: "/metrics"
{{- end -}}
{{- end -}}

{{/*
Component selector labels for the combined (run.all) Deployment.
Alias of appSelectorLabels kept for explicitness.
*/}}
{{- define "inventario.allSelectorLabels" -}}
{{ include "inventario.appSelectorLabels" . }}
{{- end -}}

{{/*
Component selector labels for the split API-server Deployment.
*/}}
{{- define "inventario.apiserverSelectorLabels" -}}
{{- include "inventario.selectorLabels" . }}
app.kubernetes.io/component: apiserver
{{- end -}}

{{/*
Component selector labels for a worker Deployment.
Usage: include "inventario.workerSelectorLabels" (dict "root" . "role" "media")
*/}}
{{- define "inventario.workerSelectorLabels" -}}
{{- $cli := include "inventario.workerCliId" .role -}}
{{ include "inventario.selectorLabels" .root }}
app.kubernetes.io/component: {{ printf "worker-%s" $cli }}
{{- end -}}

{{/*
Deep-merge the role-specific worker values block over run.workers.common.
Returns the merged dict. The caller is expected to deepCopy the result
before mutating.
Usage: $cfg := include "inventario.workerConfig" (dict "root" . "role" "media") | fromYaml
(or use a with-$ pattern when only selected fields are read).
*/}}
{{- define "inventario.workerConfig" -}}
{{- $common := deepCopy .root.Values.run.workers.common -}}
{{- $role := index .root.Values.run.workers .role -}}
{{- $override := deepCopy (default (dict) $role) -}}
{{- $merged := mustMergeOverwrite $common $override -}}
{{- toYaml $merged -}}
{{- end -}}

{{/*
Build the HPA metrics list for an autoscaling block. CPU and memory
target utilization percentages turn into Resource metric entries;
any extra entries from `<block>.metrics` are appended verbatim.
Fails the render when autoscaling.enabled=true but no metric ends
up configured (empty `spec.metrics` is invalid for autoscaling/v2).
The `scope` arg names the offending values path in the error.
Usage:
  include "inventario.hpaMetrics" (dict "cfg" .Values.run.all.autoscaling "scope" "run.all")
Returns the indented YAML list ready to drop under `metrics:` with
`{{- include "inventario.hpaMetrics" ... | nindent 4 }}`.
*/}}
{{- define "inventario.hpaMetrics" -}}
{{- $cfg := .cfg -}}
{{- $metrics := list -}}
{{- if $cfg.targetCPUUtilizationPercentage -}}
{{- $metrics = append $metrics (dict "type" "Resource" "resource" (dict "name" "cpu" "target" (dict "type" "Utilization" "averageUtilization" (int $cfg.targetCPUUtilizationPercentage)))) -}}
{{- end -}}
{{- if $cfg.targetMemoryUtilizationPercentage -}}
{{- $metrics = append $metrics (dict "type" "Resource" "resource" (dict "name" "memory" "target" (dict "type" "Utilization" "averageUtilization" (int $cfg.targetMemoryUtilizationPercentage)))) -}}
{{- end -}}
{{- with $cfg.metrics -}}
{{- $metrics = concat $metrics . -}}
{{- end -}}
{{- if not $metrics -}}
{{- fail (printf "%s.autoscaling.enabled=true but no metrics are configured. Set %s.autoscaling.targetCPUUtilizationPercentage, .targetMemoryUtilizationPercentage, or add entries to .metrics — an empty spec.metrics list is invalid for autoscaling/v2." .scope .scope) -}}
{{- end -}}
{{- toYaml $metrics -}}
{{- end -}}

{{/*
True when the apiserver endpoint is served by an internally-rendered
Deployment (either run.all or run.apiserver). Used by Service and
Ingress to decide whether to emit.
*/}}
{{- define "inventario.apiserverRendered" -}}
{{- if or .Values.run.all.enabled .Values.run.apiserver.enabled -}}true{{- end -}}
{{- end -}}

{{/*
Selector labels used by the apiserver Service/Ingress. Matches
whichever Deployment (all or apiserver) is currently enabled.
*/}}
{{- define "inventario.apiserverServiceSelectorLabels" -}}
{{- if .Values.run.all.enabled -}}
{{ include "inventario.allSelectorLabels" . }}
{{- else -}}
{{ include "inventario.apiserverSelectorLabels" . }}
{{- end -}}
{{- end -}}

{{- define "inventario.serviceAccountName" -}}
{{- if .Values.serviceAccount.create -}}
{{- default (include "inventario.fullname" .) .Values.serviceAccount.name -}}
{{- else -}}
{{- default "default" .Values.serviceAccount.name -}}
{{- end -}}
{{- end -}}

{{- define "inventario.secretName" -}}
{{- default (printf "%s-secret" (include "inventario.fullname" .)) .Values.secrets.existingSecret -}}
{{- end -}}

{{/*
Effective metrics bearer token (#2102). metrics.token is the primary knob;
secrets.metricsToken is an explicit alias/override. Empty when neither is set,
which means /metrics stays open (the app logs a one-time warning). Ignored when
secrets.existingSecret is used — the operator supplies INVENTARIO_RUN_METRICS_TOKEN
in that Secret instead.
*/}}
{{- define "inventario.metricsToken" -}}
{{- default .Values.metrics.token .Values.secrets.metricsToken -}}
{{- end -}}

{{/*
Whether a bearer token guards /metrics. True when secrets.existingSecret is set
(we cannot read its contents, so we assume the operator provided
INVENTARIO_RUN_METRICS_TOKEN and wire the ServiceMonitor's authorization stanza),
or when an inline metrics token resolves to a non-empty value.
*/}}
{{- define "inventario.metricsTokenEnabled" -}}
{{- if .Values.secrets.existingSecret -}}
true
{{- else if (include "inventario.metricsToken" .) -}}
true
{{- end -}}
{{- end -}}

{{/*
The backup signing key from secrets.backupSigningKey, or empty when unset. The
app takes only 64 hex characters or exactly 32 bytes and refuses to start on
anything else, so the render fails here instead of every pod at startup. With
secrets.existingSecret the chart renders no Secret, so a value here would be
dropped without a word; that fails the render too. configmap.yaml includes
this in every mode, so both checks run with existingSecret as well.
*/}}
{{- define "inventario.backupSigningKey" -}}
{{- $key := toString (default "" .Values.secrets.backupSigningKey) -}}
{{- if $key -}}
{{- if .Values.secrets.existingSecret -}}
{{- fail (printf "secrets.backupSigningKey is ignored with secrets.existingSecret: put INVENTARIO_RUN_BACKUP_SIGNING_KEY in the Secret %s and leave secrets.backupSigningKey empty." .Values.secrets.existingSecret) -}}
{{- end -}}
{{- if not (or (regexMatch "^[0-9a-fA-F]{64}$" $key) (eq (len $key) 32)) -}}
{{- fail (printf "secrets.backupSigningKey must be 64 hex characters (openssl rand -hex 32) or exactly 32 bytes, got %d bytes. Pass it with --set-string." (len $key)) -}}
{{- end -}}
{{- $key -}}
{{- end -}}
{{- end -}}

{{- define "inventario.demoPostgresName" -}}
{{- printf "%s-demo-postgres" (include "inventario.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "inventario.demoPostgresSecretName" -}}
{{- printf "%s-credentials" (include "inventario.demoPostgresName" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "inventario.demoPostgresInitName" -}}
{{- printf "%s-init" (include "inventario.demoPostgresName" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "inventario.demoPostgresPvcName" -}}
{{- printf "%s-data" (include "inventario.demoPostgresName" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "inventario.demoRedisName" -}}
{{- printf "%s-demo-redis" (include "inventario.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "inventario.demoMinioName" -}}
{{- printf "%s-demo-minio" (include "inventario.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "inventario.demoMinioSecretName" -}}
{{- printf "%s-credentials" (include "inventario.demoMinioName" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "inventario.demoMinioPvcName" -}}
{{- printf "%s-data" (include "inventario.demoMinioName" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "inventario.demoMinioBucketJobName" -}}
{{- printf "%s-create-bucket" (include "inventario.demoMinioName" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "inventario.demoMailpitName" -}}
{{- printf "%s-demo-mailpit" (include "inventario.fullname" .) | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/*
mailpitIngressHost — full FQDN the Mailpit web UI is published at.

Defaults to "mail-"-prefixing the app's first ingress host so each demo
environment gets a sibling tailnet node (mail-<app-host>) with zero
per-environment wiring — the app ingress host is already layered per-Application
in infra/argocd/applicationset-*.yaml, so master/PR/longevity all derive
correctly. Override with demo.mailpit.ingress.host for non-derivable setups.
*/}}
{{- define "inventario.mailpitIngressHost" -}}
{{- $explicit := .Values.demo.mailpit.ingress.host | default "" | trim -}}
{{- if $explicit -}}
{{- $explicit -}}
{{- else if .Values.ingress.hosts -}}
{{- printf "mail-%s" (index .Values.ingress.hosts 0).host -}}
{{- end -}}
{{- end -}}

{{/*
mailpitTsHostname — the tailscale.com/hostname (first DNS label, no tailnet
suffix; the TS operator appends the suffix from MagicDNS) for the Mailpit
Ingress. Derived from the resolved Mailpit ingress host unless overridden.
*/}}
{{- define "inventario.mailpitTsHostname" -}}
{{- $explicit := .Values.demo.mailpit.ingress.tsHostname | default "" | trim -}}
{{- if $explicit -}}
{{- $explicit -}}
{{- else -}}
{{- include "inventario.mailpitIngressHost" . | splitList "." | first -}}
{{- end -}}
{{- end -}}

{{/*
publicUrl — external base URL used in transactional email links. Prefers an
explicit app.publicUrl; in demo-mailpit mode it falls back to
https://<first ingress host> so verification / invite / reset links resolve to
the same tailnet node the demo is served on, again without per-environment
wiring. Outside demo-mailpit mode the historical empty default is preserved.

NOTE: the fallback derives from the APP's ingress host, not the Mailpit one —
the public URL is where the app (and its email links) live. If demo.mailpit is
on with an explicit demo.mailpit.ingress.host but an EMPTY ingress.hosts (the
app has no ingress host to derive from), set app.publicUrl explicitly; an empty
public URL is rejected at boot for the smtp provider (ValidateEmailPublicURLConfig),
so this fails loudly rather than silently shipping broken links.
*/}}
{{- define "inventario.publicUrl" -}}
{{- $explicit := .Values.app.publicUrl | default "" | trim -}}
{{- if $explicit -}}
{{- $explicit -}}
{{- else if and .Values.demo.mailpit.enabled .Values.ingress.hosts -}}
{{- printf "https://%s" (index .Values.ingress.hosts 0).host -}}
{{- end -}}
{{- end -}}

{{- define "inventario.dbDsn" -}}
{{- if .Values.demo.postgresql.enabled -}}
{{- printf "postgres://%s:%s@%s:5432/%s?sslmode=disable" .Values.demo.postgresql.username .Values.demo.postgresql.password (include "inventario.demoPostgresName" .) .Values.demo.postgresql.database -}}
{{- else -}}
{{- required "secrets.dbDsn must be set when demo.postgresql.enabled=false and secrets.existingSecret is empty" (.Values.secrets.dbDsn | trim) -}}
{{- end -}}
{{- end -}}

{{- define "inventario.migratorDsn" -}}
{{- if .Values.secrets.migratorDbDsn -}}
{{- .Values.secrets.migratorDbDsn -}}
{{- else if .Values.demo.postgresql.enabled -}}
{{- printf "postgres://%s:%s@%s:5432/%s?sslmode=disable" .Values.demo.postgresql.migratorUser .Values.demo.postgresql.migratorPassword (include "inventario.demoPostgresName" .) .Values.demo.postgresql.database -}}
{{- else -}}
{{- include "inventario.dbDsn" . -}}
{{- end -}}
{{- end -}}

{{- define "inventario.superuserDsn" -}}
{{- if .Values.setupJob.bootstrap.superuserDsn -}}
{{- .Values.setupJob.bootstrap.superuserDsn -}}
{{- else if .Values.demo.postgresql.enabled -}}
{{- printf "postgres://%s:%s@%s:5432/%s?sslmode=disable" .Values.demo.postgresql.username .Values.demo.postgresql.password (include "inventario.demoPostgresName" .) .Values.demo.postgresql.database -}}
{{- else -}}
{{- include "inventario.dbDsn" . -}}
{{- end -}}
{{- end -}}

{{- define "inventario.redisUrl" -}}
{{- if .Values.demo.redis.enabled -}}
{{- printf "redis://%s:6379/0" (include "inventario.demoRedisName" .) -}}
{{- end -}}
{{- end -}}

{{/*
Whether schema migrations run from an init container on the app Deployment(s)
rather than from the setup Job. Returns the string "true" or "false".

This is the ordering that has no old-image/new-schema window: the migration
runs in the same pod revision as the image it is for, so no old pod ever
serves traffic against a schema it was not built against. It arrived with
ArgoCD support (#1884) and was reachable only through argocdMode, which left
plain-Helm and Helmfile installs on the weaker hook ordering without saying so
(#2086).

setupJob.migrateInInitContainer decides it. Left unset it follows argocdMode,
so nothing changes for an existing install of either kind; set it true to get
the same ordering under plain Helm, or false to keep the hook ordering under
ArgoCD.

Usage:
  {{- if eq (include "inventario.migrateInPod" .) "true" }}
*/}}
{{- define "inventario.migrateInPod" -}}
{{- if kindIs "bool" .Values.setupJob.migrateInInitContainer -}}
{{- .Values.setupJob.migrateInInitContainer -}}
{{- else -}}
{{- .Values.setupJob.argocdMode -}}
{{- end -}}
{{- end -}}

{{/*
Migration init container, used by the app Deployment(s) when migrations run
in the pod so the schema is brought up to date by the same pod revision that
runs the new image (approach A from #1884). Runs `inventario db migrate up` with MIGRATOR_DB_DSN
(falling back to INVENTARIO_DB_DSN); identical retry-loop semantics to the
setup Job's migrate step. Idempotent — re-runs on every pod start, no-ops
when schema is already at the embedded max version.

The container's name is hard-coded `migrate` so callers don't pick the wrong
name; rolling-update / advisory-lock semantics make concurrent runs safe
across replicas.

Usage:
  {{ include "inventario.migrateInitContainer" . | nindent 8 }}
The caller is expected to render this list item under `initContainers:`.
*/}}
{{- define "inventario.migrateInitContainer" -}}
{{- $secretName := include "inventario.secretName" . -}}
{{- $imageTag := default .Chart.AppVersion .Values.image.tag -}}
- name: migrate
  image: {{ printf "%s:%s" .Values.image.repository $imageTag | quote }}
  imagePullPolicy: {{ .Values.image.pullPolicy }}
  command: ["sh", "-c"]
  args:
    - |
      set -eu
      export INVENTARIO_DB_DSN="${MIGRATOR_DB_DSN:-$APP_DB_DSN}"
      attempts={{ int .Values.dbRetry.attempts }}
      interval={{ int .Values.dbRetry.intervalSeconds }}
      i=1
      while [ "$i" -le "$attempts" ]; do
        set +e
        inventario db migrate up
        status=$?
        set -e
        if [ "$status" -eq 0 ]; then
          echo "Schema migrations completed successfully"
          exit 0
        fi
        # Exit 3 means a previous attempt left a migration half-applied.
        # Ptah refuses to re-run it and no retry will change that, so stop
        # here rather than spending the rest of the budget reaching the same
        # answer with the real error scrolled out of view (#2416).
        if [ "$status" -eq 3 ]; then
          echo "Schema migrations stopped: a migration is recorded as dirty."
          echo "Reconcile the schema and the revision row before retrying."
          exit "$status"
        fi
        # Exit 4 means the database's migration history does not match this
        # release's migrations: a gap below newer migrations, a changed
        # file, an applied migration with no file, or a pending migration
        # older than the newest applied one. That is as settled as a dirty
        # one (#3127).
        if [ "$status" -eq 4 ]; then
          echo "Schema migrations stopped: the database's migration history does not match this release."
          echo "The error above names the migration; see 'inventario db migrate up --help'."
          exit "$status"
        fi
        echo "Migration attempt $i/$attempts failed (exit $status), retrying in ${interval}s..."
        i=$((i + 1))
        sleep "$interval"
      done
      echo "Schema migrations failed after $attempts attempts"
      exit 1
  env:
    - name: APP_DB_DSN
      {{- if .Values.demo.postgresql.enabled }}
      value: {{ include "inventario.dbDsn" . | quote }}
      {{- else }}
      valueFrom:
        secretKeyRef:
          name: {{ $secretName }}
          key: INVENTARIO_DB_DSN
      {{- end }}
    - name: MIGRATOR_DB_DSN
      {{- if .Values.demo.postgresql.enabled }}
      value: {{ include "inventario.migratorDsn" . | quote }}
      {{- else }}
      valueFrom:
        secretKeyRef:
          name: {{ $secretName }}
          key: MIGRATOR_DB_DSN
          optional: true
      {{- end }}
  {{- with .Values.containerSecurityContext }}
  securityContext:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  volumeMounts:
    - name: tmp
      mountPath: /tmp
    {{- with .Values.extraVolumeMounts }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
{{- end -}}

{{- define "inventario.uploadLocation" -}}
{{- if .Values.demo.minio.enabled -}}
{{- printf "s3://%s?prefix=%s&region=us-east-1&endpoint=%s&s3ForcePathStyle=true" .Values.demo.minio.bucket .Values.demo.minio.prefix (include "inventario.minioEndpointUrl" .) -}}
{{- else -}}
{{- .Values.app.uploadLocation -}}
{{- end -}}
{{- end -}}

{{- define "inventario.minioEndpoint" -}}
{{- if .Values.demo.minio.enabled -}}
{{- printf "%s:9000" (include "inventario.demoMinioName" .) -}}
{{- end -}}
{{- end -}}

{{- define "inventario.minioEndpointUrl" -}}
{{- if .Values.demo.minio.enabled -}}
{{- printf "http://%s" (include "inventario.minioEndpoint" .) -}}
{{- end -}}
{{- end -}}

{{/*
demoRecreatePodAnnotations — pod-template annotations that force an emptyDir-backed
demo datastore (Postgres / MinIO / Redis) to be RECREATED, and thereby WIPED, on
every deploy whose resolved app image tag changes.

Why this exists (the disposable-master model):
  The preview platform runs two long-lived envs off the SAME master image pin:
    * inv-vcl01-master    — meant to be DISPOSABLE: a fresh, empty demo dataset
                            each merge (so stale rows — e.g. an old back-office
                            operator — never linger).
    * inv-vcl01-longevity — DURABLE: PVC-backed + Velero-backed; its data MUST
                            survive every deploy.
  A master push only rolls the app Deployment + setup/init-data Jobs; the
  demo-postgres / demo-minio pods survive app redeploys, so on emptyDir their
  state ACCUMULATES across merges and master never actually resets. Keying a
  pod-template annotation to the per-commit image tag (`sha-<7>` on master)
  changes the pod template every merge → the pod is recreated → its emptyDir is
  wiped → the wave -5 setup Job + wave +5 init-data Job re-migrate, re-seed, and
  (via #2001's idempotent `--ensure`) re-create the sops-sourced operator on the
  clean store.

Hard safety guard (impossible to wipe durable data):
  This annotation is emitted ONLY when persistence is DISABLED for that store. If
  a caller is configured with `demo.recreateOnDeploy: true` AND persistence on
  (the longevity profile, gated by demo.<store>.persistence.enabled), rendering
  FAILS LOUDLY — a roll-wipe of a PVC-backed store would be silent data loss, so
  we refuse to render rather than annotate. Net effect: even an accidental
  recreateOnDeploy=true on longevity can NEVER roll-wipe its Velero-backed PVCs.

Usage (caller passes a dict so the helper knows which store's persistence to check):
  {{- include "inventario.demoRecreatePodAnnotations"
        (dict "root" $ "store" "postgresql" "persistenceEnabled" .Values.demo.postgresql.persistence.enabled) }}
  Render under the pod template's `metadata.annotations:`; emits nothing (a no-op)
  unless recreateOnDeploy is true on an emptyDir-backed store.
*/}}
{{- define "inventario.demoRecreatePodAnnotations" -}}
{{- $root := .root -}}
{{- if $root.Values.demo.recreateOnDeploy -}}
{{- if .persistenceEnabled -}}
{{- fail (printf "demo.recreateOnDeploy=true is incompatible with demo persistence: store %q has persistence.enabled=true. recreateOnDeploy rolls the demo pod on every deploy, which WIPES an emptyDir store — on a PVC-backed (e.g. longevity) store that would be silent data loss. Disable recreateOnDeploy for any env with demo persistence on; it is intended ONLY for the disposable, emptyDir-backed master env." .store) -}}
{{- end -}}
{{- $imageTag := default $root.Chart.AppVersion $root.Values.image.tag -}}
checksum/recreate-on-deploy: {{ $imageTag | quote }}
{{- end -}}
{{- end -}}

{{/*
The init-data script: data migrations, the back-office bootstrap, and the
optional seed. Both Jobs that run it talk to the same database and have to
behave identically, so it lives here instead of in either of them. It was
copied between the two, and the copies had already begun to diverge in their
comments (#2086).

Runs as `sh -c` under `set -eu`, and takes the root context for dbRetry.*.
The Job supplies APP_DB_DSN, MIGRATOR_DB_DSN and the INVENTARIO_MIGRATE_DATA_*
environment the script reads.

`indent` pads blank lines with spaces, so the `replace` puts them back the way
a hand-written block scalar has them.

Usage:
  args:
    - |
      {{- include "inventario.initDataScript" . | nindent 6 | replace "\n      \n" "\n\n" }}
*/}}
{{- define "inventario.initDataScript" -}}
set -eu
# The admin's email: the SETUP_ADMIN_EMAIL key of the Secret wins over
# setupJob.initData.adminEmail, so a real address need not be in the values.
if [ -n "${SETUP_ADMIN_EMAIL:-}" ]; then
  INVENTARIO_MIGRATE_DATA_ADMIN_EMAIL="$SETUP_ADMIN_EMAIL"
fi
export INVENTARIO_DB_DSN="${MIGRATOR_DB_DSN:-$APP_DB_DSN}"
# Shared with the `migrate` init container (dbRetry.*). These two wait on
# the same database, and when their budgets diverged a stall the init
# container rode out failed this Job alone, and with it
# `helm install --wait-for-jobs` (#2243).
attempts={{ int .Values.dbRetry.attempts }}
interval={{ int .Values.dbRetry.intervalSeconds }}
i=1
while [ "$i" -le "$attempts" ]; do
  if inventario db migrate data \
    --default-tenant-name="$INVENTARIO_MIGRATE_DATA_DEFAULT_TENANT_NAME" \
    --default-tenant-slug="$INVENTARIO_MIGRATE_DATA_DEFAULT_TENANT_SLUG" \
    --admin-email="$INVENTARIO_MIGRATE_DATA_ADMIN_EMAIL" \
    --admin-password="$INVENTARIO_MIGRATE_DATA_ADMIN_PASSWORD" \
    --admin-name="$INVENTARIO_MIGRATE_DATA_ADMIN_NAME"; then
    break
  fi
  echo "Initial data attempt $i/$attempts failed, retrying in ${interval}s..."
  i=$((i + 1))
  sleep "$interval"
done
if [ "$i" -gt "$attempts" ]; then
  echo "Initial data setup failed after $attempts attempts"
  exit 1
fi

# Auto-provision the back-office (platform-operator) identity for
# /backoffice/login when enabled (#1967). Demo/preview only —
# gated by backofficeUser.enabled. --ensure makes this a no-op
# (exit 0) whenever ANY operator already exists, including one
# seeded with a different email than this chart passes: a fresh
# install (count=0) still CREATES the operator, while an
# already-bootstrapped env (master/longevity) reports "nothing to
# do" instead of failing the Job (which would red ArgoCD Degraded).
# The bootstrap command reuses the INVENTARIO_DB_DSN exported above
# (migrator DSN).
if [ "${BACKOFFICE_USER_ENABLED:-false}" = "true" ]; then
  if [ -z "${INVENTARIO_BACKOFFICE_BOOTSTRAP_PASSWORD:-}" ]; then
    echo "backofficeUser.enabled=true but BACKOFFICE_USER_PASSWORD is empty; refusing to provision an operator with an uncapturable auto-generated password (set setupJob.initData.backofficeUserPassword for PR previews, or the BACKOFFICE_USER_PASSWORD key in secrets.existingSecret / the sops bundle for master+longevity)"
    exit 1
  fi
  # Operator identity: prefer the sops-sourced BACKOFFICE_USER_EMAIL
  # (apply-secrets.sh materializes it into inventario-admin from the
  # bundle's backoffice.email on master/longevity) so /backoffice/login
  # uses the bundle-defined address; fall back to the chart's
  # backofficeUser.email when the Secret key is absent (PR previews). (#1967)
  bo_email="${BACKOFFICE_USER_EMAIL:-$INVENTARIO_BACKOFFICE_BOOTSTRAP_EMAIL}"
  k=1
  while [ "$k" -le "$attempts" ]; do
    if inventario backoffice bootstrap \
      --email="$bo_email" \
      --name="$INVENTARIO_BACKOFFICE_BOOTSTRAP_NAME" \
      --role="$INVENTARIO_BACKOFFICE_BOOTSTRAP_ROLE" \
      --password="$INVENTARIO_BACKOFFICE_BOOTSTRAP_PASSWORD" \
      --mfa-enforced="$INVENTARIO_BACKOFFICE_BOOTSTRAP_MFA_ENFORCED" \
      --ensure; then
      break
    fi
    echo "Back-office bootstrap attempt $k/$attempts failed, retrying in ${interval}s..."
    k=$((k + 1))
    sleep "$interval"
  done
  if [ "$k" -gt "$attempts" ]; then
    echo "Back-office bootstrap failed after $attempts attempts"
    exit 1
  fi
fi

if [ "${SEED_DATABASE:-false}" != "true" ]; then
  echo "Skipping database seeding"
  exit 0
fi

if [ "${SETUP_SKIP_SEED_ON_UPGRADE:-false}" = "true" ]; then
  echo "Skipping database seeding during an upgrade to avoid duplicate demo data"
  exit 0
fi

export INVENTARIO_DB_DSN="${INVENTARIO_SEED_DB_DSN:-$APP_DB_DSN}"
seed_addr="${INVENTARIO_RUN_ADDR:-:3333}"
case "$seed_addr" in
  :*)
    seed_url="http://127.0.0.1${seed_addr}"
    ;;
  0.0.0.0:*)
    seed_url="http://127.0.0.1:${seed_addr#*:}"
    ;;
  localhost:*|127.0.0.1:*)
    seed_url="http://${seed_addr}"
    ;;
  *)
    echo "Unsupported INVENTARIO_RUN_ADDR '$seed_addr' for in-job seeding; falling back to http://127.0.0.1:3333"
    seed_url="http://127.0.0.1:3333"
    ;;
esac

inventario run &
server_pid=$!
trap 'kill "$server_pid" 2>/dev/null || true; wait "$server_pid" 2>/dev/null || true' EXIT

j=1
while [ "$j" -le 30 ]; do
  if curl -sf "${seed_url}/readyz" > /dev/null; then
    break
  fi
  echo "Waiting for temporary server... attempt $j/30"
  j=$((j + 1))
  sleep 1
done
if [ "$j" -gt 30 ]; then
  echo "Temporary server did not become ready for seeding"
  exit 1
fi

seed_json=$(printf '{"user_email":"%s","tenant_slug":"%s"}' \
  "$INVENTARIO_MIGRATE_DATA_ADMIN_EMAIL" \
  "$INVENTARIO_MIGRATE_DATA_DEFAULT_TENANT_SLUG")
printf '%s' "$seed_json" | curl -fsS -X POST \
  -H 'Content-Type: application/json' \
  --data-binary @- \
  "${seed_url}/api/v1/seed"
echo

kill "$server_pid" 2>/dev/null || true
wait "$server_pid" 2>/dev/null || true
trap - EXIT
{{- end -}}

{{/*
inventario.intEnv renders an integer setting for an environment variable;
call it with a dict of "key", the values key for error messages, and "value".
Helm loads YAML numbers as float64, and quote alone renders 1000000 as
"1e+06", which the server refuses, so a number goes through int64; a number
with a fraction fails the render rather than lose it. A null or empty value
renders as "", which the server reads as unset, so the built-in default
applies; any other string is passed on as it is, so the server can name the
variable if it is not a number. Any other kind of value, true or false
among them, fails the render: int64 would turn it into 0 or 1.
*/}}
{{- define "inventario.intEnv" -}}
{{- $v := .value -}}
{{- if kindIs "invalid" $v -}}
""
{{- else if kindIs "string" $v -}}
{{ $v | quote }}
{{- else if not (has (kindOf $v) (list "float64" "float32" "int" "int64" "int32" "uint" "uint64" "uint32")) -}}
{{- fail (printf "%s must be a whole number, got %v" .key $v) -}}
{{- else if ne (float64 $v) (floor $v) -}}
{{- fail (printf "%s must be a whole number, got %v" .key $v) -}}
{{- else -}}
{{ $v | int64 | quote }}
{{- end -}}
{{- end -}}
