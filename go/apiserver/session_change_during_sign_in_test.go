package apiserver_test

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
	"go.5x5.cz/inventario/services/admin"
)

// The tests in this file change the account between the checks a sign-in or
// a refresh makes and the store of its refresh token. The change, and the
// revocation of the account's sessions that follows it, run right before the
// store, so the revocation finds no token to revoke. Each test checks that
// no session of the account survives.

const changedPassword = "ChangedPassword456"

// changeBeforeStore runs a change once, right before the next refresh token
// is stored.
type changeBeforeStore struct {
	registry.RefreshTokenRegistry
	mu     sync.Mutex
	change func(ctx context.Context)
}

func (r *changeBeforeStore) beforeNextStore(change func(ctx context.Context)) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.change = change
}

func (r *changeBeforeStore) Create(ctx context.Context, token models.RefreshToken) (*models.RefreshToken, error) {
	r.mu.Lock()
	change := r.change
	r.change = nil
	r.mu.Unlock()
	if change != nil {
		change(ctx)
	}
	return r.RefreshTokenRegistry.Create(ctx, token)
}

// newChangeBeforeStoreEnv is newSelfServiceEnv with the refresh tokens stored
// through a changeBeforeStore.
func newChangeBeforeStoreEnv(c *qt.C, configure ...func(*apiserver.AuthParams)) (selfServiceEnv, *changeBeforeStore) {
	c.Helper()
	var gate *changeBeforeStore
	wrap := func(p *apiserver.AuthParams) {
		gate = &changeBeforeStore{RefreshTokenRegistry: p.RefreshTokenRegistry}
		p.RefreshTokenRegistry = gate
	}
	env := newSelfServiceEnv(c, append([]func(*apiserver.AuthParams){wrap}, configure...)...)
	return env, gate
}

// withMFA wires two-factor authentication into the auth router.
func withMFA(p *apiserver.AuthParams) {
	p.MFARegistry = memory.NewUserMFASecretRegistry()
	p.MFAService = must.Must(services.NewMFAService(testJWTSecret))
}

// changePassword changes the password through the change-password endpoint,
// which stores the new hash and then revokes the account's sessions.
func (e selfServiceEnv) changePassword(c *qt.C) func(context.Context) {
	return func(context.Context) {
		rr := e.asOwner(c, http.MethodPost, "/change-password",
			map[string]string{"current_password": selfServicePassword, "new_password": changedPassword})
		c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
	}
}

// endSessions revokes the account's refresh tokens, as an administrator who
// ends its sessions does.
func (e selfServiceEnv) endSessions(c *qt.C) func(context.Context) {
	return func(ctx context.Context) {
		c.Assert(e.refreshTokens.RevokeByUserID(ctx, e.user.ID), qt.IsNil)
	}
}

// suspendTenant suspends the account's tenant with the admin service, which
// stores the status and then ends the sessions of the tenant's users.
func (e selfServiceEnv) suspendTenant(c *qt.C) func(context.Context) {
	return func(ctx context.Context) {
		svc := admin.NewServiceWithFactorySet(&registry.FactorySet{
			TenantRegistry:       e.tenants,
			UserRegistry:         e.users,
			RefreshTokenRegistry: e.refreshTokens,
		})
		_, err := svc.SuspendTenant(ctx, e.user.TenantID)
		c.Assert(err, qt.IsNil)
	}
}

// passwordStep passes the first step of a sign-in with two-factor
// authentication and returns the challenge token.
func (e selfServiceEnv) passwordStep(c *qt.C) string {
	c.Helper()
	rr := e.post(c, "/login", map[string]string{"email": e.user.Email, "password": selfServicePassword})
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
	var challenge apiserver.LoginMFARequiredResponse
	c.Assert(json.Unmarshal(rr.Body.Bytes(), &challenge), qt.IsNil)
	c.Assert(challenge.MFAToken, qt.Not(qt.Equals), "")
	return challenge.MFAToken
}

// signIn signs in with the password and returns the refresh cookie.
func (e selfServiceEnv) signIn(c *qt.C) *http.Cookie {
	c.Helper()
	return e.signInWith(c, selfServicePassword)
}

func (e selfServiceEnv) signInWith(c *qt.C, password string) *http.Cookie {
	c.Helper()
	rr := e.post(c, "/login", map[string]string{"email": e.user.Email, "password": password})
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
	for _, cookie := range rr.Result().Cookies() {
		if cookie.Name == "refresh_token" && cookie.Value != "" {
			return cookie
		}
	}
	c.Fatal("the sign-in set no refresh cookie")
	return nil
}

func (e selfServiceEnv) refresh(c *qt.C, cookie *http.Cookie) *httptest.ResponseRecorder {
	c.Helper()
	req := e.request(c, http.MethodPost, "/refresh", nil)
	req.AddCookie(cookie)
	return e.serve(req)
}

// checkNoLiveSession checks that the account holds no live refresh token.
func (e selfServiceEnv) checkNoLiveSession(c *qt.C) {
	c.Helper()
	live, err := e.refreshTokens.ListActiveByUserID(context.Background(), e.user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(live, qt.HasLen, 0)
}

func TestLogin_PasswordChangeDuringSignInEndsTheSession(t *testing.T) {
	c := qt.New(t)
	env, gate := newChangeBeforeStoreEnv(c)
	gate.beforeNextStore(env.changePassword(c))

	rr := env.post(c, "/login", map[string]string{"email": env.user.Email, "password": selfServicePassword})

	c.Assert(rr.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rr.Body.String()))
	env.checkNoLiveSession(c)
}

func TestLoginMFA_PasswordChangeDuringSignInEndsTheSession(t *testing.T) {
	c := qt.New(t)
	env, gate := newChangeBeforeStoreEnv(c, withMFA)
	backupCodes := env.enrollMFA(c)
	challenge := env.passwordStep(c)
	gate.beforeNextStore(env.changePassword(c))

	rr := env.post(c, "/login/mfa", apiserver.LoginMFARequest{MFAToken: challenge, BackupCode: backupCodes[0]})

	c.Assert(rr.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rr.Body.String()))
	env.checkNoLiveSession(c)
}

func TestLoginMFA_PasswordChangeAfterTheChallengeEndsTheSignIn(t *testing.T) {
	c := qt.New(t)
	env := newSelfServiceEnv(c, withMFA)
	backupCodes := env.enrollMFA(c)
	challenge := env.passwordStep(c)
	env.changePassword(c)(context.Background())

	rr := env.post(c, "/login/mfa", apiserver.LoginMFARequest{MFAToken: challenge, BackupCode: backupCodes[0]})

	c.Assert(rr.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rr.Body.String()))
	env.checkNoLiveSession(c)
}

func TestRefresh_PasswordChangeDuringRotationEndsTheSession(t *testing.T) {
	c := qt.New(t)
	env, gate := newChangeBeforeStoreEnv(c)
	cookie := env.signIn(c)
	gate.beforeNextStore(env.changePassword(c))

	rr := env.refresh(c, cookie)

	c.Assert(rr.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rr.Body.String()))
	env.checkNoLiveSession(c)
}

// A password change stores the new hash before it revokes the sessions. A
// refresh that stores its token in between sees the new hash, though the
// token it rotates from is not revoked yet.
func TestRefresh_PasswordChangeBeforeItsRevocationEndsTheRotation(t *testing.T) {
	c := qt.New(t)
	env, gate := newChangeBeforeStoreEnv(c)
	cookie := env.signIn(c)
	gate.beforeNextStore(func(ctx context.Context) {
		account := *env.user
		c.Assert(account.SetPassword(changedPassword), qt.IsNil)
		_, err := env.users.UpdateFields(ctx, account, registry.UserFieldPasswordHash)
		c.Assert(err, qt.IsNil)
	})

	rr := env.refresh(c, cookie)

	c.Assert(rr.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rr.Body.String()))
	// Only the session the refresh rotated from is left, for the
	// revocation to end.
	live, err := env.refreshTokens.ListActiveByUserID(context.Background(), env.user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(live, qt.HasLen, 1)
}

// An account that signs in only through a provider has no password hash.
// Setting its first password ends its sessions too, so a refresh that
// stores its token while the first hash lands is refused.
func TestRefresh_FirstPasswordSetDuringRotationEndsTheRotation(t *testing.T) {
	c := qt.New(t)
	env, gate := newChangeBeforeStoreEnv(c)
	cookie := env.signIn(c)
	passwordless := *env.user
	passwordless.PasswordHash = ""
	_, err := env.users.Update(context.Background(), passwordless)
	c.Assert(err, qt.IsNil)
	gate.beforeNextStore(func(ctx context.Context) {
		account := passwordless
		c.Assert(account.SetPassword(changedPassword), qt.IsNil)
		_, err := env.users.UpdateFields(ctx, account, registry.UserFieldPasswordHash)
		c.Assert(err, qt.IsNil)
	})

	rr := env.refresh(c, cookie)

	c.Assert(rr.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rr.Body.String()))
	live, err := env.refreshTokens.ListActiveByUserID(context.Background(), env.user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(live, qt.HasLen, 1)
}

func TestRefresh_SessionsEndedDuringRotationEndTheSession(t *testing.T) {
	c := qt.New(t)
	env, gate := newChangeBeforeStoreEnv(c)
	cookie := env.signIn(c)
	gate.beforeNextStore(env.endSessions(c))

	rr := env.refresh(c, cookie)

	c.Assert(rr.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rr.Body.String()))
	env.checkNoLiveSession(c)
	// The cookie is left for a rotation of it that runs alongside to replace.
	c.Assert(rr.Header().Values("Set-Cookie"), qt.HasLen, 0)
}

func TestLogin_TenantSuspendedDuringSignInEndsTheSession(t *testing.T) {
	c := qt.New(t)
	env, gate := newChangeBeforeStoreEnv(c)
	gate.beforeNextStore(env.suspendTenant(c))

	rr := env.post(c, "/login", map[string]string{"email": env.user.Email, "password": selfServicePassword})

	c.Assert(rr.Code, qt.Equals, http.StatusForbidden, qt.Commentf(rr.Body.String()))
	env.checkNoLiveSession(c)
}

func TestLoginMFA_TenantSuspendedDuringSignInEndsTheSession(t *testing.T) {
	c := qt.New(t)
	env, gate := newChangeBeforeStoreEnv(c, withMFA)
	backupCodes := env.enrollMFA(c)
	challenge := env.passwordStep(c)
	gate.beforeNextStore(env.suspendTenant(c))

	rr := env.post(c, "/login/mfa", apiserver.LoginMFARequest{MFAToken: challenge, BackupCode: backupCodes[0]})

	c.Assert(rr.Code, qt.Equals, http.StatusForbidden, qt.Commentf(rr.Body.String()))
	env.checkNoLiveSession(c)
}

func TestRefresh_TenantSuspendedDuringRotationEndsTheSession(t *testing.T) {
	c := qt.New(t)
	env, gate := newChangeBeforeStoreEnv(c)
	cookie := env.signIn(c)
	gate.beforeNextStore(env.suspendTenant(c))

	rr := env.refresh(c, cookie)

	c.Assert(rr.Code, qt.Equals, http.StatusForbidden, qt.Commentf(rr.Body.String()))
	env.checkNoLiveSession(c)
}

// suspendedTenants answers every tenant read with a suspended tenant: the
// tenant was suspended after the request resolved it.
type suspendedTenants struct {
	registry.TenantRegistry
}

func (suspendedTenants) Get(_ context.Context, id string) (*models.Tenant, error) {
	return &models.Tenant{EntityID: models.EntityID{ID: id}, Status: models.TenantStatusSuspended}, nil
}

func TestOAuthCallback_TenantSuspendedDuringSignInEndsTheSession(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{tenants: suspendedTenants{}})
	user := f.seedUser("alice@example.com", true)
	f.seedIdentity(user, models.OAuthProviderGoogle, "google-sub-1", "alice@example.com")

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-1", state)

	c.Assert(rec.Code, qt.Equals, http.StatusForbidden, qt.Commentf(rec.Body.String()))
	live, err := f.refreshTokenReg.ListActiveByUserID(context.Background(), user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(live, qt.HasLen, 0)
}
