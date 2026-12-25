package postgres_test

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres"
)

// An end of a session that waits for a running exchange of its token finds
// the token exchanged and leaves it so. The exchange is an UPDATE that sets
// revoked_at alone: a server that does not know session_ended writes the
// same, and its row counts as exchanged too.
func TestRefreshTokenRevocation_LeavesATokenExchangedWhileItWaited(t *testing.T) {
	testCases := []struct {
		name string
		// setup stores a live token.
		setup func(t *testing.T, set *registry.Set, fs *registry.FactorySet) exchangedToken
	}{
		{
			name: "RevokeByID",
			setup: func(t *testing.T, set *registry.Set, fs *registry.FactorySet) exchangedToken {
				return tenantExchangedToken(t, set, fs, func(ctx context.Context, r registry.RefreshTokenRegistry, token *models.RefreshToken) error {
					return r.RevokeByID(ctx, token.UserID, token.ID)
				})
			},
		},
		{
			name: "RevokeByUserID",
			setup: func(t *testing.T, set *registry.Set, fs *registry.FactorySet) exchangedToken {
				return tenantExchangedToken(t, set, fs, func(ctx context.Context, r registry.RefreshTokenRegistry, token *models.RefreshToken) error {
					return r.RevokeByUserID(ctx, token.UserID)
				})
			},
		},
		{
			name: "RevokeAllExceptID",
			setup: func(t *testing.T, set *registry.Set, fs *registry.FactorySet) exchangedToken {
				return tenantExchangedToken(t, set, fs, func(ctx context.Context, r registry.RefreshTokenRegistry, token *models.RefreshToken) error {
					return r.RevokeAllExceptID(ctx, token.UserID, "another-token")
				})
			},
		},
		{
			name: "Revoke",
			setup: func(t *testing.T, set *registry.Set, fs *registry.FactorySet) exchangedToken {
				return backofficeExchangedToken(t, set, fs, func(ctx context.Context, r registry.BackofficeRefreshTokenRegistry, token *models.BackofficeRefreshToken) error {
					return r.Revoke(ctx, token.BackofficeUserID, token.ID)
				})
			},
		},
		{
			name: "RevokeByBackofficeUserID",
			setup: func(t *testing.T, set *registry.Set, fs *registry.FactorySet) exchangedToken {
				return backofficeExchangedToken(t, set, fs, func(ctx context.Context, r registry.BackofficeRefreshTokenRegistry, token *models.BackofficeRefreshToken) error {
					return r.RevokeByBackofficeUserID(ctx, token.BackofficeUserID)
				})
			},
		},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			set, _ := setupTestRegistrySet(t)
			pool, err := getOrCreatePool(skipIfNoPostgreSQL(t))
			c.Assert(err, qt.IsNil)
			dbx := sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx")
			token := tc.setup(t, set, postgres.NewFactorySet(dbx))

			tx, err := dbx.BeginTxx(context.Background(), nil)
			c.Assert(err, qt.IsNil)
			c.Cleanup(func() { _ = tx.Rollback() })
			_, err = tx.ExecContext(context.Background(), `UPDATE `+token.table+` SET revoked_at = now() WHERE id = $1`, token.id)
			c.Assert(err, qt.IsNil)
			ended := make(chan error, 1)
			go func() { ended <- token.end(context.Background()) }()
			waitForLockWaiters(c, dbx, 1, ended)
			c.Assert(tx.Commit(), qt.IsNil)

			c.Assert(<-ended, qt.IsNil)
			exchanged, err := token.isExchanged(context.Background())
			c.Assert(err, qt.IsNil)
			c.Assert(exchanged, qt.IsTrue)
		})
	}
}

type exchangedToken struct {
	table, id   string
	end         func(ctx context.Context) error
	isExchanged func(ctx context.Context) (bool, error)
}

func tenantExchangedToken(
	t *testing.T, set *registry.Set, fs *registry.FactorySet,
	end func(ctx context.Context, r registry.RefreshTokenRegistry, token *models.RefreshToken) error,
) exchangedToken {
	t.Helper()
	c := qt.New(t)
	r := fs.CreateServiceRegistrySet().RefreshTokenRegistry
	user := getTestUser(c, set)
	_, hash, err := models.GenerateRefreshToken()
	c.Assert(err, qt.IsNil)
	token, err := r.Create(context.Background(), newTestRefreshToken(user, hash))
	c.Assert(err, qt.IsNil)
	return exchangedToken{
		table: "refresh_tokens",
		id:    token.ID,
		end:   func(ctx context.Context) error { return end(ctx, r, token) },
		isExchanged: func(ctx context.Context) (bool, error) {
			got, err := r.GetByTokenHash(ctx, hash)
			if err != nil {
				return false, err
			}
			return got.IsExchanged(), nil
		},
	}
}

func backofficeExchangedToken(
	t *testing.T, set *registry.Set, fs *registry.FactorySet,
	end func(ctx context.Context, r registry.BackofficeRefreshTokenRegistry, token *models.BackofficeRefreshToken) error,
) exchangedToken {
	t.Helper()
	c := qt.New(t)
	r := fs.BackofficeRefreshTokenRegistry
	adminID := createBackofficeUserForRefreshTest(t, set, "exchange-race@example.com")
	_, hash, err := models.GenerateRefreshToken()
	c.Assert(err, qt.IsNil)
	token, err := r.Create(context.Background(), newTestBackofficeRefreshToken(adminID, hash))
	c.Assert(err, qt.IsNil)
	return exchangedToken{
		table: "backoffice_refresh_tokens",
		id:    token.ID,
		end:   func(ctx context.Context) error { return end(ctx, r, token) },
		isExchanged: func(ctx context.Context) (bool, error) {
			got, err := r.GetByHash(ctx, hash)
			if err != nil {
				return false, err
			}
			return got.IsExchanged(), nil
		},
	}
}

func newTestRefreshToken(user *models.User, hash string) models.RefreshToken {
	return models.RefreshToken{
		TenantUserAwareEntityID: models.TenantUserAwareEntityID{TenantID: user.TenantID, UserID: user.ID},
		TokenHash:               hash,
		ExpiresAt:               time.Now().Add(time.Hour),
	}
}
