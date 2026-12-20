package apiserver_test

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-chi/chi/v5"
	"github.com/go-chi/render"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/internal/aivision"
	"go.5x5.cz/inventario/internal/aivision/mock"
	"go.5x5.cz/inventario/internal/checkers"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services"
)

// groupAIEnv is a group test env whose router has the AI settings service.
type groupAIEnv struct {
	groupTestEnv
	svc *services.AIVisionSettingsService
}

func newGroupAIEnv(t *testing.T) groupAIEnv {
	t.Helper()
	env := newGroupTestEnv(t, models.Currency("USD"))
	svc := services.NewAIVisionSettingsService(env.factorySet.TenantRegistry, nil, services.AIVisionSettingsConfig{RootKey: []byte("0123456789abcdef0123456789abcdef")})
	svc.SetGroupRegistry(env.factorySet.LocationGroupRegistry)
	svc.SetProviderFactory(func(aivision.ProviderConfig) (aivision.Provider, error) { return mock.New(), nil })
	groupService := services.NewGroupService(env.factorySet.LocationGroupRegistry, env.factorySet.GroupMembershipRegistry, env.factorySet.GroupInviteRegistry)

	r := chi.NewRouter()
	r.Use(render.SetContentType(render.ContentTypeJSON))
	r.Use(func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			ctx := appctx.WithGroup(appctx.WithUser(r.Context(), env.user), env.group)
			next.ServeHTTP(w, r.WithContext(ctx))
		})
	})
	r.Use(apiserver.RegistrySetMiddleware(env.factorySet))
	r.Route("/groups", apiserver.Groups(apiserver.Params{
		FactorySet: env.factorySet, AIVisionSettingsService: svc,
		CommodityScanService: services.NewCommodityScanService(mock.New(), env.factorySet.CommodityScanAuditRegistry, services.CommodityScanConfig{}),
	}, groupService, env.audit))
	env.router = r
	return groupAIEnv{groupTestEnv: env, svc: svc}
}

func (env groupAIEnv) do(method, path string, body any) *httptest.ResponseRecorder {
	var raw []byte
	if body != nil {
		raw, _ = json.Marshal(body)
	}
	req := httptest.NewRequest(method, "/groups/"+env.group.ID+path, bytes.NewReader(raw))
	req.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()
	env.router.ServeHTTP(w, req)
	return w
}

func (env groupAIEnv) allowGroups(c *qt.C) {
	allowed := true
	_, err := env.svc.Put(context.Background(), env.user.TenantID, 0, "", nil, &allowed)
	c.Assert(err, qt.IsNil)
}

func TestGroupAIVision_RefusedUntilAllowed(t *testing.T) {
	c := qt.New(t)
	env := newGroupAIEnv(t)

	w := env.do(http.MethodGet, "/ai-vision", nil)
	c.Assert(w.Code, qt.Equals, http.StatusOK, qt.Commentf("body: %s", w.Body.String()))
	c.Check(w.Body.String(), checkers.JSONPathEquals("$.data.allowed"), false)
	c.Check(w.Body.String(), checkers.JSONPathEquals("$.data.source"), "none")

	w = env.do(http.MethodPut, "/ai-vision", map[string]any{"revision": 0, "mode": "off"})
	c.Assert(w.Code, qt.Equals, http.StatusForbidden, qt.Commentf("body: %s", w.Body.String()))
	c.Check(w.Body.String(), checkers.JSONPathEquals("$.errors[0].code"), apiserver.GroupAIVisionNotAllowedCode)
}

func TestGroupAIVision_SaveAndRead(t *testing.T) {
	c := qt.New(t)
	env := newGroupAIEnv(t)
	env.allowGroups(c)

	w := env.do(http.MethodPut, "/ai-vision", map[string]any{
		"revision": 0, "mode": "custom",
		"providers": []map[string]any{{"kind": "anthropic", "model": "claude-sonnet-5-5", "api_key": "sk-ant-group-key"}},
	})
	c.Assert(w.Code, qt.Equals, http.StatusOK, qt.Commentf("body: %s", w.Body.String()))
	c.Check(w.Body.String(), checkers.JSONPathEquals("$.data.source"), "group")
	c.Check(w.Body.String(), checkers.JSONPathEquals("$.data.providers[0].api_key_hint"), "-key")
	c.Assert(bytes.Contains(w.Body.Bytes(), []byte("sk-ant-group-key")), qt.IsFalse)

	// The group's JSON never carries the stored settings.
	w = env.do(http.MethodGet, "", nil)
	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(bytes.Contains(w.Body.Bytes(), []byte("api_key_encrypted")), qt.IsFalse)
	c.Assert(bytes.Contains(w.Body.Bytes(), []byte("ai_vision")), qt.IsFalse)

	// A stale revision conflicts.
	w = env.do(http.MethodPut, "/ai-vision", map[string]any{"revision": 0, "mode": "off"})
	c.Assert(w.Code, qt.Equals, http.StatusConflict, qt.Commentf("body: %s", w.Body.String()))

	// An invalid entry names the reason.
	w = env.do(http.MethodPut, "/ai-vision", map[string]any{
		"revision": 1, "mode": "custom",
		"providers": []map[string]any{{"kind": "anthropic", "model": "m"}},
	})
	c.Assert(w.Code, qt.Equals, http.StatusUnprocessableEntity, qt.Commentf("body: %s", w.Body.String()))
	c.Check(w.Body.String(), checkers.JSONPathEquals("$.errors[0].meta.reason"), "key_required")
}

func TestGroupAIVision_AdminOnly(t *testing.T) {
	tests := []struct {
		role models.GroupRole
		want int
	}{
		{role: models.GroupRoleAdmin, want: http.StatusOK},
		{role: models.GroupRoleUser, want: http.StatusForbidden},
		{role: models.GroupRoleViewer, want: http.StatusForbidden},
	}
	for _, tt := range tests {
		t.Run(string(tt.role), func(t *testing.T) {
			c := qt.New(t)
			env := newGroupAIEnv(t)
			env.allowGroups(c)
			env.setRole(c, tt.role)

			w := env.do(http.MethodGet, "/ai-vision", nil)
			c.Assert(w.Code, qt.Equals, tt.want, qt.Commentf("body: %s", w.Body.String()))
			w = env.do(http.MethodPut, "/ai-vision", map[string]any{"revision": 0, "mode": "off"})
			c.Assert(w.Code, qt.Equals, tt.want, qt.Commentf("body: %s", w.Body.String()))
			w = env.do(http.MethodPost, "/ai-vision/test", map[string]any{"provider": map[string]any{"kind": "nope"}})
			c.Assert(w.Code, qt.Equals, tt.want, qt.Commentf("body: %s", w.Body.String()))
		})
	}
}

func TestGroupDeliveredDocumentScan_Setting(t *testing.T) {
	c := qt.New(t)
	env := newGroupAIEnv(t)
	const path = "/ai-vision/delivered-documents"
	first := env.do(http.MethodGet, path, nil)
	c.Assert(first.Code, qt.Equals, http.StatusOK)
	var response apiserver.DeliveredDocumentScanResponse
	c.Assert(json.Unmarshal(first.Body.Bytes(), &response), qt.IsNil)
	c.Check(response.Data.Enabled, qt.IsFalse)
	c.Check(response.Data.Available, qt.IsTrue)
	c.Check(env.do(http.MethodPut, path, map[string]bool{}).Code, qt.Equals, http.StatusUnprocessableEntity)
	c.Assert(env.do(http.MethodPut, path, map[string]bool{"enabled": true}).Code, qt.Equals, http.StatusOK)
	current := env.do(http.MethodGet, path, nil)
	c.Assert(current.Code, qt.Equals, http.StatusOK)
	c.Assert(json.Unmarshal(current.Body.Bytes(), &response), qt.IsNil)
	c.Check(response.Data.Enabled, qt.IsTrue)
	env.setRole(c, models.GroupRoleUser)
	c.Check(env.do(http.MethodGet, path, nil).Code, qt.Equals, http.StatusForbidden)
	c.Check(env.do(http.MethodPut, path, map[string]bool{"enabled": false}).Code, qt.Equals, http.StatusForbidden)
}
