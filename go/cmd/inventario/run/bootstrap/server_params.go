package bootstrap

import (
	"errors"
	"fmt"
	"log/slog"
	"math"
	"net"
	"net/http"
	"strings"
	"time"

	"github.com/jellydator/validation"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/backup/export"
	"go.5x5.cz/inventario/debug"
	"go.5x5.cz/inventario/internal/aivision"
	_ "go.5x5.cz/inventario/internal/aivision/anthropic" // register the anthropic provider via init()
	_ "go.5x5.cz/inventario/internal/aivision/mock"      // register the mock provider via init()
	_ "go.5x5.cz/inventario/internal/aivision/openai"    // register the openai provider via init()
	"go.5x5.cz/inventario/internal/filekit"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// serverSetup aggregates everything produced by buildServerParams: the
// apiserver.Params (consumed by apiserver.APIServer), the email lifecycle, and
// a closer for any Redis readiness clients allocated while building the params.
type serverSetup struct {
	params                    apiserver.Params
	emailLifecycle            EmailServiceLifecycle
	closeReadinessRedisPinger func()
}

// applyCORSConfig parses the configured allowed-origins list and falls
// back to dev defaults when running against the memory backend with no
// origins configured. Extracted from buildServerParams to keep the
// parent function's cyclomatic complexity inside the linter budget.
func applyCORSConfig(cfg *Config, dsn string, params *apiserver.Params) error {
	params.CORSConfig = apiserver.DefaultCORSConfig()
	origins, err := apiserver.ParseAllowedOrigins(cfg.AllowedOrigins)
	if err != nil {
		slog.Error("Failed to parse allowed CORS origins", "error", err)
		return err
	}
	params.CORSConfig.AllowedOrigins = origins
	if len(origins) > 0 {
		return nil
	}
	if strings.HasPrefix(strings.ToLower(strings.TrimSpace(dsn)), "memory://") {
		params.CORSConfig.AllowedOrigins = apiserver.DefaultDevAllowedOrigins()
		slog.Warn("No CORS origins explicitly configured; using local development defaults in memory-db mode. Set --allowed-origins for custom values.")
		return nil
	}
	slog.Warn("No CORS origins explicitly configured; cross-origin requests are denied. Set --allowed-origins to allow specific origins.")
	return nil
}

// buildServerParams constructs apiserver.Params from cfg + the resolved registry
// factorySet. On any failure it releases the Redis readiness clients it
// allocated locally so the caller never observes a partial state. On success
// the close function is returned in serverSetup and lifetime ownership moves to
// the caller.
// trustedProxyNets parses the merged trusted proxy list and warns when it
// trusts every peer, which lets any client pick its rate-limit key and the
// address the audit log records.
func trustedProxyNets(cfg *Config) ([]*net.IPNet, error) {
	nets, err := apiserver.ParseTrustedProxyCIDRs(cfg.TrustedProxyList())
	if err != nil {
		slog.Error("Failed to parse trusted proxies", "error", err)
		return nil, err
	}
	if apiserver.TrustsEveryPeer(nets) {
		slog.Warn("The trusted proxy list contains 0.0.0.0/0 or ::/0, so every peer may name any client in X-Forwarded-For: "+
			"any client can pick its rate-limit key and the IP the audit log records. List only the ingress controller's range",
			"trusted_proxies", cfg.TrustedProxyList())
	}
	return nets, nil
}

func buildServerParams(cfg *Config, factorySet *registry.FactorySet, dsn string) (_ serverSetup, err error) {
	params := apiserver.Params{
		FactorySet: factorySet,
		// A Windows path arrives here as `file://D:\...`, which url.Parse
		// rejects outright and gocloud never sees (#251).
		UploadLocation: filekit.NormalizeFileURL(cfg.UploadLocation),
		MaxUploadBytes: cfg.MaxUploadBytes,
		StartTime:      time.Now(),
		// Reported by /system as the default loan lead time (#2805).
		LoanReminderDueSoonDays: cfg.LoanReminderDueSoonDays,
	}
	params.EntityService = services.NewEntityService(factorySet, params.UploadLocation)
	params.DebugInfo = debug.NewInfo(dsn, params.UploadLocation)

	// Configure JWT secret from config/environment or generate a secure default.
	jwtSecret, err := getJWTSecret(cfg.JWTSecret)
	if err != nil {
		slog.Error("Failed to configure JWT secret", "error", err)
		return serverSetup{}, err
	}

	// Configure file signing key from config/environment or generate a secure default.
	fileSigningKey, err := getFileSigningKey(cfg.FileSigningKey)
	if err != nil {
		slog.Error("Failed to configure file signing key", "error", err)
		return serverSetup{}, err
	}

	// Configure the .inb backup signing key (#534) from config/environment
	// or generate a secure random Ed25519 seed.
	backupSigner, err := getBackupSigningKey(cfg.BackupSigningKey)
	if err != nil {
		slog.Error("Failed to configure backup signing key", "error", err)
		return serverSetup{}, err
	}

	// Parse file URL expiration duration.
	fileURLExpiration, err := time.ParseDuration(cfg.FileURLExpiration)
	if err != nil {
		slog.Error("Failed to parse file URL expiration duration", "error", err, "duration", cfg.FileURLExpiration)
		return serverSetup{}, err
	}

	// Parse thumbnail slot duration and create thumbnail config.
	thumbnailSlotDuration, err := time.ParseDuration(cfg.ThumbnailSlotDuration)
	if err != nil {
		slog.Error("Failed to parse thumbnail slot duration", "error", err, "duration", cfg.ThumbnailSlotDuration)
		return serverSetup{}, err
	}

	// Parse the admin impersonation-session TTL (#1750). The apiserver
	// clamps any value above the 30-min spec ceiling, so an over-long
	// duration here is not rejected — only a syntactically invalid one.
	impersonationTTL, err := time.ParseDuration(cfg.ImpersonationTTL)
	if err != nil {
		slog.Error("Failed to parse impersonation TTL duration", "error", err, "duration", cfg.ImpersonationTTL)
		return serverSetup{}, err
	}

	params.JWTSecret = jwtSecret
	params.FileSigningKey = fileSigningKey
	params.BackupSigner = backupSigner
	params.FileURLExpiration = fileURLExpiration
	params.ImpersonationTTL = impersonationTTL
	params.ThumbnailConfig = services.ThumbnailGenerationConfig{
		MaxConcurrentPerUser: cfg.ThumbnailMaxConcurrentPerUser,
		RateLimitPerMinute:   cfg.ThumbnailRateLimitPerMinute,
		SlotDuration:         thumbnailSlotDuration,
	}
	params.TokenBlacklister = services.NewTokenBlacklister(cfg.TokenBlacklistRedisURL)
	if cfg.AuthRateLimitDisabled {
		slog.Warn("Auth rate limiting is disabled via configuration — do not use this in production")
		params.AuthRateLimiter = services.NewNoOpAuthRateLimiter()
	} else {
		params.AuthRateLimiter = services.NewAuthRateLimiter(cfg.AuthRateLimitRedisURL)
	}
	if cfg.GlobalRateLimitDisabled {
		slog.Warn("Global API rate limiting is disabled via configuration — do not use this in production")
		params.GlobalRateLimiter = services.NewNoOpGlobalRateLimiter()
	} else {
		globalRateWindow, parseErr := time.ParseDuration(cfg.GlobalRateWindow)
		if parseErr != nil {
			slog.Error("Failed to parse global rate window duration", "error", parseErr, "duration", cfg.GlobalRateWindow)
			return serverSetup{}, parseErr
		}
		params.GlobalRateLimiter = services.NewGlobalRateLimiter(cfg.GlobalRateLimitRedisURL, cfg.GlobalRateLimit, globalRateWindow)
	}

	params.TrustedProxyNets, err = trustedProxyNets(cfg)
	if err != nil {
		return serverSetup{}, err
	}

	params.CSRFService = services.NewCSRFService(cfg.CSRFRedisURL)
	// Assign through a typed local so that a nil *ReadinessRedisPinger is stored
	// as a genuinely-nil apiserver.RedisPinger (avoiding the typed-nil-in-
	// interface pitfall) and so the close closure can be omitted entirely when
	// no Redis readiness clients were allocated.
	redisPinger := NewReadinessRedisPinger(cfg)
	closeReadinessRedisPinger := func() {}
	if redisPinger != nil {
		params.RedisPinger = redisPinger
		closeReadinessRedisPinger = func() {
			if closeErr := redisPinger.Close(); closeErr != nil {
				slog.Warn("Failed to close Redis readiness client(s)", "error", closeErr)
			}
		}
	}
	// Release Redis readiness clients on any failure path below. On success the
	// closer is returned in serverSetup and the caller owns its lifetime.
	defer func() {
		if err != nil {
			closeReadinessRedisPinger()
		}
	}()

	if err = applyCORSConfig(cfg, dsn, &params); err != nil {
		return serverSetup{}, err
	}

	params.PublicURL = strings.TrimSpace(cfg.PublicURL)
	if err = ValidateEmailPublicURLConfig(cfg.EmailProvider, params.PublicURL, cfg.AllowStubEmail); err != nil {
		slog.Error("Invalid email or public URL configuration", "error", err)
		return serverSetup{}, err
	}

	params.FeatureCurrencyMigration = cfg.FeatureCurrencyMigration
	params.MagicLinkLoginEnabled = resolveMagicLinkLoginEnabled(cfg)
	// Public, unauthenticated /seed gate (#2039). Off by default; mounting
	// the route exposes a privileged RLS-bypassing operation, so it must stay
	// off in production and is opted into only on dev / e2e / the init-data
	// seed server.
	params.SeedEndpointEnabled = cfg.SeedEndpointEnabled
	// Plan surfaces (#1389). Off by default: the feature is frozen.
	params.PlansEnabled = cfg.PlansEnabled
	// /metrics bearer-token gate (#2102). Empty leaves /metrics open and the
	// apiserver logs a one-time startup warning; a non-empty token requires
	// "Authorization: Bearer <token>" on every scrape.
	params.MetricsToken = cfg.MetricsToken
	// /swagger docs gate (#2102 / L-5). Default true so dev/e2e keep the
	// interactive docs; production flips it off to hide the API surface.
	params.EnableAPIDocs = cfg.EnableAPIDocs

	emailLifecycle, err := buildEmailService(cfg)
	if err != nil {
		slog.Error("Failed to initialize email service", "error", err)
		return serverSetup{}, err
	}
	params.EmailService = emailLifecycle.Service
	params.SupportEmail = strings.TrimSpace(cfg.SupportEmail)
	// One service for the API and the export worker, so the worker sends
	// the ready email through the same email service (#2177).
	params.PersonalDataExports = export.NewPersonalDataExportService(factorySet, params.UploadLocation,
		export.WithPersonalDataExportNotifier(services.NewPersonalDataExportNotifier(params.EmailService, factorySet.SettingsRegistryFactory, factorySet.TenantRegistry,
			newTenantLinks(cfg, factorySet.TenantRegistry))))

	if err = wireCommodityScan(cfg, &params); err != nil {
		slog.Error("Failed to wire commodity scan service", "error", err)
		return serverSetup{}, err
	}

	if err = wireOAuth(cfg, &params); err != nil {
		slog.Error("Failed to wire OAuth providers", "error", err)
		return serverSetup{}, err
	}

	// Before maybeWireTestTenantHeader, which wraps whatever resolver is in
	// place — wiring after it would wrap nothing and drop the base domain.
	wireTenantBaseDomain(cfg, &params)
	maybeWireTestTenantHeader(cfg, &params)
	wireCatchAllTenant(cfg, &params)

	if err = validation.Validate(params); err != nil {
		slog.Error("Invalid server parameters", "error", err)
		return serverSetup{}, err
	}

	return serverSetup{
		params:                    params,
		emailLifecycle:            emailLifecycle,
		closeReadinessRedisPinger: closeReadinessRedisPinger,
	}, nil
}

// resolveMagicLinkLoginEnabled computes the effective magic-link gate. The
// feature is auto-inert when the email provider is the stub: a stubbed provider
// black-holes the sign-in link, so even with the flag on the user could never
// complete the flow. Both conditions fold into one boolean; the flag-on-but-stub
// combo warns loudly. Extracted from buildServerParams to keep its cyclomatic
// complexity inside the linter budget.
func resolveMagicLinkLoginEnabled(cfg *Config) bool {
	stubEmail := normalizeEmailProvider(cfg.EmailProvider) == services.EmailProviderStub
	if cfg.MagicLinkLoginEnabled && stubEmail {
		slog.Warn("Magic-link login is enabled but the email provider is 'stub'; the feature is inert because sign-in links cannot be delivered. Configure a real email provider or set --magic-link-login-enabled=false to silence this warning.")
	}
	return cfg.MagicLinkLoginEnabled && !stubEmail
}

// wireCommodityScan constructs the apiserver.Params CommodityScanService
// + CommodityScanMaxBodyBytes from the AIVision* config. A provider of
// "none" (the default) builds the service with a nil provider so the
// route stays mounted but returns 503 — matches the "feature gated
// off" contract the FE branches on. An unknown provider name fails
// boot loudly so a typo doesn't silently downgrade to "disabled".
func wireCommodityScan(cfg *Config, params *apiserver.Params) error {
	timeout, err := time.ParseDuration(cfg.AIVisionTimeout)
	if err != nil {
		return err
	}

	if cfg.AIVisionMaxTokens < 0 {
		return errors.New("AI_VISION_MAX_TOKENS must not be negative")
	}
	effort := strings.TrimSpace(cfg.AIVisionEffort)
	if name := strings.TrimSpace(cfg.AIVisionProvider); effort != "" && (name == "anthropic" || name == "openai") && !aivision.ValidEffort(name, effort) {
		return fmt.Errorf("AI_VISION_EFFORT %q is not an effort the %s provider takes: %s", effort, name, strings.Join(aivision.EffortLevels[name], ", "))
	}

	provider, err := aivision.NewProvider(aivision.ProviderConfig{
		Name:             strings.TrimSpace(cfg.AIVisionProvider),
		AnthropicAPIKey:  cfg.AIVisionAnthropicAPIKey,
		AnthropicModel:   cfg.AIVisionAnthropicModel,
		AnthropicBaseURL: cfg.AIVisionAnthropicBaseURL,
		OpenAIAPIKey:     cfg.AIVisionOpenAIAPIKey,
		OpenAIModel:      cfg.AIVisionOpenAIModel,
		OpenAIBaseURL:    cfg.AIVisionOpenAIBaseURL,
		MaxTokens:        cfg.AIVisionMaxTokens,
		Effort:           effort,
		// Derive the HTTP-client cap from the configured per-call deadline so
		// the context (AI_VISION_TIMEOUT) is always the binding timeout — even
		// when an operator raises it above the provider's fixed 90s fallback.
		// +30s slack keeps the client a safety net strictly above the context.
		HTTPClient: &http.Client{Timeout: timeout + 30*time.Second},
	})
	switch {
	case err == nil:
		// got a provider; carry on
	case errors.Is(err, aivision.ErrProviderDisabled):
		// intentional "feature off" path — keep provider nil; the
		// service surfaces ErrScanProviderDisabled per request.
		provider = nil
	default:
		// Unknown provider name or per-provider construction failure
		// (e.g. anthropic/openai with an empty API key while a real
		// provider was selected). Loud boot failure is correct.
		return err
	}

	params.CommodityScanService = services.NewCommodityScanService(
		provider,
		params.FactorySet.CommodityScanAuditRegistry,
		services.CommodityScanConfig{
			MaxPhotos:        cfg.AIVisionMaxPhotos,
			MaxPhotoBytes:    cfg.AIVisionMaxPhotoBytes,
			RateLimitPerHour: cfg.AIVisionRateLimitPerHour,
			Timeout:          timeout,
		},
	)
	// Per-tenant providers (#3169): a tenant's own list replaces the
	// server's provider for that tenant. The stored API keys are encrypted
	// with a key derived from the JWT secret, as MFA secrets are.
	if !cfg.AIVisionDisableTenantProviders {
		settings := services.NewAIVisionSettingsService(params.FactorySet.TenantRegistry, provider, services.AIVisionSettingsConfig{
			RootKey:               params.JWTSecret,
			AllowPrivateEndpoints: cfg.AIVisionAllowPrivateEndpoints,
			MaxTokens:             cfg.AIVisionMaxTokens,
			Timeout:               timeout,
		})
		settings.SetGroupRegistry(params.FactorySet.LocationGroupRegistry)
		params.CommodityScanService.SetProviderResolver(settings)
		params.AIVisionSettingsService = settings
	}
	// Body cap = per-photo cap * max photos + a 1MB headroom for
	// multipart overhead/JSON form fields. Zero when either cap is
	// unset so the handler doesn't accidentally clamp to zero.
	//
	// Guard against operator misconfiguration: silly-large caps would
	// overflow int64 during the multiplication and yield a tiny or
	// negative cap, which is much worse than refusing to scale beyond
	// math.MaxInt64. When the product would overflow we clamp to
	// math.MaxInt64 and skip the +1MB headroom — at that magnitude
	// the headroom is noise anyway and saturating is the safe choice.
	if cfg.AIVisionMaxPhotoBytes > 0 && cfg.AIVisionMaxPhotos > 0 {
		perPhoto := int64(cfg.AIVisionMaxPhotoBytes)
		count := int64(cfg.AIVisionMaxPhotos)
		const headroom int64 = 1 << 20
		switch {
		case perPhoto > math.MaxInt64/count:
			// Multiplication overflow guard.
			params.CommodityScanMaxBodyBytes = math.MaxInt64
		case perPhoto*count > math.MaxInt64-headroom:
			// Multiplication fits but adding the 1MB headroom would
			// overflow. Cap at MaxInt64 without the headroom.
			params.CommodityScanMaxBodyBytes = math.MaxInt64
		default:
			params.CommodityScanMaxBodyBytes = perPhoto*count + headroom
		}
	}
	// Per-part cap mirrors the service-level validator. A single
	// hostile multipart part is rejected before io.ReadAll allocates
	// more than (cap+1) bytes.
	params.CommodityScanMaxPhotoBytes = cfg.AIVisionMaxPhotoBytes

	// Effective gate for the public, unauthenticated scan endpoint (#1988):
	// the config opt-in AND a real provider. With no provider the endpoint
	// would only ever 503, so mounting an anonymous route in that state is
	// pointless; gate it off and warn so a misconfigured opt-in is visible.
	params.PublicScanEnabled = cfg.PublicAIVisionScanEnabled && provider != nil
	if cfg.PublicAIVisionScanEnabled && provider == nil {
		slog.Warn("Public AI photo-scan is enabled but no AI vision provider is configured; the endpoint is inert. Set --ai-vision-provider to a real provider or set --public-ai-vision-scan-enabled=false to silence this warning.")
	}
	// Dedicated limiter for the public scan's per-IP + global-daily caps,
	// constructed independently of the auth limiter so --no-auth-rate-limit
	// (a test-only switch) can't strip the cost/abuse backstop from an
	// endpoint that spends real vendor tokens. Shares the auth limiter's
	// backend (Redis or in-memory) but the keys are disjoint ("global" +
	// per-IP scan keys), so there is no cross-talk with login throttling.
	// Only built when the route will actually mount.
	if params.PublicScanEnabled {
		params.PublicScanRateLimiter = services.NewAuthRateLimiter(cfg.AuthRateLimitRedisURL)
	}
	return nil
}

// maybeWireTestTenantHeader installs the test-only
// X-Inventario-Test-Tenant override (#1851) when the operator flips
// cfg.TestTenantHeaderEnabled (env: INVENTARIO_RUN_TEST_TENANT_HEADER_
// ENABLED, CLI: --test-tenant-header-enabled). It wraps whatever
// resolver buildServerParams produced in a TestHeaderTenantResolver
// AND opens the matching exemption in ValidateNoUserProvidedTenantID
// so the namespaced header isn't blanket-rejected before the resolver
// sees it. Both effects are no-ops when the flag is off, which is the
// production default — the helper exists mainly to keep
// buildServerParams under the gocyclo budget.
func maybeWireTestTenantHeader(cfg *Config, params *apiserver.Params) {
	if !cfg.TestTenantHeaderEnabled {
		return
	}
	slog.Warn("Test-only tenant override header is ENABLED — do not use this in production",
		"header", apiserver.TestTenantHeaderName)
	inner := params.TenantResolver
	if inner == nil {
		inner = &apiserver.HostTenantResolver{}
	}
	params.TenantResolver = &apiserver.TestHeaderTenantResolver{Inner: inner}
	params.TestTenantHeaderEnabled = true
}

// wireTenantBaseDomain installs the subdomain-per-tenant resolver when a base
// domain is configured. Left empty, params.TenantResolver stays nil and the
// server falls back to single-tenant mode, where every host is served the
// tenant marked default.
//
// Custom per-tenant domains do not depend on this: the tenant middleware looks
// the request host up against tenants.domain before it consults the resolver at
// all. What the base domain adds is the slug-per-subdomain scheme, and with it
// the redirect from a slug host to a tenant's own domain (#1036).
func wireTenantBaseDomain(cfg *Config, params *apiserver.Params) {
	domain := configuredTenantBaseDomain(cfg)
	if domain == "" {
		return
	}
	slog.Info("Multi-tenant host resolution enabled — subdomains name tenants",
		"base_domain", domain)
	params.TenantResolver = &apiserver.HostTenantResolver{BaseDomain: domain}
}

// configuredTenantBaseDomain returns the tenant base domain in cfg as the
// request resolver and the email links take it: trimmed and lowercased, ""
// when it is not set.
func configuredTenantBaseDomain(cfg *Config) string {
	return strings.ToLower(strings.TrimSpace(cfg.TenantBaseDomain))
}

// wireCatchAllTenant carries cfg.TenantCatchAllSlug into the server params and
// says so at startup. The warning is the point: with a catch-all set, any host
// that reaches the server is served that tenant, which is what a deployment
// separating tenants by domain must not have.
func wireCatchAllTenant(cfg *Config, params *apiserver.Params) {
	slug := strings.TrimSpace(cfg.TenantCatchAllSlug)
	if slug == "" {
		return
	}
	slog.Warn("Catch-all tenant is configured — every unresolved Host is served this tenant",
		"tenant_slug", slug)
	params.CatchAllTenantSlug = slug
}
