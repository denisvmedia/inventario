package services_test

import (
	"context"
	"encoding/json"
	"net"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/errx"

	"go.5x5.cz/inventario/internal/aivision"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
)

// fakeVisionProvider answers a scan with a fixed result or error.
type fakeVisionProvider struct {
	name, model string
	err         error
	calls       int
}

func (p *fakeVisionProvider) Name() string  { return p.name }
func (p *fakeVisionProvider) Model() string { return p.model }
func (p *fakeVisionProvider) Scan(context.Context, aivision.ScanRequest) (*aivision.ScanResult, error) {
	p.calls++
	if p.err != nil {
		return nil, p.err
	}
	return &aivision.ScanResult{Fields: map[string]aivision.FieldGuess{"name": {Value: p.name + " says kettle", Confidence: 0.9}}}, nil
}

var errNoSuchHost = errx.NewSentinel("no such host")

const aiVisionTestRootKey = "0123456789abcdef0123456789abcdef-root-key"

type aiSettingsEnv struct {
	tenants  registry.TenantRegistry
	tenantID string
	built    []aivision.ProviderConfig
}

func newAISettingsEnv(c *qt.C) *aiSettingsEnv {
	fs := memory.NewFactorySet()
	tenant, err := fs.TenantRegistry.Create(context.Background(), models.Tenant{
		Name: "T", Slug: "t", Status: models.TenantStatusActive,
		Settings: models.TenantSettings{"theme": "dark"},
	})
	c.Assert(err, qt.IsNil)
	return &aiSettingsEnv{tenants: fs.TenantRegistry, tenantID: tenant.ID}
}

// service builds the settings service with a provider factory that records
// each config and returns a fake named after the config's model.
func (e *aiSettingsEnv) service(server aivision.Provider, cfg services.AIVisionSettingsConfig) *services.AIVisionSettingsService {
	if cfg.RootKey == nil {
		cfg.RootKey = []byte(aiVisionTestRootKey)
	}
	svc := services.NewAIVisionSettingsService(e.tenants, server, cfg)
	svc.SetProviderFactory(func(pc aivision.ProviderConfig) (aivision.Provider, error) {
		e.built = append(e.built, pc)
		model := pc.AnthropicModel
		if pc.Name == "openai" {
			model = pc.OpenAIModel
		}
		return &fakeVisionProvider{name: pc.Name, model: model}, nil
	})
	svc.SetResolver(func(_ context.Context, host string) ([]net.IPAddr, error) {
		switch host {
		case "api.example.com":
			return []net.IPAddr{{IP: net.ParseIP("93.184.216.34")}}, nil
		case "internal.example.com":
			return []net.IPAddr{{IP: net.ParseIP("10.1.2.3")}}, nil
		}
		return nil, errNoSuchHost
	})
	return svc
}

func TestAIVisionSettings_ServerProviderWhenTenantHasNone(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	server := &fakeVisionProvider{name: "anthropic", model: "claude-sonnet-5-5"}
	svc := env.service(server, services.AIVisionSettingsConfig{})

	providers, source, err := svc.Providers(context.Background(), env.tenantID, "")
	c.Assert(err, qt.IsNil)
	c.Assert(source, qt.Equals, services.AIVisionSourceServer)
	c.Assert(providers, qt.HasLen, 1)
	c.Assert(providers[0], qt.Equals, aivision.Provider(server))
	c.Assert(svc.EnabledFor(context.Background(), env.tenantID, ""), qt.IsTrue)

	view, err := svc.Get(context.Background(), env.tenantID)
	c.Assert(err, qt.IsNil)
	c.Assert(view.Source, qt.Equals, services.AIVisionSourceServer)
	c.Assert(view.Providers, qt.HasLen, 0)
	c.Assert(view.Server, qt.DeepEquals, &services.ServerAIProviderView{Kind: "anthropic", Model: "claude-sonnet-5-5"})
}

func TestAIVisionSettings_NothingAnywhereMeansOff(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	svc := env.service(nil, services.AIVisionSettingsConfig{})

	providers, source, err := svc.Providers(context.Background(), env.tenantID, "")
	c.Assert(err, qt.IsNil)
	c.Assert(source, qt.Equals, services.AIVisionSourceNone)
	c.Assert(providers, qt.HasLen, 0)
	c.Assert(svc.EnabledFor(context.Background(), env.tenantID, ""), qt.IsFalse)

	view, err := svc.Get(context.Background(), env.tenantID)
	c.Assert(err, qt.IsNil)
	c.Assert(view.Source, qt.Equals, services.AIVisionSourceNone)
	c.Assert(view.Server, qt.IsNil)
}

func TestAIVisionSettings_TenantProvidersReplaceTheServers(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	server := &fakeVisionProvider{name: "anthropic", model: "claude-sonnet-4-6"}
	svc := env.service(server, services.AIVisionSettingsConfig{})

	view, err := putLatest(svc, env.tenantID, []services.TenantAIProviderInput{
		{Kind: "openai", Model: "gpt-5", APIKey: "sk-openai-key-0001"},
		{Kind: "anthropic", Model: "claude-sonnet-5-5", APIKey: "sk-ant-key-0002", BaseURL: "https://api.example.com"},
	})
	c.Assert(err, qt.IsNil)
	c.Assert(view.Source, qt.Equals, services.AIVisionSourceTenant)
	c.Assert(view.Providers, qt.HasLen, 2)
	c.Check(view.Providers[0].Kind, qt.Equals, "openai")
	c.Check(view.Providers[0].APIKeySet, qt.IsTrue)
	c.Check(view.Providers[0].APIKeyHint, qt.Equals, "0001")
	c.Check(view.Providers[1].BaseURL, qt.Equals, "https://api.example.com")
	c.Check(view.Providers[0].ID, qt.Not(qt.Equals), "")

	// The key is stored encrypted, the other settings stay.
	tenant, err := env.tenants.Get(context.Background(), env.tenantID)
	c.Assert(err, qt.IsNil)
	raw, err := json.Marshal(tenant.Settings)
	c.Assert(err, qt.IsNil)
	c.Check(string(raw), qt.Not(qt.Contains), "sk-openai-key-0001")
	c.Check(string(raw), qt.Not(qt.Contains), "sk-ant-key-0002")
	c.Check(tenant.Settings["theme"], qt.Equals, "dark")

	// The scan uses the tenant's providers, in order, with the real keys.
	env.built = nil
	providers, source, err := svc.Providers(context.Background(), env.tenantID, "")
	c.Assert(err, qt.IsNil)
	c.Assert(source, qt.Equals, services.AIVisionSourceTenant)
	c.Assert(providers, qt.HasLen, 2)
	c.Check(providers[0].Name(), qt.Equals, "openai")
	c.Check(providers[1].Model(), qt.Equals, "claude-sonnet-5-5")
	c.Assert(env.built, qt.HasLen, 2)
	c.Check(env.built[0].OpenAIAPIKey, qt.Equals, "sk-openai-key-0001")
	c.Check(env.built[1].AnthropicAPIKey, qt.Equals, "sk-ant-key-0002")
	c.Check(env.built[1].AnthropicBaseURL, qt.Equals, "https://api.example.com")
}

func TestAIVisionSettings_TenantProvidersWithoutServerProvider(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	svc := env.service(nil, services.AIVisionSettingsConfig{})

	_, err := putLatest(svc, env.tenantID, []services.TenantAIProviderInput{
		{Kind: "anthropic", Model: "claude-sonnet-5-5", APIKey: "sk-ant-key-0003"},
	})
	c.Assert(err, qt.IsNil)
	c.Assert(svc.EnabledFor(context.Background(), env.tenantID, ""), qt.IsTrue)
}

func TestAIVisionSettings_KeepsTheStoredKeyAndReorders(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	svc := env.service(nil, services.AIVisionSettingsConfig{})

	view, err := putLatest(svc, env.tenantID, []services.TenantAIProviderInput{
		{Kind: "anthropic", Model: "claude-sonnet-5-5", APIKey: "sk-ant-key-first"},
		{Kind: "openai", Model: "gpt-5", APIKey: "sk-openai-second"},
	})
	c.Assert(err, qt.IsNil)
	first, second := view.Providers[0], view.Providers[1]

	// Swap them and change a model; no key is sent.
	view, err = putLatest(svc, env.tenantID, []services.TenantAIProviderInput{
		{ID: second.ID, Kind: "openai", Model: "gpt-5-mini"},
		{ID: first.ID, Kind: "anthropic", Model: "claude-sonnet-5-5"},
	})
	c.Assert(err, qt.IsNil)
	c.Assert(view.Providers[0].ID, qt.Equals, second.ID)
	c.Assert(view.Providers[0].Model, qt.Equals, "gpt-5-mini")
	c.Assert(view.Providers[0].APIKeyHint, qt.Equals, second.APIKeyHint)

	env.built = nil
	_, _, err = svc.Providers(context.Background(), env.tenantID, "")
	c.Assert(err, qt.IsNil)
	c.Assert(env.built, qt.HasLen, 2)
	c.Check(env.built[0].OpenAIAPIKey, qt.Equals, "sk-openai-second")
	c.Check(env.built[1].AnthropicAPIKey, qt.Equals, "sk-ant-key-first")
}

func TestAIVisionSettings_EmptyListGoesBackToTheServer(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	server := &fakeVisionProvider{name: "anthropic", model: "claude-sonnet-4-6"}
	svc := env.service(server, services.AIVisionSettingsConfig{})

	_, err := putLatest(svc, env.tenantID, []services.TenantAIProviderInput{
		{Kind: "anthropic", Model: "claude-sonnet-5-5", APIKey: "sk-ant-key-0004"},
	})
	c.Assert(err, qt.IsNil)
	view, err := putLatest(svc, env.tenantID, nil)
	c.Assert(err, qt.IsNil)
	c.Assert(view.Source, qt.Equals, services.AIVisionSourceServer)

	tenant, err := env.tenants.Get(context.Background(), env.tenantID)
	c.Assert(err, qt.IsNil)
	// The key stays, with no providers and the next revision.
	c.Assert(tenant.Settings[services.AIVisionSettingsKey], qt.DeepEquals, map[string]any{"revision": float64(2), "mode": "inherit", "providers": []any{}})
	c.Assert(tenant.Settings["theme"], qt.Equals, "dark")
}

func TestAIVisionSettings_RejectsInvalidEntries(t *testing.T) {
	env := newAISettingsEnv(qt.New(t))
	svc := env.service(nil, services.AIVisionSettingsConfig{})

	tests := []struct {
		name   string
		in     services.TenantAIProviderInput
		reason string
	}{
		{"unknown kind", services.TenantAIProviderInput{Kind: "mock", Model: "m", APIKey: "sk-123456789"}, "unknown_kind"},
		{"missing model", services.TenantAIProviderInput{Kind: "anthropic", APIKey: "sk-123456789"}, "model_required"},
		{"new entry without a key", services.TenantAIProviderInput{Kind: "anthropic", Model: "m"}, "key_required"},
		{"unknown id without a key", services.TenantAIProviderInput{ID: "nope", Kind: "anthropic", Model: "m"}, "key_required"},
		{"not a URL", services.TenantAIProviderInput{Kind: "openai", Model: "m", APIKey: "sk-123456789", BaseURL: "api.example.com"}, "bad_endpoint"},
		{"plain http", services.TenantAIProviderInput{Kind: "openai", Model: "m", APIKey: "sk-123456789", BaseURL: "http://api.example.com"}, "https_required"},
		{"private address", services.TenantAIProviderInput{Kind: "openai", Model: "m", APIKey: "sk-123456789", BaseURL: "https://192.168.1.10/v1"}, "private_endpoint"},
		{"loopback", services.TenantAIProviderInput{Kind: "openai", Model: "m", APIKey: "sk-123456789", BaseURL: "https://127.0.0.1:8080"}, "private_endpoint"},
		{"tailnet address", services.TenantAIProviderInput{Kind: "openai", Model: "m", APIKey: "sk-123456789", BaseURL: "https://100.100.1.1"}, "private_endpoint"},
		{"localhost", services.TenantAIProviderInput{Kind: "openai", Model: "m", APIKey: "sk-123456789", BaseURL: "https://localhost"}, "private_endpoint"},
		{"name of a private address", services.TenantAIProviderInput{Kind: "openai", Model: "m", APIKey: "sk-123456789", BaseURL: "https://internal.example.com"}, "private_endpoint"},
		{"name that does not resolve", services.TenantAIProviderInput{Kind: "openai", Model: "m", APIKey: "sk-123456789", BaseURL: "https://nowhere.example.com"}, "unresolvable_endpoint"},
		{"credentials in the URL", services.TenantAIProviderInput{Kind: "openai", Model: "m", APIKey: "sk-123456789", BaseURL: "https://u:p@api.example.com"}, "bad_endpoint"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			_, err := putLatest(svc, env.tenantID, []services.TenantAIProviderInput{tt.in})
			c.Assert(err, qt.ErrorIs, services.ErrAIVisionInvalidProvider)
			var pe *services.AIVisionProviderError
			c.Assert(err, qt.ErrorAs, &pe)
			c.Assert(pe.Reason, qt.Equals, tt.reason)
			c.Assert(pe.Index, qt.Equals, 1)
		})
	}
}

func TestAIVisionSettings_RejectsTooManyProviders(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	svc := env.service(nil, services.AIVisionSettingsConfig{})
	in := make([]services.TenantAIProviderInput, services.MaxTenantAIProviders+1)
	for i := range in {
		in[i] = services.TenantAIProviderInput{Kind: "anthropic", Model: "m", APIKey: "sk-123456789"}
	}
	_, err := putLatest(svc, env.tenantID, in)
	c.Assert(err, qt.ErrorIs, services.ErrAIVisionInvalidProvider)
}

func TestAIVisionSettings_PrivateEndpointsWhenAllowed(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	svc := env.service(nil, services.AIVisionSettingsConfig{AllowPrivateEndpoints: true})

	view, err := putLatest(svc, env.tenantID, []services.TenantAIProviderInput{
		{Kind: "openai", Model: "llava", APIKey: "local-key-12345", BaseURL: "http://192.168.1.10:11434/v1"},
	})
	c.Assert(err, qt.IsNil)
	c.Assert(view.Providers[0].BaseURL, qt.Equals, "http://192.168.1.10:11434/v1")
}

func TestAIVisionSettings_KeyNeedsTheRootKey(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	svc := services.NewAIVisionSettingsService(env.tenants, nil, services.AIVisionSettingsConfig{})
	_, err := putLatest(svc, env.tenantID, []services.TenantAIProviderInput{
		{Kind: "anthropic", Model: "m", APIKey: "sk-123456789"},
	})
	c.Assert(err, qt.ErrorIs, services.ErrAIVisionKeyUnavailable)
}

func TestAIVisionSettings_TestUsesTheStoredKey(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	svc := env.service(nil, services.AIVisionSettingsConfig{Timeout: time.Second})
	view, err := putLatest(svc, env.tenantID, []services.TenantAIProviderInput{
		{Kind: "anthropic", Model: "claude-sonnet-5-5", APIKey: "sk-ant-stored-key"},
	})
	c.Assert(err, qt.IsNil)

	env.built = nil
	err = svc.Test(context.Background(), env.tenantID, services.TenantAIProviderInput{
		ID: view.Providers[0].ID, Kind: "anthropic", Model: "claude-opus-5-5",
	})
	c.Assert(err, qt.IsNil)
	c.Assert(env.built, qt.HasLen, 1)
	c.Check(env.built[0].AnthropicAPIKey, qt.Equals, "sk-ant-stored-key")
	c.Check(env.built[0].AnthropicModel, qt.Equals, "claude-opus-5-5")
}

func TestCommodityScanService_FallsBackToTheNextTenantProvider(t *testing.T) {
	c := qt.New(t)
	audit := &recordingScanAudit{CommodityScanAuditRegistry: memory.NewCommodityScanAuditRegistry()}
	first := &fakeVisionProvider{name: "anthropic", model: "claude-sonnet-5-5", err: aivision.ErrProviderUnavailable}
	second := &fakeVisionProvider{name: "openai", model: "gpt-5"}
	svc := services.NewCommodityScanService(nil, audit, services.CommodityScanConfig{MaxPhotos: 5, MaxPhotoBytes: 1024})
	svc.SetProviderResolver(staticResolver{first, second})

	result, err := svc.Scan(context.Background(), "tenant-1", "user-1", newScanInput(jpegPhoto("a.jpg", 64)))
	c.Assert(err, qt.IsNil)
	c.Assert(result.Fields["name"].Value, qt.Equals, "openai says kettle")
	c.Assert(first.calls, qt.Equals, 1)
	c.Assert(second.calls, qt.Equals, 1)

	rows := audit.rows
	c.Assert(rows, qt.HasLen, 1)
	c.Check(rows[0].Provider, qt.Equals, "openai")
	c.Check(rows[0].Model, qt.Equals, "gpt-5")
	c.Check(rows[0].Status, qt.Equals, models.CommodityScanStatusOK)
}

func TestCommodityScanService_FallbackForEachRetryableError(t *testing.T) {
	for _, providerErr := range []error{aivision.ErrProviderUnavailable, aivision.ErrProviderTimeout, aivision.ErrProviderAuth, aivision.ErrProviderBadResponse} {
		t.Run(providerErr.Error(), func(t *testing.T) {
			c := qt.New(t)
			first := &fakeVisionProvider{name: "anthropic", model: "a", err: providerErr}
			second := &fakeVisionProvider{name: "openai", model: "b"}
			svc := services.NewCommodityScanService(nil, memory.NewCommodityScanAuditRegistry(), services.CommodityScanConfig{MaxPhotos: 5, MaxPhotoBytes: 1024})
			svc.SetProviderResolver(staticResolver{first, second})
			_, err := svc.Scan(context.Background(), "tenant-1", "user-1", newScanInput(jpegPhoto("a.jpg", 64)))
			c.Assert(err, qt.IsNil)
			c.Assert(second.calls, qt.Equals, 1)
		})
	}
}

func TestCommodityScanService_AllProvidersFailReportsTheLast(t *testing.T) {
	c := qt.New(t)
	audit := &recordingScanAudit{CommodityScanAuditRegistry: memory.NewCommodityScanAuditRegistry()}
	first := &fakeVisionProvider{name: "anthropic", model: "a", err: aivision.ErrProviderUnavailable}
	second := &fakeVisionProvider{name: "openai", model: "b", err: aivision.ErrProviderTimeout}
	svc := services.NewCommodityScanService(nil, audit, services.CommodityScanConfig{MaxPhotos: 5, MaxPhotoBytes: 1024})
	svc.SetProviderResolver(staticResolver{first, second})

	_, err := svc.Scan(context.Background(), "tenant-1", "user-1", newScanInput(jpegPhoto("a.jpg", 64)))
	c.Assert(err, qt.ErrorIs, services.ErrScanProviderTimeout)
	rows := audit.rows
	c.Assert(rows, qt.HasLen, 1)
	c.Check(rows[0].Provider, qt.Equals, "openai")
}

func TestCommodityScanService_InvalidInputReachesNoProvider(t *testing.T) {
	c := qt.New(t)
	first := &fakeVisionProvider{name: "anthropic", model: "a"}
	svc := services.NewCommodityScanService(nil, memory.NewCommodityScanAuditRegistry(), services.CommodityScanConfig{MaxPhotos: 1, MaxPhotoBytes: 1024})
	svc.SetProviderResolver(staticResolver{first})

	_, err := svc.Scan(context.Background(), "tenant-1", "user-1", newScanInput(jpegPhoto("a.jpg", 64), jpegPhoto("b.jpg", 64)))
	c.Assert(err, qt.ErrorIs, services.ErrScanTooManyPhotos)
	c.Assert(first.calls, qt.Equals, 0)
}

func TestCommodityScanService_NoProviderForTheTenantIsDisabled(t *testing.T) {
	c := qt.New(t)
	server := &fakeVisionProvider{name: "anthropic", model: "a"}
	svc := services.NewCommodityScanService(server, memory.NewCommodityScanAuditRegistry(), services.CommodityScanConfig{MaxPhotos: 5, MaxPhotoBytes: 1024})
	svc.SetProviderResolver(staticResolver{})

	c.Assert(svc.EnabledFor(context.Background(), "tenant-1"), qt.IsFalse)
	c.Assert(svc.MayScan(), qt.IsTrue)
	_, err := svc.Scan(context.Background(), "tenant-1", "user-1", newScanInput(jpegPhoto("a.jpg", 64)))
	c.Assert(err, qt.ErrorIs, services.ErrScanProviderDisabled)
	c.Assert(server.calls, qt.Equals, 0)
}

// staticResolver gives every tenant the same providers.
type staticResolver []aivision.Provider

func (r staticResolver) Providers(context.Context, string, string) ([]aivision.Provider, string, error) {
	if len(r) == 0 {
		return nil, services.AIVisionSourceNone, nil
	}
	return r, services.AIVisionSourceTenant, nil
}

func (r staticResolver) EnabledFor(context.Context, string, string) bool { return len(r) > 0 }

// recordingScanAudit keeps every audit row it records.
type recordingScanAudit struct {
	*memory.CommodityScanAuditRegistry
	rows []models.CommodityScanAudit
}

func (r *recordingScanAudit) Record(ctx context.Context, row models.CommodityScanAudit) (*models.CommodityScanAudit, error) {
	r.rows = append(r.rows, row)
	return r.CommodityScanAuditRegistry.Record(ctx, row)
}

func TestAIVisionSettings_StoredKeyStaysWithItsEndpoint(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	svc := env.service(nil, services.AIVisionSettingsConfig{})
	view, err := putLatest(svc, env.tenantID, []services.TenantAIProviderInput{
		{Kind: "anthropic", Model: "m", APIKey: "sk-ant-stored-key", BaseURL: "https://api.example.com"},
	})
	c.Assert(err, qt.IsNil)
	id := view.Providers[0].ID

	// The same entry at another endpoint, or as another kind, without the
	// key again: refused for a save and for a test.
	for _, in := range []services.TenantAIProviderInput{
		{ID: id, Kind: "anthropic", Model: "m"},
		{ID: id, Kind: "openai", Model: "m", BaseURL: "https://api.example.com"},
	} {
		_, err = putLatest(svc, env.tenantID, []services.TenantAIProviderInput{in})
		var pe *services.AIVisionProviderError
		c.Assert(err, qt.ErrorAs, &pe)
		c.Assert(pe.Reason, qt.Equals, "key_required")
		c.Assert(svc.Test(context.Background(), env.tenantID, in), qt.ErrorIs, services.ErrAIVisionInvalidProvider)
	}
}

func TestAIVisionSettings_UnusableProvidersMeanOff(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	server := &fakeVisionProvider{name: "anthropic", model: "a"}
	svc := env.service(server, services.AIVisionSettingsConfig{})
	_, err := putLatest(svc, env.tenantID, []services.TenantAIProviderInput{
		{Kind: "anthropic", Model: "m", APIKey: "sk-ant-stored-key"},
	})
	c.Assert(err, qt.IsNil)

	// Another root key cannot decrypt the stored key: the tenant's list is
	// unusable, and the server's provider does not take its place.
	other := env.service(server, services.AIVisionSettingsConfig{RootKey: []byte("another-root-key-of-thirty-two-bytes!")})
	c.Assert(other.EnabledFor(context.Background(), env.tenantID, ""), qt.IsFalse)
	providers, source, err := other.Providers(context.Background(), env.tenantID, "")
	c.Assert(err, qt.IsNil)
	c.Assert(source, qt.Equals, services.AIVisionSourceNone)
	// The admin still sees the entries, to repair them, and no provider in use.
	view, err := other.Get(context.Background(), env.tenantID)
	c.Assert(err, qt.IsNil)
	c.Assert(view.Providers, qt.HasLen, 1)
	c.Assert(view.Source, qt.Equals, services.AIVisionSourceNone)
	c.Assert(providers, qt.HasLen, 0)

	// An unknown tenant cannot be read: not available either.
	c.Assert(svc.EnabledFor(context.Background(), "no-such-tenant", ""), qt.IsFalse)
}

func TestAIVisionSettings_SaveKeepsOtherTenantFields(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	svc := env.service(nil, services.AIVisionSettingsConfig{})

	// A status change lands between the admin's read and the save.
	tenant, err := env.tenants.Get(context.Background(), env.tenantID)
	c.Assert(err, qt.IsNil)
	tenant.Status = models.TenantStatusSuspended
	_, err = env.tenants.Update(context.Background(), *tenant)
	c.Assert(err, qt.IsNil)

	_, err = putLatest(svc, env.tenantID, []services.TenantAIProviderInput{
		{Kind: "anthropic", Model: "m", APIKey: "sk-ant-stored-key"},
	})
	c.Assert(err, qt.IsNil)
	stored, err := env.tenants.Get(context.Background(), env.tenantID)
	c.Assert(err, qt.IsNil)
	c.Assert(stored.Status, qt.Equals, models.TenantStatusSuspended)
	c.Assert(stored.Settings["theme"], qt.Equals, "dark")
}

func TestAIVisionSettings_DoesNotFollowRedirects(t *testing.T) {
	c := qt.New(t)
	var hits atomic.Int32
	target := httptest.NewServer(http.HandlerFunc(func(http.ResponseWriter, *http.Request) { hits.Add(1) }))
	defer target.Close()
	origin := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, target.URL+"/v1/messages", http.StatusTemporaryRedirect)
	}))
	defer origin.Close()

	env := newAISettingsEnv(c)
	// The real provider constructors, with private endpoints allowed so the
	// local test servers are accepted.
	svc := services.NewAIVisionSettingsService(env.tenants, nil, services.AIVisionSettingsConfig{
		RootKey: []byte(aiVisionTestRootKey), AllowPrivateEndpoints: true, Timeout: 5 * time.Second,
	})
	err := svc.Test(context.Background(), env.tenantID, services.TenantAIProviderInput{
		Kind: "anthropic", Model: "m", APIKey: "sk-ant-redirect-test", BaseURL: origin.URL,
	})
	c.Assert(err, qt.IsNotNil)
	c.Assert(hits.Load(), qt.Equals, int32(0))
}

// hangingProvider blocks until its context ends.
type hangingProvider struct{ calls int }

func (*hangingProvider) Name() string  { return "anthropic" }
func (*hangingProvider) Model() string { return "slow" }
func (p *hangingProvider) Scan(ctx context.Context, _ aivision.ScanRequest) (*aivision.ScanResult, error) {
	p.calls++
	<-ctx.Done()
	return nil, aivision.ErrProviderTimeout
}

func TestCommodityScanService_HangingProviderLeavesTimeForTheNext(t *testing.T) {
	c := qt.New(t)
	first := &hangingProvider{}
	second := &fakeVisionProvider{name: "openai", model: "b"}
	svc := services.NewCommodityScanService(nil, memory.NewCommodityScanAuditRegistry(), services.CommodityScanConfig{
		MaxPhotos: 5, MaxPhotoBytes: 1024, Timeout: 400 * time.Millisecond,
	})
	svc.SetProviderResolver(staticResolver{first, second})

	result, err := svc.Scan(context.Background(), "tenant-1", "user-1", newScanInput(jpegPhoto("a.jpg", 64)))
	c.Assert(err, qt.IsNil)
	c.Assert(result, qt.IsNotNil)
	c.Assert(first.calls, qt.Equals, 1)
	c.Assert(second.calls, qt.Equals, 1)
}

// failingResolver cannot read the tenant's settings.
type failingResolver struct{}

func (failingResolver) Providers(context.Context, string, string) ([]aivision.Provider, string, error) {
	return nil, services.AIVisionSourceNone, errNoSuchHost
}
func (failingResolver) EnabledFor(context.Context, string, string) bool { return false }

func TestCommodityScanService_UnreadableSettingsDoNotUseTheServer(t *testing.T) {
	c := qt.New(t)
	server := &fakeVisionProvider{name: "anthropic", model: "a"}
	svc := services.NewCommodityScanService(server, memory.NewCommodityScanAuditRegistry(), services.CommodityScanConfig{MaxPhotos: 5, MaxPhotoBytes: 1024})
	svc.SetProviderResolver(failingResolver{})

	_, err := svc.Scan(context.Background(), "tenant-1", "user-1", newScanInput(jpegPhoto("a.jpg", 64)))
	c.Assert(err, qt.ErrorIs, services.ErrScanProviderUnavailable)
	c.Assert(server.calls, qt.Equals, 0)
}

// listingProvider is a fake that also lists models.
type listingProvider struct{ fakeVisionProvider }

func (*listingProvider) ListModels(context.Context) ([]aivision.ModelInfo, error) {
	return []aivision.ModelInfo{{ID: "claude-sonnet-5-5"}}, nil
}

func TestAIVisionSettings_ModelsUsesTheStoredKey(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	svc := env.service(nil, services.AIVisionSettingsConfig{})
	var built []aivision.ProviderConfig
	svc.SetProviderFactory(func(pc aivision.ProviderConfig) (aivision.Provider, error) {
		built = append(built, pc)
		return &listingProvider{}, nil
	})
	view, err := putLatest(svc, env.tenantID, []services.TenantAIProviderInput{
		{Kind: "anthropic", Model: "m", APIKey: "sk-ant-stored-key"},
	})
	c.Assert(err, qt.IsNil)

	listed, err := svc.Models(context.Background(), env.tenantID, services.TenantAIProviderInput{ID: view.Providers[0].ID, Kind: "anthropic"})
	c.Assert(err, qt.IsNil)
	c.Assert(listed, qt.DeepEquals, []aivision.ModelInfo{{ID: "claude-sonnet-5-5"}})
	c.Assert(built[len(built)-1].AnthropicAPIKey, qt.Equals, "sk-ant-stored-key")

	// A provider that cannot list its models says so.
	svc.SetProviderFactory(func(aivision.ProviderConfig) (aivision.Provider, error) {
		return &fakeVisionProvider{name: "anthropic"}, nil
	})
	_, err = svc.Models(context.Background(), env.tenantID, services.TenantAIProviderInput{Kind: "anthropic", APIKey: "sk-123456789"})
	c.Assert(err, qt.ErrorIs, services.ErrAIVisionInvalidProvider)
}

// putLatest saves providers over the stored revision, as a form loaded just
// before would.
func putLatest(svc *services.AIVisionSettingsService, tenantID string, in []services.TenantAIProviderInput) (*services.TenantAIVisionView, error) {
	view, err := svc.Get(context.Background(), tenantID)
	if err != nil {
		return nil, err
	}
	return svc.Put(context.Background(), tenantID, view.Revision, "", in, nil)
}

func TestAIVisionSettings_StaleSaveIsAConflict(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	svc := env.service(nil, services.AIVisionSettingsConfig{})

	// Two admins load the empty settings (revision 0).
	first, err := svc.Put(context.Background(), env.tenantID, 0, "", []services.TenantAIProviderInput{
		{Kind: "anthropic", Model: "m", APIKey: "sk-ant-first-key"},
	}, nil)
	c.Assert(err, qt.IsNil)
	c.Assert(first.Revision, qt.Equals, 1)

	_, err = svc.Put(context.Background(), env.tenantID, 0, "", []services.TenantAIProviderInput{
		{Kind: "openai", Model: "m", APIKey: "sk-openai-second"},
	}, nil)
	c.Assert(err, qt.ErrorIs, services.ErrAIVisionConflict)

	view, err := svc.Get(context.Background(), env.tenantID)
	c.Assert(err, qt.IsNil)
	c.Assert(view.Providers, qt.HasLen, 1)
	c.Assert(view.Providers[0].Kind, qt.Equals, "anthropic")

	// An empty list keeps the revision going.
	cleared, err := svc.Put(context.Background(), env.tenantID, 1, "", nil, nil)
	c.Assert(err, qt.IsNil)
	c.Assert(cleared.Revision, qt.Equals, 2)
	c.Assert(cleared.Source, qt.Equals, services.AIVisionSourceNone)
}

func TestAIVisionSettings_UnreadableSettingsDisableTheScan(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	tenant, err := env.tenants.Get(context.Background(), env.tenantID)
	c.Assert(err, qt.IsNil)
	tenant.Settings[services.AIVisionSettingsKey] = map[string]any{"providers": "not a list"}
	_, err = env.tenants.Update(context.Background(), *tenant)
	c.Assert(err, qt.IsNil)

	server := &fakeVisionProvider{name: "anthropic", model: "a"}
	svc := env.service(server, services.AIVisionSettingsConfig{})
	_, _, err = svc.Providers(context.Background(), env.tenantID, "")
	c.Assert(err, qt.ErrorIs, services.ErrAIVisionSettingsUnreadable)
	c.Assert(svc.EnabledFor(context.Background(), env.tenantID, ""), qt.IsFalse)

	// The admin sees AI off and can save over them.
	view, err := svc.Get(context.Background(), env.tenantID)
	c.Assert(err, qt.IsNil)
	c.Assert(view.Source, qt.Equals, services.AIVisionSourceNone)
	_, err = svc.Put(context.Background(), env.tenantID, 0, "", []services.TenantAIProviderInput{
		{Kind: "anthropic", Model: "m", APIKey: "sk-ant-repair-key"},
	}, nil)
	c.Assert(err, qt.IsNil)
	c.Assert(svc.EnabledFor(context.Background(), env.tenantID, ""), qt.IsTrue)
}

func TestAIVisionSettings_ModeOffDisablesTheServersProvider(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	server := &fakeVisionProvider{name: "anthropic", model: "a"}
	svc := env.service(server, services.AIVisionSettingsConfig{})

	view, err := svc.Put(context.Background(), env.tenantID, 0, services.AIVisionModeOff, nil, nil)
	c.Assert(err, qt.IsNil)
	c.Assert(view.Mode, qt.Equals, services.AIVisionModeOff)
	c.Assert(view.Source, qt.Equals, services.AIVisionSourceOff)
	c.Assert(svc.EnabledFor(context.Background(), env.tenantID, ""), qt.IsFalse)
	providers, source, err := svc.Providers(context.Background(), env.tenantID, "")
	c.Assert(err, qt.IsNil)
	c.Assert(providers, qt.HasLen, 0)
	c.Assert(source, qt.Equals, services.AIVisionSourceOff)

	// Providers kept while off come back with custom.
	view, err = svc.Put(context.Background(), env.tenantID, 1, services.AIVisionModeOff, []services.TenantAIProviderInput{
		{Kind: "anthropic", Model: "m", APIKey: "sk-ant-kept-key"},
	}, nil)
	c.Assert(err, qt.IsNil)
	c.Assert(view.Providers, qt.HasLen, 1)
	c.Assert(svc.EnabledFor(context.Background(), env.tenantID, ""), qt.IsFalse)
	view, err = svc.Put(context.Background(), env.tenantID, 2, services.AIVisionModeCustom, []services.TenantAIProviderInput{
		{ID: view.Providers[0].ID, Kind: "anthropic", Model: "m"},
	}, nil)
	c.Assert(err, qt.IsNil)
	c.Assert(view.Source, qt.Equals, services.AIVisionSourceTenant)

	// Inherit goes back to the server's provider.
	view, err = svc.Put(context.Background(), env.tenantID, 3, services.AIVisionModeInherit, nil, nil)
	c.Assert(err, qt.IsNil)
	c.Assert(view.Source, qt.Equals, services.AIVisionSourceServer)

	// Custom needs a provider; unknown modes are refused.
	for _, tc := range []struct{ mode, reason string }{{services.AIVisionModeCustom, "providers_required"}, {"maybe", "bad_mode"}} {
		_, err = svc.Put(context.Background(), env.tenantID, 4, tc.mode, nil, nil)
		var pe *services.AIVisionProviderError
		c.Assert(err, qt.ErrorAs, &pe)
		c.Assert(pe.Reason, qt.Equals, tc.reason)
	}
}

func TestAIVisionSettings_StoredHTTPEndpointNeedsThePolicy(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	allowing := env.service(nil, services.AIVisionSettingsConfig{AllowPrivateEndpoints: true})
	_, err := allowing.Put(context.Background(), env.tenantID, 0, "", []services.TenantAIProviderInput{
		{Kind: "openai", Model: "m", APIKey: "sk-openai-local", BaseURL: "http://93.184.216.34/v1"},
	}, nil)
	c.Assert(err, qt.IsNil)
	c.Assert(allowing.EnabledFor(context.Background(), env.tenantID, ""), qt.IsTrue)

	// After a restart without private endpoints, the http entry is not used.
	strict := env.service(nil, services.AIVisionSettingsConfig{})
	c.Assert(strict.EnabledFor(context.Background(), env.tenantID, ""), qt.IsFalse)
}

func TestAIVisionSettings_UnreadableSettingsKeepTheirRevision(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	tenant, err := env.tenants.Get(context.Background(), env.tenantID)
	c.Assert(err, qt.IsNil)
	tenant.Settings[services.AIVisionSettingsKey] = map[string]any{"revision": float64(3), "providers": "not a list"}
	_, err = env.tenants.Update(context.Background(), *tenant)
	c.Assert(err, qt.IsNil)

	svc := env.service(nil, services.AIVisionSettingsConfig{})
	view, err := svc.Get(context.Background(), env.tenantID)
	c.Assert(err, qt.IsNil)
	c.Assert(view.Revision, qt.Equals, 3)
	_, err = svc.Put(context.Background(), env.tenantID, view.Revision, "", []services.TenantAIProviderInput{
		{Kind: "anthropic", Model: "m", APIKey: "sk-ant-repair-key"},
	}, nil)
	c.Assert(err, qt.IsNil)
}

func TestAIVisionSettings_ModeChangeKeepsAnEntryThePolicyNoLongerAllows(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	allowing := env.service(nil, services.AIVisionSettingsConfig{AllowPrivateEndpoints: true})
	view, err := allowing.Put(context.Background(), env.tenantID, 0, "", []services.TenantAIProviderInput{
		{Kind: "openai", Model: "m", APIKey: "sk-openai-local", BaseURL: "http://93.184.216.34/v1"},
	}, nil)
	c.Assert(err, qt.IsNil)
	kept := view.Providers[0]

	strict := env.service(nil, services.AIVisionSettingsConfig{})
	view, err = strict.Put(context.Background(), env.tenantID, view.Revision, services.AIVisionModeOff, []services.TenantAIProviderInput{
		{ID: kept.ID, Kind: kept.Kind, Model: kept.Model, BaseURL: kept.BaseURL},
	}, nil)
	c.Assert(err, qt.IsNil)
	c.Assert(view.Mode, qt.Equals, services.AIVisionModeOff)
	c.Assert(view.Providers, qt.HasLen, 1)

	// A changed endpoint is checked against the current policy.
	_, err = strict.Put(context.Background(), env.tenantID, view.Revision, services.AIVisionModeOff, []services.TenantAIProviderInput{
		{ID: kept.ID, Kind: kept.Kind, Model: kept.Model, BaseURL: "http://93.184.216.35/v1", APIKey: "sk-openai-other"},
	}, nil)
	c.Assert(err, qt.ErrorIs, services.ErrAIVisionInvalidProvider)
}

func TestAIVisionSettings_Effort(t *testing.T) {
	c := qt.New(t)
	env := newAISettingsEnv(c)
	svc := env.service(nil, services.AIVisionSettingsConfig{})

	view, err := putLatest(svc, env.tenantID, []services.TenantAIProviderInput{
		{Kind: "anthropic", Model: "claude-sonnet-5-5", Effort: "low", APIKey: "sk-ant-key-effort"},
		{Kind: "openai", Model: "o4-mini", APIKey: "sk-openai-key-effort"},
	})
	c.Assert(err, qt.IsNil)
	c.Assert(view.Providers[0].Effort, qt.Equals, "low")
	c.Assert(view.Providers[1].Effort, qt.Equals, "")

	env.built = nil
	_, _, err = svc.Providers(context.Background(), env.tenantID, "")
	c.Assert(err, qt.IsNil)
	c.Assert(env.built[0].Effort, qt.Equals, "low")
	c.Assert(env.built[1].Effort, qt.Equals, "")

	// xhigh is Anthropic's; OpenAI does not take it.
	_, err = putLatest(svc, env.tenantID, []services.TenantAIProviderInput{
		{Kind: "openai", Model: "o4-mini", Effort: "xhigh", APIKey: "sk-openai-key-effort"},
	})
	var pe *services.AIVisionProviderError
	c.Assert(err, qt.ErrorAs, &pe)
	c.Assert(pe.Reason, qt.Equals, "bad_effort")
}
