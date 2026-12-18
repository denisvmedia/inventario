package memory_test

import (
	"context"
	"testing"

	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/registry/registrytest"
)

func TestTenantFieldsContract_Memory(t *testing.T) {
	registrytest.RunTenantFieldsContract(t, func(*testing.T) registrytest.TenantFieldsEnv {
		return registrytest.TenantFieldsEnv{
			Ctx:     context.Background(),
			Tenants: memory.NewFactorySet().TenantRegistry,
		}
	})
}
