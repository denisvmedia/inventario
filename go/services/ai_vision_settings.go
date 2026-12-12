package services

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"net/url"
	"slices"
	"strings"
	"syscall"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/google/uuid"

	"go.5x5.cz/inventario/internal/aivision"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/secrets"
)

// AIVisionSettingsKey is the key of a tenant's AI photo scan settings in
// tenants.settings (#3169). The value is a TenantAIVision.
const AIVisionSettingsKey = "ai_vision"

// AIVisionKeySubkeyLabel namespaces the HKDF derivation of the key that
// encrypts the tenants' provider API keys. Bumping the suffix makes every
// stored key unreadable.
const AIVisionKeySubkeyLabel = "inventario/ai-vision-key-v1"

// MaxTenantAIProviders caps the fallback list of one tenant.
const MaxTenantAIProviders = 5

// TenantAIProviderKinds are the provider kinds a tenant may configure. The
// mock provider is for development and stays a server-wide option.
var TenantAIProviderKinds = []string{"anthropic", "openai"}

// The source of the providers a scan uses, as the admin API reports it.
const (
	// AIVisionSourceGroup: the group's own providers.
	AIVisionSourceGroup = "group"
	// AIVisionSourceGroupOff: the group turned AI scanning off.
	AIVisionSourceGroupOff = "group_off"
	AIVisionSourceTenant   = "tenant"
	AIVisionSourceServer   = "server"
	// AIVisionSourceOff: the tenant turned AI scanning off.
	AIVisionSourceOff = "off"
	// AIVisionSourceNone: no provider is available (no server provider to
	// inherit, or none of the tenant's own can be used).
	AIVisionSourceNone = "none"
)

// The modes of a tenant's AI scan settings.
const (
	// AIVisionModeInherit uses the server's provider.
	AIVisionModeInherit = "inherit"
	// AIVisionModeCustom uses the tenant's own providers, in order.
	AIVisionModeCustom = "custom"
	// AIVisionModeOff turns AI scanning off for the tenant, whatever the
	// server has.
	AIVisionModeOff = "off"
)

var (
	// ErrAIVisionInvalidProvider marks a provider entry the admin sent that
	// cannot be stored: an unknown kind, a missing model or key, a bad URL.
	ErrAIVisionInvalidProvider = errx.NewSentinel("invalid AI vision provider")
	// ErrAIVisionKeyUnavailable means the server has no key to encrypt or
	// decrypt the stored API keys (no JWT secret).
	ErrAIVisionKeyUnavailable = errx.NewSentinel("AI vision key encryption is not available")
	// ErrAIVisionSettingsUnreadable means the stored settings do not decode.
	// A scan then fails; neither the tenant's providers nor the server's are
	// used. Saving new settings replaces them.
	ErrAIVisionSettingsUnreadable = errx.NewSentinel("stored AI vision settings cannot be read")
	// ErrAIVisionConflict means the settings were saved by someone else
	// since the revision a save started from.
	ErrAIVisionConflict = errx.NewSentinel("the AI vision settings changed since they were read")
	// ErrAIVisionGroupsNotAllowed means the tenant does not let its groups
	// set their own AI providers (or the server turned tenant and group
	// providers off).
	ErrAIVisionGroupsNotAllowed = errx.NewSentinel("groups may not set their own AI providers")
)

// AIVisionProviderError says why an entry cannot be stored. Reason is a
// stable code: too_many, duplicate_id, unknown_kind, model_required,
// key_required, bad_endpoint, https_required, private_endpoint,
// unresolvable_endpoint or bad_effort. Index is the entry's position, counted from 1, or 0
// when the error is about the whole list. It matches
// ErrAIVisionInvalidProvider.
type AIVisionProviderError struct {
	Index  int
	Reason string
	Detail string
}

func (e *AIVisionProviderError) Error() string {
	if e.Index > 0 {
		return fmt.Sprintf("invalid AI vision provider %d: %s", e.Index, e.Detail)
	}
	return "invalid AI vision provider: " + e.Detail
}

// Is makes the error match ErrAIVisionInvalidProvider.
func (*AIVisionProviderError) Is(target error) bool {
	return target == ErrAIVisionInvalidProvider
}

func invalidProvider(index int, reason, detail string) error {
	return &AIVisionProviderError{Index: index, Reason: reason, Detail: detail}
}

// TenantAIVision is the stored shape of a tenant's AI scan settings: the
// providers, in the order a scan tries them.
type TenantAIVision struct {
	// Revision counts the saves; a save names the revision it started from,
	// so one admin's save never silently replaces another's.
	Revision int `json:"revision"`
	// Mode is inherit, custom or off. Empty (settings saved before modes
	// existed) means custom with providers and inherit without.
	Mode      string             `json:"mode,omitempty"`
	Providers []TenantAIProvider `json:"providers"`
	// GroupsAllowed lets the tenant's groups set their own providers and
	// mode, which then replace the tenant's for the group. Only in a
	// tenant's settings; off by default, because any user who creates a
	// group is its admin.
	GroupsAllowed bool `json:"groups_allowed,omitempty"`
}

// effectiveMode is the stored mode, or the one an empty mode stands for.
func (v TenantAIVision) effectiveMode() string {
	if v.Mode != "" {
		return v.Mode
	}
	if len(v.Providers) > 0 {
		return AIVisionModeCustom
	}
	return AIVisionModeInherit
}

// TenantAIProvider is one stored provider. APIKeyEncrypted is the AES-GCM
// ciphertext of the key (secrets.EncryptString); APIKeyHint keeps its last
// four characters so the admin can tell keys apart.
type TenantAIProvider struct {
	ID              string `json:"id"`
	Kind            string `json:"kind"`
	Model           string `json:"model"`
	BaseURL         string `json:"base_url,omitempty"`
	Effort          string `json:"effort,omitempty"`
	APIKeyEncrypted string `json:"api_key_encrypted"`
	APIKeyHint      string `json:"api_key_hint"`
}

// TenantAIProviderInput is one provider as the admin sends it. An empty
// APIKey keeps the stored key of the entry with the same ID.
type TenantAIProviderInput struct {
	ID      string
	Kind    string
	Model   string
	BaseURL string
	// Effort is empty for the model's default; see aivision.EffortLevels.
	Effort string
	APIKey string
}

// TenantAIProviderView is one provider as the admin API returns it: never
// the key, only whether one is set and its hint.
type TenantAIProviderView struct {
	ID         string `json:"id"`
	Kind       string `json:"kind"`
	Model      string `json:"model"`
	BaseURL    string `json:"base_url"`
	Effort     string `json:"effort"`
	APIKeySet  bool   `json:"api_key_set"`
	APIKeyHint string `json:"api_key_hint"`
}

// ServerAIProviderView describes the server-wide provider, which a tenant
// without its own providers uses.
type ServerAIProviderView struct {
	Kind  string `json:"kind"`
	Model string `json:"model"`
}

// TenantAIVisionView is what the admin API returns for a tenant.
type TenantAIVisionView struct {
	// Revision is the stored revision; a save sends it back.
	Revision int `json:"revision"`
	// Mode is inherit, custom or off.
	Mode string `json:"mode"`
	// Source is the providers a scan of this tenant uses now: "tenant",
	// "server" or "none" (AI scanning off).
	Source    string                 `json:"source"`
	Providers []TenantAIProviderView `json:"providers"`
	// Server is the server-wide provider, nil when the server has none.
	Server *ServerAIProviderView `json:"server" extensions:"x-nullable"`
	// GroupsAllowed: the tenant's groups may set their own providers.
	GroupsAllowed bool `json:"groups_allowed"`
}

// GroupAIVisionView is what the group API returns to a group admin.
type GroupAIVisionView struct {
	// Revision is the stored revision; a save sends it back.
	Revision int `json:"revision"`
	// Mode is inherit (the organization's setting), custom or off.
	Mode string `json:"mode"`
	// Allowed: the organization lets its groups set their own providers.
	// When false, the group's settings are kept but not used.
	Allowed bool `json:"allowed"`
	// Source is what a scan in the group uses now: "group", "group_off",
	// "tenant", "server", "off" or "none".
	Source string `json:"source"`
	// InheritedSource is what the organization's setting gives the group in
	// inherit mode: "tenant", "server", "off" or "none".
	InheritedSource string                 `json:"inherited_source"`
	Providers       []TenantAIProviderView `json:"providers"`
}

// AIVisionProviderFactory builds a provider from its config. Tests replace
// it to avoid the network.
type AIVisionProviderFactory func(cfg aivision.ProviderConfig) (aivision.Provider, error)

// AIVisionSettingsConfig configures the settings service.
type AIVisionSettingsConfig struct {
	// RootKey derives the key that encrypts the stored API keys (the JWT
	// secret, as for MFA secrets).
	RootKey []byte
	// AllowPrivateEndpoints lets a tenant point a provider at a private,
	// loopback or link-local address, such as a model in the same network.
	// Off by default: the server would otherwise make requests into its own
	// network on a tenant's behalf.
	AllowPrivateEndpoints bool
	// MaxTokens and Timeout apply to tenant providers as to the server's.
	MaxTokens int
	Timeout   time.Duration
}

// AIVisionSettingsService stores the tenants' AI scan providers and builds
// the provider list a scan of a tenant uses (#3169). A tenant with its own
// providers uses them, in order; a tenant without them uses the server's
// provider; with neither, AI scanning is off for the tenant.
type AIVisionSettingsService struct {
	tenants  registry.TenantRegistry
	groups   registry.LocationGroupRegistry
	server   aivision.Provider
	cfg      AIVisionSettingsConfig
	key      []byte
	newProv  AIVisionProviderFactory
	resolver func(ctx context.Context, host string) ([]net.IPAddr, error)
}

// NewAIVisionSettingsService constructs the service. server is the
// server-wide provider, nil when the server has none.
func NewAIVisionSettingsService(tenants registry.TenantRegistry, server aivision.Provider, cfg AIVisionSettingsConfig) *AIVisionSettingsService {
	s := &AIVisionSettingsService{
		tenants:  tenants,
		server:   server,
		cfg:      cfg,
		newProv:  aivision.NewProvider,
		resolver: net.DefaultResolver.LookupIPAddr,
	}
	if len(cfg.RootKey) > 0 {
		if key, err := secrets.DeriveSubkey(cfg.RootKey, AIVisionKeySubkeyLabel); err == nil {
			s.key = key
		}
	}
	return s
}

// SetGroupRegistry enables the group level: a group's own providers and
// mode replace the tenant's for scans in the group, when the tenant allows
// it. Without it, groups use the tenant's setting.
func (s *AIVisionSettingsService) SetGroupRegistry(groups registry.LocationGroupRegistry) {
	s.groups = groups
}

// SetProviderFactory replaces the provider constructor. Used by tests.
func (s *AIVisionSettingsService) SetProviderFactory(f AIVisionProviderFactory) {
	if f != nil {
		s.newProv = f
	}
}

// SetResolver replaces the DNS lookup of the endpoint check. Used by tests.
func (s *AIVisionSettingsService) SetResolver(f func(ctx context.Context, host string) ([]net.IPAddr, error)) {
	if f != nil {
		s.resolver = f
	}
}

// ServerProvider returns the server-wide provider, nil when there is none.
func (s *AIVisionSettingsService) ServerProvider() aivision.Provider {
	if s == nil {
		return nil
	}
	return s.server
}

// Providers returns the providers a scan of the tenant tries, in order, and
// where they come from. An empty list means AI scanning is off for the
// tenant. A tenant provider whose key cannot be decrypted or whose
// constructor fails is left out and logged, so one broken entry does not
// take the others down.
//
// groupID names the group the scan runs in; empty for none. A group's own
// mode and providers replace the tenant's when the tenant allows it.
func (s *AIVisionSettingsService) Providers(ctx context.Context, tenantID, groupID string) ([]aivision.Provider, string, error) {
	stored, err := s.load(ctx, tenantID)
	if err != nil {
		return nil, AIVisionSourceNone, err
	}
	if groupID != "" && stored.GroupsAllowed && s.groups != nil {
		group, err := s.loadGroup(ctx, groupID)
		if err != nil {
			return nil, AIVisionSourceNone, err
		}
		if providers, source, ok := s.resolveGroup(ctx, groupID, group); ok {
			return providers, source, nil
		}
	}
	providers, source := s.resolve(ctx, tenantID, stored)
	return providers, source, nil
}

// resolveGroup builds the providers a group's own settings select. ok is
// false in inherit mode, when the tenant's setting applies.
func (s *AIVisionSettingsService) resolveGroup(ctx context.Context, groupID string, stored TenantAIVision) (providers []aivision.Provider, source string, ok bool) {
	switch stored.effectiveMode() {
	case AIVisionModeOff:
		return nil, AIVisionSourceGroupOff, true
	case AIVisionModeCustom:
		out := s.buildAll(ctx, "group_id", groupID, stored.Providers)
		if len(out) == 0 {
			return nil, AIVisionSourceNone, true
		}
		return out, AIVisionSourceGroup, true
	default:
		return nil, "", false
	}
}

// buildAll builds the stored providers that can be built, in order; the
// others are left out and logged.
func (s *AIVisionSettingsService) buildAll(ctx context.Context, scopeKey, scopeID string, stored []TenantAIProvider) []aivision.Provider {
	out := make([]aivision.Provider, 0, len(stored))
	for _, p := range stored {
		prov, err := s.build(p)
		if err != nil {
			slog.WarnContext(ctx, "AI vision: a provider is left out", scopeKey, scopeID, "provider_id", p.ID, "kind", p.Kind, "error", err)
			continue
		}
		out = append(out, prov)
	}
	return out
}

// resolve builds the providers the stored settings select, in order, and
// says where they come from. A tenant provider that cannot be built (its
// key does not decrypt, its endpoint breaks the current policy) is left
// out and logged; when none is left, the source is none.
func (s *AIVisionSettingsService) resolve(ctx context.Context, tenantID string, stored TenantAIVision) ([]aivision.Provider, string) {
	switch stored.effectiveMode() {
	case AIVisionModeOff:
		return nil, AIVisionSourceOff
	case AIVisionModeCustom:
		out := s.buildAll(ctx, "tenant_id", tenantID, stored.Providers)
		if len(out) == 0 {
			return nil, AIVisionSourceNone
		}
		return out, AIVisionSourceTenant
	default:
		if s.server != nil {
			return []aivision.Provider{s.server}, AIVisionSourceServer
		}
		return nil, AIVisionSourceNone
	}
}

// EnabledFor reports whether a scan in the tenant's group (empty for none)
// has a provider to try.
func (s *AIVisionSettingsService) EnabledFor(ctx context.Context, tenantID, groupID string) bool {
	if s == nil {
		return false
	}
	// Unreadable settings decide nothing: no provider is offered until they
	// can be read.
	providers, _, err := s.Providers(ctx, tenantID, groupID)
	return err == nil && len(providers) > 0
}

// Get returns the tenant's settings for the admin API.
func (s *AIVisionSettingsService) Get(ctx context.Context, tenantID string) (*TenantAIVisionView, error) {
	// One read gives both the settings and, when they do not decode, the
	// revision a repairing save must name.
	tenant, err := s.tenants.Get(ctx, tenantID)
	if err != nil {
		return nil, err
	}
	stored, err := decodeTenantAIVision(tenant.Settings)
	if errors.Is(err, ErrAIVisionSettingsUnreadable) {
		// The admin sees no providers and no provider available, and a save
		// over the stored revision replaces them.
		view := s.view(ctx, tenantID, TenantAIVision{Mode: AIVisionModeCustom})
		view.Revision = storedRevision(tenant.Settings)
		return view, nil
	}
	if err != nil {
		return nil, err
	}
	return s.view(ctx, tenantID, stored), nil
}

// Put replaces the tenant's providers with the given list, in the given
// order. An entry without a key keeps the stored key of the entry with the
// same ID; a new entry needs a key. An empty list removes the tenant's
// providers, so the server's provider applies again.
//
// revision is the stored revision the admin's form started from (0 for a
// tenant that never had settings). When the stored revision differs, the
// save is refused with ErrAIVisionConflict.
//
// mode is inherit, custom or off; empty derives it as before modes existed
// (custom with providers, inherit without). custom needs a provider. The
// providers are kept in every mode, so switching back to custom restores
// them.
//
// groupsAllowed sets whether the tenant's groups may set their own
// providers; nil keeps the stored choice.
func (s *AIVisionSettingsService) Put(ctx context.Context, tenantID string, revision int, mode string, in []TenantAIProviderInput, groupsAllowed *bool) (*TenantAIVisionView, error) {
	tenant, err := s.tenants.Get(ctx, tenantID)
	if err != nil {
		return nil, err
	}
	// Unreadable stored settings are replaced; they keep no key to reuse.
	stored, _ := decodeTenantAIVision(tenant.Settings)
	next, err := s.prepareAll(ctx, revision, mode, in, stored)
	if err != nil {
		return nil, err
	}
	next.GroupsAllowed = stored.GroupsAllowed
	if groupsAllowed != nil {
		next.GroupsAllowed = *groupsAllowed
	}

	// Only the ai_vision key is written, in one statement, so a status
	// change or another setting saved at the same time is kept. Two admins
	// saving AI providers at once: the later save wins.
	// An empty list is stored too, with its revision: the tenant then uses
	// the server's provider.
	raw, err := json.Marshal(next)
	if err != nil {
		return nil, errxtrace.Wrap("marshal AI vision settings", err)
	}
	err = s.tenants.SetSettingsKey(ctx, tenant.ID, AIVisionSettingsKey, raw, &revision)
	if errors.Is(err, registry.ErrSettingsConflict) {
		return nil, errxtrace.Classify(ErrAIVisionConflict)
	}
	if err != nil {
		return nil, err
	}
	return s.view(ctx, tenantID, next), nil
}

// prepareAll checks the mode and the entries of a save and builds the
// settings to store, with the next revision. stored gives the keys an entry
// without a new key keeps.
func (s *AIVisionSettingsService) prepareAll(ctx context.Context, revision int, mode string, in []TenantAIProviderInput, stored TenantAIVision) (TenantAIVision, error) {
	mode = strings.TrimSpace(mode)
	switch mode {
	case "":
		mode = AIVisionModeInherit
		if len(in) > 0 {
			mode = AIVisionModeCustom
		}
	case AIVisionModeInherit, AIVisionModeOff:
	case AIVisionModeCustom:
		if len(in) == 0 {
			return TenantAIVision{}, invalidProvider(0, "providers_required", "custom mode needs a provider")
		}
	default:
		return TenantAIVision{}, invalidProvider(0, "bad_mode", fmt.Sprintf("unknown mode %q", mode))
	}
	if len(in) > MaxTenantAIProviders {
		return TenantAIVision{}, invalidProvider(0, "too_many", fmt.Sprintf("at most %d providers", MaxTenantAIProviders))
	}
	existing := storedByID(stored)
	next := TenantAIVision{Revision: revision + 1, Mode: mode, Providers: make([]TenantAIProvider, 0, len(in))}
	seen := map[string]bool{}
	for i, p := range in {
		entry, err := s.prepare(ctx, p, existing)
		if err != nil {
			if pe, ok := errors.AsType[*AIVisionProviderError](err); ok {
				pe.Index = i + 1
			}
			return TenantAIVision{}, err
		}
		if seen[entry.ID] {
			return TenantAIVision{}, invalidProvider(i+1, "duplicate_id", "the id repeats")
		}
		seen[entry.ID] = true
		next.Providers = append(next.Providers, entry)
	}
	return next, nil
}

func storedByID(stored TenantAIVision) map[string]TenantAIProvider {
	existing := make(map[string]TenantAIProvider, len(stored.Providers))
	for _, p := range stored.Providers {
		existing[p.ID] = p
	}
	return existing
}

// Test sends a small scan through one provider, as the admin would store
// it, and returns the provider's error, nil on success. An entry without a
// key uses the stored key of the entry with the same ID.
func (s *AIVisionSettingsService) Test(ctx context.Context, tenantID string, in TenantAIProviderInput) error {
	tenant, err := s.tenants.Get(ctx, tenantID)
	if err != nil {
		return err
	}
	stored, _ := decodeTenantAIVision(tenant.Settings)
	return s.test(ctx, in, stored)
}

func (s *AIVisionSettingsService) test(ctx context.Context, in TenantAIProviderInput, stored TenantAIVision) error {
	entry, err := s.prepare(ctx, in, storedByID(stored))
	if err != nil {
		return err
	}
	prov, err := s.build(entry)
	if err != nil {
		return err
	}
	callCtx := ctx
	if s.cfg.Timeout > 0 {
		var cancel context.CancelFunc
		callCtx, cancel = context.WithTimeout(ctx, s.cfg.Timeout)
		defer cancel()
	}
	_, err = prov.Scan(callCtx, aivision.ScanRequest{
		Photos: []aivision.PhotoInput{{Filename: "test.png", ContentType: "image/png", Data: aiVisionTestImage}},
	})
	return err
}

// Models lists the models one provider offers, as the admin would store it:
// the key typed in the form, or the stored key of the entry with the same id
// (for the same kind and endpoint only). The model of the entry does not
// matter here.
func (s *AIVisionSettingsService) Models(ctx context.Context, tenantID string, in TenantAIProviderInput) ([]aivision.ModelInfo, error) {
	tenant, err := s.tenants.Get(ctx, tenantID)
	if err != nil {
		return nil, err
	}
	stored, _ := decodeTenantAIVision(tenant.Settings)
	return s.models(ctx, in, stored)
}

func (s *AIVisionSettingsService) models(ctx context.Context, in TenantAIProviderInput, stored TenantAIVision) ([]aivision.ModelInfo, error) {
	if strings.TrimSpace(in.Model) == "" {
		in.Model = "-"
	}
	entry, err := s.prepare(ctx, in, storedByID(stored))
	if err != nil {
		return nil, err
	}
	prov, err := s.build(entry)
	if err != nil {
		return nil, err
	}
	lister, ok := prov.(aivision.ModelLister)
	if !ok {
		return nil, invalidProvider(0, "unknown_kind", "this provider cannot list its models")
	}
	callCtx := ctx
	if s.cfg.Timeout > 0 {
		var cancel context.CancelFunc
		callCtx, cancel = context.WithTimeout(ctx, s.cfg.Timeout)
		defer cancel()
	}
	return lister.ListModels(callCtx)
}

// prepare validates an input entry and turns it into a stored one.
func (s *AIVisionSettingsService) prepare(ctx context.Context, p TenantAIProviderInput, existing map[string]TenantAIProvider) (TenantAIProvider, error) {
	kind := strings.TrimSpace(p.Kind)
	if !isTenantAIProviderKind(kind) {
		return TenantAIProvider{}, invalidProvider(0, "unknown_kind", fmt.Sprintf("unknown kind %q", kind))
	}
	model := strings.TrimSpace(p.Model)
	if model == "" || len(model) > 100 {
		return TenantAIProvider{}, invalidProvider(0, "model_required", "the model is required (at most 100 characters)")
	}
	baseURL := strings.TrimSpace(p.BaseURL)
	// An entry kept as it was stored (same id, kind and endpoint, no new
	// key) is not checked again: it passed when it was saved, and build
	// applies the current policy before it is used. So a mode change saves
	// even when a kept entry no longer passes the policy.
	stored, isStored := existing[strings.TrimSpace(p.ID)]
	unchanged := isStored && stored.Kind == kind && stored.BaseURL == baseURL && strings.TrimSpace(p.APIKey) == ""
	if baseURL != "" && !unchanged {
		if err := s.checkEndpoint(ctx, baseURL); err != nil {
			return TenantAIProvider{}, err
		}
	}

	effort := strings.TrimSpace(p.Effort)
	if !aivision.ValidEffort(kind, effort) {
		return TenantAIProvider{}, invalidProvider(0, "bad_effort", fmt.Sprintf("%q is not an effort of %s", effort, kind))
	}

	id := strings.TrimSpace(p.ID)
	entry := TenantAIProvider{ID: id, Kind: kind, Model: model, BaseURL: baseURL, Effort: effort}
	apiKey := strings.TrimSpace(p.APIKey)
	switch {
	case apiKey != "":
		if s.key == nil {
			return TenantAIProvider{}, errxtrace.Classify(ErrAIVisionKeyUnavailable)
		}
		enc, err := secrets.EncryptString(s.key, apiKey)
		if err != nil {
			return TenantAIProvider{}, errxtrace.Wrap("encrypt AI vision key", err)
		}
		entry.APIKeyEncrypted = enc
		entry.APIKeyHint = keyHint(apiKey)
	case id != "" && existing[id].APIKeyEncrypted != "" && existing[id].Kind == kind && existing[id].BaseURL == baseURL:
		// A stored key goes only where it went before: the same kind of
		// provider at the same endpoint. A new endpoint needs the key typed
		// again, or a test could send the stored key to any host.
		entry.APIKeyEncrypted = existing[id].APIKeyEncrypted
		entry.APIKeyHint = existing[id].APIKeyHint
	default:
		return TenantAIProvider{}, invalidProvider(0, "key_required", "the API key is required")
	}
	if entry.ID == "" {
		entry.ID = uuid.NewString()
	}
	return entry, nil
}

// build makes a provider from a stored entry.
func (s *AIVisionSettingsService) build(p TenantAIProvider) (aivision.Provider, error) {
	if s.key == nil {
		return nil, errxtrace.Classify(ErrAIVisionKeyUnavailable)
	}
	// The current endpoint policy applies to stored entries too: an http
	// endpoint saved while private endpoints were allowed is not used once
	// they are not. The dialer checks the addresses on every connection.
	if p.BaseURL != "" && !s.cfg.AllowPrivateEndpoints && !strings.HasPrefix(strings.ToLower(p.BaseURL), "https://") {
		return nil, invalidProvider(0, "https_required", "the endpoint must use https")
	}
	apiKey, err := secrets.DecryptString(s.key, p.APIKeyEncrypted)
	if err != nil {
		return nil, errxtrace.Wrap("decrypt AI vision key", err)
	}
	cfg := aivision.ProviderConfig{
		Name:       p.Kind,
		HTTPClient: s.httpClient(),
		MaxTokens:  s.cfg.MaxTokens,
		Effort:     p.Effort,
	}
	switch p.Kind {
	case "anthropic":
		cfg.AnthropicAPIKey, cfg.AnthropicModel, cfg.AnthropicBaseURL = apiKey, p.Model, p.BaseURL
	case "openai":
		cfg.OpenAIAPIKey, cfg.OpenAIModel, cfg.OpenAIBaseURL = apiKey, p.Model, p.BaseURL
	default:
		return nil, invalidProvider(0, "unknown_kind", fmt.Sprintf("unknown kind %q", p.Kind))
	}
	return s.newProv(cfg)
}

// httpClient is the client of the tenant providers. Unless private
// endpoints are allowed, it refuses to connect to a private, loopback or
// link-local address, whatever the name resolved to when it was saved.
func (s *AIVisionSettingsService) httpClient() *http.Client {
	dialer := &net.Dialer{Timeout: 10 * time.Second}
	if !s.cfg.AllowPrivateEndpoints {
		dialer.Control = func(_, address string, _ syscall.RawConn) error {
			host, _, err := net.SplitHostPort(address)
			if err != nil {
				return err
			}
			if ip := net.ParseIP(host); ip != nil && isPrivateAddress(ip) {
				return invalidProvider(0, "private_endpoint", ip.String()+" is a private address")
			}
			return nil
		}
	}
	transport := http.DefaultTransport.(*http.Transport).Clone()
	transport.DialContext = dialer.DialContext
	transport.Proxy = nil
	// Above the scan service's per-call deadline, as for the server's
	// providers, so that deadline is the one that trips.
	// The cap sits above the scan's own deadline, so that deadline is the
	// one that trips, also when AI_VISION_TIMEOUT is raised.
	clientTimeout := max(90*time.Second, s.cfg.Timeout+30*time.Second)
	return &http.Client{
		Transport: transport,
		Timeout:   clientTimeout,
		// A redirect would replay the request, key and files included, to a
		// URL the endpoint check never saw, possibly over plain http. The
		// providers' APIs do not redirect, so a redirect is an error.
		CheckRedirect: func(*http.Request, []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}
}

// checkEndpoint accepts an http(s) URL whose host is not a private,
// loopback or link-local address, unless private endpoints are allowed.
func (s *AIVisionSettingsService) checkEndpoint(ctx context.Context, raw string) error {
	u, err := url.Parse(raw)
	if err != nil || u.Host == "" || (u.Scheme != "https" && u.Scheme != "http") || u.User != nil {
		return invalidProvider(0, "bad_endpoint", "the endpoint must be an http or https URL")
	}
	if s.cfg.AllowPrivateEndpoints {
		return nil
	}
	if u.Scheme != "https" {
		return invalidProvider(0, "https_required", "the endpoint must use https")
	}
	host := u.Hostname()
	if ip := net.ParseIP(host); ip != nil {
		if isPrivateAddress(ip) {
			return invalidProvider(0, "private_endpoint", "the endpoint is a private address")
		}
		return nil
	}
	if strings.EqualFold(host, "localhost") || strings.HasSuffix(strings.ToLower(host), ".localhost") {
		return invalidProvider(0, "private_endpoint", "the endpoint is a private address")
	}
	addrs, err := s.resolver(ctx, host)
	if err != nil || len(addrs) == 0 {
		return invalidProvider(0, "unresolvable_endpoint", "the endpoint's host does not resolve")
	}
	for _, a := range addrs {
		if isPrivateAddress(a.IP) {
			return invalidProvider(0, "private_endpoint", "the endpoint resolves to a private address")
		}
	}
	return nil
}

func (s *AIVisionSettingsService) load(ctx context.Context, tenantID string) (TenantAIVision, error) {
	if s == nil || s.tenants == nil || tenantID == "" {
		return TenantAIVision{}, nil
	}
	tenant, err := s.tenants.Get(ctx, tenantID)
	if err != nil {
		return TenantAIVision{}, err
	}
	return decodeTenantAIVision(tenant.Settings)
}

func (s *AIVisionSettingsService) view(ctx context.Context, tenantID string, stored TenantAIVision) *TenantAIVisionView {
	out := &TenantAIVisionView{
		Revision:      stored.Revision,
		Mode:          stored.effectiveMode(),
		Providers:     providerViews(stored.Providers),
		GroupsAllowed: stored.GroupsAllowed,
	}
	if s.server != nil {
		out.Server = &ServerAIProviderView{Kind: s.server.Name(), Model: s.server.Model()}
	}
	// The source follows what a scan would use, the same checks included.
	_, out.Source = s.resolve(ctx, tenantID, stored)
	return out
}

func providerViews(stored []TenantAIProvider) []TenantAIProviderView {
	out := make([]TenantAIProviderView, 0, len(stored))
	for _, p := range stored {
		out = append(out, TenantAIProviderView{
			ID:         p.ID,
			Kind:       p.Kind,
			Model:      p.Model,
			BaseURL:    p.BaseURL,
			Effort:     p.Effort,
			APIKeySet:  p.APIKeyEncrypted != "",
			APIKeyHint: p.APIKeyHint,
		})
	}
	return out
}

// storedRevision reads the revision of the stored settings even when the
// rest of them does not decode, so a save over unreadable settings can name
// it.
func storedRevision(settings models.TenantSettings) int {
	m, ok := settings[AIVisionSettingsKey].(map[string]any)
	if !ok {
		return 0
	}
	if n, ok := m["revision"].(float64); ok {
		return int(n)
	}
	return 0
}

// decodeTenantAIVision reads the AI settings out of the tenant's settings.
// Anything it cannot read counts as no providers.
func decodeTenantAIVision(settings models.TenantSettings) (TenantAIVision, error) {
	raw, ok := settings[AIVisionSettingsKey]
	if !ok || raw == nil {
		return TenantAIVision{}, nil
	}
	blob, err := json.Marshal(raw)
	if err != nil {
		return TenantAIVision{}, errxtrace.Wrap("encode stored AI vision settings", err)
	}
	var out TenantAIVision
	if err := json.Unmarshal(blob, &out); err != nil {
		return TenantAIVision{}, errxtrace.Classify(ErrAIVisionSettingsUnreadable)
	}
	return out, nil
}

func isTenantAIProviderKind(kind string) bool {
	return slices.Contains(TenantAIProviderKinds, kind)
}

// keyHint is the last four characters of a key, for telling keys apart.
func keyHint(key string) string {
	r := []rune(key)
	if len(r) <= 8 {
		return ""
	}
	return string(r[len(r)-4:])
}

// isPrivateAddress reports loopback, private, link-local, unspecified,
// CGNAT (100.64.0.0/10, a tailnet) and IPv4-mapped forms of them.
func isPrivateAddress(ip net.IP) bool {
	if v4 := ip.To4(); v4 != nil {
		ip = v4
	}
	if ip.IsLoopback() || ip.IsPrivate() || ip.IsLinkLocalUnicast() || ip.IsLinkLocalMulticast() || ip.IsUnspecified() || ip.IsMulticast() {
		return true
	}
	_, cgnat, _ := net.ParseCIDR("100.64.0.0/10")
	return cgnat.Contains(ip)
}

// aiVisionTestImage is a 16x16 white PNG, the image of a provider test.
var aiVisionTestImage = []byte{
	0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44, 0x52,
	0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x10, 0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x91, 0x68,
	0x36, 0x00, 0x00, 0x00, 0x14, 0x49, 0x44, 0x41, 0x54, 0x78, 0xda, 0x63, 0xf8, 0x4f, 0x22, 0x60,
	0x18, 0xd5, 0x30, 0xaa, 0x61, 0xf8, 0x6a, 0x00, 0x00, 0xaf, 0xad, 0xfd, 0x1f, 0x6d, 0xe8, 0xa0,
	0xca, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
}
