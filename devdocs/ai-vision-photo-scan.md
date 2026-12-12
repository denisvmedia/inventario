# AI vision photo-scan

The Add-Item dialog can prefill the form from one or more product photos **or
PDF documents** (a receipt, invoice, or manual): the user uploads the sources,
the backend asks a vision model to extract structured fields (name, short name, type, price,
currency, serial number, URLs, purchase date, warranty expiry date, comments, tags), and the
user reviews/accepts per-field before saving. A multi-product receipt/invoice returns one such
field set per product (`items`), and the dialog lets the user pick which to add. When a
receipt/invoice is supplied the model reads the price, currency, and purchase date and puts the
seller/vendor name into `comments` (there is no dedicated seller field).

Tracked under #1720 (feature), #1976 (deploy/config wiring), and #1983 Part B
(accept PDFs as a prefill source — `application/pdf` joins the MIME allowlist and
each provider sends a PDF as a document/file content block instead of an image).

This doc is the operator + developer guide for **turning the feature on**. The
application code (backend + frontend) already ships; only configuration selects
a provider and supplies a key.

## How it works (code map)

- Provider abstraction: `go/internal/aivision/` — `Provider` interface +
  `ScanRequest`/`ScanResult` types, a name→constructor registry
  (`registry.go`), and three implementations: `anthropic/` (Claude, one
  extraction tool the model is asked to call), `openai/` (GPT-4o, structured output), and `mock/` (deterministic
  canned result, no network).
- Service: `go/services/commodity_scan_service.go` — validation (photo count,
  per-photo bytes, MIME allowlist), per-user hourly rate limit, and an audit
  row on **every** outcome (`commodity_scan_audits` table). `Scan` is the
  authenticated path; `ScanAnonymous` runs the same pipeline with **no
  identity, no audit row, and no per-user rate limit** (the shared
  `validatePhotos` helper keeps the validation rules identical).
- HTTP (authenticated): `POST /g/{groupSlug}/commodities/scan` in
  `go/apiserver/commodity_scan.go` — multipart `photos` (+ optional `hint`),
  behind JWT + RLS + CSRF + group-role gate, with body/part size caps.
- HTTP (public, #1988): `POST /public/commodities/scan` in the same file
  (`CommodityScanPublic` / `handlePublicScan`) — the **unauthenticated**
  variant backing the landing-page "add your first item" CTA. Same pipeline
  via `ScanAnonymous`, but mounted OUTSIDE the JWT/RLS/registry/group
  middleware, gated behind a feature flag (default OFF), and guarded by
  `PublicScanRateLimitMiddleware` (per-IP sliding window + a single global
  daily cap). It writes no DB rows. Mounted only when
  `PUBLIC_AI_VISION_SCAN_ENABLED=true` AND a real provider is configured;
  otherwise the route returns `404` and the `public_scan` feature flag reads
  `false` so the FE hides the CTA.
- Config: parsed in `go/cmd/inventario/run/bootstrap/config.go`, wired in
  `server_params.go` (`wireCommodityScan`).
- Frontend: `frontend/src/components/items/AiScanStep.tsx` +
  `frontend/src/features/commodities/scanApi.ts` / `scanHooks.ts`.

When the provider is `none` (the default), the route stays mounted but returns
`503` and the FE shows an "AI vision is unavailable" banner with a "Fill
manually" fallback.

### Per-file suggestions (#1626)

Besides the products, the model returns `files`: one entry per input file
with its `index` (the file's position in the request, counted from 0), a
`document_type` (`invoice`, `receipt`, `manual`, `warranty`, `photo` for a
picture of the product, or `other`) and a `title` of at most 120 characters,
each a value with a confidence. Each provider puts a `File N` text label
before every file so the model can name the file it means; the schema asks
for exactly one entry per file. The response schema lists `items` before
`files` (`aivision.ResponseProperties` keeps that order when it is
marshaled), so the model writes the product lines first and a long receipt
does not spend the output budget on file suggestions before its products.

The scan handler skips an empty `photos` part. It maps each file it sent to
the provider back to the part's position in the request, so `index` in the
response always names the part the client sent, empty parts included.

`aivision.ToScanResult` checks the list against the number of files sent.
It drops an entry whose index is missing, out of range or repeated, and
leaves out an unknown document type or an empty title. A title loses its
format characters (bidi overrides, zero-width spaces), has control
characters and runs of whitespace collapsed into one space, and is cut to
120 characters. Each drop is a `low_confidence` warning with
`field: "files"`, never a failed scan. The scan-level
`fields.document_type` must be one of `invoice`, `manual`, `receipt`,
`warranty` or `other`; any other value is dropped with a `low_confidence`
warning. It stays for older clients: when the model gives none,
`ScanResult.FillDocumentType` takes the first document among the files, or
`other` for photos only. The mock provider reads the type from a keyword in
the file name and gives a fixed title per type.

### Batch intake (#2810)

Add items from files reuses this pipeline from a background worker instead
of the request.

- Model: `go/models/intake.go`. An `intake_sessions` row is one drop, unique
  per group and `client_key`, so a repeated create returns the stored
  session. Each `intake_sources` row is one purchase (one file, or several
  with `one_item`), linked to its files through `file_links` with entity type
  `intake`. Each `intake_candidates` row is one detected product with its
  field guesses, the member's choices (`selected`, `accepted_fields`,
  `quantity`) and its outcome (`pending`, `created`, `skipped`, `failed`)
  with the `draft_id`.
- Worker: `go/services/intake_worker.go` (worker type `intake`) claims due
  sources and calls `CommodityScanService.Scan` as the session's author, so
  the per-user hourly limit, the per-call caps (`AI_VISION_MAX_PHOTOS` is the
  most files of one purchase, `AI_VISION_MAX_PHOTO_BYTES` the largest file)
  and the audit row apply as in the item form. A rate-limited source waits
  (`wait_reason = rate_limited`) without using an attempt; a provider error
  that may pass is retried with a delay and fails after three attempts. A
  stored scan is never repeated unless the member asks for a rescan. The
  per-file suggestions (`go/services/intake_file_suggestions.go`) are applied
  by `StoreScan` in the transaction that stores the candidates, each under its
  file's row lock, so the source reads as scanned only together with the new
  titles and tags. A file deleted or in Trash since the scan is skipped. Any
  other error while updating a file fails the whole store; the source stays
  `processing` and the stuck sweep hands it to a worker again. A suggestion
  applies only to a file that still has both values its upload gave it: the
  title equals the file name without the extension, and the file has none of
  the tags a scan gives (`invoice`, `manual`, `warranty`, `photo`). Then the
  tag of the document type is added (`invoice` for an invoice or a receipt,
  `manual`, `warranty`, `photo`; none for other) and the title is replaced. A
  file the member renamed or classified before the scan gets nothing, and a
  file a scan changed is left alone by a rescan. One edge is accepted: when
  the scan gave a document type but no title and the member removed the tag,
  the file has its upload values again and a rescan adds the tag back.
  Suggestions under the review's accept confidence (0.3) are skipped, and so
  is a source that carries a document of another system. A result the registry
  refuses as stale (`ErrIntakeSourceChanged`) changes no file. The check runs
  on the locked row, so an edit the member saves during the scan is never
  overwritten.
- Service: `go/services/intake_service.go`. A batch takes at most 50 files
  and a group at most 200 waiting purchases. `CreateDrafts` makes one draft
  per selected candidate with the client key `intake:<candidate id>`, so a
  retry after a lost answer returns the drafts it made. A draft takes the
  candidate's own line amount, never the receipt total, and only the
  accepted fields; it links the purchase's files.
- HTTP: `go/apiserver/intake.go`, under `/g/{groupSlug}/intake`.
- Backups leave sessions out: they are a work queue, and the drafts made from
  them are in the backup. A file only a session holds is exported as a
  standalone file, and a full-replace restore removes the group's sessions.

A document delivered by another system (#2809) is meant to enter the same
lifecycle: a session with origin `external` and one source carrying
`external_system`, `external_instance` and `external_document_id`. That
triple is unique per group (`idx_intake_sources_external`), so a replayed
delivery finds its source through `IntakeRegistry.GetSourceByExternalID` or
gets `registry.ErrAlreadyExists` from the unique index, and the worker,
review and drafts then work as for an upload.

## Per-tenant providers (#3169)

A tenant can have its own providers, which a platform admin sets on the
tenant's **AI** tab in the back office.

- **Modes.** A tenant's settings have a mode: `inherit` (the server's
  provider), `custom` (the tenant's own list) or `off` (no AI scanning for
  the tenant, whatever the server has). Settings saved without a mode count
  as `custom` with providers and `inherit` without. The list is kept in
  every mode, so switching back to `custom` restores it.
- **Which providers a scan uses.** `services.AIVisionSettingsService`
  (`go/services/ai_vision_settings.go`) resolves them per tenant (`resolve`,
  shared by scans, availability and the admin view):
  - `custom`: the tenant's own list, in its order, leaving out entries
    that cannot be built (a key that does not decrypt, an `http` endpoint
    once private endpoints are no longer allowed); the server's provider is
    never used for that tenant;
  - `inherit`: the server's provider (`INVENTARIO_RUN_AI_VISION_PROVIDER`),
    when there is one;
  - `off`, or nothing left: none, and AI scanning is off for the tenant.

  `CommodityScanService` asks it on every scan (`SetProviderResolver`).
  `EnabledFor(ctx, tenantID)` answers the same question without building
  providers; the intake service puts it into `GET /g/{slug}/intake/limits`
  as `enabled`, and the add item dialog reads that before anything is
  uploaded. With `enabled: false` the dialog opens on Basics with a notice.
  The public scan (#1988) keeps using the server's provider only.
- **Fallback.** `scanWithFallback` tries the providers in order. It moves on
  after `ErrProviderUnavailable`, `ErrProviderTimeout`, `ErrProviderAuth` or
  `ErrProviderBadResponse` (a refused model is an HTTP 400, which the
  providers report as unavailable), unless the request's deadline is gone.
  Each attempt gets the time left minus 20 seconds for each provider still
  to try, but at least half of what is left, so a provider that hangs until
  its deadline still leaves the next one a chance. When the tenant's
  settings cannot be read, the scan fails: the server's provider is not
  used, since the tenant may have replaced it.
  Invalid input never reaches a provider: validation and the per-user rate
  limit run first. One audit row is written per scan, naming the provider
  and model that answered, or the last one tried; each fallback is logged
  as a warning with the provider and the error.
- **Intake while AI is off.** A batch source whose tenant has no provider
  waits (`wait_reason` `ai_off`, checked again every 10 minutes) without
  using an attempt, as a rate-limited one does, instead of failing.
- **Storage.** `tenants.settings` (JSONB) under `ai_vision`:
  `{"providers": [{"id", "kind", "model", "base_url", "api_key_encrypted",
  "api_key_hint"}]}`. No migration: the column exists, and no API returns
  it. The value also holds a `revision`. A save names the revision its
  form was loaded with and writes only this key, with
  `TenantRegistry.SetSettingsKey` (`jsonb_set` in PostgreSQL, with the
  revision compared in the same `UPDATE`), so a concurrent status change or
  another setting is kept, and a save over someone else's newer save is
  refused with 409 `admin.tenant.ai_vision_conflict`. Settings that do not
  decode disable the scan for the tenant (no fallback to the server's
  provider); the admin sees AI off and a save replaces them. The key is encrypted with `secrets.EncryptString` (AES-256-GCM) under
  a subkey derived from the JWT secret with the label
  `inventario/ai-vision-key-v1`, as MFA secrets are. `api_key_hint` is the
  last four characters, so the admin can tell keys apart. A provider whose
  key cannot be decrypted (the JWT secret changed) is left out and logged.
- **Endpoints.** A tenant's `base_url` must be an `https` URL whose host is
  not a private, loopback, link-local, multicast or 100.64.0.0/10 address,
  checked when the entry is saved (the name is resolved) and again on every
  connection (the dialer refuses such an address), so a name that later
  resolves inward is refused too. Redirects are not followed: they would
  replay the key and the files to a URL nobody checked. A stored key is
  reused only for the same kind and endpoint; a changed endpoint needs the
  key again, so a test cannot send the stored key to a new host. `--ai-vision-allow-private-endpoints`
  lifts both checks and allows `http`, for a model in the same network.
- **Admin API** (back-office plane, `go/apiserver/admin_tenant_ai_vision.go`):
  - `GET /admin/tenants/{id}/ai-vision`: the providers without keys, the
    server's provider, `source` (`tenant`, `server` or `none`) and
    `tenant_providers_allowed`. Open to support agents.
  - `PUT /admin/tenants/{id}/ai-vision` `{"revision": n, "providers":
    [...]}`: replaces the list (409 on a stale revision); an entry without `api_key` keeps the stored key of the entry with
    the same `id`; an empty list hands the tenant back to the server's
    provider. Platform admins only; audit action
    `admin.tenant_ai_vision_update`, with kinds, models, endpoints and whether
    each key changed, never the key.
  - `POST /admin/tenants/{id}/ai-vision/test` `{"provider": {...}}`: one small
    scan through the entry as the form holds it; answers
    `{"ok": false, "error": "auth" | "timeout" | "unavailable" |
    "bad_response" | "invalid"}` on a failure. Platform admins only.
  - `POST /admin/tenants/{id}/ai-vision/models` `{"provider": {...}}`: the
    models the provider's key may use (`GET /v1/models` of Anthropic or
    OpenAI, through `aivision.ModelLister`), for the model field's
    suggestions; the key rules of the test apply. Platform admins only;
    audit action `admin.tenant_ai_vision_models`.
- **Operator switches.** `--ai-vision-disable-tenant-providers` (default
  false, Helm `aivision.tenantProviders: false` sets it) and `--ai-vision-allow-private-endpoints`
  (default false, Helm `aivision.allowPrivateEndpoints`). With tenant
  providers off, the AI tab shows the server's provider only and refuses
  changes with 403 `admin.tenant.ai_providers_disabled`.
- **Tenant kinds.** `anthropic` and `openai`; `mock` stays a server-only
  option for development.
- **Effort.** Each tenant provider may set an effort (`aivision.EffortLevels`
  lists the levels per kind; anything else is a 422 with reason
  `bad_effort`). Empty sends nothing, so the model's default applies:
  `high` with adaptive thinking on Claude Sonnet 5.5, `medium` on Claude
  Opus 5.5 and Haiku 5.5. A level the model refuses fails that provider,
  and the next one takes over. Measured on 2026-12-12 with a three-line
  receipt: Sonnet 5.5 took about 6 s and 1,200 output tokens at every
  level; Haiku 5.5 took about 7 s and 1,900 tokens at low and medium,
  9 s and 2,400 tokens at high.

## Per-group providers (#3169)

A group admin can give a group its own mode and providers in **Group
settings → AI**. They replace the tenant's setting for scans in the group.

- **Permission.** The tenant decides: `groups_allowed` in its `ai_vision`
  settings, set by a platform admin with the **Let groups set their own AI
  providers** switch on the tenant's **AI** tab (`PUT
  /admin/tenants/{id}/ai-vision` with `groups_allowed`; omitted keeps the
  stored value). Off by default, because any user who creates a group is
  its admin and could make the server call an endpoint of their choice.
  `--ai-vision-disable-tenant-providers` turns the group level off too.
  While a tenant does not allow it, a group's stored settings are kept and
  ignored.
- **Resolution.** `AIVisionSettingsService.Providers(ctx, tenantID,
  groupID)`: when the tenant allows groups and the scan runs in a group, the
  group's `custom` list (in order) or `off` decides; `inherit` falls through
  to the tenant's resolution above. Sources: `group`, `group_off`, then the
  tenant's. A group's custom list none of whose entries can be built gives
  `none`, without falling back to the tenant. `CommodityScanService` takes
  the group from the request context (`appctx.GroupIDFromContext`): the
  group-scoped routes and the intake worker (`authorContext`) put it there.
  `GET /g/{slug}/intake/limits` answers `enabled` for the group.
- **Storage.** `location_groups.settings` (JSONB, `'{}'` by default, never
  in the group's JSON) under `ai_vision`, in the tenant's shape, keys
  encrypted with the same subkey. `LocationGroupRegistry.SetSettingsKey`
  writes the key of an active group in one statement with the revision
  compared, as for a tenant. A group's entry never reuses a tenant's key.
- **Group API** (`go/apiserver/group_ai_vision.go`, group admins and
  owners, under `requireGroupAdmin`):
  - `GET /groups/{id}/ai-vision`: `revision`, `mode`, `allowed`, `source`,
    `inherited_source` (what the tenant's setting gives the group) and the
    providers without keys. The tenant's providers are not shown.
  - `PUT /groups/{id}/ai-vision` `{"revision", "mode", "providers"}`: 403
    `group.ai_providers_not_allowed` while the tenant does not allow it; the
    409 and 422 of the tenant API otherwise.
  - `POST /groups/{id}/ai-vision/test` and `/models`: as for a tenant.

  Audit actions `group_ai_vision_update`, `group_ai_vision_test` and
  `group_ai_vision_models` (auth audit log, entity `location_group`), with
  kinds, models, redacted endpoints and whether each key changed.
- **UI.** `frontend/src/components/ai-vision/AIVisionSettingsForm.tsx` is
  the form both the back office's tenant tab and the group's AI section
  (`frontend/src/components/groups/GroupAISection.tsx`) use.

## Configuration reference

All settings read from the `run` config section, i.e. the env var name is the
`INVENTARIO_RUN_` prefix + the name below.

| Env (under `INVENTARIO_RUN_`) | Default | Notes |
| --- | --- | --- |
| `AI_VISION_PROVIDER` | `none` | `none` \| `mock` \| `anthropic` \| `openai` |
| `AI_VISION_ANTHROPIC_API_KEY` | `""` | Required when provider=`anthropic` |
| `AI_VISION_ANTHROPIC_MODEL` | `claude-sonnet-4-6` | Any current Claude model with vision. The request offers the extraction tool with `tool_choice` `auto` and asks for it in the system prompt: `claude-sonnet-5-5` and `claude-opus-5-5` refuse a forced tool, and structured outputs refuse the response schema as too large to compile (#3170). |
| `AI_VISION_ANTHROPIC_BASE_URL` | `""` | Empty = public `api.anthropic.com` |
| `AI_VISION_OPENAI_API_KEY` | `""` | Required when provider=`openai` |
| `AI_VISION_OPENAI_MODEL` | `gpt-4o` | |
| `AI_VISION_OPENAI_BASE_URL` | `""` | Empty = public `api.openai.com` |
| `AI_VISION_EFFORT` | `""` | How hard the server's provider works: Anthropic `output_config.effort` (`low`, `medium`, `high`, `xhigh`, `max`), OpenAI `reasoning_effort` (`minimal`, `low`, `medium`, `high`, reasoning models only). Empty = the model's default; an unknown level fails boot. A tenant provider has its own effort. |
| `AI_VISION_TIMEOUT` | `60s` | Per-call upstream deadline. A PDF + multi-product invoice extraction can take 20–45s; the provider HTTP client cap sits above this (90s). |
| `AI_VISION_MAX_PHOTOS` | `5` | Per scan request |
| `AI_VISION_MAX_PHOTO_BYTES` | `10485760` | 10 MiB per photo |
| `AI_VISION_RATE_LIMIT_PER_HOUR` | `30` | Per-user; `0` disables |
| `AI_VISION_MAX_TOKENS` | `4096` | Cap on the model's structured output. Must hold a multi-line invoice (each product ≈10 fields); too low truncates the JSON and a multi-product scan returns empty/partial. `0` = provider default (4096). |
| `AI_VISION_DISABLE_TENANT_PROVIDERS` | `false` | Stop the back office from giving a tenant its own providers, which otherwise replace the server's for that tenant (#3169). |
| `AI_VISION_ALLOW_PRIVATE_ENDPOINTS` | `false` | Allow a tenant's provider endpoint to be a private, loopback or link-local address, and `http`. |
| `PUBLIC_AI_VISION_SCAN_ENABLED` | `false` | **Opt-in.** Enable the unauthenticated `POST /public/commodities/scan` endpoint (#1988). No effect unless a real provider is also configured. |

> ⚠️ **The public endpoint has no auth wall.** Every anonymous call spends
> real vendor tokens, so it ships **off by default**. When you flip
> `PUBLIC_AI_VISION_SCAN_ENABLED=true`, abuse is contained by three layers:
> the feature flag (route absent otherwise), the per-call `AI_VISION_MAX_*`
> spend caps (shared with the authenticated path), and
> `PublicScanRateLimitMiddleware` — a small per-IP sliding window plus a single
> deployment-wide daily cap (defaults `3/hour` per IP and `200/day` global,
> constants in `go/services/auth_rate_limiter.go`). The per-IP key is the
> client address resolved through `--trusted-proxies`, so a forged
> `X-Forwarded-For` from a peer that is not a trusted proxy can't move the
> bucket, and an IPv6 client is keyed on its /64; both checks fail open on a
> limiter-backend outage.

> ⚠️ **Fail-loud on empty key.** Selecting a real provider (`anthropic` /
> `openai`) with an empty API key makes the apiserver **fail to boot** — this is
> intentional (a misconfig should be loud, not a silent downgrade). `none` and
> `mock` never need a key.

## Local / dev quickstart

`.env` (see `.env.example`) drives `docker-compose.yaml`:

```bash
# Deterministic, no key, no network — best for UI work:
AI_VISION_PROVIDER=mock

# Real Claude extraction:
AI_VISION_PROVIDER=anthropic
AI_VISION_ANTHROPIC_API_KEY=sk-ant-...
```

Then `docker compose up -d`. The e2e stack pins `mock` (see
`docker-compose.e2e.yaml`); the `ai-scan.spec.ts` suite mainly intercepts the
network call, so it does not depend on a real provider.

## Production enablement (Helm + sops cluster)

Two halves — both required to actually serve scans:

1. **Provider selector** (non-secret, ConfigMap). Set `aivision.provider` in the
   chart values. Every preview-stack env pins `anthropic` in its ApplicationSet:
   `inv-vcl01-master` + `inv-vcl01-longevity`
   (`infra/argocd/applicationset-{master,longevity}.yaml`) and the per-PR
   previews (`applicationset-pr.yaml`). Generic `helm install` defaults to
   `none`.
2. **API key** (secret). Add `anthropic.api_key` to the sops bundle
   (`infra/vm/secrets/secrets.example.yaml` is the schema; see
   `infra/SECRETS.md` step 7). `apply-secrets.sh` delivers it two ways:
   - **master + longevity** (static namespaces): materialized into the
     `inventario-admin` Secret as `INVENTARIO_RUN_AI_VISION_ANTHROPIC_API_KEY`,
     loaded via `envFrom`.
   - **per-PR previews** (dynamic namespaces, #1976): put into a separate
     `inventario-ai-vision` Secret in `inventario-shared`, which
     **emberstack/reflector** (installed by `vm-install.sh`) auto-copies into
     each `inv-vcl01-pr{N}` namespace; the PR chart's `extraEnvFrom` loads it.

   For a chart-managed secret (no `existingSecret`), set
   `secrets.aiVisionAnthropicApiKey` instead.

> ⚠️ **Ordering / dependency.** Because all three preview envs pin
> `provider: anthropic`, the key must be in place **before** that config syncs,
> or those apiservers CrashLoop (fail-loud above) — including **every** PR
> preview. A fresh PR preview may CrashLoop briefly until reflector copies the
> Secret into its new namespace — the kubelet then restarts the pod, which
> re-reads the now-present Secret. Fill
> `anthropic.api_key` + run `apply-secrets.sh` first, or flip the
> ApplicationSet's `aivision.provider` to `none`/`mock` to defer.

### Verify

```bash
# the materialized Secret carries the key:
kubectl -n inv-vcl01-master get secret inventario-admin \
  -o jsonpath='{.data.INVENTARIO_RUN_AI_VISION_ANTHROPIC_API_KEY}' | base64 -d | head -c8

# a successful scan lands an audit row:
#   SELECT status, provider, model FROM commodity_scan_audits ORDER BY created_at DESC LIMIT 1;
#   -> ok | anthropic | claude-sonnet-4-6

# in a PR preview, confirm reflector copied the key into the per-PR namespace:
kubectl -n inv-vcl01-pr<N> get secret inventario-ai-vision
```

## Operability

- **Audit / rate limit**: every *authenticated* scan attempt writes a
  `commodity_scan_audits` row (status `ok` / `error` / `timeout` /
  `validation` / `rate_limited` / `disabled`). The per-user hourly limiter
  counts only rows that actually reached the provider. The table is
  RLS-isolated per tenant. The **public** endpoint (#1988) writes NO audit
  row (there is no tenant/user to attribute it to) — its abuse controls are
  the per-IP + global-daily rate limiter, not the audit table.
- **Cost control**: keep `AI_VISION_RATE_LIMIT_PER_HOUR` and
  `AI_VISION_MAX_PHOTOS`/`AI_VISION_MAX_PHOTO_BYTES` set in production. PR
  previews run the real provider too, so each preview scan bills the vendor —
  they're tailnet-gated and rate-limited, but flip `applicationset-pr.yaml`'s
  `aivision.provider` to `mock` if you'd rather previews not spend.
  **`PUBLIC_AI_VISION_SCAN_ENABLED` is the highest-blast-radius cost knob**:
  it exposes spend to anonymous traffic, so leave it `false` unless you've
  sized the per-IP + global-daily caps for your deployment (see the
  Configuration reference warning above).
- **Preview key delivery (#1976)**: per-PR namespaces are dynamic, so the key
  reaches them via emberstack/reflector copying the `inventario-ai-vision`
  Secret (AI keys only — never the admin/JWT material) into each
  `inv-vcl01-pr{N}` namespace. The reflector is a hard dependency for preview
  scans: if it's down, new previews CrashLoop until the Secret is present.
- **Security**: the providers never log the API key or the auth header. The key
  lives only in the sops bundle and the cluster Secrets it's materialized into
  (`inventario-admin` + the reflected `inventario-ai-vision`) — never in git,
  the ConfigMap, or logs.
