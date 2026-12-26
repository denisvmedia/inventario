package postgres_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/google/uuid"

	"go.5x5.cz/inventario/registry/registrytest"
)

func TestRefreshTokenConsumeContract_Postgres(t *testing.T) {
	registrytest.RunRefreshTokenConsumeContract(t, newRefreshTokenEnv)
}

func TestRefreshTokenRevocationContract_Postgres(t *testing.T) {
	registrytest.RunRefreshTokenRevocationContract(t, newRefreshTokenEnv)
}

func newRefreshTokenEnv(t *testing.T) registrytest.RefreshTokenConsumeEnv {
	t.Helper()
	c := qt.New(t)
	set, cleanup := setupTestRegistrySet(t)
	t.Cleanup(cleanup)
	user := getTestUser(c, set)
	fs := testFactorySet(t)
	ctx := context.Background()
	other := mustCreateUser(c, ctx, fs, user.TenantID, "consume-"+uuid.NewString()+"@example.com")
	operators := make([]string, 0, 2)
	for range 2 {
		operator, err := fs.BackofficeUserRegistry.Create(ctx, newTestBackofficeUser("consume-"+uuid.NewString()+"@example.com"))
		c.Assert(err, qt.IsNil)
		operators = append(operators, operator.ID)
	}
	return registrytest.RefreshTokenConsumeEnv{
		Ctx:              ctx,
		Tokens:           fs.CreateServiceRegistrySet().RefreshTokenRegistry,
		BackofficeTokens: fs.BackofficeRefreshTokenRegistry,
		TenantID:         user.TenantID,
		UserID:           user.ID,
		OtherUserID:      other.ID,
		OperatorID:       operators[0],
		OtherOperatorID:  operators[1],
	}
}
