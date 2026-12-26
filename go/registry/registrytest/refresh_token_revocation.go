package registrytest

import (
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
)

// raceRounds is how many tokens the contract exchanges and ends at the same
// moment, per way to end a session.
const raceRounds = 10

// RunRefreshTokenRevocationContract checks that a revoked refresh token says
// whether it was exchanged for a newer one (IsExchanged) or its session was
// ended (SessionEnded), on the tenant plane and in the back office. Whichever
// comes first decides, and the later call changes neither the answer nor the
// time of the revocation. Only the calls that end every session of the user
// mark an exchanged token as ended, and they keep the time of its exchange.
func RunRefreshTokenRevocationContract(t *testing.T, newEnv func(t *testing.T) RefreshTokenConsumeEnv) {
	t.Helper()
	t.Run("tenant", func(t *testing.T) {
		runRevocationContract(t, tenantRevocations(newEnv(t)))
	})
	t.Run("back office", func(t *testing.T) {
		runRevocationContract(t, backofficeRevocations(newEnv(t)))
	})
}

// tokenState is what a stored token says about its revocation.
type tokenState struct {
	RevokedAt    *time.Time
	SessionEnded bool
	Exchanged    bool
}

// revocations stores, reads and revokes the tokens of one user on one plane.
type revocations struct {
	// create stores a live token and returns its id and its hash.
	create func(c *qt.C) (id, hash string)
	read   func(c *qt.C, hash string) tokenState
	// exchange revokes the token as a refresh does.
	exchange func(id string) (bool, error)
	// ends are the ways to end the session of the token id.
	ends []sessionEnd
}

type sessionEnd struct {
	name string
	end  func(c *qt.C, id string) error
	// all is true for a call that ends every session of the user and so
	// marks the exchanged tokens as ended, too.
	all bool
}

func tenantRevocations(env RefreshTokenConsumeEnv) revocations {
	return revocations{
		create: func(c *qt.C) (string, string) {
			token := createConsumeToken(c, env, env.UserID)
			return token.ID, token.TokenHash
		},
		read: func(c *qt.C, hash string) tokenState {
			token, err := env.Tokens.GetByTokenHash(env.Ctx, hash)
			c.Assert(err, qt.IsNil)
			return tokenState{RevokedAt: token.RevokedAt, SessionEnded: token.SessionEnded, Exchanged: token.IsExchanged()}
		},
		exchange: func(id string) (bool, error) { return env.Tokens.ConsumeByID(env.Ctx, env.UserID, id) },
		ends: []sessionEnd{
			{name: "RevokeByID", end: func(_ *qt.C, id string) error {
				return env.Tokens.RevokeByID(env.Ctx, env.UserID, id)
			}},
			{name: "RevokeByUserID", all: true, end: func(*qt.C, string) error {
				return env.Tokens.RevokeByUserID(env.Ctx, env.UserID)
			}},
			{name: "RevokeAllExceptID", end: func(c *qt.C, _ string) error {
				kept := createConsumeToken(c, env, env.UserID)
				return env.Tokens.RevokeAllExceptID(env.Ctx, env.UserID, kept.ID)
			}},
			{name: "RevokeAllExceptID without a token to keep", end: func(*qt.C, string) error {
				return env.Tokens.RevokeAllExceptID(env.Ctx, env.UserID, "")
			}},
		},
	}
}

func backofficeRevocations(env RefreshTokenConsumeEnv) revocations {
	return revocations{
		create: func(c *qt.C) (string, string) {
			token := createConsumeBackofficeToken(c, env, env.OperatorID)
			return token.ID, token.TokenHash
		},
		read: func(c *qt.C, hash string) tokenState {
			token, err := env.BackofficeTokens.GetByHash(env.Ctx, hash)
			c.Assert(err, qt.IsNil)
			return tokenState{RevokedAt: token.RevokedAt, SessionEnded: token.SessionEnded, Exchanged: token.IsExchanged()}
		},
		exchange: func(id string) (bool, error) { return env.BackofficeTokens.Consume(env.Ctx, env.OperatorID, id) },
		ends: []sessionEnd{
			{name: "Revoke", end: func(_ *qt.C, id string) error {
				return env.BackofficeTokens.Revoke(env.Ctx, env.OperatorID, id)
			}},
			{name: "RevokeByBackofficeUserID", all: true, end: func(*qt.C, string) error {
				return env.BackofficeTokens.RevokeByBackofficeUserID(env.Ctx, env.OperatorID)
			}},
		},
	}
}

func runRevocationContract(t *testing.T, r revocations) {
	t.Helper()

	t.Run("a live token is neither", func(t *testing.T) {
		c := qt.New(t)
		_, hash := r.create(c)

		c.Assert(r.read(c, hash), qt.DeepEquals, tokenState{})
	})

	for _, way := range r.ends {
		t.Run(way.name+" ends the session, and an exchange after it changes nothing", func(t *testing.T) {
			c := qt.New(t)
			id, hash := r.create(c)

			c.Assert(way.end(c, id), qt.IsNil)
			ended := r.read(c, hash)
			c.Assert(ended.RevokedAt, qt.IsNotNil)
			c.Assert(ended.SessionEnded, qt.IsTrue)
			c.Assert(ended.Exchanged, qt.IsFalse)

			exchanged, err := r.exchange(id)
			c.Assert(err, qt.IsNil)
			c.Assert(exchanged, qt.IsFalse)
			c.Assert(r.read(c, hash), qt.DeepEquals, ended)
		})

		t.Run(way.name+" after an exchange", func(t *testing.T) {
			c := qt.New(t)
			id, hash := r.create(c)

			exchanged, err := r.exchange(id)
			c.Assert(err, qt.IsNil)
			c.Assert(exchanged, qt.IsTrue)
			before := r.read(c, hash)
			c.Assert(before.RevokedAt, qt.IsNotNil)
			c.Assert(before.SessionEnded, qt.IsFalse)
			c.Assert(before.Exchanged, qt.IsTrue)

			c.Assert(way.end(c, id), qt.IsNil)
			c.Assert(r.read(c, hash), qt.DeepEquals, tokenState{
				RevokedAt:    before.RevokedAt,
				SessionEnded: way.all,
				Exchanged:    !way.all,
			})
		})

		t.Run(way.name+" and an exchange at the same moment agree", func(t *testing.T) {
			c := qt.New(t)
			for range raceRounds {
				id, hash := r.create(c)
				var (
					wg                  sync.WaitGroup
					start               = make(chan struct{})
					exchanged           bool
					exchangeErr, endErr error
				)
				wg.Go(func() {
					<-start
					exchanged, exchangeErr = r.exchange(id)
				})
				wg.Go(func() {
					<-start
					endErr = way.end(c, id)
				})
				close(start)
				wg.Wait()

				c.Assert(exchangeErr, qt.IsNil)
				c.Assert(endErr, qt.IsNil)
				state := r.read(c, hash)
				c.Assert(state.RevokedAt, qt.IsNotNil)
				c.Assert(state.Exchanged, qt.Equals, exchanged && !way.all)
				c.Assert(state.SessionEnded, qt.Equals, !exchanged || way.all)
			}
		})
	}
}
