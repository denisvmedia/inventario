package apiserver_test

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/internal/aivision"
	"go.5x5.cz/inventario/internal/aivision/mock"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services"
)

// aiVisionEnv is the tenant write env with the AI settings service wired:
// the server's provider is the mock, and tenant providers are built as
// mocks too, so nothing reaches the network.
type aiVisionEnv struct {
	tenantWriteEnv
	handler http.Handler
}

// newAIVisionEnv wires server as the server-wide provider; nil for none.
func newAIVisionEnv(c *qt.C, server aivision.Provider) aiVisionEnv {
	c.Helper()
	env := newTenantWriteEnv(c)
	params := env.params
	params.CommodityScanService = services.NewCommodityScanService(server, params.FactorySet.CommodityScanAuditRegistry, services.CommodityScanConfig{MaxPhotos: 5, MaxPhotoBytes: 1 << 20})
	settings := services.NewAIVisionSettingsService(params.FactorySet.TenantRegistry, server, services.AIVisionSettingsConfig{RootKey: params.JWTSecret})
	settings.SetProviderFactory(func(aivision.ProviderConfig) (aivision.Provider, error) { return mock.New(), nil })
	params.CommodityScanService.SetProviderResolver(settings)
	params.AIVisionSettingsService = settings
	return aiVisionEnv{tenantWriteEnv: env, handler: apiserver.APIServer(params, &mockRestoreWorker{})}
}

func (e aiVisionEnv) call(c *qt.C, method, path, token string, body any) *httptest.ResponseRecorder {
	c.Helper()
	return doAdminJSONRequest(c.TB.(*testing.T), e.handler, method, path, token, body)
}

func decodeAIVision(c *qt.C, rr *httptest.ResponseRecorder) apiserver.AdminTenantAIVision {
	c.Helper()
	var body apiserver.AdminTenantAIVisionResponse
	c.Assert(json.Unmarshal(rr.Body.Bytes(), &body), qt.IsNil, qt.Commentf(rr.Body.String()))
	return body.Data
}

func TestAdminTenantAIVision_ServerProviderByDefault(t *testing.T) {
	c := qt.New(t)
	env := newAIVisionEnv(c, mock.New())

	rr := env.call(c, http.MethodGet, tenantsPath("/"+env.acme.ID+"/ai-vision"), env.adminToken, nil)
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
	got := decodeAIVision(c, rr)
	c.Assert(got.Source, qt.Equals, services.AIVisionSourceServer)
	c.Assert(got.TenantProvidersAllowed, qt.IsTrue)
	c.Assert(got.Server, qt.IsNotNil)
	c.Assert(got.Server.Kind, qt.Equals, "mock")
}

func TestAdminTenantAIVision_PutStoresProvidersAndNeverReturnsTheKey(t *testing.T) {
	c := qt.New(t)
	env := newAIVisionEnv(c, nil)
	const key = "sk-ant-secret-value-9876"

	rr := env.call(c, http.MethodPut, tenantsPath("/"+env.acme.ID+"/ai-vision"), env.adminToken, map[string]any{
		"providers": []map[string]any{{"kind": "anthropic", "model": "claude-sonnet-5-5", "api_key": key}},
	})
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
	c.Assert(rr.Body.String(), qt.Not(qt.Contains), key)
	got := decodeAIVision(c, rr)
	c.Assert(got.Source, qt.Equals, services.AIVisionSourceTenant)
	c.Assert(got.Providers, qt.HasLen, 1)
	c.Assert(got.Providers[0].APIKeySet, qt.IsTrue)
	c.Assert(got.Providers[0].APIKeyHint, qt.Equals, "9876")

	rr = env.call(c, http.MethodGet, tenantsPath("/"+env.acme.ID+"/ai-vision"), env.adminToken, nil)
	c.Assert(rr.Code, qt.Equals, http.StatusOK)
	c.Assert(rr.Body.String(), qt.Not(qt.Contains), key)
	c.Assert(rr.Body.String(), qt.Not(qt.Contains), "api_key_encrypted")

	// The tenant detail does not carry the settings either.
	rr = env.call(c, http.MethodGet, tenantsPath("/"+env.acme.ID), env.adminToken, nil)
	c.Assert(rr.Code, qt.Equals, http.StatusOK)
	c.Assert(rr.Body.String(), qt.Not(qt.Contains), "ai_vision")

	rows := env.auditRows(c, apiserver.AuditActionAdminTenantAIVisionUpdate)
	c.Assert(rows, qt.HasLen, 1)
	c.Assert(rows[0].Success, qt.IsTrue)
	raw, err := json.Marshal(rows[0])
	c.Assert(err, qt.IsNil)
	c.Assert(string(raw), qt.Not(qt.Contains), key)
}

func TestAdminTenantAIVision_InvalidEntryIs422(t *testing.T) {
	c := qt.New(t)
	env := newAIVisionEnv(c, nil)

	rr := env.call(c, http.MethodPut, tenantsPath("/"+env.acme.ID+"/ai-vision"), env.adminToken, map[string]any{
		"providers": []map[string]any{{"kind": "anthropic", "model": "m", "api_key": "sk-123456789", "base_url": "https://10.0.0.1"}},
	})
	c.Assert(rr.Code, qt.Equals, http.StatusUnprocessableEntity, qt.Commentf(rr.Body.String()))
	c.Assert(errorCode(c, rr), qt.Equals, apiserver.AdminTenantAIProviderInvalidCode)
	var body struct {
		Errors []struct {
			Meta map[string]string `json:"meta"`
		} `json:"errors"`
	}
	c.Assert(json.Unmarshal(rr.Body.Bytes(), &body), qt.IsNil)
	c.Assert(body.Errors, qt.HasLen, 1)
	c.Assert(body.Errors[0].Meta, qt.DeepEquals, map[string]string{"reason": "private_endpoint", "provider": "1"})
	stored := env.storedTenant(c, env.acme.ID)
	_, has := stored.Settings[services.AIVisionSettingsKey]
	c.Assert(has, qt.IsFalse)
}

func TestAdminTenantAIVision_WritesAreForPlatformAdmins(t *testing.T) {
	c := qt.New(t)
	env := newAIVisionEnv(c, nil)
	_, supportToken := withBackofficeOperator(t, env.params, models.BackofficeRoleSupportAgent)

	body := map[string]any{"providers": []map[string]any{{"kind": "anthropic", "model": "m", "api_key": "sk-123456789"}}}
	rr := env.call(c, http.MethodPut, tenantsPath("/"+env.acme.ID+"/ai-vision"), supportToken, body)
	c.Assert(rr.Code, qt.Equals, http.StatusForbidden, qt.Commentf(rr.Body.String()))
	rr = env.call(c, http.MethodPost, tenantsPath("/"+env.acme.ID+"/ai-vision/test"), supportToken, map[string]any{"provider": body["providers"].([]map[string]any)[0]})
	c.Assert(rr.Code, qt.Equals, http.StatusForbidden)
	// Reading is open to the support agent.
	rr = env.call(c, http.MethodGet, tenantsPath("/"+env.acme.ID+"/ai-vision"), supportToken, nil)
	c.Assert(rr.Code, qt.Equals, http.StatusOK)
	// A tenant session gets nothing.
	rr = env.call(c, http.MethodGet, tenantsPath("/"+env.acme.ID+"/ai-vision"), createTestJWTToken(env.member.ID), nil)
	c.Assert(rr.Code, qt.Equals, http.StatusUnauthorized)
}

func TestAdminTenantAIVision_TestReportsTheOutcome(t *testing.T) {
	c := qt.New(t)
	env := newAIVisionEnv(c, nil)

	rr := env.call(c, http.MethodPost, tenantsPath("/"+env.acme.ID+"/ai-vision/test"), env.adminToken, map[string]any{
		"provider": map[string]any{"kind": "anthropic", "model": "m", "api_key": "sk-123456789"},
	})
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
	var ok apiserver.AdminTenantAIVisionTestResponse
	c.Assert(json.Unmarshal(rr.Body.Bytes(), &ok), qt.IsNil)
	c.Assert(ok.Data.OK, qt.IsTrue)

	rr = env.call(c, http.MethodPost, tenantsPath("/"+env.acme.ID+"/ai-vision/test"), env.adminToken, map[string]any{
		"provider": map[string]any{"kind": "anthropic", "model": "m"},
	})
	c.Assert(rr.Code, qt.Equals, http.StatusOK)
	var bad apiserver.AdminTenantAIVisionTestResponse
	c.Assert(json.Unmarshal(rr.Body.Bytes(), &bad), qt.IsNil)
	c.Assert(bad.Data.OK, qt.IsFalse)
	c.Assert(bad.Data.Error, qt.Equals, "invalid")
}

func TestAdminTenantAIVision_TenantProvidersTurnedOff(t *testing.T) {
	c := qt.New(t)
	env := newTenantWriteEnv(c)
	params := env.params
	params.CommodityScanService = services.NewCommodityScanService(mock.New(), params.FactorySet.CommodityScanAuditRegistry, services.CommodityScanConfig{})
	handler := apiserver.APIServer(params, &mockRestoreWorker{})

	rr := doAdminJSONRequest(t, handler, http.MethodGet, tenantsPath("/"+env.acme.ID+"/ai-vision"), env.adminToken, nil)
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
	got := decodeAIVision(c, rr)
	c.Assert(got.TenantProvidersAllowed, qt.IsFalse)
	c.Assert(got.Source, qt.Equals, services.AIVisionSourceServer)

	rr = doAdminJSONRequest(t, handler, http.MethodPut, tenantsPath("/"+env.acme.ID+"/ai-vision"), env.adminToken, map[string]any{"providers": []any{}})
	c.Assert(rr.Code, qt.Equals, http.StatusForbidden)
}

func TestAdminTenantAIVision_AuditDropsEndpointCredentials(t *testing.T) {
	c := qt.New(t)
	env := newAIVisionEnv(c, nil)

	rr := env.call(c, http.MethodPut, tenantsPath("/"+env.acme.ID+"/ai-vision"), env.adminToken, map[string]any{
		"providers": []map[string]any{{"kind": "openai", "model": "m", "api_key": "sk-123456789", "base_url": "https://user:hunter2@8.8.8.8/v1?token=abc"}},
	})
	c.Assert(rr.Code, qt.Equals, http.StatusUnprocessableEntity, qt.Commentf(rr.Body.String()))
	rows := env.auditRows(c, apiserver.AuditActionAdminTenantAIVisionUpdate)
	c.Assert(rows, qt.HasLen, 1)
	raw, err := json.Marshal(rows[0])
	c.Assert(err, qt.IsNil)
	c.Assert(string(raw), qt.Not(qt.Contains), "hunter2")
	c.Assert(string(raw), qt.Not(qt.Contains), "token=abc")
	c.Assert(string(raw), qt.Contains, "https://8.8.8.8/v1")
}

func TestAdminTenantAIVision_Models(t *testing.T) {
	c := qt.New(t)
	env := newAIVisionEnv(c, nil)
	_, supportToken := withBackofficeOperator(t, env.params, models.BackofficeRoleSupportAgent)
	body := map[string]any{"provider": map[string]any{"kind": "anthropic", "api_key": "sk-123456789"}}

	rr := env.call(c, http.MethodPost, tenantsPath("/"+env.acme.ID+"/ai-vision/models"), supportToken, body)
	c.Assert(rr.Code, qt.Equals, http.StatusForbidden)

	// The test env builds mock providers, which cannot list models.
	rr = env.call(c, http.MethodPost, tenantsPath("/"+env.acme.ID+"/ai-vision/models"), env.adminToken, body)
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
	var got apiserver.AdminTenantAIVisionModelsResponse
	c.Assert(json.Unmarshal(rr.Body.Bytes(), &got), qt.IsNil)
	c.Assert(got.Data.Models, qt.HasLen, 0)
	c.Assert(got.Data.Error, qt.Equals, "invalid")
}
