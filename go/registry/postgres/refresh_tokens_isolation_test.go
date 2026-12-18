package postgres_test

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres"
)

// A revocation of a user's refresh tokens waits for the stores of the user's
// tokens that started before it, and must then revoke what they stored. That
// holds whatever default_transaction_isolation the server or the connection
// sets: under REPEATABLE READ a transaction keeps the snapshot of its first
// query, taken before the revocation waited, and would not see the stored
// token.
//
// The test runs on connections whose default is REPEATABLE READ. It holds a
// store part way, by locking the row of the user its foreign key checks,
// starts a revocation meanwhile, lets the store finish and checks that the
// revocation revoked the stored token.
func TestRefreshTokenRevocation_RevokesTokensStoredWhileItWaitedUnderRepeatableRead(t *testing.T) {
	testCases := []struct {
		name  string
		setup func(t *testing.T, set *registry.Set, fs *registry.FactorySet) userTokens
	}{
		{
			name: "RevokeByUserID",
			setup: func(t *testing.T, set *registry.Set, fs *registry.FactorySet) userTokens {
				r := fs.CreateServiceRegistrySet().RefreshTokenRegistry
				return tenantUserTokens(t, set, r, func(ctx context.Context, userID string) error {
					return r.RevokeByUserID(ctx, userID)
				})
			},
		},
		{
			name: "RevokeAllExceptID",
			setup: func(t *testing.T, set *registry.Set, fs *registry.FactorySet) userTokens {
				r := fs.CreateServiceRegistrySet().RefreshTokenRegistry
				return tenantUserTokens(t, set, r, func(ctx context.Context, userID string) error {
					return r.RevokeAllExceptID(ctx, userID, "")
				})
			},
		},
		{
			name: "RevokeByBackofficeUserID",
			setup: func(t *testing.T, set *registry.Set, fs *registry.FactorySet) userTokens {
				adminID := createBackofficeUserForRefreshTest(t, set, "isolation@example.com")
				r := fs.BackofficeRefreshTokenRegistry
				return userTokens{
					store: func(ctx context.Context, hash string) error {
						_, err := r.Create(ctx, newTestBackofficeRefreshToken(adminID, hash))
						return err
					},
					revoked: func(ctx context.Context, hash string) (bool, error) {
						token, err := r.GetByHash(ctx, hash)
						if err != nil {
							return false, err
						}
						return token.RevokedAt != nil, nil
					},
					revoke:    func(ctx context.Context) error { return r.RevokeByBackofficeUserID(ctx, adminID) },
					userTable: "backoffice_users",
					userID:    adminID,
				}
			},
		},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			set, _ := setupTestRegistrySet(t)
			dbx := repeatableReadDB(c, skipIfNoPostgreSQL(t))
			tokens := tc.setup(t, set, postgres.NewFactorySet(dbx))
			_, hash, err := models.GenerateRefreshToken()
			c.Assert(err, qt.IsNil)

			release := holdRowForUpdate(c, dbx, tokens.userTable, tokens.userID)
			stored := make(chan error, 1)
			go func() { stored <- tokens.store(context.Background(), hash) }()
			waitForLockWaiters(c, dbx, 1, stored)
			revoked := make(chan error, 1)
			go func() { revoked <- tokens.revoke(context.Background()) }()
			waitForLockWaiters(c, dbx, 2, stored, revoked)
			release()

			c.Assert(<-stored, qt.IsNil)
			c.Assert(<-revoked, qt.IsNil)
			isRevoked, err := tokens.revoked(context.Background(), hash)
			c.Assert(err, qt.IsNil)
			c.Assert(isRevoked, qt.IsTrue, qt.Commentf("the token stored before the revocation ran survived it"))
		})
	}
}

// userTokens stores, reads and revokes the refresh tokens of one user.
type userTokens struct {
	// store stores a token for the user, with the given hash.
	store func(ctx context.Context, hash string) error
	// revoked reports whether the token with the given hash is revoked.
	revoked func(ctx context.Context, hash string) (bool, error)
	// revoke revokes the user's tokens.
	revoke func(ctx context.Context) error
	// userTable and userID name the row the store's foreign key checks.
	userTable string
	userID    string
}

// tenantUserTokens returns the userTokens of the first seeded tenant user,
// revoked with revoke.
func tenantUserTokens(t *testing.T, set *registry.Set, r registry.RefreshTokenRegistry, revoke func(ctx context.Context, userID string) error) userTokens {
	t.Helper()
	user := getTestUser(qt.New(t), set)
	return userTokens{
		store: func(ctx context.Context, hash string) error {
			_, err := r.Create(ctx, models.RefreshToken{
				TenantUserAwareEntityID: models.TenantUserAwareEntityID{TenantID: user.TenantID, UserID: user.ID},
				TokenHash:               hash,
				ExpiresAt:               time.Now().Add(time.Hour),
			})
			return err
		},
		revoked: func(ctx context.Context, hash string) (bool, error) {
			token, err := r.GetByTokenHash(ctx, hash)
			if err != nil {
				return false, err
			}
			return token.RevokedAt != nil, nil
		},
		revoke:    func(ctx context.Context) error { return revoke(ctx, user.ID) },
		userTable: "users",
		userID:    user.ID,
	}
}

// repeatableReadDB opens connections to the test database at dsn whose
// transactions default to REPEATABLE READ.
func repeatableReadDB(c *qt.C, dsn string) *sqlx.DB {
	c.Helper()
	config, err := postgres.ParsePoolConfig(dsn)
	c.Assert(err, qt.IsNil)
	config.ConnConfig.RuntimeParams["default_transaction_isolation"] = "repeatable read"
	pool, err := pgxpool.NewWithConfig(context.Background(), config)
	c.Assert(err, qt.IsNil)
	c.Cleanup(pool.Close)
	return sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx")
}

// A consume that waits on the row lock of a revocation of the same token
// reports that it did not revoke it, whatever default_transaction_isolation
// says. Under REPEATABLE READ the UPDATE would fail with a serialization
// error instead, once the revocation commits.
func TestRefreshTokenConsume_WaitsForARevocationUnderRepeatableRead(t *testing.T) {
	testCases := []struct {
		name  string
		setup func(t *testing.T, set *registry.Set, fs *registry.FactorySet) (table, id string, consume func(ctx context.Context) (bool, error))
	}{
		{
			name: "ConsumeByID",
			setup: func(t *testing.T, set *registry.Set, fs *registry.FactorySet) (string, string, func(ctx context.Context) (bool, error)) {
				c := qt.New(t)
				user := getTestUser(c, set)
				r := fs.CreateServiceRegistrySet().RefreshTokenRegistry
				_, hash, err := models.GenerateRefreshToken()
				c.Assert(err, qt.IsNil)
				token, err := r.Create(context.Background(), models.RefreshToken{
					TenantUserAwareEntityID: models.TenantUserAwareEntityID{TenantID: user.TenantID, UserID: user.ID},
					TokenHash:               hash,
					ExpiresAt:               time.Now().Add(time.Hour),
				})
				c.Assert(err, qt.IsNil)
				return "refresh_tokens", token.ID, func(ctx context.Context) (bool, error) { return r.ConsumeByID(ctx, user.ID, token.ID) }
			},
		},
		{
			name: "Consume",
			setup: func(t *testing.T, set *registry.Set, fs *registry.FactorySet) (string, string, func(ctx context.Context) (bool, error)) {
				c := qt.New(t)
				adminID := createBackofficeUserForRefreshTest(t, set, "consume-isolation@example.com")
				r := fs.BackofficeRefreshTokenRegistry
				_, hash, err := models.GenerateRefreshToken()
				c.Assert(err, qt.IsNil)
				token, err := r.Create(context.Background(), newTestBackofficeRefreshToken(adminID, hash))
				c.Assert(err, qt.IsNil)
				return "backoffice_refresh_tokens", token.ID, func(ctx context.Context) (bool, error) { return r.Consume(ctx, adminID, token.ID) }
			},
		},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			set, _ := setupTestRegistrySet(t)
			dbx := repeatableReadDB(c, skipIfNoPostgreSQL(t))
			table, id, consume := tc.setup(t, set, postgres.NewFactorySet(dbx))

			tx, err := dbx.BeginTxx(context.Background(), nil)
			c.Assert(err, qt.IsNil)
			c.Cleanup(func() { _ = tx.Rollback() })
			_, err = tx.ExecContext(context.Background(), `UPDATE `+table+` SET revoked_at = now() WHERE id = $1`, id)
			c.Assert(err, qt.IsNil)

			type result struct {
				consumed bool
				err      error
			}
			results := make(chan result, 1)
			waited := make(chan error, 1)
			go func() {
				consumed, err := consume(context.Background())
				results <- result{consumed, err}
				waited <- err
			}()
			waitForLockWaiters(c, dbx, 1, waited)
			c.Assert(tx.Commit(), qt.IsNil)

			got := <-results
			c.Assert(got.err, qt.IsNil)
			c.Assert(got.consumed, qt.IsFalse)
		})
	}
}
