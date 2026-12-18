package mfa_test

import (
	"bytes"
	"context"
	"testing"
	"time"

	"github.com/alicebob/miniredis/v2"
	qt "github.com/frankban/quicktest"
	"github.com/redis/go-redis/v9"

	"go.5x5.cz/inventario/cmd/inventario/backoffice/mfa"
	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/cmd/inventario/shared/tokenblacklist"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
	"go.5x5.cz/inventario/services/backoffice"
)

// The tests in this file run the commands that change a back-office user's
// second factor, and check that they end the user's back-office sessions:
// the refresh tokens are revoked and the user is stamped in the server's
// blacklist in Redis.

const (
	testDSN       = "postgres://test"
	operatorEmail = "ops@example.com"
	jwtSecret     = "0123456789abcdef0123456789abcdef"
)

// setupMemoryAsPostgres registers the in-memory registry under the
// `postgres` scheme, as the bootstrap command's tests do, and returns the
// factory set the commands use.
func setupMemoryAsPostgres(c *qt.C) *registry.FactorySet {
	c.Helper()
	newFn, _ := memory.NewMemoryRegistrySet()
	fs, err := newFn(registry.Config(testDSN))
	c.Assert(err, qt.IsNil)
	registry.Register("postgres", func(registry.Config) (*registry.FactorySet, error) { return fs, nil })
	c.Cleanup(func() { registry.Unregister("postgres") })
	return fs
}

// seedEnrolledOperator creates the operator with an enabled enrollment and
// one live back-office session, and returns the operator id and the hash of
// the session's refresh token.
func seedEnrolledOperator(c *qt.C, fs *registry.FactorySet) (id, tokenHash string) {
	c.Helper()
	ctx := context.Background()
	svc, err := backoffice.NewService(&shared.DatabaseConfig{DBDSN: testDSN})
	c.Assert(err, qt.IsNil)
	defer func() { _ = svc.Close() }()
	result, err := svc.Bootstrap(ctx, backoffice.BootstrapRequest{Email: operatorEmail, Name: "Operator", Force: true})
	c.Assert(err, qt.IsNil)
	mfaSvc, err := services.NewMFAService([]byte(jwtSecret))
	c.Assert(err, qt.IsNil)
	_, err = svc.SetupMFA(ctx, mfaSvc, backoffice.MFASetupRequest{Email: operatorEmail})
	c.Assert(err, qt.IsNil)

	_, tokenHash, err = models.GenerateRefreshToken()
	c.Assert(err, qt.IsNil)
	_, err = fs.BackofficeRefreshTokenRegistry.Create(ctx, models.BackofficeRefreshToken{
		BackofficeUserID: result.User.ID,
		TokenHash:        tokenHash,
		ExpiresAt:        time.Now().Add(time.Hour),
	})
	c.Assert(err, qt.IsNil)
	return result.User.ID, tokenHash
}

func run(c *qt.C, args ...string) (string, error) {
	c.Helper()
	cmd := mfa.New(&shared.DatabaseConfig{DBDSN: testDSN})
	var out bytes.Buffer
	cmd.SetOut(&out)
	cmd.SetErr(&out)
	cmd.SetArgs(args)
	err := cmd.Execute()
	return out.String(), err
}

func sessionRevoked(c *qt.C, fs *registry.FactorySet, tokenHash string) bool {
	c.Helper()
	token, err := fs.BackofficeRefreshTokenRegistry.GetByHash(context.Background(), tokenHash)
	c.Assert(err, qt.IsNil)
	return token.RevokedAt != nil
}

func stamped(c *qt.C, mr *miniredis.Miniredis, id string) bool {
	c.Helper()
	client := redis.NewClient(&redis.Options{Addr: mr.Addr()})
	defer func() { _ = client.Close() }()
	_, ok, err := services.NewRedisTokenBlacklister(client).UserBlacklistedSince(context.Background(), services.BackofficeBlacklistKey(id))
	c.Assert(err, qt.IsNil)
	return ok
}

func TestDisable_EndsTheUsersBackofficeSessions(t *testing.T) {
	c := qt.New(t)
	mr := miniredis.RunT(t)
	fs := setupMemoryAsPostgres(c)
	id, tokenHash := seedEnrolledOperator(c, fs)

	out, err := run(c, "disable", "--email", operatorEmail, "--confirm", "--token-blacklist-redis-url=redis://"+mr.Addr())

	c.Assert(err, qt.IsNil, qt.Commentf(out))
	c.Assert(sessionRevoked(c, fs, tokenHash), qt.IsTrue)
	c.Assert(stamped(c, mr, id), qt.IsTrue)
}

func TestSetup_ForcedEndsTheUsersBackofficeSessions(t *testing.T) {
	c := qt.New(t)
	mr := miniredis.RunT(t)
	fs := setupMemoryAsPostgres(c)
	id, tokenHash := seedEnrolledOperator(c, fs)

	out, err := run(c, "setup", "--email", operatorEmail, "--force", "--jwt-secret", jwtSecret, "--token-blacklist-redis-url=redis://"+mr.Addr())

	c.Assert(err, qt.IsNil, qt.Commentf(out))
	c.Assert(sessionRevoked(c, fs, tokenHash), qt.IsTrue)
	c.Assert(stamped(c, mr, id), qt.IsTrue)
}

// Without a blacklist to stamp, the command still revokes the sessions and
// says that the access tokens keep working until they expire.
func TestDisable_WithoutABlacklistRevokesTheSessions(t *testing.T) {
	c := qt.New(t)
	t.Setenv("INVENTARIO_RUN_TOKEN_BLACKLIST_REDIS_URL", "")
	fs := setupMemoryAsPostgres(c)
	_, tokenHash := seedEnrolledOperator(c, fs)

	out, err := run(c, "disable", "--email", operatorEmail, "--confirm")

	c.Assert(err, qt.IsNil, qt.Commentf(out))
	c.Assert(sessionRevoked(c, fs, tokenHash), qt.IsTrue)
	c.Assert(out, qt.Contains, "works until it expires")
}

// unreachableRedisURL names a Redis that refuses connections.
func unreachableRedisURL(t *testing.T) string {
	mr := miniredis.RunT(t)
	addr := mr.Addr()
	mr.Close()
	return "redis://" + addr
}

// With a blacklist that does not answer, the command still makes its change
// and revokes the sessions, warns, and fails saying the access tokens were
// not stamped.
func TestDisable_UnreachableBlacklistStillRevokesTheSessions(t *testing.T) {
	c := qt.New(t)
	fs := setupMemoryAsPostgres(c)
	id, tokenHash := seedEnrolledOperator(c, fs)

	out, err := run(c, "disable", "--email", operatorEmail, "--confirm", "--token-blacklist-redis-url="+unreachableRedisURL(t))

	c.Assert(err, qt.ErrorIs, tokenblacklist.ErrUnreachable)
	c.Assert(sessionRevoked(c, fs, tokenHash), qt.IsTrue)
	c.Assert(out, qt.Contains, "Warning: ")
	_, err = fs.BackofficeUserMFASecretRegistry.Get(context.Background(), id)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
}

func TestSetup_ForcedWithAnUnreachableBlacklistStillRevokesTheSessions(t *testing.T) {
	c := qt.New(t)
	fs := setupMemoryAsPostgres(c)
	_, tokenHash := seedEnrolledOperator(c, fs)

	out, err := run(c, "setup", "--email", operatorEmail, "--force", "--jwt-secret", jwtSecret, "--token-blacklist-redis-url="+unreachableRedisURL(t))

	c.Assert(err, qt.ErrorIs, tokenblacklist.ErrUnreachable)
	c.Assert(sessionRevoked(c, fs, tokenHash), qt.IsTrue)
	c.Assert(out, qt.Contains, "Warning: ")
	c.Assert(out, qt.Contains, "BACKUP CODES")
}
