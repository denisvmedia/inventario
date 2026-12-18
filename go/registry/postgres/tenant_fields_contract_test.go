package postgres_test

import (
	"context"
	"testing"

	"go.5x5.cz/inventario/registry/registrytest"
)

func TestTenantFieldsContract_Postgres(t *testing.T) {
	registrytest.RunTenantFieldsContract(t, func(t *testing.T) registrytest.TenantFieldsEnv {
		_, cleanup := setupTestRegistrySet(t)
		t.Cleanup(cleanup)
		return registrytest.TenantFieldsEnv{
			Ctx:     context.Background(),
			Tenants: testFactorySet(t).TenantRegistry,
		}
	})
}
