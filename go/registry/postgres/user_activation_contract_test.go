package postgres_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/registry/registrytest"
)

func TestUserActivationContract_Postgres(t *testing.T) {
	registrytest.RunUserActivationContract(t, func(t *testing.T) registrytest.UserActivationEnv {
		c := qt.New(t)
		set, cleanup := setupTestRegistrySet(t)
		t.Cleanup(cleanup)
		admin := getTestUser(c, set)
		fs := testFactorySet(t)
		ctx := context.Background()
		return registrytest.UserActivationEnv{
			Ctx:     ctx,
			Users:   fs.UserRegistry,
			Mover:   fs.UserTenantMover,
			TenantA: admin.TenantID,
			TenantB: mustCreateTenant(c, ctx, fs, "activation-b"),
		}
	})
}
