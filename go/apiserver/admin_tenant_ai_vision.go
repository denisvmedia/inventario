package apiserver

import (
	"context"
	"errors"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/render"
	"github.com/go-extras/errx"

	"go.5x5.cz/inventario/internal/aivision"
	"go.5x5.cz/inventario/jsonapi"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// Audit actions of the tenant AI scan settings (#3169).
const (
	AuditActionAdminTenantAIVisionUpdate = "admin.tenant_ai_vision_update"
	AuditActionAdminTenantAIVisionTest   = "admin.tenant_ai_vision_test"
	AuditActionAdminTenantAIVisionModels = "admin.tenant_ai_vision_models"
)

// adminAIVisionTestTimeout bounds a provider test. It is detached from the
// request so a client that goes away does not cut the test short.
const adminAIVisionTestTimeout = 90 * time.Second

// AdminTenantAIProviderRequest is one provider in a PUT of a tenant's AI
// scan settings. Leave api_key empty to keep the stored key of the entry
// with the same id.
type AdminTenantAIProviderRequest struct {
	ID      string `json:"id"`
	Kind    string `json:"kind"`
	Model   string `json:"model"`
	BaseURL string `json:"base_url"`
	// Effort is empty for the model's default: Anthropic low, medium,
	// high, xhigh or max; OpenAI minimal, low, medium or high. Support
	// depends on the model: OpenAI takes an effort only on reasoning
	// models (gpt-4o takes none), and a model that refuses the level
	// fails that provider's attempt.
	Effort string `json:"effort"`
	APIKey string `json:"api_key"`
}

// AdminTenantAIVisionRequest replaces a tenant's AI scan settings: the mode
// and the providers, in the order a scan tries them. The providers are kept
// in every mode; only custom uses them.
type AdminTenantAIVisionRequest struct {
	// Revision is the revision the form was loaded with (GET .revision).
	// A save over a newer revision is refused with 409
	// admin.tenant.ai_vision_conflict.
	Revision int `json:"revision"`
	// Mode is inherit (the server's provider), custom (the providers below)
	// or off (no AI scanning for this tenant). Empty: custom when providers
	// are given, inherit otherwise.
	Mode      string                         `json:"mode"`
	Providers []AdminTenantAIProviderRequest `json:"providers"`
	// GroupsAllowed lets the tenant's groups set their own mode and
	// providers, which replace the tenant's for the group. Omitted keeps the
	// stored choice; off until set.
	GroupsAllowed *bool `json:"groups_allowed,omitempty" extensions:"x-nullable"`
}

// AdminTenantAIVisionTestRequest names one provider to test, as the form
// holds it.
type AdminTenantAIVisionTestRequest struct {
	Provider AdminTenantAIProviderRequest `json:"provider"`
}

// AdminTenantAIVision is a tenant's AI scan settings as the back office
// sees them.
type AdminTenantAIVision struct {
	services.TenantAIVisionView
	// TenantProvidersAllowed is false when the operator does not let
	// tenants set their own providers (--ai-vision-disable-tenant-providers).
	TenantProvidersAllowed bool `json:"tenant_providers_allowed"`
}

// AdminTenantAIVisionResponse wraps the settings.
type AdminTenantAIVisionResponse struct {
	Data AdminTenantAIVision `json:"data"`
}

// Render implements render.Renderer.
func (*AdminTenantAIVisionResponse) Render(_ http.ResponseWriter, r *http.Request) error {
	render.Status(r, http.StatusOK)
	return nil
}

// AdminTenantAIVisionTestResult is the outcome of a provider test. Error
// is a short code: "auth" (the key was refused), "timeout",
// "unavailable" (the provider is down or refused the model or request),
// "bad_response", or "invalid" (the entry cannot be used as given).
type AdminTenantAIVisionTestResult struct {
	OK    bool   `json:"ok"`
	Error string `json:"error,omitempty"`
}

// AdminTenantAIVisionTestResponse wraps the test outcome.
type AdminTenantAIVisionTestResponse struct {
	Data AdminTenantAIVisionTestResult `json:"data"`
}

// Render implements render.Renderer.
func (*AdminTenantAIVisionTestResponse) Render(_ http.ResponseWriter, r *http.Request) error {
	render.Status(r, http.StatusOK)
	return nil
}

// ErrTenantAIProvidersDisabled refuses a change when the operator does not
// let tenants set their own providers.
var ErrTenantAIProvidersDisabled = errx.NewSentinel("tenant AI providers are turned off on this server")

// getTenantAIVision returns a tenant's AI scan settings.
//
// @Summary Get a tenant's AI scan providers (admin)
// @Description Returns the tenant's own AI photo scan providers, in the order a scan tries them, and the server-wide provider. API keys are never returned: only whether one is set and its last four characters.
// @Description source is "tenant" when the tenant's providers apply, "server" when the server's provider applies, and "none" when AI scanning is off for the tenant.
// @Tags admin
// @Produce json
// @Param tenantID path string true "Tenant ID"
// @Success 200 {object} AdminTenantAIVisionResponse "OK"
// @Failure 401 {object} jsonapi.Errors "Unauthorized - back-office authentication required"
// @Failure 404 {object} jsonapi.Errors "Tenant not found"
// @Router /admin/tenants/{tenantID}/ai-vision [get]
func (api *adminTenantsAPI) getTenantAIVision(w http.ResponseWriter, r *http.Request) {
	tenant, ok := api.loadTenantForRead(w, r)
	if !ok {
		return
	}
	api.renderAIVision(w, r, tenant.ID)
}

// putTenantAIVision replaces a tenant's AI scan providers.
//
// @Summary Set a tenant's AI scan providers (admin)
// @Description Replaces the tenant's AI photo scan providers. A scan tries them in the given order.
// @Description It moves on to the next one when a provider is unreachable, times out, refuses the key, the model or the request, or answers with something unreadable.
// @Description mode custom uses these providers and needs at least one; they replace the server's provider for this tenant.
// @Description mode inherit uses the server's provider, and mode off turns AI scanning off for the tenant.
// @Description Without mode, an empty list means inherit and a non-empty one custom. The list is kept in every mode.
// @Description mode is inherit (the server's provider), custom (these providers) or off (no AI scanning for this tenant, whatever the server has).
// @Description An entry without api_key keeps the stored key of the entry with the same id, kind and endpoint; a changed kind or endpoint needs the key again. Keys are stored encrypted and never returned.
// @Description An endpoint must be an https URL that is not a private, loopback or link-local address, unless the server allows private endpoints.
// @Description groups_allowed lets the tenant's groups set their own mode and providers, which then replace the tenant's for scans in the group; omit it to keep the stored choice.
// @Description Requires the platform_admin role.
// @Tags admin
// @Accept json
// @Produce json
// @Param tenantID path string true "Tenant ID"
// @Param data body AdminTenantAIVisionRequest true "Providers in order"
// @Success 200 {object} AdminTenantAIVisionResponse "OK"
// @Failure 400 {object} jsonapi.Errors "Bad Request - invalid body"
// @Failure 401 {object} jsonapi.Errors "Unauthorized - back-office authentication required"
// @Failure 403 {object} jsonapi.Errors "Forbidden - not a platform admin, or tenant providers are turned off (admin.tenant.ai_providers_disabled)"
// @Failure 404 {object} jsonapi.Errors "Tenant not found"
// @Failure 409 {object} jsonapi.Errors "Conflict - the settings were saved since the given revision (admin.tenant.ai_vision_conflict)"
// @Failure 422 {object} jsonapi.Errors "Unprocessable Entity - an invalid provider entry"
// @Router /admin/tenants/{tenantID}/ai-vision [put]
func (api *adminTenantsAPI) putTenantAIVision(w http.ResponseWriter, r *http.Request) {
	tenant, ok := api.loadTenant(w, r, AuditActionAdminTenantAIVisionUpdate)
	if !ok {
		return
	}
	if api.aiVision == nil {
		api.auditWrite(r, tenantWriteAudit{action: AuditActionAdminTenantAIVisionUpdate, tenantID: tenant.ID, err: ErrTenantAIProvidersDisabled})
		_ = codedForbiddenError(w, r, ErrTenantAIProvidersDisabled, "admin.tenant.ai_providers_disabled")
		return
	}
	var req AdminTenantAIVisionRequest
	if !decodeAdminBody(w, r, &req) {
		return
	}
	in := make([]services.TenantAIProviderInput, 0, len(req.Providers))
	summary := make([]map[string]any, 0, len(req.Providers))
	for _, p := range req.Providers {
		in = append(in, providerInput(p))
		summary = append(summary, map[string]any{
			"kind":        p.Kind,
			"model":       p.Model,
			"base_url":    redactURL(p.BaseURL),
			"effort":      p.Effort,
			"key_changed": strings.TrimSpace(p.APIKey) != "",
		})
	}
	ctx, cancel := detachedContext(r, adminTenantStatusTimeout)
	defer cancel()
	_, err := api.aiVision.Put(ctx, tenant.ID, req.Revision, req.Mode, in, req.GroupsAllowed)
	extra := map[string]any{"mode": req.Mode, "revision": req.Revision, "providers": summary}
	if req.GroupsAllowed != nil {
		extra["groups_allowed"] = *req.GroupsAllowed
	}
	api.auditWrite(r, tenantWriteAudit{
		action:   AuditActionAdminTenantAIVisionUpdate,
		tenantID: tenant.ID,
		err:      err,
		extra:    extra,
	})
	if err != nil {
		if errors.Is(err, services.ErrAIVisionConflict) {
			_ = render.Render(w, r, jsonapi.NewErrors(jsonapi.Error{
				Err:            err,
				HTTPStatusCode: http.StatusConflict,
				StatusText:     "Conflict",
				Code:           AdminTenantAIVisionConflictCode,
			}))
			return
		}
		if errors.Is(err, services.ErrAIVisionInvalidProvider) || errors.Is(err, services.ErrAIVisionKeyUnavailable) {
			_ = render.Render(w, r, jsonapi.NewErrors(aiProviderInvalidError(err)))
			return
		}
		_ = renderEntityError(w, r, err)
		return
	}
	api.renderAIVision(w, r, tenant.ID)
}

// testTenantAIVision sends a small scan through one provider.
//
// @Summary Test an AI scan provider of a tenant (admin)
// @Description Sends a small image through the given provider, as the form holds it, and reports whether the provider answered.
// @Description An entry without api_key uses the stored key of the entry with the same id, kind and endpoint. The test spends a few vendor tokens.
// @Description Requires the platform_admin role.
// @Tags admin
// @Accept json
// @Produce json
// @Param tenantID path string true "Tenant ID"
// @Param data body AdminTenantAIVisionTestRequest true "Provider"
// @Success 200 {object} AdminTenantAIVisionTestResponse "OK"
// @Failure 400 {object} jsonapi.Errors "Bad Request - invalid body"
// @Failure 401 {object} jsonapi.Errors "Unauthorized - back-office authentication required"
// @Failure 403 {object} jsonapi.Errors "Forbidden - not a platform admin, or tenant providers are turned off"
// @Failure 404 {object} jsonapi.Errors "Tenant not found"
// @Router /admin/tenants/{tenantID}/ai-vision/test [post]
func (api *adminTenantsAPI) testTenantAIVision(w http.ResponseWriter, r *http.Request) {
	tenant, ok := api.loadTenant(w, r, AuditActionAdminTenantAIVisionTest)
	if !ok {
		return
	}
	if api.aiVision == nil {
		_ = codedForbiddenError(w, r, ErrTenantAIProvidersDisabled, "admin.tenant.ai_providers_disabled")
		return
	}
	var req AdminTenantAIVisionTestRequest
	if !decodeAdminBody(w, r, &req) {
		return
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), adminAIVisionTestTimeout)
	defer cancel()
	err := api.aiVision.Test(ctx, tenant.ID, providerInput(req.Provider))
	result := AdminTenantAIVisionTestResult{OK: err == nil, Error: aiVisionTestErrorCode(err)}
	api.auditWrite(r, tenantWriteAudit{
		action:   AuditActionAdminTenantAIVisionTest,
		tenantID: tenant.ID,
		err:      err,
		extra:    map[string]any{"kind": req.Provider.Kind, "model": req.Provider.Model, "result": result.Error},
	})
	_ = render.Render(w, r, &AdminTenantAIVisionTestResponse{Data: result})
}

// AdminTenantAIVisionModelsResult lists the models a provider offers, or
// says why it could not (the codes of a provider test).
type AdminTenantAIVisionModelsResult struct {
	Models []aivision.ModelInfo `json:"models"`
	Error  string               `json:"error,omitempty"`
}

// AdminTenantAIVisionModelsResponse wraps the model list.
type AdminTenantAIVisionModelsResponse struct {
	Data AdminTenantAIVisionModelsResult `json:"data"`
}

// Render implements render.Renderer.
func (*AdminTenantAIVisionModelsResponse) Render(_ http.ResponseWriter, r *http.Request) error {
	render.Status(r, http.StatusOK)
	return nil
}

// listTenantAIModels asks one provider which models its key may use.
//
// @Summary List the models of an AI scan provider of a tenant (admin)
// @Description Asks the provider, as the form holds it, for the models its key may use, so the back office can offer them.
// @Description An entry without api_key uses the stored key of the entry with the same id, for the same kind and endpoint only. Requires the platform_admin role.
// @Tags admin
// @Accept json
// @Produce json
// @Param tenantID path string true "Tenant ID"
// @Param data body AdminTenantAIVisionTestRequest true "Provider"
// @Success 200 {object} AdminTenantAIVisionModelsResponse "OK"
// @Failure 400 {object} jsonapi.Errors "Bad Request - invalid body"
// @Failure 401 {object} jsonapi.Errors "Unauthorized - back-office authentication required"
// @Failure 403 {object} jsonapi.Errors "Forbidden - not a platform admin, or tenant providers are turned off"
// @Failure 404 {object} jsonapi.Errors "Tenant not found"
// @Router /admin/tenants/{tenantID}/ai-vision/models [post]
func (api *adminTenantsAPI) listTenantAIModels(w http.ResponseWriter, r *http.Request) {
	tenant, ok := api.loadTenant(w, r, AuditActionAdminTenantAIVisionModels)
	if !ok {
		return
	}
	if api.aiVision == nil {
		_ = codedForbiddenError(w, r, ErrTenantAIProvidersDisabled, "admin.tenant.ai_providers_disabled")
		return
	}
	var req AdminTenantAIVisionTestRequest
	if !decodeAdminBody(w, r, &req) {
		return
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), adminAIVisionTestTimeout)
	defer cancel()
	models, err := api.aiVision.Models(ctx, tenant.ID, providerInput(req.Provider))
	if models == nil {
		models = []aivision.ModelInfo{}
	}
	result := AdminTenantAIVisionModelsResult{Models: models, Error: aiVisionTestErrorCode(err)}
	api.auditWrite(r, tenantWriteAudit{
		action:   AuditActionAdminTenantAIVisionModels,
		tenantID: tenant.ID,
		err:      err,
		extra:    map[string]any{"kind": req.Provider.Kind, "base_url": redactURL(req.Provider.BaseURL), "result": result.Error},
	})
	_ = render.Render(w, r, &AdminTenantAIVisionModelsResponse{Data: result})
}

// loadTenantForRead reads the tenant the route names, without an audit row.
func (api *adminTenantsAPI) loadTenantForRead(w http.ResponseWriter, r *http.Request) (*tenantRef, bool) {
	tenantID := strings.TrimSpace(chi.URLParam(r, "tenantID"))
	if tenantID == "" {
		_ = renderEntityError(w, r, registry.ErrNotFound)
		return nil, false
	}
	tenant, err := api.factorySet.TenantRegistry.Get(r.Context(), tenantID)
	if err != nil {
		_ = renderEntityError(w, r, err)
		return nil, false
	}
	return &tenantRef{ID: tenant.ID}, true
}

func (api *adminTenantsAPI) renderAIVision(w http.ResponseWriter, r *http.Request, tenantID string) {
	resp := &AdminTenantAIVisionResponse{}
	if api.aiVision == nil {
		resp.Data.Providers = []services.TenantAIProviderView{}
		resp.Data.Source = services.AIVisionSourceNone
		if api.serverAIProvider != nil {
			resp.Data.Source = services.AIVisionSourceServer
			resp.Data.Server = &services.ServerAIProviderView{Kind: api.serverAIProvider.Name(), Model: api.serverAIProvider.Model()}
		}
		_ = render.Render(w, r, resp)
		return
	}
	view, err := api.aiVision.Get(r.Context(), tenantID)
	if err != nil {
		_ = renderEntityError(w, r, err)
		return
	}
	resp.Data.TenantAIVisionView = *view
	resp.Data.TenantProvidersAllowed = true
	_ = render.Render(w, r, resp)
}

// AdminTenantAIProviderInvalidCode is the code of a 422 for an entry the
// server refuses. meta.reason says why (see services.AIVisionProviderError;
// key_unavailable when the server has no key to encrypt with) and
// meta.provider names the entry, counted from 1.
const AdminTenantAIProviderInvalidCode = "admin.tenant.ai_provider_invalid"

// AdminTenantAIVisionConflictCode is the code of a 409 for a save over
// settings someone else saved after the form was loaded.
const AdminTenantAIVisionConflictCode = "admin.tenant.ai_vision_conflict"

func aiProviderInvalidError(err error) jsonapi.Error {
	jsErr := NewUnprocessableEntityError(err)
	jsErr.Code = AdminTenantAIProviderInvalidCode
	meta := map[string]any{"reason": "key_unavailable"}
	if pe, ok := errors.AsType[*services.AIVisionProviderError](err); ok {
		meta["reason"] = pe.Reason
		if pe.Index > 0 {
			meta["provider"] = strconv.Itoa(pe.Index)
		}
	}
	jsErr.Meta = meta
	return jsErr
}

func providerInput(p AdminTenantAIProviderRequest) services.TenantAIProviderInput {
	return services.TenantAIProviderInput{
		ID:      p.ID,
		Kind:    p.Kind,
		Model:   p.Model,
		BaseURL: p.BaseURL,
		Effort:  p.Effort,
		APIKey:  p.APIKey,
	}
}

func aiVisionTestErrorCode(err error) string {
	switch {
	case err == nil:
		return ""
	case errors.Is(err, services.ErrAIVisionInvalidProvider), errors.Is(err, services.ErrAIVisionKeyUnavailable):
		return "invalid"
	case errors.Is(err, aivision.ErrProviderAuth):
		return "auth"
	case errors.Is(err, aivision.ErrProviderTimeout), errors.Is(err, context.DeadlineExceeded):
		return "timeout"
	case errors.Is(err, aivision.ErrProviderBadResponse):
		return "bad_response"
	default:
		return "unavailable"
	}
}

// tenantRef is the part of a tenant the read handler needs.
type tenantRef struct {
	ID string
}

// redactURL keeps the scheme, host and path of an endpoint for the audit
// row and drops credentials, the query and the fragment, which may hold
// secrets. A value that does not parse is left out.
func redactURL(raw string) string {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return ""
	}
	u, err := url.Parse(raw)
	if err != nil {
		return "<unparsable>"
	}
	return (&url.URL{Scheme: u.Scheme, Host: u.Host, Path: u.Path}).String()
}
