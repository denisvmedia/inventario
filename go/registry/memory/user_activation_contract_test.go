package memory_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/registry/registrytest"
)

func TestUserActivationContract_Memory(t *testing.T) {
	registrytest.RunUserActivationContract(t, func(t *testing.T) registrytest.UserActivationEnv {
		c := qt.New(t)
		ctx := context.Background()
		fs := memory.NewFactorySet()
		tenants := make([]string, 0, 2)
		for _, slug := range []string{"activation-a", "activation-b"} {
			tenant, err := fs.TenantRegistry.Create(ctx, models.Tenant{Name: slug, Slug: slug, Status: models.TenantStatusActive})
			c.Assert(err, qt.IsNil)
			tenants = append(tenants, tenant.ID)
		}
		return registrytest.UserActivationEnv{
			Ctx:     ctx,
			Users:   fs.UserRegistry,
			Mover:   fs.UserTenantMover,
			TenantA: tenants[0],
			TenantB: tenants[1],
		}
	})
}
