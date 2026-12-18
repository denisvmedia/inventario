package users_test

import (
	"bytes"
	"context"
	"testing"
	"time"

	"github.com/alicebob/miniredis/v2"
	qt "github.com/frankban/quicktest"
	"github.com/redis/go-redis/v9"

	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/cmd/inventario/shared/tokenblacklist"
	"go.5x5.cz/inventario/cmd/inventario/users"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// seedSignedInMFAUser gives the seeded user a second factor, a refresh token
// and a personal API token.
func seedSignedInMFAUser(c *qt.C) (*registry.FactorySet, *models.User) {
	c.Helper()
	ctx := context.Background()
	fs, user := seedUser(c)
	owner := models.TenantUserAwareEntityID{TenantID: user.TenantID, UserID: user.ID}
	_, err := fs.UserMFASecretRegistry.Create(ctx, models.UserMFASecret{TenantUserAwareEntityID: owner, SecretEncrypted: "cipher"})
	c.Assert(err, qt.IsNil)
	_, err = fs.RefreshTokenRegistry.Create(ctx, models.RefreshToken{
		TenantUserAwareEntityID: owner,
		TokenHash:               "refresh-" + user.ID,
		ExpiresAt:               time.Now().Add(24 * time.Hour),
	})
	c.Assert(err, qt.IsNil)
	gen, err := models.GenerateAPIToken()
	c.Assert(err, qt.IsNil)
	_, err = fs.APITokenRegistry.Create(ctx, models.APIToken{
		TenantUserAwareEntityID: owner,
		Name:                    "script",
		TokenHash:               "api-" + user.ID,
		TokenPrefix:             gen.DisplayPrefix,
		Scope:                   models.APITokenScopeReadOnly,
	})
	c.Assert(err, qt.IsNil)
	return fs, user
}

// sessionsEnded reports whether the user's refresh token and API token are
// both revoked.
func sessionsEnded(c *qt.C, fs *registry.FactorySet, user *models.User) bool {
	c.Helper()
	ctx := context.Background()
	refresh, err := fs.RefreshTokenRegistry.GetByTokenHash(ctx, "refresh-"+user.ID)
	c.Assert(err, qt.IsNil)
	apiToken, err := fs.APITokenRegistry.GetByTokenHash(ctx, "api-"+user.ID)
	c.Assert(err, qt.IsNil)
	return !refresh.IsValid() && apiToken.IsRevoked()
}

// stamped reports whether the blacklist in mr refuses the user's access
// tokens issued so far.
func stamped(c *qt.C, mr *miniredis.Miniredis, userID string) bool {
	c.Helper()
	client := redis.NewClient(&redis.Options{Addr: mr.Addr()})
	defer func() { _ = client.Close() }()
	_, ok, err := services.NewRedisTokenBlacklister(client).UserBlacklistedSince(context.Background(), userID)
	c.Assert(err, qt.IsNil)
	return ok
}

func TestUserMFAReset_EndsTheSessionsInTheServersBlacklist(t *testing.T) {
	c := qt.New(t)
	fs, user := seedSignedInMFAUser(c)
	mr := miniredis.RunT(t)

	out := runUsers(c, "mfa-reset", testEmail, "--force", "--token-blacklist-redis-url=redis://"+mr.Addr())

	c.Assert(sessionsEnded(c, fs, user), qt.IsTrue)
	c.Assert(stamped(c, mr, user.ID), qt.IsTrue)
	c.Assert(out, qt.Contains, "the access tokens they hold are refused from now on")
	_, err := fs.UserMFASecretRegistry.GetByUser(context.Background(), user.TenantID, user.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
}

// Without a blacklist in Redis the command ends the sessions and says that
// the access tokens the user holds work until they expire.
func TestUserMFAReset_WithoutASharedBlacklistEndsTheSessions(t *testing.T) {
	c := qt.New(t)
	t.Setenv("INVENTARIO_RUN_TOKEN_BLACKLIST_REDIS_URL", "")
	fs, user := seedSignedInMFAUser(c)

	out := runUsers(c, "mfa-reset", testEmail, "--force")

	c.Assert(sessionsEnded(c, fs, user), qt.IsTrue)
	c.Assert(out, qt.Contains, tokenblacklist.NotStampedNote)
}

// A blacklist that does not answer does not stop the reset: the second factor
// is removed and the sessions are ended, and the command fails to say the
// access tokens were not stamped.
func TestUserMFAReset_UnreachableBlacklistStillEndsTheSessions(t *testing.T) {
	c := qt.New(t)
	fs, user := seedSignedInMFAUser(c)
	mr := miniredis.RunT(t)
	addr := mr.Addr()
	mr.Close()

	err := runUsersErr(c, "mfa-reset", testEmail, "--force", "--token-blacklist-redis-url=redis://"+addr)

	c.Assert(err, qt.ErrorIs, tokenblacklist.ErrUnreachable)
	c.Assert(sessionsEnded(c, fs, user), qt.IsTrue)
	_, err = fs.UserMFASecretRegistry.GetByUser(context.Background(), user.TenantID, user.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
}

func runUsersErr(c *qt.C, args ...string) error {
	c.Helper()
	cmd := users.New(&shared.DatabaseConfig{DBDSN: testDSN})
	cmd.SetOut(&bytes.Buffer{})
	cmd.SetErr(&bytes.Buffer{})
	cmd.SetArgs(args)
	return cmd.Execute()
}
