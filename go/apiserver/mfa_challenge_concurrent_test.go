package apiserver_test

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"slices"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// The tests in this file send two second steps of one two-factor challenge
// at the same moment, each with its own valid backup code. Both read the
// challenge before either of them signs in; one of them signs in.

// arrivalBarrier holds the calls of wait in groups: once arm named a group
// size and a number of rounds, each call waits until its group is complete,
// so the requests that make the calls are all past the reads before it. A
// call that waits longer than five seconds goes on alone. Calls after the
// last round do not wait.
type arrivalBarrier struct {
	mu      sync.Mutex
	size    int
	rounds  int
	pending int
	all     chan struct{}
}

func (b *arrivalBarrier) arm(size, rounds int) {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.size = size
	b.rounds = rounds
	b.pending = 0
}

func (b *arrivalBarrier) wait() {
	b.mu.Lock()
	if b.pending == 0 {
		if b.rounds == 0 {
			b.mu.Unlock()
			return
		}
		b.rounds--
		b.pending = b.size
		b.all = make(chan struct{})
	}
	b.pending--
	all := b.all
	if b.pending == 0 {
		close(all)
	}
	b.mu.Unlock()
	select {
	case <-all:
	case <-time.After(5 * time.Second):
	}
}

// barrierUserMFARegistry waits at the barrier before it reads an enrollment.
type barrierUserMFARegistry struct {
	registry.UserMFASecretRegistry
	barrier *arrivalBarrier
}

func (r *barrierUserMFARegistry) GetByUser(ctx context.Context, tenantID, userID string) (*models.UserMFASecret, error) {
	r.barrier.wait()
	return r.UserMFASecretRegistry.GetByUser(ctx, tenantID, userID)
}

// barrierBackofficeMFARegistry waits at the barrier before it reads an
// enrollment.
type barrierBackofficeMFARegistry struct {
	registry.BackofficeUserMFASecretRegistry
	barrier *arrivalBarrier
}

func (r *barrierBackofficeMFARegistry) Get(ctx context.Context, backofficeUserID string) (*models.BackofficeUserMFASecret, error) {
	r.barrier.wait()
	return r.BackofficeUserMFASecretRegistry.Get(ctx, backofficeUserID)
}

// serveAtOnce serves the requests on handler at the same time and returns
// their status codes in ascending order.
func serveAtOnce(handler http.Handler, requests ...*http.Request) []int {
	codes := make(chan int, len(requests))
	for _, req := range requests {
		go func() {
			rec := httptest.NewRecorder()
			handler.ServeHTTP(rec, req)
			codes <- rec.Code
		}()
	}
	got := make([]int, 0, len(requests))
	for range requests {
		got = append(got, <-codes)
	}
	slices.Sort(got)
	return got
}

func jsonPost(c *qt.C, path string, body any) *http.Request {
	c.Helper()
	raw, err := json.Marshal(body)
	c.Assert(err, qt.IsNil)
	req := httptest.NewRequest(http.MethodPost, path, bytes.NewReader(raw))
	req.Header.Set("Content-Type", "application/json")
	return req
}

func TestLoginMFA_TwoCodesAtOnceSignInOnce(t *testing.T) {
	c := qt.New(t)
	barrier := &arrivalBarrier{}
	env := newSelfServiceEnv(c, withMFA, withBlacklist, func(p *apiserver.AuthParams) {
		p.MFARegistry = &barrierUserMFARegistry{UserMFASecretRegistry: p.MFARegistry, barrier: barrier}
	})
	backupCodes := env.enrollMFA(c)
	challenge := env.passwordStep(c)
	barrier.arm(2, 1)

	codes := serveAtOnce(env.router,
		jsonPost(c, "/login/mfa", apiserver.LoginMFARequest{MFAToken: challenge, BackupCode: backupCodes[0]}),
		jsonPost(c, "/login/mfa", apiserver.LoginMFARequest{MFAToken: challenge, BackupCode: backupCodes[1]}),
	)

	c.Assert(codes, qt.DeepEquals, []int{http.StatusOK, http.StatusUnauthorized})
	live, err := env.refreshTokens.ListActiveByUserID(context.Background(), env.user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(live, qt.HasLen, 1)
}

func TestBackofficeLoginMFA_TwoCodesAtOnceSignInOnce(t *testing.T) {
	c := qt.New(t)
	barrier := &arrivalBarrier{}
	env := newBackofficeSessionEnv(c, true, func(p *apiserver.BackofficeAuthParams) {
		p.BackofficeUserMFASecretRegistry = &barrierBackofficeMFARegistry{
			BackofficeUserMFASecretRegistry: p.BackofficeUserMFASecretRegistry,
			barrier:                         barrier,
		}
	})
	backupCodes := env.enrollMFA(c)
	challenge := env.passwordStep(c)
	barrier.arm(2, 1)

	codes := serveAtOnce(env.router,
		jsonPost(c, "/login/mfa", apiserver.BackofficeLoginMFARequest{MFAToken: challenge, BackupCode: backupCodes[0]}),
		jsonPost(c, "/login/mfa", apiserver.BackofficeLoginMFARequest{MFAToken: challenge, BackupCode: backupCodes[1]}),
	)

	c.Assert(codes, qt.DeepEquals, []int{http.StatusOK, http.StatusUnauthorized})
	c.Assert(env.liveSessions(c), qt.HasLen, 1)
}
