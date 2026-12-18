package apiserver_test

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// The tests in this file send two refreshes of one cookie at the same
// moment. After each read of the refresh token, a refresh waits until the
// other one read it too, so both pass the checks before either rotates; one
// of them rotates.

// barrierRefreshTokenRegistry waits at the barrier after it read a token by
// its hash.
type barrierRefreshTokenRegistry struct {
	registry.RefreshTokenRegistry
	barrier *arrivalBarrier
}

func (r *barrierRefreshTokenRegistry) GetByTokenHash(ctx context.Context, tokenHash string) (*models.RefreshToken, error) {
	token, err := r.RefreshTokenRegistry.GetByTokenHash(ctx, tokenHash)
	r.barrier.wait()
	return token, err
}

// barrierBackofficeRefreshTokenRegistry waits at the barrier after it read a
// token by its hash.
type barrierBackofficeRefreshTokenRegistry struct {
	registry.BackofficeRefreshTokenRegistry
	barrier *arrivalBarrier
}

func (r *barrierBackofficeRefreshTokenRegistry) GetByHash(ctx context.Context, tokenHash string) (*models.BackofficeRefreshToken, error) {
	token, err := r.BackofficeRefreshTokenRegistry.GetByHash(ctx, tokenHash)
	r.barrier.wait()
	return token, err
}

func refreshRequest(cookie *http.Cookie) *http.Request {
	req := httptest.NewRequest(http.MethodPost, "/refresh", nil)
	req.AddCookie(cookie)
	return req
}

func TestRefresh_TwoRefreshesOfOneCookieRotateOnce(t *testing.T) {
	c := qt.New(t)
	barrier := &arrivalBarrier{}
	env := newSelfServiceEnv(c, func(p *apiserver.AuthParams) {
		p.RefreshTokenRegistry = &barrierRefreshTokenRegistry{RefreshTokenRegistry: p.RefreshTokenRegistry, barrier: barrier}
	})
	cookie := env.signIn(c)
	// Two rounds: a handler that reads the token again after storing the new
	// one, to check that it was not revoked meanwhile, has both requests line
	// up at that read too, so the test catches such a check every time
	// rather than sometimes.
	barrier.arm(2, 2)

	codes := serveAtOnce(env.router, refreshRequest(cookie), refreshRequest(cookie))

	c.Assert(codes, qt.DeepEquals, []int{http.StatusOK, http.StatusUnauthorized})
	live, err := env.refreshTokens.ListActiveByUserID(context.Background(), env.user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(live, qt.HasLen, 1)
}

func TestBackofficeRefresh_TwoRefreshesOfOneCookieRotateOnce(t *testing.T) {
	c := qt.New(t)
	barrier := &arrivalBarrier{}
	env := newBackofficeSessionEnv(c, false, func(p *apiserver.BackofficeAuthParams) {
		p.BackofficeRefreshTokenRegistry = &barrierBackofficeRefreshTokenRegistry{
			BackofficeRefreshTokenRegistry: p.BackofficeRefreshTokenRegistry,
			barrier:                        barrier,
		}
	})
	cookie := env.signIn(c)
	barrier.arm(2, 2) // two rounds, as above

	codes := serveAtOnce(env.router, refreshRequest(cookie), refreshRequest(cookie))

	c.Assert(codes, qt.DeepEquals, []int{http.StatusOK, http.StatusUnauthorized})
	c.Assert(env.liveSessions(c), qt.HasLen, 1)
}
