package admin_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
	"go.5x5.cz/inventario/services/admin"
)

// A settings update writes the keys it names and leaves the others, the AI
// scan settings among them, as they are.

func newSettingsTenant(c *qt.C) (*admin.Service, string) {
	c.Helper()
	svc := admin.NewServiceWithFactorySet(memory.NewFactorySet())
	tenant, err := svc.CreateTenant(context.Background(), admin.TenantCreateRequest{
		Name: "Acme",
		Slug: "acme",
		Settings: map[string]any{
			services.AIVisionSettingsKey: map[string]any{"revision": float64(3), "enabled": true},
			"theme":                      "dark",
			"old":                        "value",
		},
	})
	c.Assert(err, qt.IsNil)
	return svc, tenant.ID
}

func TestService_UpdateTenant_SettingsWriteTheNamedKeys(t *testing.T) {
	c := qt.New(t)
	svc, tenantID := newSettingsTenant(c)

	updated, err := svc.UpdateTenant(context.Background(), tenantID, admin.TenantUpdateRequest{
		Settings: map[string]any{"theme": "light", "old": nil, "new": float64(1)},
	})

	c.Assert(err, qt.IsNil)
	c.Assert(map[string]any(updated.Settings), qt.DeepEquals, map[string]any{
		services.AIVisionSettingsKey: map[string]any{"revision": float64(3), "enabled": true},
		"theme":                      "light",
		"new":                        float64(1),
	})
}

func TestService_UpdateTenant_RefusesTheAIScanSettings(t *testing.T) {
	c := qt.New(t)
	svc, tenantID := newSettingsTenant(c)

	_, err := svc.UpdateTenant(context.Background(), tenantID, admin.TenantUpdateRequest{
		Name:     new("Renamed"),
		Settings: map[string]any{services.AIVisionSettingsKey: map[string]any{"enabled": false}, "theme": "light"},
	})

	c.Assert(err, qt.ErrorIs, admin.ErrTenantSettingsKeyManaged)
	stored, err := svc.GetTenant(context.Background(), tenantID)
	c.Assert(err, qt.IsNil)
	c.Assert(stored.Name, qt.Equals, "Acme")
	c.Assert(stored.Settings["theme"], qt.Equals, "dark")
}
