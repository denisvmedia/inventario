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

// A refresh stores the token it rotates to and then reads the token it
// rotates from, to see whether the session was ended meanwhile. That holds
// only when a revocation and a store do not overlap: a token stored while a
// revocation runs is either revoked by it, or stored after it committed, so
// the read that follows the store sees the other token revoked.
//
// The test stops a revocation part way by holding a lock on one of the
// user's tokens, stores a token meanwhile, and lets the revocation finish.
func TestRefreshTokenRegistryPostgres_RevocationAndStoreDoNotOverlap(t *testing.T) {
	testCases := []struct {
		name   string
		revoke func(r registry.RefreshTokenRegistry, userID, keepID string) error
	}{
		{
			name: "RevokeByUserID",
			revoke: func(r registry.RefreshTokenRegistry, userID, _ string) error {
				return r.RevokeByUserID(context.Background(), userID)
			},
		},
		{
			name: "RevokeAllExceptID",
			revoke: func(r registry.RefreshTokenRegistry, userID, keepID string) error {
				return r.RevokeAllExceptID(context.Background(), userID, keepID)
			},
		},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			set, _ := setupTestRegistrySet(t)
			user := getTestUser(c, set)
			pool, err := getOrCreatePool(skipIfNoPostgreSQL(t))
			c.Assert(err, qt.IsNil)
			dbx := sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx")
			r := postgres.NewFactorySet(dbx).CreateServiceRegistrySet().RefreshTokenRegistry

			store := func() *models.RefreshToken {
				c.Helper()
				_, hash, err := models.GenerateRefreshToken()
				c.Assert(err, qt.IsNil)
				token, err := r.Create(context.Background(), models.RefreshToken{
					TenantUserAwareEntityID: models.TenantUserAwareEntityID{TenantID: user.TenantID, UserID: user.ID},
					TokenHash:               hash,
					ExpiresAt:               time.Now().Add(time.Hour),
				})
				c.Assert(err, qt.IsNil)
				return token
			}
			kept := store()
			rotatedFrom := store()
			held := store()

			release := holdRowForUpdate(c, dbx, "refresh_tokens", held.ID)
			revoked := make(chan error, 1)
			go func() { revoked <- tc.revoke(r, user.ID, kept.ID) }()
			waitForLockWaiters(c, dbx, 1, revoked)

			type stored struct {
				token *models.RefreshToken
				// sawRevoked: the read of rotatedFrom that follows the store
				// found it revoked.
				sawRevoked bool
				err        error
			}
			storeDone := make(chan stored, 1)
			go func() {
				_, hash, err := models.GenerateRefreshToken()
				if err != nil {
					storeDone <- stored{err: err}
					return
				}
				token, err := r.Create(context.Background(), models.RefreshToken{
					TenantUserAwareEntityID: models.TenantUserAwareEntityID{TenantID: user.TenantID, UserID: user.ID},
					TokenHash:               hash,
					ExpiresAt:               time.Now().Add(time.Hour),
				})
				if err != nil {
					storeDone <- stored{err: err}
					return
				}
				current, err := r.GetByTokenHash(context.Background(), rotatedFrom.TokenHash)
				if err != nil {
					storeDone <- stored{err: err}
					return
				}
				storeDone <- stored{token: token, sawRevoked: current.RevokedAt != nil}
			}()

			// Let the store run to its end, or until it waits for the
			// revocation.
			var result *stored
			deadline := time.Now().Add(20 * time.Second)
			for result == nil && lockWaiters(c, dbx) < 2 {
				select {
				case got := <-storeDone:
					result = &got
				case <-time.After(10 * time.Millisecond):
				}
				if time.Now().After(deadline) {
					c.Fatal("the store neither ended nor waited")
				}
			}
			release()
			c.Assert(<-revoked, qt.IsNil)
			if result == nil {
				got := <-storeDone
				result = &got
			}
			c.Assert(result.err, qt.IsNil)

			stillValid, err := r.GetByTokenHash(context.Background(), result.token.TokenHash)
			c.Assert(err, qt.IsNil)
			c.Assert(result.sawRevoked || stillValid.RevokedAt != nil, qt.IsTrue,
				qt.Commentf("the token stored during the revocation survived it, and the read after the store saw no revocation"))
		})
	}
}

// lockWaiters counts the sessions of the test database that wait on a lock.
func lockWaiters(c *qt.C, dbx *sqlx.DB) int {
	c.Helper()
	var waiting int
	c.Assert(dbx.GetContext(context.Background(), &waiting,
		`SELECT COUNT(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'`), qt.IsNil)
	return waiting
}
