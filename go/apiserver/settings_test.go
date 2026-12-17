package apiserver_test

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-chi/chi/v5"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/memory"
)

func TestSettingsAPI(t *testing.T) {
	c := qt.New(t)

	// Create a memory factory set for testing
	factorySet := memory.NewFactorySet()
	c.Assert(factorySet, qt.IsNotNil)

	// Create a router with the settings endpoint and registry middleware
	r := chi.NewRouter()
	r.Use(apiserver.RegistrySetMiddleware(factorySet))
	r.Route("/settings", apiserver.Settings())

	userCtx := appctx.WithUser(context.Background(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			TenantID: "test-tenant-id",
			EntityID: models.EntityID{ID: "test-user-id"},
		},
	})

	// Test GET /settings (empty settings)
	req := httptest.NewRequest("GET", "/settings", nil)
	req = req.WithContext(userCtx)
	w := httptest.NewRecorder()
	r.ServeHTTP(w, req)

	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(w.Header().Get("Content-Type"), qt.Equals, "application/json")

	var emptySettings models.SettingsObject
	err := json.Unmarshal(w.Body.Bytes(), &emptySettings)
	c.Assert(err, qt.IsNil)
	c.Assert(emptySettings.Theme, qt.IsNil)
	c.Assert(emptySettings.ShowDebugInfo, qt.IsNil)

	// Test PUT /settings
	theme := "dark"
	showDebugInfo := true
	testSettings := models.SettingsObject{
		Theme:         &theme,
		ShowDebugInfo: &showDebugInfo,
	}
	settingsJSON, err := json.Marshal(testSettings)
	c.Assert(err, qt.IsNil)

	req = httptest.NewRequest("PUT", "/settings", bytes.NewReader(settingsJSON))
	req = req.WithContext(userCtx)
	w = httptest.NewRecorder()
	r.ServeHTTP(w, req)

	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(w.Header().Get("Content-Type"), qt.Equals, "application/json")

	var updatedSettings models.SettingsObject
	err = json.Unmarshal(w.Body.Bytes(), &updatedSettings)
	c.Assert(err, qt.IsNil)
	c.Assert(updatedSettings.Theme, qt.DeepEquals, testSettings.Theme)
	c.Assert(updatedSettings.ShowDebugInfo, qt.DeepEquals, testSettings.ShowDebugInfo)

	// Test GET /settings after PUT
	req = httptest.NewRequest("GET", "/settings", nil)
	req = req.WithContext(userCtx)
	w = httptest.NewRecorder()
	r.ServeHTTP(w, req)

	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(w.Header().Get("Content-Type"), qt.Equals, "application/json")

	var retrievedSettings models.SettingsObject
	err = json.Unmarshal(w.Body.Bytes(), &retrievedSettings)
	c.Assert(err, qt.IsNil)
	c.Assert(retrievedSettings.Theme, qt.DeepEquals, testSettings.Theme)
	c.Assert(retrievedSettings.ShowDebugInfo, qt.DeepEquals, testSettings.ShowDebugInfo)

	// Test PATCH /settings/{field}
	newTheme := "light"
	themeJSON, err := json.Marshal(newTheme)
	c.Assert(err, qt.IsNil)

	req = httptest.NewRequest("PATCH", "/settings/uiconfig.theme", bytes.NewReader(themeJSON))
	req = req.WithContext(userCtx)
	w = httptest.NewRecorder()
	r.ServeHTTP(w, req)

	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(w.Header().Get("Content-Type"), qt.Equals, "application/json")

	var patchedSettings models.SettingsObject
	err = json.Unmarshal(w.Body.Bytes(), &patchedSettings)
	c.Assert(err, qt.IsNil)
	c.Assert(*patchedSettings.Theme, qt.Equals, newTheme)
	c.Assert(*patchedSettings.ShowDebugInfo, qt.Equals, showDebugInfo)

	// Test GET /settings after PATCH
	req = httptest.NewRequest("GET", "/settings", nil)
	req = req.WithContext(userCtx)
	w = httptest.NewRecorder()
	r.ServeHTTP(w, req)

	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(w.Header().Get("Content-Type"), qt.Equals, "application/json")

	var finalSettings models.SettingsObject
	err = json.Unmarshal(w.Body.Bytes(), &finalSettings)
	c.Assert(err, qt.IsNil)
	c.Assert(*finalSettings.Theme, qt.Equals, newTheme)
	c.Assert(*finalSettings.ShowDebugInfo, qt.Equals, showDebugInfo)
}

// settingsServer serves the settings routes for one user with no stored
// settings and returns the decoded body of each 200 response.
func settingsServer(c *qt.C) func(method, path, body string) map[string]any {
	r := chi.NewRouter()
	r.Use(apiserver.RegistrySetMiddleware(memory.NewFactorySet()))
	r.Route("/settings", apiserver.Settings())
	ctx := appctx.WithUser(context.Background(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			TenantID: "test-tenant-id",
			EntityID: models.EntityID{ID: "test-user-id"},
		},
	})
	return func(method, path, body string) map[string]any {
		c.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		w := httptest.NewRecorder()
		r.ServeHTTP(w, req)
		c.Assert(w.Code, qt.Equals, http.StatusOK, qt.Commentf("body: %s", w.Body.String()))
		var got map[string]any
		c.Assert(json.Unmarshal(w.Body.Bytes(), &got), qt.IsNil)
		return got
	}
}

// A user who never touched a notification toggle gets the value the senders
// apply, so Preferences shows what the server does: the weekly digest and
// push are off, everything else is on (#3359).
func TestSettingsAPI_ReturnsNotificationDefaults(t *testing.T) {
	c := qt.New(t)
	serve := settingsServer(c)

	got := serve(http.MethodGet, "/settings", "")

	c.Assert(got["notificationsWeeklyDigest"], qt.IsFalse)
	c.Assert(got["notificationsChannelPush"], qt.IsFalse)
	c.Assert(got["notificationsWarrantyExpiry"], qt.IsTrue)
	c.Assert(got["notificationsMaintenanceReminder"], qt.IsTrue)
	c.Assert(got["notificationsPriceDrop"], qt.IsTrue)
	c.Assert(got["notificationsLoanReminder"], qt.IsTrue)
	c.Assert(got["notificationsItemReminder"], qt.IsTrue)
	c.Assert(got["notificationsChannelEmail"], qt.IsTrue)
}

func TestSettingsAPI_StoredNotificationToggleWinsOverDefault(t *testing.T) {
	c := qt.New(t)
	serve := settingsServer(c)

	patched := serve(http.MethodPatch, "/settings/notifications.weekly_digest", "true")
	c.Assert(patched["notificationsWeeklyDigest"], qt.IsTrue)
	c.Assert(patched["notificationsChannelPush"], qt.IsFalse)

	got := serve(http.MethodGet, "/settings", "")
	c.Assert(got["notificationsWeeklyDigest"], qt.IsTrue)
}
