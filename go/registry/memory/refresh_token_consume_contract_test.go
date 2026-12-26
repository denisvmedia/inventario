package memory_test

import (
	"context"
	"testing"

	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/registry/registrytest"
)

func TestRefreshTokenConsumeContract_Memory(t *testing.T) {
	registrytest.RunRefreshTokenConsumeContract(t, newRefreshTokenEnv)
}

func TestRefreshTokenRevocationContract_Memory(t *testing.T) {
	registrytest.RunRefreshTokenRevocationContract(t, newRefreshTokenEnv)
}

func newRefreshTokenEnv(*testing.T) registrytest.RefreshTokenConsumeEnv {
	return registrytest.RefreshTokenConsumeEnv{
		Ctx:              context.Background(),
		Tokens:           memory.NewRefreshTokenRegistry(),
		BackofficeTokens: memory.NewBackofficeRefreshTokenRegistry(),
		TenantID:         "tenant-1",
		UserID:           "user-1",
		OtherUserID:      "user-2",
		OperatorID:       "operator-1",
		OtherOperatorID:  "operator-2",
	}
}
