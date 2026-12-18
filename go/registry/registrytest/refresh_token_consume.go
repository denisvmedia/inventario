package registrytest

import (
	"context"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/google/uuid"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// RefreshTokenConsumeEnv is what RunRefreshTokenConsumeContract needs from a
// backend: the tenant and back-office refresh-token registries, two users of
// one tenant and two operators. The registries may hold tokens of other
// users.
type RefreshTokenConsumeEnv struct {
	Ctx              context.Context
	Tokens           registry.RefreshTokenRegistry
	BackofficeTokens registry.BackofficeRefreshTokenRegistry
	TenantID         string
	UserID           string
	OtherUserID      string
	OperatorID       string
	OtherOperatorID  string
}

// consumeConcurrency is how many calls the contract makes for one token at
// the same moment.
const consumeConcurrency = 8

// RunRefreshTokenConsumeContract checks RefreshTokenRegistry.ConsumeByID and
// BackofficeRefreshTokenRegistry.Consume: a call revokes a live token of its
// user and reports true once, and reports false for a token that is revoked,
// unknown or another user's. Of calls for one token at the same moment
// exactly one reports true.
func RunRefreshTokenConsumeContract(t *testing.T, newEnv func(t *testing.T) RefreshTokenConsumeEnv) {
	t.Helper()
	runTenantConsumeContract(t, newEnv)
	runBackofficeConsumeContract(t, newEnv)
}

func runTenantConsumeContract(t *testing.T, newEnv func(t *testing.T) RefreshTokenConsumeEnv) {
	t.Helper()

	t.Run("tenant: consumes a live token once", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		token := createConsumeToken(c, env, env.UserID)

		consumed, err := env.Tokens.ConsumeByID(env.Ctx, env.UserID, token.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(consumed, qt.IsTrue)
		got, err := env.Tokens.GetByTokenHash(env.Ctx, token.TokenHash)
		c.Assert(err, qt.IsNil)
		c.Assert(got.RevokedAt, qt.IsNotNil)

		consumed, err = env.Tokens.ConsumeByID(env.Ctx, env.UserID, token.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(consumed, qt.IsFalse)
	})

	t.Run("tenant: does not consume a revoked token", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		token := createConsumeToken(c, env, env.UserID)
		c.Assert(env.Tokens.RevokeByUserID(env.Ctx, env.UserID), qt.IsNil)

		consumed, err := env.Tokens.ConsumeByID(env.Ctx, env.UserID, token.ID)

		c.Assert(err, qt.IsNil)
		c.Assert(consumed, qt.IsFalse)
	})

	t.Run("tenant: does not consume another user's token", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		token := createConsumeToken(c, env, env.OtherUserID)

		consumed, err := env.Tokens.ConsumeByID(env.Ctx, env.UserID, token.ID)

		c.Assert(err, qt.IsNil)
		c.Assert(consumed, qt.IsFalse)
		got, err := env.Tokens.GetByTokenHash(env.Ctx, token.TokenHash)
		c.Assert(err, qt.IsNil)
		c.Assert(got.RevokedAt, qt.IsNil)
	})

	t.Run("tenant: does not consume an unknown token", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)

		consumed, err := env.Tokens.ConsumeByID(env.Ctx, env.UserID, uuid.New().String())

		c.Assert(err, qt.IsNil)
		c.Assert(consumed, qt.IsFalse)
	})

	t.Run("tenant: one of the calls at the same moment consumes a token", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		token := createConsumeToken(c, env, env.UserID)

		consumed, failed := consumeAtOnce(func() (bool, error) {
			return env.Tokens.ConsumeByID(env.Ctx, env.UserID, token.ID)
		})

		c.Assert(failed, qt.Equals, int32(0))
		c.Assert(consumed, qt.Equals, int32(1))
	})
}

func runBackofficeConsumeContract(t *testing.T, newEnv func(t *testing.T) RefreshTokenConsumeEnv) {
	t.Helper()

	t.Run("back office: consumes a live token once", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		token := createConsumeBackofficeToken(c, env, env.OperatorID)

		consumed, err := env.BackofficeTokens.Consume(env.Ctx, env.OperatorID, token.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(consumed, qt.IsTrue)
		got, err := env.BackofficeTokens.GetByHash(env.Ctx, token.TokenHash)
		c.Assert(err, qt.IsNil)
		c.Assert(got.RevokedAt, qt.IsNotNil)

		consumed, err = env.BackofficeTokens.Consume(env.Ctx, env.OperatorID, token.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(consumed, qt.IsFalse)
	})

	t.Run("back office: does not consume a revoked token", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		token := createConsumeBackofficeToken(c, env, env.OperatorID)
		c.Assert(env.BackofficeTokens.Revoke(env.Ctx, env.OperatorID, token.ID), qt.IsNil)

		consumed, err := env.BackofficeTokens.Consume(env.Ctx, env.OperatorID, token.ID)

		c.Assert(err, qt.IsNil)
		c.Assert(consumed, qt.IsFalse)
	})

	t.Run("back office: does not consume another operator's token", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		token := createConsumeBackofficeToken(c, env, env.OtherOperatorID)

		consumed, err := env.BackofficeTokens.Consume(env.Ctx, env.OperatorID, token.ID)

		c.Assert(err, qt.IsNil)
		c.Assert(consumed, qt.IsFalse)
		got, err := env.BackofficeTokens.GetByHash(env.Ctx, token.TokenHash)
		c.Assert(err, qt.IsNil)
		c.Assert(got.RevokedAt, qt.IsNil)
	})

	t.Run("back office: does not consume an unknown token", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)

		consumed, err := env.BackofficeTokens.Consume(env.Ctx, env.OperatorID, uuid.New().String())

		c.Assert(err, qt.IsNil)
		c.Assert(consumed, qt.IsFalse)
	})

	t.Run("back office: one of the calls at the same moment consumes a token", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		token := createConsumeBackofficeToken(c, env, env.OperatorID)

		consumed, failed := consumeAtOnce(func() (bool, error) {
			return env.BackofficeTokens.Consume(env.Ctx, env.OperatorID, token.ID)
		})

		c.Assert(failed, qt.Equals, int32(0))
		c.Assert(consumed, qt.Equals, int32(1))
	})
}

// consumeAtOnce makes consumeConcurrency calls of consume at the same moment
// and counts the calls that reported true and the calls that failed.
func consumeAtOnce(consume func() (bool, error)) (consumed, failed int32) {
	var (
		wg        sync.WaitGroup
		start     = make(chan struct{})
		nConsumed atomic.Int32
		nFailed   atomic.Int32
	)
	for range consumeConcurrency {
		wg.Go(func() {
			<-start
			ok, err := consume()
			if err != nil {
				nFailed.Add(1)
			}
			if ok {
				nConsumed.Add(1)
			}
		})
	}
	close(start)
	wg.Wait()
	return nConsumed.Load(), nFailed.Load()
}

func createConsumeToken(c *qt.C, env RefreshTokenConsumeEnv, userID string) *models.RefreshToken {
	c.Helper()
	_, hash, err := models.GenerateRefreshToken()
	c.Assert(err, qt.IsNil)
	token, err := env.Tokens.Create(env.Ctx, models.RefreshToken{
		TenantUserAwareEntityID: models.TenantUserAwareEntityID{TenantID: env.TenantID, UserID: userID},
		TokenHash:               hash,
		ExpiresAt:               time.Now().Add(time.Hour),
	})
	c.Assert(err, qt.IsNil)
	return token
}

func createConsumeBackofficeToken(c *qt.C, env RefreshTokenConsumeEnv, operatorID string) *models.BackofficeRefreshToken {
	c.Helper()
	_, hash, err := models.GenerateRefreshToken()
	c.Assert(err, qt.IsNil)
	token, err := env.BackofficeTokens.Create(env.Ctx, models.BackofficeRefreshToken{
		BackofficeUserID: operatorID,
		TokenHash:        hash,
		ExpiresAt:        time.Now().Add(time.Hour),
	})
	c.Assert(err, qt.IsNil)
	return token
}
