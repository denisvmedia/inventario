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
// the token exchanged and leaves it so. Only a call that ends every session
// of the user marks it as ended. Both keep the time of the exchange. The
// exchange is an UPDATE that sets revoked_at alone: a server that does not
// know session_ended writes the same, and its row counts as exchanged too.
func TestRefreshTokenRevocation_FindsATokenExchangedWhileItWaited(t *testing.T) {
	testCases := []struct {
		name string
		// all is true for a call that ends every session of the user.
		all bool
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
			all:  true,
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
			all:  true,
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
			var exchangedAt time.Time
			err = tx.GetContext(context.Background(), &exchangedAt,
				`UPDATE `+token.table+` SET revoked_at = now() - interval '1 hour' WHERE id = $1 RETURNING revoked_at`, token.id)
			c.Assert(err, qt.IsNil)
			ended := make(chan error, 1)
			go func() { ended <- token.end(context.Background()) }()
			waitForLockWaiters(c, dbx, 1, ended)
			c.Assert(tx.Commit(), qt.IsNil)

			c.Assert(<-ended, qt.IsNil)
			revokedAt, sessionEnded, err := token.read(context.Background())
			c.Assert(err, qt.IsNil)
			c.Assert(revokedAt, qt.IsNotNil)
			c.Assert(*revokedAt, qt.Equals, exchangedAt)
			c.Assert(sessionEnded, qt.Equals, tc.all)
		})
	}
}

type exchangedToken struct {
	table, id string
	end       func(ctx context.Context) error
	read      func(ctx context.Context) (revokedAt *time.Time, sessionEnded bool, err error)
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
		read: func(ctx context.Context) (*time.Time, bool, error) {
			got, err := r.GetByTokenHash(ctx, hash)
			if err != nil {
				return nil, false, err
			}
			return got.RevokedAt, got.SessionEnded, nil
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
		read: func(ctx context.Context) (*time.Time, bool, error) {
			got, err := r.GetByHash(ctx, hash)
			if err != nil {
				return nil, false, err
			}
			return got.RevokedAt, got.SessionEnded, nil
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
