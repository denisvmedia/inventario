package memory_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/registry/registrytest"
)

func TestUserFieldsContract_Memory(t *testing.T) {
	registrytest.RunUserFieldsContract(t, func(t *testing.T) registrytest.UserFieldsEnv {
		c := qt.New(t)
		ctx := context.Background()
		fs := memory.NewFactorySet()
		tenants := make([]string, 0, 2)
		for _, slug := range []string{"user-fields-a", "user-fields-b"} {
			tenant, err := fs.TenantRegistry.Create(ctx, models.Tenant{Name: slug, Slug: slug, Status: models.TenantStatusActive})
			c.Assert(err, qt.IsNil)
			tenants = append(tenants, tenant.ID)
		}
		group, err := fs.LocationGroupRegistry.Create(ctx, models.LocationGroup{
			TenantAwareEntityID: models.TenantAwareEntityID{TenantID: tenants[0]},
			Name:                "Home",
			Slug:                "home",
			Status:              models.LocationGroupStatusActive,
			CreatedBy:           "creator",
			GroupCurrency:       "USD",
		})
		c.Assert(err, qt.IsNil)
		return registrytest.UserFieldsEnv{
			Ctx:     ctx,
			Users:   fs.UserRegistry,
			Mover:   fs.UserTenantMover,
			TenantA: tenants[0],
			TenantB: tenants[1],
			GroupID: group.ID,
		}
	})
}
