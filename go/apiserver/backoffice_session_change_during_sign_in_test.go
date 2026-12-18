package apiserver_test

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-chi/chi/v5"
	"github.com/go-extras/go-kit/must"
	"golang.org/x/crypto/bcrypt"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
)

// The tests in this file change the operator account between the checks a
// back-office sign-in or refresh makes and the store of its refresh token.
// The change, and the revocation of the operator's sessions that follows it,
// run right before the store, so the revocation finds no token to revoke.
// Each test checks that no session of the operator survives.

const (
	backofficeSessionEmail    = "operator@example.com"
	backofficeSessionPassword = "S3cretPass!"
)

// backofficeChangeBeforeStore runs a change once, right before the next
// back-office refresh token is stored.
type backofficeChangeBeforeStore struct {
	registry.BackofficeRefreshTokenRegistry
	mu     sync.Mutex
	change func(ctx context.Context)
}

func (r *backofficeChangeBeforeStore) beforeNextStore(change func(ctx context.Context)) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.change = change
}

func (r *backofficeChangeBeforeStore) Create(ctx context.Context, token models.BackofficeRefreshToken) (*models.BackofficeRefreshToken, error) {
	r.mu.Lock()
	change := r.change
	r.change = nil
	r.mu.Unlock()
	if change != nil {
		change(ctx)
	}
	return r.BackofficeRefreshTokenRegistry.Create(ctx, token)
}

type backofficeSessionEnv struct {
	router     http.Handler
	users      *memory.BackofficeUserRegistry
	tokens     *memory.BackofficeRefreshTokenRegistry
	mfa        *memory.BackofficeUserMFASecretRegistry
	mfaService *services.MFAService
	gate       *backofficeChangeBeforeStore
	blacklist  services.TokenBlacklister
	user       *models.BackofficeUser
}

// newBackofficeSessionEnv mounts the back-office auth routes over memory
// registries, with the refresh tokens stored through a
// backofficeChangeBeforeStore, and seeds one operator; mfaEnforced turns on
// two-factor authentication for the operator. configure can change the
// parameters before the routes are mounted.
func newBackofficeSessionEnv(c *qt.C, mfaEnforced bool, configure ...func(*apiserver.BackofficeAuthParams)) backofficeSessionEnv {
	c.Helper()
	env := backofficeSessionEnv{
		users:      memory.NewBackofficeUserRegistry(),
		tokens:     memory.NewBackofficeRefreshTokenRegistry(),
		mfa:        memory.NewBackofficeUserMFASecretRegistry(),
		mfaService: must.Must(services.NewMFAService(backofficeTestSecret)),
		blacklist:  services.NewInMemoryTokenBlacklister(),
	}
	env.gate = &backofficeChangeBeforeStore{BackofficeRefreshTokenRegistry: env.tokens}
	hash := must.Must(bcrypt.GenerateFromPassword([]byte(backofficeSessionPassword), bcrypt.MinCost))
	env.user = must.Must(env.users.Create(context.Background(), models.BackofficeUser{
		Email:        backofficeSessionEmail,
		Name:         "Operator",
		PasswordHash: string(hash),
		Role:         models.BackofficeRolePlatformAdmin,
		IsActive:     true,
		MFAEnforced:  mfaEnforced,
	}))
	params := apiserver.BackofficeAuthParams{
		BackofficeUserRegistry:          env.users,
		BackofficeRefreshTokenRegistry:  env.gate,
		BackofficeUserMFASecretRegistry: env.mfa,
		MFAService:                      env.mfaService,
		BlacklistService:                env.blacklist,
		RateLimiter:                     services.NewNoOpAuthRateLimiter(),
		AuditService:                    services.NewAuditService(memory.NewAuditLogRegistry()),
		JWTSecret:                       backofficeTestSecret,
	}
	for _, fn := range configure {
		fn(&params)
	}
	router := chi.NewRouter()
	router.Route("/", apiserver.BackofficeAuth(params))
	env.router = router
	return env
}

// enrollMFA stores an enabled two-factor enrollment for the operator and
// returns its backup codes.
func (e backofficeSessionEnv) enrollMFA(c *qt.C) []string {
	c.Helper()
	ctx := context.Background()
	enrollment := must.Must(e.mfaService.GenerateEnrollment(e.user.Email))
	encrypted := must.Must(e.mfaService.EncryptSecret(enrollment.Secret))
	plain, hashes, err := e.mfaService.GenerateBackupCodes(services.MFABackupCodeCount)
	c.Assert(err, qt.IsNil)
	_, err = e.mfa.Upsert(ctx, models.BackofficeUserMFASecret{
		BackofficeUserID:  e.user.ID,
		SecretEncrypted:   encrypted,
		BackupCodesHashed: models.ValuerSlice[string](hashes),
	})
	c.Assert(err, qt.IsNil)
	c.Assert(e.mfa.MarkEnabled(ctx, e.user.ID, time.Now()), qt.IsNil)
	return plain
}

func (e backofficeSessionEnv) post(c *qt.C, path string, body any) *httptest.ResponseRecorder {
	c.Helper()
	req := httptest.NewRequest(http.MethodPost, path, bytes.NewReader(must.Must(json.Marshal(body))))
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	e.router.ServeHTTP(rec, req)
	return rec
}

func (e backofficeSessionEnv) login(c *qt.C) *httptest.ResponseRecorder {
	c.Helper()
	return e.post(c, "/login", apiserver.BackofficeLoginRequest{Email: backofficeSessionEmail, Password: backofficeSessionPassword})
}

// signIn signs in with the password and returns the refresh cookie.
func (e backofficeSessionEnv) signIn(c *qt.C) *http.Cookie {
	c.Helper()
	rec := e.login(c)
	c.Assert(rec.Code, qt.Equals, http.StatusOK, qt.Commentf(rec.Body.String()))
	cookie := backofficeRefreshCookie(rec)
	c.Assert(cookie, qt.IsNotNil)
	return cookie
}

// passwordStep passes the first step of a sign-in with two-factor
// authentication and returns the challenge token.
func (e backofficeSessionEnv) passwordStep(c *qt.C) string {
	c.Helper()
	rec := e.login(c)
	c.Assert(rec.Code, qt.Equals, http.StatusOK, qt.Commentf(rec.Body.String()))
	var challenge apiserver.BackofficeMFARequiredResponse
	c.Assert(json.Unmarshal(rec.Body.Bytes(), &challenge), qt.IsNil)
	c.Assert(challenge.MFAToken, qt.Not(qt.Equals), "")
	return challenge.MFAToken
}

func (e backofficeSessionEnv) refresh(cookie *http.Cookie) *httptest.ResponseRecorder {
	req := httptest.NewRequest(http.MethodPost, "/refresh", nil)
	req.AddCookie(cookie)
	rec := httptest.NewRecorder()
	e.router.ServeHTTP(rec, req)
	return rec
}

// deactivate deactivates the operator and then ends their sessions.
func (e backofficeSessionEnv) deactivate(c *qt.C) func(context.Context) {
	return func(ctx context.Context) {
		c.Assert(e.users.SetActive(ctx, e.user.ID, false), qt.IsNil)
		c.Assert(e.tokens.RevokeByBackofficeUserID(ctx, e.user.ID), qt.IsNil)
	}
}

// setNewPassword stores a new password hash for the operator, without
// ending their sessions.
func (e backofficeSessionEnv) setNewPassword(c *qt.C) func(context.Context) {
	return func(ctx context.Context) {
		hash := must.Must(bcrypt.GenerateFromPassword([]byte("N3wPassword!"), bcrypt.MinCost))
		c.Assert(e.users.SetPasswordHash(ctx, e.user.ID, string(hash)), qt.IsNil)
	}
}

// changePassword stores a new password hash for the operator and then ends
// their sessions.
func (e backofficeSessionEnv) changePassword(c *qt.C) func(context.Context) {
	return func(ctx context.Context) {
		e.setNewPassword(c)(ctx)
		c.Assert(e.tokens.RevokeByBackofficeUserID(ctx, e.user.ID), qt.IsNil)
	}
}

// endSessions revokes the operator's refresh tokens.
func (e backofficeSessionEnv) endSessions(c *qt.C) func(context.Context) {
	return func(ctx context.Context) {
		c.Assert(e.tokens.RevokeByBackofficeUserID(ctx, e.user.ID), qt.IsNil)
	}
}

// liveSessions returns the operator's refresh tokens that are neither
// revoked nor expired.
func (e backofficeSessionEnv) liveSessions(c *qt.C) []*models.BackofficeRefreshToken {
	c.Helper()
	live, err := e.tokens.ListActiveByBackofficeUserID(context.Background(), e.user.ID)
	c.Assert(err, qt.IsNil)
	return live
}

func TestBackofficeLogin_DeactivationDuringSignInEndsTheSession(t *testing.T) {
	c := qt.New(t)
	env := newBackofficeSessionEnv(c, false)
	env.gate.beforeNextStore(env.deactivate(c))

	rec := env.login(c)

	c.Assert(rec.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rec.Body.String()))
	c.Assert(env.liveSessions(c), qt.HasLen, 0)
}

func TestBackofficeLogin_PasswordChangeDuringSignInEndsTheSession(t *testing.T) {
	c := qt.New(t)
	env := newBackofficeSessionEnv(c, false)
	env.gate.beforeNextStore(env.changePassword(c))

	rec := env.login(c)

	c.Assert(rec.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rec.Body.String()))
	c.Assert(env.liveSessions(c), qt.HasLen, 0)
}

func TestBackofficeLoginMFA_DeactivationDuringSignInEndsTheSession(t *testing.T) {
	c := qt.New(t)
	env := newBackofficeSessionEnv(c, true)
	backupCodes := env.enrollMFA(c)
	challenge := env.passwordStep(c)
	env.gate.beforeNextStore(env.deactivate(c))

	rec := env.post(c, "/login/mfa", apiserver.BackofficeLoginMFARequest{MFAToken: challenge, BackupCode: backupCodes[0]})

	c.Assert(rec.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rec.Body.String()))
	c.Assert(env.liveSessions(c), qt.HasLen, 0)
}

func TestBackofficeLoginMFA_PasswordChangeDuringSignInEndsTheSession(t *testing.T) {
	c := qt.New(t)
	env := newBackofficeSessionEnv(c, true)
	backupCodes := env.enrollMFA(c)
	challenge := env.passwordStep(c)
	env.gate.beforeNextStore(env.changePassword(c))

	rec := env.post(c, "/login/mfa", apiserver.BackofficeLoginMFARequest{MFAToken: challenge, BackupCode: backupCodes[0]})

	c.Assert(rec.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rec.Body.String()))
	c.Assert(env.liveSessions(c), qt.HasLen, 0)
}

func TestBackofficeLoginMFA_PasswordChangeAfterTheChallengeEndsTheSignIn(t *testing.T) {
	c := qt.New(t)
	env := newBackofficeSessionEnv(c, true)
	backupCodes := env.enrollMFA(c)
	challenge := env.passwordStep(c)
	env.changePassword(c)(context.Background())

	rec := env.post(c, "/login/mfa", apiserver.BackofficeLoginMFARequest{MFAToken: challenge, BackupCode: backupCodes[0]})

	c.Assert(rec.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rec.Body.String()))
	c.Assert(env.liveSessions(c), qt.HasLen, 0)
}

func TestBackofficeRefresh_DeactivationDuringRotationEndsTheSession(t *testing.T) {
	c := qt.New(t)
	env := newBackofficeSessionEnv(c, false)
	cookie := env.signIn(c)
	env.gate.beforeNextStore(env.deactivate(c))

	rec := env.refresh(cookie)

	c.Assert(rec.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rec.Body.String()))
	c.Assert(env.liveSessions(c), qt.HasLen, 0)
}

// A new password is stored before the sessions are revoked. A refresh that
// stores its token in between sees the new hash, though the token it rotates
// from is not revoked yet.
func TestBackofficeRefresh_PasswordChangeBeforeItsRevocationEndsTheRotation(t *testing.T) {
	c := qt.New(t)
	env := newBackofficeSessionEnv(c, false)
	cookie := env.signIn(c)
	env.gate.beforeNextStore(env.setNewPassword(c))

	rec := env.refresh(cookie)

	c.Assert(rec.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rec.Body.String()))
	// Only the session the refresh rotated from is left, for the revocation
	// to end.
	live := env.liveSessions(c)
	c.Assert(live, qt.HasLen, 1)
	c.Assert(live[0].TokenHash, qt.Equals, hashCookie(cookie.Value))
}

func TestBackofficeRefresh_SessionsEndedDuringRotationEndTheSession(t *testing.T) {
	c := qt.New(t)
	env := newBackofficeSessionEnv(c, false)
	cookie := env.signIn(c)
	env.gate.beforeNextStore(env.endSessions(c))

	rec := env.refresh(cookie)

	c.Assert(rec.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rec.Body.String()))
	c.Assert(env.liveSessions(c), qt.HasLen, 0)
	// The cookie is left for a rotation of it that runs alongside to replace.
	c.Assert(rec.Header().Values("Set-Cookie"), qt.HasLen, 0)
}
