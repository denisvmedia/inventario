package postgres_test

import (
	"context"
	"encoding/json"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

func newRegistryTestTenant(name, slug string) models.Tenant {
	return models.Tenant{
		Name:   name,
		Slug:   slug,
		Status: models.TenantStatusActive,
	}
}

func TestTenantRegistry_Create_RefusesATakenSlug(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := context.Background()

	_, err := registrySet.TenantRegistry.Create(ctx, newRegistryTestTenant("Acme", "acme-registry"))
	c.Assert(err, qt.IsNil)

	_, err = registrySet.TenantRegistry.Create(ctx, newRegistryTestTenant("Acme again", "acme-registry"))
	c.Assert(err, qt.ErrorIs, registry.ErrSlugAlreadyExists)
}

func TestTenantRegistry_Update_RefusesAnotherTenantsSlug(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := context.Background()

	_, err := registrySet.TenantRegistry.Create(ctx, newRegistryTestTenant("Acme", "acme-registry"))
	c.Assert(err, qt.IsNil)
	globex, err := registrySet.TenantRegistry.Create(ctx, newRegistryTestTenant("Globex", "globex-registry"))
	c.Assert(err, qt.IsNil)

	taken := *globex
	taken.Slug = "acme-registry"
	_, err = registrySet.TenantRegistry.Update(ctx, taken)
	c.Assert(err, qt.ErrorIs, registry.ErrSlugAlreadyExists)

	stored, err := registrySet.TenantRegistry.Get(ctx, globex.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(stored.Slug, qt.Equals, "globex-registry")
}

func TestTenantRegistry_Update_KeepsItsOwnSlug(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := context.Background()

	globex, err := registrySet.TenantRegistry.Create(ctx, newRegistryTestTenant("Globex", "globex-registry"))
	c.Assert(err, qt.IsNil)

	renamed := *globex
	renamed.Name = "Globex Corporation"
	updated, err := registrySet.TenantRegistry.Update(ctx, renamed)
	c.Assert(err, qt.IsNil)
	c.Assert(updated.Name, qt.Equals, "Globex Corporation")
	c.Assert(updated.Slug, qt.Equals, "globex-registry")
}

func newRegistryTestTenantWithDomain(name, slug, domain string) models.Tenant {
	tenant := newRegistryTestTenant(name, slug)
	tenant.Domain = new(domain)
	return tenant
}

// The service checks a domain before it writes, so these writes reach the
// registry only when two of them race past that check. The unique index then
// refuses the second, and the registry names the conflict.
func TestTenantRegistry_Create_RefusesATakenDomain(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := context.Background()

	_, err := registrySet.TenantRegistry.Create(ctx, newRegistryTestTenantWithDomain("Acme", "acme-registry", "acme-registry.example"))
	c.Assert(err, qt.IsNil)

	_, err = registrySet.TenantRegistry.Create(ctx, newRegistryTestTenantWithDomain("Acme again", "acme-again-registry", "acme-registry.example"))
	c.Assert(err, qt.ErrorIs, registry.ErrDomainAlreadyExists)
}

func TestTenantRegistry_Update_RefusesAnotherTenantsDomain(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := context.Background()

	_, err := registrySet.TenantRegistry.Create(ctx, newRegistryTestTenantWithDomain("Acme", "acme-registry", "acme-registry.example"))
	c.Assert(err, qt.IsNil)
	globex, err := registrySet.TenantRegistry.Create(ctx, newRegistryTestTenantWithDomain("Globex", "globex-registry", "globex-registry.example"))
	c.Assert(err, qt.IsNil)

	taken := *globex
	taken.Domain = new("acme-registry.example")
	_, err = registrySet.TenantRegistry.Update(ctx, taken)
	c.Assert(err, qt.ErrorIs, registry.ErrDomainAlreadyExists)

	stored, err := registrySet.TenantRegistry.Get(ctx, globex.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(*stored.Domain, qt.Equals, "globex-registry.example")
}

func TestTenantRegistry_LetsTenantsWithoutADomainThrough(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	c := qt.New(t)
	ctx := context.Background()

	_, err := registrySet.TenantRegistry.Create(ctx, newRegistryTestTenant("Acme", "acme-registry"))
	c.Assert(err, qt.IsNil)
	globex, err := registrySet.TenantRegistry.Create(ctx, newRegistryTestTenant("Globex", "globex-registry"))
	c.Assert(err, qt.IsNil)

	renamed := *globex
	renamed.Name = "Globex Corporation"
	_, err = registrySet.TenantRegistry.Update(ctx, renamed)
	c.Assert(err, qt.IsNil)
}

// SetSettingsKey writes one settings key and leaves the others, and every
// other column, as they are (#3169).
func TestTenantRegistry_SetSettingsKey(t *testing.T) {
	registrySet, cleanup := setupTestRegistrySet(t)
	defer cleanup()
	c := qt.New(t)
	ctx := context.Background()

	tenant := newRegistryTestTenant("Acme", "acme-settings")
	tenant.Settings = models.TenantSettings{"theme": "dark"}
	created, err := registrySet.TenantRegistry.Create(ctx, tenant)
	c.Assert(err, qt.IsNil)

	err = registrySet.TenantRegistry.SetSettingsKey(ctx, created.ID, "ai_vision", json.RawMessage(`{"revision":1,"providers":[{"id":"p1"}]}`), nil)
	c.Assert(err, qt.IsNil)
	stored, err := registrySet.TenantRegistry.Get(ctx, created.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(stored.Settings["theme"], qt.Equals, "dark")
	c.Assert(stored.Settings["ai_vision"], qt.DeepEquals, map[string]any{"revision": float64(1), "providers": []any{map[string]any{"id": "p1"}}})

	// A write that expects another revision is refused and changes nothing.
	stale := 0
	err = registrySet.TenantRegistry.SetSettingsKey(ctx, created.ID, "ai_vision", json.RawMessage(`{"revision":1,"providers":[]}`), &stale)
	c.Assert(err, qt.ErrorIs, registry.ErrSettingsConflict)
	current := 1
	err = registrySet.TenantRegistry.SetSettingsKey(ctx, created.ID, "ai_vision", json.RawMessage(`{"revision":2,"providers":[]}`), &current)
	c.Assert(err, qt.IsNil)
	stored, err = registrySet.TenantRegistry.Get(ctx, created.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(stored.Settings["ai_vision"], qt.DeepEquals, map[string]any{"revision": float64(2), "providers": []any{}})
	c.Assert(stored.Status, qt.Equals, models.TenantStatusActive)
	c.Assert(stored.Settings["theme"], qt.Equals, "dark")
	c.Assert(stored.Status, qt.Equals, models.TenantStatusActive)

	err = registrySet.TenantRegistry.SetSettingsKey(ctx, created.ID, "ai_vision", nil, nil)
	c.Assert(err, qt.IsNil)
	stored, err = registrySet.TenantRegistry.Get(ctx, created.ID)
	c.Assert(err, qt.IsNil)
	_, has := stored.Settings["ai_vision"]
	c.Assert(has, qt.IsFalse)
	c.Assert(stored.Settings["theme"], qt.Equals, "dark")

	err = registrySet.TenantRegistry.SetSettingsKey(ctx, "00000000-0000-0000-0000-000000000000", "ai_vision", nil, nil)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
}
