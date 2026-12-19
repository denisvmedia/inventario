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
	"github.com/golang-jwt/jwt/v5"
	"github.com/pquerna/otp"
	"github.com/pquerna/otp/totp"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
)

// The tests in this file block an account between the moment a request reads
// the user and the moment it writes to the users row, the way an
// administrator's block that commits in between does, and check that the
// request's own write leaves the block in place.

const selfServicePassword = "Lantern-Pebble-42"

// blockAfterRead deactivates an account right after a read of it returns,
// once blockNextRead named it, and then revokes the account's refresh tokens
// in sessions when it is set, as an administrator's block does. The read
// hands out the account as it was, still active.
type blockAfterRead struct {
	registry.UserRegistry
	sessions registry.RefreshTokenRegistry
	mu       sync.Mutex
	userID   string
}

// blockNextRead makes the next read of the account block it.
func (r *blockAfterRead) blockNextRead(id string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.userID = id
}

func (r *blockAfterRead) Get(ctx context.Context, id string) (*models.User, error) {
	user, err := r.UserRegistry.Get(ctx, id)
	if err == nil {
		r.blockIfNamed(ctx, user.ID)
	}
	return user, err
}

func (r *blockAfterRead) GetByEmail(ctx context.Context, tenantID, email string) (*models.User, error) {
	user, err := r.UserRegistry.GetByEmail(ctx, tenantID, email)
	if err == nil {
		r.blockIfNamed(ctx, user.ID)
	}
	return user, err
}

func (r *blockAfterRead) blockIfNamed(ctx context.Context, id string) {
	r.mu.Lock()
	named := r.userID != "" && r.userID == id
	if named {
		r.userID = ""
	}
	r.mu.Unlock()
	if !named {
		return
	}
	user := must.Must(r.UserRegistry.Get(ctx, id))
	user.SetActive(false)
	must.Must(r.UserRegistry.Update(ctx, *user))
	if r.sessions != nil {
		if err := r.sessions.RevokeByUserID(ctx, id); err != nil {
			panic(err)
		}
	}
}

// selfServiceEnv is the auth router over a memory user registry that holds
// one active account, in an active tenant.
type selfServiceEnv struct {
	users         *memory.UserRegistry
	gate          *blockAfterRead
	refreshTokens *memory.RefreshTokenRegistry
	tenants       *memory.TenantRegistry
	user          *models.User
	router        chi.Router
}

func newSelfServiceEnv(c *qt.C, configure ...func(*apiserver.AuthParams)) selfServiceEnv {
	c.Helper()
	tenants := memory.NewTenantRegistry()
	tenant := must.Must(tenants.Create(context.Background(), models.Tenant{
		Name:   "Tenant",
		Slug:   "tenant",
		Status: models.TenantStatusActive,
	}))
	users := memory.NewUserRegistry()
	account := models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: tenant.ID},
		Email:               "owner@example.com",
		Name:                "Owner",
		IsActive:            true,
	}
	c.Assert(account.SetPassword(selfServicePassword), qt.IsNil)
	user := must.Must(users.Create(context.Background(), account))

	refreshTokens := memory.NewRefreshTokenRegistry()
	gate := &blockAfterRead{UserRegistry: users, sessions: refreshTokens}
	params := apiserver.AuthParams{
		UserRegistry:         gate,
		RefreshTokenRegistry: refreshTokens,
		TenantRegistry:       tenants,
		JWTSecret:            testJWTSecret,
	}
	for _, fn := range configure {
		fn(&params)
	}
	router := chi.NewRouter()
	// The tenant as the request resolved it when it started, the way
	// PublicTenantMiddleware puts it in the context.
	router.Use(func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			next.ServeHTTP(w, r.WithContext(apiserver.WithTenant(r.Context(), tenant)))
		})
	})
	apiserver.Auth(params)(router)
	return selfServiceEnv{users: users, gate: gate, refreshTokens: refreshTokens, tenants: tenants, user: user, router: router}
}

// post sends body to the router without a session, as a sign-in does.
func (e selfServiceEnv) post(c *qt.C, path string, body any) *httptest.ResponseRecorder {
	c.Helper()
	return e.serve(e.request(c, http.MethodPost, path, body))
}

// asOwner sends body to the router signed in as the account.
func (e selfServiceEnv) asOwner(c *qt.C, method, path string, body any) *httptest.ResponseRecorder {
	c.Helper()
	req := e.request(c, method, path, body)
	token := jwt.NewWithClaims(jwt.SigningMethodHS256, jwt.MapClaims{
		"user_id":    e.user.ID,
		"token_type": "access",
		"exp":        time.Now().Add(time.Hour).Unix(),
	})
	req.Header.Set("Authorization", "Bearer "+must.Must(token.SignedString(testJWTSecret)))
	return e.serve(req)
}

func (e selfServiceEnv) request(c *qt.C, method, path string, body any) *http.Request {
	c.Helper()
	raw, err := json.Marshal(body)
	c.Assert(err, qt.IsNil)
	req := httptest.NewRequest(method, path, bytes.NewReader(raw))
	req.Header.Set("Content-Type", "application/json")
	return req
}

func (e selfServiceEnv) serve(req *http.Request) *httptest.ResponseRecorder {
	rr := httptest.NewRecorder()
	e.router.ServeHTTP(rr, req)
	return rr
}

func (e selfServiceEnv) stored(c *qt.C) *models.User {
	c.Helper()
	stored, err := e.users.Get(context.Background(), e.user.ID)
	c.Assert(err, qt.IsNil)
	return stored
}

// checkBlockedWithoutSession checks that the block stayed and that no
// session of the account survived the sign-in.
func checkBlockedWithoutSession(c *qt.C, users registry.UserRegistry, refreshTokens registry.RefreshTokenRegistry, userID string) {
	c.Helper()
	stored, err := users.Get(context.Background(), userID)
	c.Assert(err, qt.IsNil)
	c.Assert(stored.IsActive, qt.IsFalse)
	live, err := refreshTokens.ListActiveByUserID(context.Background(), userID)
	c.Assert(err, qt.IsNil)
	c.Assert(live, qt.HasLen, 0)
}

// enrollMFA turns on TOTP for the account and returns its backup codes.
func (e selfServiceEnv) enrollMFA(c *qt.C) []string {
	c.Helper()
	setup := e.asOwner(c, http.MethodPost, "/mfa/setup", nil)
	c.Assert(setup.Code, qt.Equals, http.StatusOK, qt.Commentf(setup.Body.String()))
	var secret apiserver.MFASetupResponse
	c.Assert(json.Unmarshal(setup.Body.Bytes(), &secret), qt.IsNil)
	code, err := totp.GenerateCodeCustom(secret.Secret, time.Now(), totp.ValidateOpts{
		Period: 30, Digits: otp.DigitsSix, Algorithm: otp.AlgorithmSHA1,
	})
	c.Assert(err, qt.IsNil)
	verify := e.asOwner(c, http.MethodPost, "/mfa/verify", apiserver.MFAVerifyRequest{Code: code})
	c.Assert(verify.Code, qt.Equals, http.StatusOK, qt.Commentf(verify.Body.String()))
	var enabled apiserver.MFAVerifyResponse
	c.Assert(json.Unmarshal(verify.Body.Bytes(), &enabled), qt.IsNil)
	c.Assert(enabled.BackupCodes, qt.Not(qt.HasLen), 0)
	return enabled.BackupCodes
}

func TestLogin_BlockDuringSignInStaysAndEndsTheSession(t *testing.T) {
	c := qt.New(t)
	env := newSelfServiceEnv(c)
	env.gate.blockNextRead(env.user.ID)

	rr := env.post(c, "/login", map[string]string{"email": env.user.Email, "password": selfServicePassword})

	c.Assert(rr.Code, qt.Equals, http.StatusForbidden)
	checkBlockedWithoutSession(c, env.users, env.refreshTokens, env.user.ID)
}

func TestLoginMFA_BlockDuringSignInStaysAndEndsTheSession(t *testing.T) {
	c := qt.New(t)
	mfaService := must.Must(services.NewMFAService(testJWTSecret))
	env := newSelfServiceEnv(c, func(p *apiserver.AuthParams) {
		p.MFARegistry = memory.NewUserMFASecretRegistry()
		p.MFAService = mfaService
	})
	backupCodes := env.enrollMFA(c)
	first := env.post(c, "/login", map[string]string{"email": env.user.Email, "password": selfServicePassword})
	c.Assert(first.Code, qt.Equals, http.StatusOK, qt.Commentf(first.Body.String()))
	var challenge apiserver.LoginMFARequiredResponse
	c.Assert(json.Unmarshal(first.Body.Bytes(), &challenge), qt.IsNil)
	env.gate.blockNextRead(env.user.ID)

	rr := env.post(c, "/login/mfa", apiserver.LoginMFARequest{MFAToken: challenge.MFAToken, BackupCode: backupCodes[0]})

	c.Assert(rr.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rr.Body.String()))
	checkBlockedWithoutSession(c, env.users, env.refreshTokens, env.user.ID)
}

func TestMagicLinkVerify_BlockDuringSignInStaysAndEndsTheSession(t *testing.T) {
	c := qt.New(t)
	links := memory.NewMagicLinkTokenRegistry()
	env := newSelfServiceEnv(c, func(p *apiserver.AuthParams) {
		p.MagicLinkRegistry = links
		p.MagicLinkLoginEnabled = true
	})
	token := must.Must(models.GenerateMagicLinkToken())
	_, err := links.Create(context.Background(), models.MagicLinkToken{
		UserID:    env.user.ID,
		TenantID:  env.user.TenantID,
		Email:     env.user.Email,
		Token:     token,
		ExpiresAt: time.Now().Add(15 * time.Minute),
	})
	c.Assert(err, qt.IsNil)
	env.gate.blockNextRead(env.user.ID)

	rr := env.post(c, "/magic-link/verify", map[string]string{"token": token})

	c.Assert(rr.Code, qt.Equals, http.StatusForbidden, qt.Commentf(rr.Body.String()))
	checkBlockedWithoutSession(c, env.users, env.refreshTokens, env.user.ID)
}

func TestOAuthCallback_BlockDuringSignInStaysAndEndsTheSession(t *testing.T) {
	c := qt.New(t)
	var gate *blockAfterRead
	f := newOAuthFixture(t, oauthFixtureOpts{wrapUsers: func(users registry.UserRegistry) registry.UserRegistry {
		gate = &blockAfterRead{UserRegistry: users}
		return gate
	}})
	gate.sessions = f.refreshTokenReg
	user := f.seedUser("alice@example.com", true)
	f.seedIdentity(user, models.OAuthProviderGoogle, "google-sub-1", "alice@example.com")
	gate.blockNextRead(user.ID)

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-1", state)

	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	c.Assert(rec.Header().Get("Location"), qt.Equals, "/login?oauth_error=account_disabled")
	checkBlockedWithoutSession(c, f.userRegistry, f.refreshTokenReg, user.ID)
}

func TestRefresh_BlockDuringRotationEndsTheSession(t *testing.T) {
	c := qt.New(t)
	env := newSelfServiceEnv(c)
	login := env.post(c, "/login", map[string]string{"email": env.user.Email, "password": selfServicePassword})
	c.Assert(login.Code, qt.Equals, http.StatusOK, qt.Commentf(login.Body.String()))
	var cookie *http.Cookie
	for _, sc := range login.Result().Cookies() {
		if sc.Name == "refresh_token" && sc.Value != "" {
			cookie = sc
		}
	}
	c.Assert(cookie, qt.IsNotNil)
	env.gate.blockNextRead(env.user.ID)

	req := env.request(c, http.MethodPost, "/refresh", nil)
	req.AddCookie(cookie)
	rr := env.serve(req)

	c.Assert(rr.Code, qt.Equals, http.StatusUnauthorized, qt.Commentf(rr.Body.String()))
	checkBlockedWithoutSession(c, env.users, env.refreshTokens, env.user.ID)
}

func TestUpdateCurrentUser_BlockAfterAuthenticationStays(t *testing.T) {
	c := qt.New(t)
	env := newSelfServiceEnv(c)
	env.gate.blockNextRead(env.user.ID)

	rr := env.asOwner(c, http.MethodPut, "/me", map[string]string{"name": "Renamed"})

	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
	stored := env.stored(c)
	c.Assert(stored.Name, qt.Equals, "Renamed")
	c.Assert(stored.IsActive, qt.IsFalse)
}

func TestChangePassword_BlockAfterAuthenticationStays(t *testing.T) {
	c := qt.New(t)
	env := newSelfServiceEnv(c)
	env.gate.blockNextRead(env.user.ID)

	rr := env.asOwner(c, http.MethodPost, "/change-password",
		map[string]string{"current_password": selfServicePassword, "new_password": "Orchard-Velvet-27"})

	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
	stored := env.stored(c)
	c.Assert(stored.CheckPassword("Orchard-Velvet-27"), qt.IsTrue)
	c.Assert(stored.IsActive, qt.IsFalse)
}
