package postgres_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/registry/registrytest"
)

func TestUserFieldsContract_Postgres(t *testing.T) {
	registrytest.RunUserFieldsContract(t, func(t *testing.T) registrytest.UserFieldsEnv {
		c := qt.New(t)
		set, cleanup := setupTestRegistrySet(t)
		t.Cleanup(cleanup)
		admin := getTestUser(c, set)
		fs := testFactorySet(t)
		ctx := context.Background()
		return registrytest.UserFieldsEnv{
			Ctx:     ctx,
			Users:   fs.UserRegistry,
			Mover:   fs.UserTenantMover,
			TenantA: admin.TenantID,
			TenantB: mustCreateTenant(c, ctx, fs, "user-fields-b"),
			GroupID: mustCreateActiveGroup(c, ctx, fs, admin.TenantID, admin.ID),
		}
	})
}
