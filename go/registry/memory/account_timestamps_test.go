package memory_test

import (
	"testing"

	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/registry/registrytest"
)

func TestAccountTimestampContract_Memory(t *testing.T) {
	registrytest.RunAccountTimestampContract(t, func(t *testing.T) registrytest.AccountTimestampEnv {
		fs := memory.NewFactorySet()
		return registrytest.AccountTimestampEnv{
			Ctx:     t.Context(),
			Tenants: fs.TenantRegistry,
			Users:   fs.UserRegistry,
		}
	})
}
