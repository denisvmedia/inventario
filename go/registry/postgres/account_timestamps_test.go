package postgres_test

import (
	"testing"

	"go.5x5.cz/inventario/registry/registrytest"
)

func TestAccountTimestampContract_Postgres(t *testing.T) {
	registrytest.RunAccountTimestampContract(t, func(t *testing.T) registrytest.AccountTimestampEnv {
		registrySet, cleanup := setupTestRegistrySet(t)
		t.Cleanup(cleanup)
		return registrytest.AccountTimestampEnv{
			Ctx:     t.Context(),
			Tenants: registrySet.TenantRegistry,
			Users:   registrySet.UserRegistry,
		}
	})
}
