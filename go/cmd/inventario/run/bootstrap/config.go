// Package bootstrap contains the shared runtime wiring consumed by the `run`
// parent command and its `all`, `apiserver` and `workers` subcommands. It is
// intentionally not a cobra command itself; the three subcommand packages own
// their own cobra.Commands and delegate the non-CLI work to Build and the
// Start* helpers defined here.
package bootstrap

import (
	"strings"

	"go.5x5.cz/inventario/internal/defaults"
)

// Config holds every flag read by `inventario run` and its subcommands. The
// struct is shared across subcommands because the overwhelming majority of
// flags (addr, database, rate limiting, email, thumbnails, …) are common to
// both `run apiserver` and `run workers`. Subcommand-specific flags (for
// example --workers-only / --workers-exclude) live on the same struct but are
// only bound to CLI flags on the subcommand that consumes them.
//
// A setting that holds a duration as text carries env-empty:"unset": an empty
// environment variable leaves it to the config file or the default, as it
// does for a number, and SetDefaults gives an empty value its default. The
// backup signing key carries it too, for another reason: the Compose files
// always set its variable, empty when .env has no key, and an empty value
// must not replace a key kept in the config file.
type Config struct {
	Addr           string `yaml:"addr" env:"ADDR" env-default:":3333"`
	UploadLocation string `yaml:"upload_location" env:"UPLOAD_LOCATION" env-default:""`
	// MaxUploadBytes caps the size of a single uploaded file (issue #2101).
	// The multipart upload path streams the body straight to the blob store
	// and deliberately bypasses the 1 MiB request-body cap, so without this
	// limit one user can fill the shared storage with an unbounded upload.
	// Default 1 GiB (1<<30). A NEGATIVE value disables the cap (explicit
	// opt-out). A 0 means the default whichever source set it: SetDefaults
	// puts the default back for the config file and the environment, and
	// UploadLimit does it for --max-upload-bytes=0, which is parsed after.
	MaxUploadBytes                   int64  `yaml:"max_upload_bytes" env:"MAX_UPLOAD_BYTES" env-default:"1073741824"`
	MaxConcurrentExports             int    `yaml:"max_concurrent_exports" env:"MAX_CONCURRENT_EXPORTS" env-default:"0"`
	MaxConcurrentImports             int    `yaml:"max_concurrent_imports" env:"MAX_CONCURRENT_IMPORTS" env-default:"0"`
	MaxConcurrentRestores            int    `yaml:"max_concurrent_restores" env:"MAX_CONCURRENT_RESTORES" env-default:"0"`
	ExportPollInterval               string `yaml:"export_poll_interval" env:"EXPORT_POLL_INTERVAL" env-default:"" env-empty:"unset"`
	ImportPollInterval               string `yaml:"import_poll_interval" env:"IMPORT_POLL_INTERVAL" env-default:"" env-empty:"unset"`
	RestorePollInterval              string `yaml:"restore_poll_interval" env:"RESTORE_POLL_INTERVAL" env-default:"" env-empty:"unset"`
	RefreshTokenCleanupInterval      string `yaml:"refresh_token_cleanup_interval" env:"REFRESH_TOKEN_CLEANUP_INTERVAL" env-default:"" env-empty:"unset"`
	EmailVerificationCleanupInterval string `yaml:"email_verification_cleanup_interval" env:"EMAIL_VERIFICATION_CLEANUP_INTERVAL" env-default:"" env-empty:"unset"`
	MagicLinkTokenCleanupInterval    string `yaml:"magic_link_token_cleanup_interval" env:"MAGIC_LINK_TOKEN_CLEANUP_INTERVAL" env-default:"" env-empty:"unset"`
	OperationSlotCleanupInterval     string `yaml:"operation_slot_cleanup_interval" env:"OPERATION_SLOT_CLEANUP_INTERVAL" env-default:"" env-empty:"unset"`
	GroupPurgeInterval               string `yaml:"group_purge_interval" env:"GROUP_PURGE_INTERVAL" env-default:"" env-empty:"unset"`
	WarrantyReminderInterval         string `yaml:"warranty_reminder_interval" env:"WARRANTY_REMINDER_INTERVAL" env-default:"" env-empty:"unset"`
	StorageQuotaReminderInterval     string `yaml:"storage_quota_reminder_interval" env:"STORAGE_QUOTA_REMINDER_INTERVAL" env-default:"" env-empty:"unset"`
	// WeeklyDigestInterval is how often the digest worker wakes up, not how
	// often it sends: the send window opens on Monday at WeeklyDigestSendHourUTC
	// and stays open until the week ends, and the per-week claim means only the
	// first tick inside it sends anything (#1391).
	WeeklyDigestInterval string `yaml:"weekly_digest_interval" env:"WEEKLY_DIGEST_INTERVAL" env-default:"" env-empty:"unset"`
	// WeeklyDigestSendHourUTC is the hour on Monday, in UTC, at which the digest
	// goes out. Per-user timezones are a follow-up.
	//
	// The default is -1 rather than 0 so that "unset" and "midnight" stay
	// distinguishable: with 0 as the zero value, an operator asking for 00:00
	// would have it silently replaced by the built-in default.
	WeeklyDigestSendHourUTC      int    `yaml:"weekly_digest_send_hour_utc" env:"WEEKLY_DIGEST_SEND_HOUR_UTC" env-default:"-1"`
	LoanReminderInterval         string `yaml:"loan_reminder_interval" env:"LOAN_REMINDER_INTERVAL" env-default:"" env-empty:"unset"`
	LoanReminderDueSoonDays      int    `yaml:"loan_reminder_due_soon_days" env:"LOAN_REMINDER_DUE_SOON_DAYS" env-default:"0"`
	MaintenanceReminderInterval  string `yaml:"maintenance_reminder_interval" env:"MAINTENANCE_REMINDER_INTERVAL" env-default:"" env-empty:"unset"`
	ItemReminderInterval         string `yaml:"item_reminder_interval" env:"ITEM_REMINDER_INTERVAL" env-default:"" env-empty:"unset"`
	CurrencyMigrationInterval    string `yaml:"currency_migration_interval" env:"CURRENCY_MIGRATION_INTERVAL" env-default:"" env-empty:"unset"`
	CurrencyMigrationRetention   string `yaml:"currency_migration_retention" env:"CURRENCY_MIGRATION_RETENTION" env-default:"" env-empty:"unset"`
	BusinessMetricsInterval      string `yaml:"business_metrics_interval" env:"BUSINESS_METRICS_INTERVAL" env-default:"" env-empty:"unset"`
	WorkerControlRefreshInterval string `yaml:"worker_control_refresh_interval" env:"WORKER_CONTROL_REFRESH_INTERVAL" env-default:"" env-empty:"unset"`
	// Orphan-file GC (#2237). Mode is off | report | delete and is validated
	// at startup — an unknown value fails fast rather than silently defaulting
	// a destructive knob.
	OrphanFileGCInterval string `yaml:"orphan_file_gc_interval" env:"ORPHAN_FILE_GC_INTERVAL" env-default:"" env-empty:"unset"`
	OrphanFileGCMinAge   string `yaml:"orphan_file_gc_min_age" env:"ORPHAN_FILE_GC_MIN_AGE" env-default:"" env-empty:"unset"`
	OrphanFileGCMode     string `yaml:"orphan_file_gc_mode" env:"ORPHAN_FILE_GC_MODE" env-default:""`
	// TrashRetention is how long a deleted item or file stays in Trash before
	// the purge worker deletes it for good; TrashPurgeInterval is how often
	// that worker runs.
	TrashRetention     string `yaml:"trash_retention" env:"TRASH_RETENTION" env-default:"" env-empty:"unset"`
	TrashPurgeInterval string `yaml:"trash_purge_interval" env:"TRASH_PURGE_INTERVAL" env-default:"" env-empty:"unset"`

	JWTSecret      string `yaml:"jwt_secret" env:"JWT_SECRET" env-default:""`
	FileSigningKey string `yaml:"file_signing_key" env:"FILE_SIGNING_KEY" env-default:""`
	// BackupSigningKey is the Ed25519 seed used to sign `.inb` backup
	// archives (issue #534). Unlike the HMAC keys above it must decode to
	// EXACTLY 32 bytes (the Ed25519 seed size): supply 64 hex characters
	// or a 32-byte raw string. Empty → a random seed is generated at boot
	// and its hex printed once to stderr so operators can persist it; a
	// random seed makes every backup re-signable but means archives signed
	// before a restart verify only with the public key printed at that boot.
	// An empty environment variable leaves the key to the config file
	// (env-empty:"unset"), since a new key would make every earlier backup
	// fail verification.
	BackupSigningKey              string `yaml:"backup_signing_key" env:"BACKUP_SIGNING_KEY" env-default:"" env-empty:"unset"`
	FileURLExpiration             string `yaml:"file_url_expiration" env:"FILE_URL_EXPIRATION" env-default:"15m" env-empty:"unset"`
	ImpersonationTTL              string `yaml:"impersonation_ttl" env:"IMPERSONATION_TTL" env-default:"30m" env-empty:"unset"`
	ThumbnailMaxConcurrentPerUser int    `yaml:"thumbnail_max_concurrent_per_user" env:"THUMBNAIL_MAX_CONCURRENT_PER_USER" env-default:"0"`
	ThumbnailRateLimitPerMinute   int    `yaml:"thumbnail_rate_limit_per_minute" env:"THUMBNAIL_RATE_LIMIT_PER_MINUTE" env-default:"0"`
	ThumbnailBatchSize            int    `yaml:"thumbnail_batch_size" env:"THUMBNAIL_BATCH_SIZE" env-default:"0"`
	ThumbnailPollInterval         string `yaml:"thumbnail_poll_interval" env:"THUMBNAIL_POLL_INTERVAL" env-default:"" env-empty:"unset"`
	ThumbnailCleanupInterval      string `yaml:"thumbnail_cleanup_interval" env:"THUMBNAIL_CLEANUP_INTERVAL" env-default:"" env-empty:"unset"`
	ThumbnailJobRetentionPeriod   string `yaml:"thumbnail_job_retention_period" env:"THUMBNAIL_JOB_RETENTION_PERIOD" env-default:"" env-empty:"unset"`
	ThumbnailJobBatchTimeout      string `yaml:"thumbnail_job_batch_timeout" env:"THUMBNAIL_JOB_BATCH_TIMEOUT" env-default:"" env-empty:"unset"`
	DetachedThumbnailJobTimeout   string `yaml:"detached_thumbnail_job_timeout" env:"DETACHED_THUMBNAIL_JOB_TIMEOUT" env-default:"" env-empty:"unset"`
	TokenBlacklistRedisURL        string `yaml:"token_blacklist_redis_url" env:"TOKEN_BLACKLIST_REDIS_URL" env-default:""`
	AuthRateLimitRedisURL         string `yaml:"auth_rate_limit_redis_url" env:"AUTH_RATE_LIMIT_REDIS_URL" env-default:""`
	AuthRateLimitDisabled         bool   `yaml:"auth_rate_limit_disabled" env:"AUTH_RATE_LIMIT_DISABLED" env-default:"false"`
	GlobalRateLimitRedisURL       string `yaml:"global_rate_limit_redis_url" env:"GLOBAL_RATE_LIMIT_REDIS_URL" env-default:""`
	GlobalRateLimit               int    `yaml:"global_rate_limit" env:"GLOBAL_RATE_LIMIT" env-default:"1000"`
	GlobalRateWindow              string `yaml:"global_rate_window" env:"GLOBAL_RATE_WINDOW" env-default:"1h" env-empty:"unset"`
	GlobalRateLimitDisabled       bool   `yaml:"global_rate_limit_disabled" env:"GLOBAL_RATE_LIMIT_DISABLED" env-default:"false"`
	TrustedProxies                string `yaml:"trusted_proxies" env:"TRUSTED_PROXIES" env-default:""`
	GlobalRateTrustedProxies      string `yaml:"global_rate_trusted_proxies" env:"GLOBAL_RATE_TRUSTED_PROXIES" env-default:""`
	CSRFRedisURL                  string `yaml:"csrf_redis_url" env:"CSRF_REDIS_URL" env-default:""`
	AllowedOrigins                string `yaml:"allowed_origins" env:"ALLOWED_ORIGINS" env-default:""`
	PublicURL                     string `yaml:"public_url" env:"PUBLIC_URL" env-default:""`

	// StatusPageURL is the address of a status page the operator keeps for
	// this instance (#2150). When set, the sign-in screens link to it as
	// "Service status", so a user who cannot sign in can check whether the
	// server is down. It must be an absolute http or https URL; anything else
	// stops the server at startup. Empty shows no link.
	StatusPageURL string `yaml:"status_page_url" env:"STATUS_PAGE_URL" env-default:""`

	LogEmailURLs bool `yaml:"log_email_urls" env:"LOG_EMAIL_URLS" env-default:"false"`

	// FeatureCurrencyMigration gates the entire currency-migration surface
	// (issue #202): the four /currency-migrations endpoints, the
	// requireGroupNotMigrating lock middleware, and the worker.
	// Default on now that the feature shipped end-to-end under #1604 —
	// flipping it off keeps the schema + registries inert (the kill-switch
	// path) without rebuilding. Helm's `features.currencyMigration` value
	// owns the operator-facing toggle. The flag is removed entirely once
	// the rollout settles (see §8 in #202).
	//
	// The kill-switch is `feature_currency_migration: false` in the run
	// section of the config file or the env var
	// INVENTARIO_RUN_FEATURE_CURRENCY_MIGRATION=false (the `run` section is
	// read with an INVENTARIO_RUN_ prefix, so the bare
	// FEATURE_CURRENCY_MIGRATION the env tag spells is never read on its own).
	// This field has no CLI flag.
	FeatureCurrencyMigration bool `yaml:"feature_currency_migration" env:"FEATURE_CURRENCY_MIGRATION" env-default:"true"`

	// MagicLinkLoginEnabled toggles the passwordless "magic link" sign-in
	// flow. Default on; the effective gate computed in buildServerParams
	// additionally requires a non-stub email provider, since a stub provider
	// black-holes the sign-in link and would leave users unable to complete
	// the flow. Flip off to remove the entry point and 404 the routes.
	MagicLinkLoginEnabled bool `yaml:"magic_link_login_enabled" env:"MAGIC_LINK_LOGIN_ENABLED" env-default:"true"`

	// CurrencyMigrationHMACKey signs the stateless preview tokens issued
	// by the preview endpoint. Verification re-derives the signature from
	// this same key on commit, so the value must be identical on every
	// replica. Empty string at startup → a random 32-byte key is generated
	// (fine in single-replica deployments; tokens issued by one process
	// don't survive a restart). Provide a stable value (≥ 32 bytes
	// recommended) for multi-replica or restart-stable deployments.
	CurrencyMigrationHMACKey string `yaml:"currency_migration_hmac_key" env:"CURRENCY_MIGRATION_HMAC_KEY" env-default:""`

	// AIVision* settings drive the photo-scan endpoint (#1720). Under the
	// `run` section loader these map to INVENTARIO_RUN_AI_VISION_* env vars
	// (e.g. INVENTARIO_RUN_AI_VISION_PROVIDER). The provider discriminator
	// selects which implementation handles the scan call ("none", "mock",
	// "anthropic", "openai"); the per-provider API key / model fields
	// override the in-tree defaults.
	AIVisionProvider         string `yaml:"ai_vision_provider" env:"AI_VISION_PROVIDER" env-default:"none"`
	AIVisionAnthropicAPIKey  string `yaml:"ai_vision_anthropic_api_key" env:"AI_VISION_ANTHROPIC_API_KEY" env-default:""`
	AIVisionAnthropicModel   string `yaml:"ai_vision_anthropic_model" env:"AI_VISION_ANTHROPIC_MODEL" env-default:"claude-sonnet-4-6"`
	AIVisionAnthropicBaseURL string `yaml:"ai_vision_anthropic_base_url" env:"AI_VISION_ANTHROPIC_BASE_URL" env-default:""`
	AIVisionOpenAIAPIKey     string `yaml:"ai_vision_openai_api_key" env:"AI_VISION_OPENAI_API_KEY" env-default:""`
	AIVisionOpenAIModel      string `yaml:"ai_vision_openai_model" env:"AI_VISION_OPENAI_MODEL" env-default:"gpt-4o"`
	AIVisionOpenAIBaseURL    string `yaml:"ai_vision_openai_base_url" env:"AI_VISION_OPENAI_BASE_URL" env-default:""`
	AIVisionTimeout          string `yaml:"ai_vision_timeout" env:"AI_VISION_TIMEOUT" env-default:"60s" env-empty:"unset"`
	AIVisionMaxPhotos        int    `yaml:"ai_vision_max_photos" env:"AI_VISION_MAX_PHOTOS" env-default:"5"`
	AIVisionMaxPhotoBytes    int    `yaml:"ai_vision_max_photo_bytes" env:"AI_VISION_MAX_PHOTO_BYTES" env-default:"10485760"`
	AIVisionRateLimitPerHour int    `yaml:"ai_vision_rate_limit_per_hour" env:"AI_VISION_RATE_LIMIT_PER_HOUR" env-default:"30"`
	// AIVisionMaxTokens caps the model's structured output. It must hold a
	// multi-line invoice (each product is ~10 fields), or the JSON truncates
	// and a multi-product scan comes back empty/partial. Zero falls back to
	// the provider default (4096). It is only a ceiling — small scans don't
	// pay for the headroom.
	AIVisionMaxTokens int `yaml:"ai_vision_max_tokens" env:"AI_VISION_MAX_TOKENS" env-default:"4096"`
	// AIVisionEffort is how hard the server's provider works on a scan
	// (#3169): Anthropic's output_config.effort (low, medium, high, xhigh,
	// max), OpenAI's reasoning_effort (minimal, low, medium, high). Empty
	// leaves the model's default.
	AIVisionEffort string `yaml:"ai_vision_effort" env:"AI_VISION_EFFORT" env-default:""`
	// AIVisionDisableTenantProviders stops the back office from giving a
	// tenant its own providers, keys and fallback order (#3169), which
	// otherwise replace the server's provider for that tenant. Default
	// false.
	AIVisionDisableTenantProviders bool `yaml:"ai_vision_disable_tenant_providers" env:"AI_VISION_DISABLE_TENANT_PROVIDERS" env-default:"false"`
	// AIVisionAllowPrivateEndpoints lets a tenant provider's endpoint be a
	// private, loopback or link-local address. Default false: the server
	// would otherwise make requests into its own network for a tenant.
	AIVisionAllowPrivateEndpoints bool `yaml:"ai_vision_allow_private_endpoints" env:"AI_VISION_ALLOW_PRIVATE_ENDPOINTS" env-default:"false"`

	// PublicAIVisionScanEnabled gates the unauthenticated public photo-scan
	// endpoint (#1988) that backs the landing-page "add your first item"
	// CTA. Default FALSE: every call spends real vendor tokens with no auth
	// wall, so it must be opted into explicitly. When false the
	// POST /public/commodities/scan route is not mounted (404) and the
	// public_scan feature flag reads false so the FE hides the CTA. Only
	// takes effect when a real AI vision provider is also configured.
	PublicAIVisionScanEnabled bool `yaml:"public_ai_vision_scan_enabled" env:"PUBLIC_AI_VISION_SCAN_ENABLED" env-default:"false"`

	// SeedEndpointEnabled gates the PUBLIC, UNAUTHENTICATED POST /api/v1/seed
	// endpoint (#2039). Default FALSE. Seed runs a privileged, RLS-bypassing
	// service-registry operation, so leaving it public lets an anonymous
	// caller pollute the production tenant — it MUST stay off in production.
	// Enable it (env INVENTARIO_RUN_ENABLE_SEED_ENDPOINT=true /
	// --enable-seed-endpoint) only where seeding is intended: dev / e2e
	// stacks and the throwaway localhost server the Helm init-data Job boots
	// to curl /seed.
	SeedEndpointEnabled bool `yaml:"enable_seed_endpoint" env:"ENABLE_SEED_ENDPOINT" env-default:"false"`

	// PlansEnabled shows the subscription-plan surfaces (#1389): the plan
	// badge and Upgrade link on the profile and settings pages, the plan
	// part of the group settings card, the /plans page and the plan in the
	// admin tenant pages. Default FALSE: the plans feature is frozen and
	// self-hosted installs do not show it. With it off GET /g/{slug}/plan
	// reports the unlimited plan whatever the tenant's plan_id says, so no
	// plan caps reach a client. Storage quotas do not come from plans and
	// apply either way. Env INVENTARIO_RUN_ENABLE_PLANS=true / --enable-plans.
	PlansEnabled bool `yaml:"enable_plans" env:"ENABLE_PLANS" env-default:"false"`

	// MetricsToken is the optional shared-secret bearer token that gates
	// GET /metrics (issue #2102). When set (≥ 32 bytes recommended), the
	// endpoint requires the header "Authorization: Bearer <token>",
	// compared with crypto/subtle.ConstantTimeCompare. When empty (the
	// default) /metrics stays open — the legacy behaviour that keeps local
	// dev working — and the server logs a one-time startup warning so an
	// operator knows the installation-wide business gauges
	// (inventario_tenants/users/commodities/file_storage_bytes) are exposed.
	// Wired via env INVENTARIO_RUN_METRICS_TOKEN / --metrics-token. Keep
	// /metrics off the public internet regardless; this is defence-in-depth
	// for the in-cluster scrape path. NEVER ship production without setting
	// this to a strong random value (e.g. openssl rand -hex 32).
	MetricsToken string `yaml:"metrics_token" env:"METRICS_TOKEN" env-default:""`

	// EnableAPIDocs gates the GET /swagger/* Swagger UI + doc.json endpoints
	// (issue #2102 / L-5). Default TRUE so dev / e2e keep the interactive
	// docs; production deployments set it false (env
	// INVENTARIO_RUN_ENABLE_API_DOCS=false / --enable-api-docs=false) so the
	// API surface (endpoint signatures, parameter names, error codes) is not
	// served publicly for reconnaissance. When false the /swagger routes are
	// not mounted and return 404. `enable_api_docs: false` in the run section
	// of the config file turns them off too.
	EnableAPIDocs bool `yaml:"enable_api_docs" env:"ENABLE_API_DOCS" env-default:"true"`

	// WorkersOnly / WorkersExclude restrict which background workers run in
	// `inventario run workers`. See the run/workers package for the accepted
	// syntax and mutual-exclusion rules. Both fields default to empty, meaning
	// "every worker", which preserves the legacy behavior.
	WorkersOnly    string `yaml:"workers_only" env:"WORKERS_ONLY" env-default:""`
	WorkersExclude string `yaml:"workers_exclude" env:"WORKERS_EXCLUDE" env-default:""`

	// ProbeAddr is the bind address of the workers' probe listener that serves
	// /healthz, /readyz and /metrics. It is only consumed by `inventario run
	// workers`; `run apiserver` and `run all` expose those endpoints on Addr.
	ProbeAddr string `yaml:"probe_addr" env:"PROBE_ADDR" env-default:":3334"`

	EmailProvider string `yaml:"email_provider" env:"EMAIL_PROVIDER" env-default:"stub"`
	// AllowStubEmail opts into running the no-op "stub" email provider even
	// when a public URL is configured. By default that combination is rejected
	// at startup because verification/reset/invite mail would be silently
	// dropped on a real deployment (#2093); this flag is the explicit dev/eval
	// escape hatch and downgrades the rejection to a loud warning.
	AllowStubEmail bool   `yaml:"allow_stub_email" env:"ALLOW_STUB_EMAIL" env-default:"false"`
	EmailFrom      string `yaml:"email_from" env:"EMAIL_FROM" env-default:""`
	EmailReplyTo   string `yaml:"email_reply_to" env:"EMAIL_REPLY_TO" env-default:""`
	// SupportEmail is the destination address for in-app feedback
	// submissions (issue #1387). Empty leaves the POST /feedback
	// endpoint mounted but it returns a typed 503 (feedback.not_configured)
	// and the FE shows a "feedback isn't configured" toast.
	SupportEmail         string `yaml:"support_email" env:"SUPPORT_EMAIL" env-default:""`
	EmailQueueRedisURL   string `yaml:"email_queue_redis_url" env:"EMAIL_QUEUE_REDIS_URL" env-default:""`
	EmailQueueWorkers    int    `yaml:"email_queue_workers" env:"EMAIL_QUEUE_WORKERS" env-default:"5"`
	EmailQueueMaxRetries int    `yaml:"email_queue_max_retries" env:"EMAIL_QUEUE_MAX_RETRIES" env-default:"5"`
	SMTPHost             string `yaml:"smtp_host" env:"SMTP_HOST" env-default:""`
	SMTPPort             int    `yaml:"smtp_port" env:"SMTP_PORT" env-default:"587"`
	SMTPUsername         string `yaml:"smtp_username" env:"SMTP_USERNAME" env-default:""`
	SMTPPassword         string `yaml:"smtp_password" env:"SMTP_PASSWORD" env-default:""`
	SMTPUseTLS           bool   `yaml:"smtp_use_tls" env:"SMTP_USE_TLS" env-default:"true"`
	SendGridAPIKey       string `yaml:"sendgrid_api_key" env:"SENDGRID_API_KEY" env-default:""`
	SendGridBaseURL      string `yaml:"sendgrid_base_url" env:"SENDGRID_BASE_URL" env-default:"https://api.sendgrid.com"`
	AWSRegion            string `yaml:"aws_region" env:"AWS_REGION" env-default:""`
	MandrillAPIKey       string `yaml:"mandrill_api_key" env:"MANDRILL_API_KEY" env-default:""`
	MandrillBaseURL      string `yaml:"mandrill_base_url" env:"MANDRILL_BASE_URL" env-default:"https://mandrillapp.com"`
	SMTP2GOAPIKey        string `yaml:"smtp2go_api_key" env:"SMTP2GO_API_KEY" env-default:""`
	SMTP2GOBaseURL       string `yaml:"smtp2go_base_url" env:"SMTP2GO_BASE_URL" env-default:"https://api.smtp2go.com"`

	// OAuth* settings drive the third-party sign-in flow (#1394). Each
	// provider is enabled only when its (client_id, client_secret) pair
	// is supplied AND OAuthRedirectBaseURL is set. OAuthStateKey signs
	// the per-request state tokens — leave empty in dev (a random key is
	// generated at boot with a warning), provide a stable value
	// (≥ 32 bytes) on multi-replica or restart-stable deployments.
	OAuthGoogleClientID     string `yaml:"oauth_google_client_id" env:"OAUTH_GOOGLE_CLIENT_ID" env-default:""`
	OAuthGoogleClientSecret string `yaml:"oauth_google_client_secret" env:"OAUTH_GOOGLE_CLIENT_SECRET" env-default:""`
	OAuthGitHubClientID     string `yaml:"oauth_github_client_id" env:"OAUTH_GITHUB_CLIENT_ID" env-default:""`
	OAuthGitHubClientSecret string `yaml:"oauth_github_client_secret" env:"OAUTH_GITHUB_CLIENT_SECRET" env-default:""`
	OAuthRedirectBaseURL    string `yaml:"oauth_redirect_base_url" env:"OAUTH_REDIRECT_BASE_URL" env-default:""`
	OAuthStateKey           string `yaml:"oauth_state_key" env:"OAUTH_STATE_KEY" env-default:""`

	// OAuthOIDC* configure one OpenID Connect provider (#2786), such as a
	// self-hosted Authelia, Keycloak or Authentik. It is enabled when the
	// issuer, the client id and the client secret are all set AND
	// OAuthRedirectBaseURL is set. The endpoints come from the issuer's
	// discovery document. OAuthOIDCDisplayName labels the sign-in button;
	// empty means "Single sign-on".
	OAuthOIDCIssuerURL    string `yaml:"oauth_oidc_issuer_url" env:"OAUTH_OIDC_ISSUER_URL" env-default:""`
	OAuthOIDCClientID     string `yaml:"oauth_oidc_client_id" env:"OAUTH_OIDC_CLIENT_ID" env-default:""`
	OAuthOIDCClientSecret string `yaml:"oauth_oidc_client_secret" env:"OAUTH_OIDC_CLIENT_SECRET" env-default:""`
	OAuthOIDCDisplayName  string `yaml:"oauth_oidc_display_name" env:"OAUTH_OIDC_DISPLAY_NAME" env-default:""`
	// OAuthOIDCBackchannelURL is optional: the issuer URL as this server
	// reaches it, when the public issuer address works in the browser but
	// not from the server. Discovery, token and userinfo requests go there.
	OAuthOIDCBackchannelURL string `yaml:"oauth_oidc_backchannel_url" env:"OAUTH_OIDC_BACKCHANNEL_URL" env-default:""`

	// OAuthGoogle{Auth,Token,UserInfo}URLOverride are TEST-ONLY hooks
	// that redirect Google's three OAuth endpoints at a local stub
	// server. NEVER set these in a production deployment — they bypass
	// the real google.Endpoint + userinfo URLs. Used exclusively by the
	// #1394 e2e flow to exercise the BE's find-or-create-or-link logic
	// without making outbound network calls to Google. Empty in any
	// real config; populated only when the e2e stub server is up.
	OAuthGoogleAuthURLOverride     string `yaml:"-" env:"OAUTH_GOOGLE_AUTH_URL_OVERRIDE" env-default:""`
	OAuthGoogleTokenURLOverride    string `yaml:"-" env:"OAUTH_GOOGLE_TOKEN_URL_OVERRIDE" env-default:""`
	OAuthGoogleUserInfoURLOverride string `yaml:"-" env:"OAUTH_GOOGLE_USERINFO_URL_OVERRIDE" env-default:""`

	// OAuthGitHub{Auth,Token,User,UserEmails}URLOverride are the same
	// TEST-ONLY hook for GitHub's four endpoints (#1929). GitHub needs
	// four rather than three because the profile and the verified email
	// come from separate calls (/user and /user/emails). NEVER set these
	// in a production deployment.
	OAuthGitHubAuthURLOverride       string `yaml:"-" env:"OAUTH_GITHUB_AUTH_URL_OVERRIDE" env-default:""`
	OAuthGitHubTokenURLOverride      string `yaml:"-" env:"OAUTH_GITHUB_TOKEN_URL_OVERRIDE" env-default:""`
	OAuthGitHubUserURLOverride       string `yaml:"-" env:"OAUTH_GITHUB_USER_URL_OVERRIDE" env-default:""`
	OAuthGitHubUserEmailsURLOverride string `yaml:"-" env:"OAUTH_GITHUB_USER_EMAILS_URL_OVERRIDE" env-default:""`

	// TestTenantHeaderEnabled is a TEST-ONLY hook that lets a request
	// override the Host-derived tenant via the X-Inventario-Test-Tenant
	// header (#1851). It exists exclusively so the Playwright e2e suite
	// can exercise cross-tenant flows (notably the OAuth callback's
	// LoginOutcomeTenantMismatch redirect from #1394) without provisioning
	// per-tenant DNS or a multi-host fixture. NEVER set this in a
	// production deployment — a request-supplied tenant header would let
	// a caller pivot the entire pre-auth surface (registration, OAuth
	// callback, public-tenant-context handlers) onto an arbitrary tenant.
	// The bootstrap layer logs a loud warning when this is enabled.
	TestTenantHeaderEnabled bool `yaml:"-" env:"TEST_TENANT_HEADER_ENABLED" env-default:"false"`

	// TenantCatchAllSlug names the tenant to serve when the request Host
	// resolves to nothing — a host outside the configured base domain, or a
	// subdomain no tenant carries (#1035). Empty, the default, leaves those
	// requests answering 503 and 404 as they do today.
	//
	// It exists for the deployments where Host-based resolution is noise:
	// local development against localhost or an /etc/hosts name, and
	// single-tenant installs reachable under whatever hostname the operator
	// put in front. Set it on a deployment whose tenants are separated by
	// domain and every unknown host is served this tenant instead of being
	// refused, so the server says so at startup.
	TenantCatchAllSlug string `yaml:"tenant_catch_all_slug" env:"TENANT_CATCH_ALL_SLUG" env-default:""`

	// TenantBaseDomain is the domain whose subdomains name tenants, so
	// `acme.inventario.com` resolves the tenant with slug `acme`. Empty, the
	// default, is single-tenant mode: every host is served the tenant marked
	// default, which is what a self-hosted install behind one hostname wants.
	//
	// It does not gate custom domains. A tenant reached by the domain on its
	// own row resolves whether or not this is set; what this adds is the
	// slug-per-subdomain scheme alongside it, and with it the redirect from a
	// slug host to the tenant's own domain (#1036).
	TenantBaseDomain string `yaml:"tenant_base_domain" env:"TENANT_BASE_DOMAIN" env-default:""`
}

// SetDefaults applies repository-wide defaults for fields left at their zero
// value. It is invoked by RegisterFlags after the config has been populated
// from YAML/env so the flag registrations see the final defaults.
//
// shared.ReadSection starts every field at its env-default tag, so a field
// whose tag is not the zero value is zero here only when the config file, an
// env var or a test set it to zero. The fields checked below treat zero as
// "use the default" whichever of those set it; the fields whose tag is empty
// or "0" get their default only here. Flags are bound after this runs, so a
// zero passed as a flag stays zero (--max-upload-bytes aside, see
// UploadLimit).
func (c *Config) SetDefaults() {
	if c.Addr == "" {
		c.Addr = defaults.GetServerAddr()
	}
	if c.UploadLocation == "" {
		c.UploadLocation = defaults.GetUploadLocation()
	}
	if c.JWTSecret == "" {
		c.JWTSecret = defaults.GetJWTSecret()
	}
	c.setWorkerDefaults()
	c.setThumbnailDefaults()
	if !c.GlobalRateLimitDisabled && c.GlobalRateLimit <= 0 {
		c.GlobalRateLimit = 1000
	}
	if c.GlobalRateWindow == "" {
		c.GlobalRateWindow = "1h"
	}
	if c.EmailQueueWorkers <= 0 {
		c.EmailQueueWorkers = 5
	}
	if c.EmailQueueMaxRetries < 0 {
		c.EmailQueueMaxRetries = 5
	}
	if c.SMTPPort == 0 {
		c.SMTPPort = 587
	}
	if c.ProbeAddr == "" {
		c.ProbeAddr = ":3334"
	}
	if c.FileURLExpiration == "" {
		c.FileURLExpiration = defaults.GetFileURLExpiration()
	}
	if c.ImpersonationTTL == "" {
		// #1750: 30 min is the spec default and also the hard ceiling
		// the apiserver clamps to. An empty value means the default.
		c.ImpersonationTTL = "30m"
	}
	if c.AIVisionTimeout == "" {
		// #1720: matches AI_VISION_TIMEOUT env-default; an empty value
		// means the default. 60s leaves room for a PDF + a multi-product
		// invoice extraction (20s timed those out at the 504 boundary).
		c.AIVisionTimeout = "60s"
	}
	if c.AIVisionProvider == "" {
		c.AIVisionProvider = "none"
	}
	c.MaxUploadBytes = c.UploadLimit()
}

// defaultMaxUploadBytes is the default cap on a single uploaded file, 1 GiB.
const defaultMaxUploadBytes = 1 << 30

// UploadLimit returns the cap on a single uploaded file in bytes. 0 means the
// default (#2101): leaving it at 0 would silently DISABLE the upload cap,
// since the enforcement path treats <= 0 as "no cap". A negative value, the
// explicit opt-out, is returned as it is and means no limit.
func (c *Config) UploadLimit() int64 {
	if c.MaxUploadBytes == 0 {
		return defaultMaxUploadBytes
	}
	return c.MaxUploadBytes
}

// TrustedProxyList returns the reverse proxies (CIDRs or IPs) whose
// X-Forwarded-For and X-Real-IP name the client and whose X-Forwarded-Proto
// and X-Forwarded-Host name the scheme and host, as one comma-separated list.
// The resolved address keys every per-address rate limit and is the IP the
// audit log, sessions and sign-in history record. GlobalRateTrustedProxies is
// the older name of TrustedProxies: an installation that set it keeps working,
// and one that sets both trusts every proxy either names;
// apiserver.ParseTrustedProxyCIDRs drops the duplicates.
func (c *Config) TrustedProxyList() string {
	lists := make([]string, 0, 2)
	for _, list := range []string{c.TrustedProxies, c.GlobalRateTrustedProxies} {
		if strings.TrimSpace(list) != "" {
			lists = append(lists, list)
		}
	}
	return strings.Join(lists, ",")
}

// setWorkerDefaults applies defaults to background worker tunables (concurrency
// limits and poll intervals for export, import, restore, and refresh-token workers).
// setWeeklyDigestDefaults fills in the weekly digest schedule (#1391). Split
// out of setWorkerDefaults, which is a long enough chain of these already that
// the complexity linter refuses another branch in it.
func (c *Config) setWeeklyDigestDefaults() {
	if c.WeeklyDigestInterval == "" {
		c.WeeklyDigestInterval = defaults.GetWeeklyDigestInterval()
	}
	// Negative means unset (see the field doc); anything outside a day is a
	// mistake worth correcting rather than honouring. Zero is a valid hour.
	if c.WeeklyDigestSendHourUTC < 0 || c.WeeklyDigestSendHourUTC > 23 {
		c.WeeklyDigestSendHourUTC = defaults.GetWeeklyDigestSendHourUTC()
	}
}

// setReminderDefaults fills the cadences of the reminder workers.
func (c *Config) setReminderDefaults() {
	if c.WarrantyReminderInterval == "" {
		c.WarrantyReminderInterval = defaults.GetWarrantyReminderInterval()
	}
	if c.StorageQuotaReminderInterval == "" {
		c.StorageQuotaReminderInterval = defaults.GetStorageQuotaReminderInterval()
	}
	if c.LoanReminderInterval == "" {
		c.LoanReminderInterval = defaults.GetLoanReminderInterval()
	}
	if c.LoanReminderDueSoonDays <= 0 {
		// Treat negative values as invalid too — operators that flip a
		// sign by mistake otherwise silently invert the due-soon window.
		c.LoanReminderDueSoonDays = defaults.GetLoanReminderDueSoonDays()
	}
	if c.MaintenanceReminderInterval == "" {
		c.MaintenanceReminderInterval = defaults.GetMaintenanceReminderInterval()
	}
	if c.ItemReminderInterval == "" {
		c.ItemReminderInterval = defaults.GetItemReminderInterval()
	}
}

func (c *Config) setWorkerDefaults() {
	if c.MaxConcurrentExports == 0 {
		c.MaxConcurrentExports = defaults.GetMaxConcurrentExports()
	}
	if c.MaxConcurrentImports == 0 {
		c.MaxConcurrentImports = defaults.GetMaxConcurrentImports()
	}
	if c.MaxConcurrentRestores == 0 {
		c.MaxConcurrentRestores = defaults.GetMaxConcurrentRestores()
	}
	if c.ExportPollInterval == "" {
		c.ExportPollInterval = defaults.GetExportPollInterval()
	}
	if c.ImportPollInterval == "" {
		c.ImportPollInterval = defaults.GetImportPollInterval()
	}
	if c.RestorePollInterval == "" {
		c.RestorePollInterval = defaults.GetRestorePollInterval()
	}
	if c.RefreshTokenCleanupInterval == "" {
		c.RefreshTokenCleanupInterval = defaults.GetRefreshTokenCleanupInterval()
	}
	if c.EmailVerificationCleanupInterval == "" {
		c.EmailVerificationCleanupInterval = defaults.GetEmailVerificationCleanupInterval()
	}
	if c.MagicLinkTokenCleanupInterval == "" {
		c.MagicLinkTokenCleanupInterval = defaults.GetMagicLinkTokenCleanupInterval()
	}
	if c.OperationSlotCleanupInterval == "" {
		c.OperationSlotCleanupInterval = defaults.GetOperationSlotCleanupInterval()
	}
	if c.GroupPurgeInterval == "" {
		c.GroupPurgeInterval = defaults.GetGroupPurgeInterval()
	}
	c.setReminderDefaults()
	c.setWeeklyDigestDefaults()
	if c.CurrencyMigrationInterval == "" {
		c.CurrencyMigrationInterval = defaults.GetCurrencyMigrationInterval()
	}
	if c.CurrencyMigrationRetention == "" {
		c.CurrencyMigrationRetention = defaults.GetCurrencyMigrationRetention()
	}
	if c.BusinessMetricsInterval == "" {
		c.BusinessMetricsInterval = defaults.GetBusinessMetricsInterval()
	}
	if c.WorkerControlRefreshInterval == "" {
		c.WorkerControlRefreshInterval = defaults.GetWorkerControlRefreshInterval()
	}
	c.setOrphanFileGCDefaults()
	c.setTrashDefaults()
}

// setTrashDefaults applies defaults to the Trash retention knobs.
func (c *Config) setTrashDefaults() {
	if c.TrashRetention == "" {
		c.TrashRetention = defaults.GetTrashRetention()
	}
	if c.TrashPurgeInterval == "" {
		c.TrashPurgeInterval = defaults.GetTrashPurgeInterval()
	}
}

// setOrphanFileGCDefaults applies defaults to the orphan-file GC knobs (#2237).
// Split out of setWorkerDefaults so the destructive worker's three safety knobs
// sit together (and so setWorkerDefaults stays inside the cyclomatic budget).
//
// The mode default is itself a safety property: the worker ships as `report`,
// which evaluates the full predicate and deletes nothing. It must never default
// to `delete`.
func (c *Config) setOrphanFileGCDefaults() {
	if c.OrphanFileGCInterval == "" {
		c.OrphanFileGCInterval = defaults.GetOrphanFileGCInterval()
	}
	if c.OrphanFileGCMinAge == "" {
		c.OrphanFileGCMinAge = defaults.GetOrphanFileGCMinAge()
	}
	if c.OrphanFileGCMode == "" {
		c.OrphanFileGCMode = defaults.GetOrphanFileGCMode()
	}
}

// setThumbnailDefaults applies defaults to thumbnail generation worker tunables
// (per-user limits, batch size, and the various interval/timeout knobs).
func (c *Config) setThumbnailDefaults() {
	if c.ThumbnailMaxConcurrentPerUser == 0 {
		c.ThumbnailMaxConcurrentPerUser = defaults.GetThumbnailMaxConcurrentPerUser()
	}
	if c.ThumbnailRateLimitPerMinute == 0 {
		c.ThumbnailRateLimitPerMinute = defaults.GetThumbnailRateLimitPerMinute()
	}
	if c.ThumbnailBatchSize == 0 {
		c.ThumbnailBatchSize = defaults.GetThumbnailBatchSize()
	}
	if c.ThumbnailPollInterval == "" {
		c.ThumbnailPollInterval = defaults.GetThumbnailPollInterval()
	}
	if c.ThumbnailCleanupInterval == "" {
		c.ThumbnailCleanupInterval = defaults.GetThumbnailCleanupInterval()
	}
	if c.ThumbnailJobRetentionPeriod == "" {
		c.ThumbnailJobRetentionPeriod = defaults.GetThumbnailJobRetentionPeriod()
	}
	if c.ThumbnailJobBatchTimeout == "" {
		c.ThumbnailJobBatchTimeout = defaults.GetThumbnailJobBatchTimeout()
	}
	if c.DetachedThumbnailJobTimeout == "" {
		c.DetachedThumbnailJobTimeout = defaults.GetDetachedThumbnailJobTimeout()
	}
}
