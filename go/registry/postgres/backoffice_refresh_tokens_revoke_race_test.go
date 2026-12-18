package postgres_test

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/postgres"
)

// A back-office refresh stores the token it rotates to and then reads the
// token it rotates from, to see whether the operator's sessions were ended
// meanwhile. That holds only when a revocation and a store do not overlap: a
// token stored while a revocation runs is either revoked by it, or stored
// after it committed, so the read that follows the store sees the other
// token revoked.
//
// The test stops a revocation part way by holding a lock on one of the
// operator's tokens, stores a token meanwhile, and lets the revocation
// finish.
func TestBackofficeRefreshTokenRegistryPostgres_RevocationAndStoreDoNotOverlap(t *testing.T) {
	c := qt.New(t)
	set, _ := setupTestRegistrySet(t)
	adminID := createBackofficeUserForRefreshTest(t, set, "overlap@example.com")
	pool, err := getOrCreatePool(skipIfNoPostgreSQL(t))
	c.Assert(err, qt.IsNil)
	dbx := sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx")
	r := postgres.NewFactorySet(dbx).BackofficeRefreshTokenRegistry

	store := func() *models.BackofficeRefreshToken {
		c.Helper()
		_, hash, err := models.GenerateRefreshToken()
		c.Assert(err, qt.IsNil)
		token, err := r.Create(context.Background(), newTestBackofficeRefreshToken(adminID, hash))
		c.Assert(err, qt.IsNil)
		return token
	}
	rotatedFrom := store()
	held := store()

	release := holdRowForUpdate(c, dbx, "backoffice_refresh_tokens", held.ID)
	revoked := make(chan error, 1)
	go func() { revoked <- r.RevokeByBackofficeUserID(context.Background(), adminID) }()
	waitForLockWaiters(c, dbx, 1, revoked)

	type stored struct {
		token *models.BackofficeRefreshToken
		// sawRevoked: the read of rotatedFrom that follows the store found
		// it revoked.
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
		token, err := r.Create(context.Background(), newTestBackofficeRefreshToken(adminID, hash))
		if err != nil {
			storeDone <- stored{err: err}
			return
		}
		current, err := r.GetByHash(context.Background(), rotatedFrom.TokenHash)
		if err != nil {
			storeDone <- stored{err: err}
			return
		}
		storeDone <- stored{token: token, sawRevoked: current.RevokedAt != nil}
	}()

	// Let the store run to its end, or until it waits for the revocation.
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

	stillValid, err := r.GetByHash(context.Background(), result.token.TokenHash)
	c.Assert(err, qt.IsNil)
	c.Assert(result.sawRevoked || stillValid.RevokedAt != nil, qt.IsTrue,
		qt.Commentf("the token stored during the revocation survived it, and the read after the store saw no revocation"))
}
