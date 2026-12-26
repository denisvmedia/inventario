package apiserver_test

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-chi/chi/v5"
	"github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/appctx"
	csrfinmemory "go.5x5.cz/inventario/csrf/inmemory"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	memreg "go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
	oauthsvc "go.5x5.cz/inventario/services/oauth"
)

// stubProvider is a deterministic oauthsvc.Provider used by every OAuth
// handler test. Exchange returns a fixed Profile (settable per-test via
// the embedded `profile` field) and a sticky error so individual cases
// can exercise the exchange-failure branch without standing up a real
// Google/GitHub stub server.
//
// Why a struct stub and not a server: the handler tests are about
// branch coverage in apiserver/oauth.go; the wire-level provider
// behaviour is exercised by services/oauth/{google,github}_test.go. A
// struct stub keeps every test single-process and removes a flaky
// network round-trip.
type stubProvider struct {
	name     models.OAuthProvider
	profile  oauthsvc.Profile
	exchErr  error
	authBase string
	// redirectURL is empty for a callback at the host that httptest requests have.
	redirectURL string
}

func (s *stubProvider) Name() models.OAuthProvider { return s.name }

func (s *stubProvider) RedirectURL() string {
	if s.redirectURL != "" {
		return s.redirectURL
	}
	return "https://example.com/api/v1/auth/oauth/" + string(s.name) + "/callback"
}

func (s *stubProvider) AuthCodeURL(state, codeChallenge string) string {
	base := s.authBase
	if base == "" {
		base = "https://example-provider.test/authorize"
	}
	v := url.Values{}
	v.Set("state", state)
	v.Set("code_challenge", codeChallenge)
	v.Set("code_challenge_method", "S256")
	return base + "?" + v.Encode()
}

func (s *stubProvider) Exchange(_ context.Context, _, _ string) (oauthsvc.Profile, error) {
	if s.exchErr != nil {
		return oauthsvc.Profile{}, s.exchErr
	}
	return s.profile, nil
}

// stubAuditLogger is the spy that captures AuthEvents the handler sent
// via api.auth.logAuth. SEC-3 + SEC-1 tests assert that link/unlink and
// MFA-refused branches write an audit row with the right Action.
type stubAuditLogger struct {
	mu     sync.Mutex
	events []services.AuthEvent
	admin  []services.AdminEvent
}

func (s *stubAuditLogger) LogAuth(_ context.Context, ev services.AuthEvent) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.events = append(s.events, ev)
}

func (s *stubAuditLogger) LogAdmin(_ context.Context, ev services.AdminEvent) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.admin = append(s.admin, ev)
}

func (s *stubAuditLogger) snapshotEvents() []services.AuthEvent {
	s.mu.Lock()
	defer s.mu.Unlock()
	out := make([]services.AuthEvent, len(s.events))
	copy(out, s.events)
	return out
}

func (s *stubAuditLogger) actions() []string {
	out := []string{}
	for _, ev := range s.snapshotEvents() {
		out = append(out, ev.Action)
	}
	return out
}

// oauthFixture assembles the router + registries the OAuth handlers
// need. Tests reach into the fixture to (a) seed a user / identity row,
// (b) sign a state token + return its raw value for the request cookie,
// (c) inspect the audit + login_events spies after the call.
type oauthFixture struct {
	t           *testing.T
	jwtSecret   []byte
	stateSigner *oauthsvc.StateSigner
	providers   *oauthsvc.Registry
	stub        *stubProvider

	userRegistry       *memreg.UserRegistry
	identityRegistry   *memreg.OAuthIdentityRegistry
	loginEventRegistry *memreg.LoginEventRegistry
	mfaRegistry        *memreg.UserMFASecretRegistry
	refreshTokenReg    *memreg.RefreshTokenRegistry
	auditLogger        *stubAuditLogger
	tenant             *models.Tenant
	router             chi.Router
}

// oauthFixtureOpts customizes the fixture. Zero values are the
// "happy path" defaults (sign-in flow against a Google stub returning a
// verified email).
type oauthFixtureOpts struct {
	// stubProfile overrides the default Google profile returned by
	// Exchange. Leave zero for the default verified profile.
	stubProfile *oauthsvc.Profile
	// stubExchErr forces Exchange to fail.
	stubExchErr error
	// registrationMode is the fixture tenant's registration mode. Zero
	// leaves it empty, which resolveRegistrationMode treats as closed, so a
	// test that expects a new account has to ask for open or approval.
	registrationMode models.RegistrationMode
	// failIdentityCreate makes every identity write fail, to exercise the
	// sign-up path's cleanup.
	failIdentityCreate bool
	// wrapUsers, when set, wraps the user registry the handlers read and
	// write; the fixture's userRegistry stays the memory registry under it.
	wrapUsers func(registry.UserRegistry) registry.UserRegistry
	// tenants, when set, is the tenant registry the handlers read. The
	// request's tenant is the fixture's active tenant either way.
	tenants registry.TenantRegistry
}

// failingIdentityStore is the identity registry with a Create that always
// fails; everything else reaches the memory registry underneath.
type failingIdentityStore struct {
	*memreg.OAuthIdentityRegistry
}

func (failingIdentityStore) Create(context.Context, models.OAuthIdentity) (*models.OAuthIdentity, error) {
	return nil, errors.New("identity store unavailable")
}

const oauthTestTenantID = "test-tenant-id"

func newOAuthFixture(t *testing.T, opts oauthFixtureOpts) *oauthFixture {
	t.Helper()

	jwtSecret := []byte("test-secret-32-bytes-minimum-length")

	// Stateful state signer — the production HMAC key is 32+ bytes; the
	// tests reuse the JWT secret since both inputs are opaque random
	// bytes from the bootstrap's perspective.
	signer, err := oauthsvc.NewStateSigner(jwtSecret)
	if err != nil {
		t.Fatalf("new state signer: %v", err)
	}

	stub := &stubProvider{
		name: models.OAuthProviderGoogle,
		profile: oauthsvc.Profile{
			ProviderUserID: "google-sub-1",
			Email:          "alice@example.com",
			EmailVerified:  true,
			DisplayName:    "Alice",
		},
	}
	if opts.stubProfile != nil {
		stub.profile = *opts.stubProfile
	}
	if opts.stubExchErr != nil {
		stub.exchErr = opts.stubExchErr
	}

	reg := oauthsvc.NewRegistry()
	if err := reg.Register(stub); err != nil {
		t.Fatalf("register stub provider: %v", err)
	}

	userReg := memreg.NewUserRegistry()
	identityReg := memreg.NewOAuthIdentityRegistry()
	loginEventReg := memreg.NewLoginEventRegistry()
	mfaReg := memreg.NewUserMFASecretRegistry()
	refreshReg := memreg.NewRefreshTokenRegistry()

	audit := &stubAuditLogger{}

	var identityStore registry.OAuthIdentityRegistry = identityReg
	if opts.failIdentityCreate {
		identityStore = failingIdentityStore{identityReg}
	}

	var users registry.UserRegistry = userReg
	if opts.wrapUsers != nil {
		users = opts.wrapUsers(userReg)
	}

	authHandler := apiserver.Auth(apiserver.AuthParams{
		UserRegistry:          users,
		RefreshTokenRegistry:  refreshReg,
		LoginEventRegistry:    loginEventReg,
		MFARegistry:           mfaReg,
		CSRFService:           csrfinmemory.New(),
		AuditService:          audit,
		JWTSecret:             jwtSecret,
		OAuthRegistry:         reg,
		OAuthStateSigner:      signer,
		OAuthIdentityRegistry: identityStore,
		TenantRegistry:        opts.tenants,
	})

	tenant := &models.Tenant{
		EntityID:         models.EntityID{ID: oauthTestTenantID},
		Status:           models.TenantStatusActive,
		RegistrationMode: opts.registrationMode,
	}

	router := chi.NewRouter()
	router.Use(func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			ctx := apiserver.WithTenant(r.Context(), tenant)
			next.ServeHTTP(w, r.WithContext(ctx))
		})
	})
	router.Route("/auth", authHandler)

	return &oauthFixture{
		t:                  t,
		jwtSecret:          jwtSecret,
		stateSigner:        signer,
		providers:          reg,
		stub:               stub,
		userRegistry:       userReg,
		identityRegistry:   identityReg,
		loginEventRegistry: loginEventReg,
		mfaRegistry:        mfaReg,
		refreshTokenReg:    refreshReg,
		auditLogger:        audit,
		tenant:             tenant,
		router:             router,
	}
}

// seedUser stores a user with the given email + IsActive into the
// fixture's UserRegistry and returns the persisted row (with the
// registry-assigned ID).
func (f *oauthFixture) seedUser(email string, isActive bool) *models.User {
	f.t.Helper()
	u := models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			TenantID: oauthTestTenantID,
		},
		Email:    strings.ToLower(strings.TrimSpace(email)),
		Name:     "Test User",
		IsActive: isActive,
	}
	if err := u.SetPassword("Lantern-Pebble-42"); err != nil {
		f.t.Fatalf("seed user: set password: %v", err)
	}
	created, err := f.userRegistry.Create(context.Background(), u)
	if err != nil {
		f.t.Fatalf("seed user: create: %v", err)
	}
	return created
}

// seedOAuthOnlyUser is the OAuth-only sign-up flavour: a user with no
// password hash (PasswordHash == ""). The default seedUser sets a
// password; the unlink-last-method test needs the empty-hash case.
func (f *oauthFixture) seedOAuthOnlyUser(email string, isActive bool) *models.User {
	f.t.Helper()
	u := models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			TenantID: oauthTestTenantID,
		},
		Email:    strings.ToLower(strings.TrimSpace(email)),
		Name:     "OAuth Only User",
		IsActive: isActive,
	}
	created, err := f.userRegistry.Create(context.Background(), u)
	if err != nil {
		f.t.Fatalf("seed oauth-only user: %v", err)
	}
	return created
}

// seedIdentity persists an OAuthIdentity row for user / provider /
// providerUserID.
func (f *oauthFixture) seedIdentity(user *models.User, provider models.OAuthProvider, providerUserID, email string) *models.OAuthIdentity {
	f.t.Helper()
	identity := models.OAuthIdentity{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: user.TenantID},
		UserID:              user.ID,
		Provider:            provider,
		ProviderUserID:      providerUserID,
		Email:               email,
	}
	created, err := f.identityRegistry.Create(context.Background(), identity)
	if err != nil {
		f.t.Fatalf("seed identity: %v", err)
	}
	return created
}

// enableMFA writes a fully-enrolled UserMFASecret row so api.auth.userMFAEnabled
// returns true for user.
func (f *oauthFixture) enableMFA(user *models.User) {
	f.t.Helper()
	now := time.Now()
	row := models.UserMFASecret{
		TenantUserAwareEntityID: models.TenantUserAwareEntityID{
			TenantID: user.TenantID,
			UserID:   user.ID,
		},
		SecretEncrypted: "ignored-by-stub",
		EnabledAt:       &now,
	}
	if _, err := f.mfaRegistry.Create(context.Background(), row); err != nil {
		f.t.Fatalf("enable mfa: %v", err)
	}
}

// signState mints a valid OAuth state token for provider, returning the
// raw signed value (used both as the URL `state` query param and as the
// cookie value).
func (f *oauthFixture) signState(provider models.OAuthProvider, linkUserID string) string {
	f.t.Helper()
	nonce, err := oauthsvc.NewNonce()
	if err != nil {
		f.t.Fatalf("nonce: %v", err)
	}
	pkce, err := oauthsvc.NewPKCE()
	if err != nil {
		f.t.Fatalf("pkce: %v", err)
	}
	st := oauthsvc.State{
		Provider:   string(provider),
		Nonce:      nonce,
		Verifier:   pkce.Verifier,
		LinkUserID: linkUserID,
	}
	signed, err := f.stateSigner.Sign(st)
	if err != nil {
		f.t.Fatalf("sign state: %v", err)
	}
	return signed
}

// bearerToken mints an access JWT for the given user — matches the
// access token the production RequireAuth middleware accepts.
func (f *oauthFixture) bearerToken(user *models.User) string {
	f.t.Helper()
	token := jwt.NewWithClaims(jwt.SigningMethodHS256, jwt.MapClaims{
		"jti":        uuid.New().String(),
		"user_id":    user.ID,
		"token_type": "access",
		"iat":        time.Now().Unix(),
		"exp":        time.Now().Add(5 * time.Minute).Unix(),
	})
	signed, err := token.SignedString(f.jwtSecret)
	if err != nil {
		f.t.Fatalf("sign bearer: %v", err)
	}
	return signed
}

// callCallback issues a GET against /auth/oauth/{provider}/callback with
// the supplied state, code, and optional state cookie value. When
// cookieValue is empty, no cookie is attached (the "cookie missing"
// case). Returns the recorder.
func (f *oauthFixture) callCallback(provider models.OAuthProvider, state, code, cookieValue string) *httptest.ResponseRecorder {
	f.t.Helper()
	u := "/auth/oauth/" + string(provider) + "/callback?state=" + url.QueryEscape(state) + "&code=" + url.QueryEscape(code)
	req := httptest.NewRequest(http.MethodGet, u, nil)
	if cookieValue != "" {
		// #nosec G124 -- test-only cookie added to a httptest.NewRequest; transport security is irrelevant here.
		req.AddCookie(&http.Cookie{Name: "oauth_state", Value: cookieValue})
	}
	rec := httptest.NewRecorder()
	f.router.ServeHTTP(rec, req)
	return rec
}

// callLinkStart issues GET /auth/oauth/{provider}/link/start. The caller may
// authenticate via a Bearer header (pass a non-empty bearer) and/or via
// cookies (pass refresh / impersonation cookies). Pass neither to exercise
// the no-session branch. link/start is reached by a top-level browser
// navigation in production, so the refresh-cookie path is the realistic one.
func (f *oauthFixture) callLinkStart(provider models.OAuthProvider, bearer string, cookies ...*http.Cookie) *httptest.ResponseRecorder {
	f.t.Helper()
	req := httptest.NewRequest(http.MethodGet, "/auth/oauth/"+string(provider)+"/link/start", nil)
	if bearer != "" {
		req.Header.Set("Authorization", "Bearer "+bearer)
	}
	for _, c := range cookies {
		req.AddCookie(c)
	}
	rec := httptest.NewRecorder()
	f.router.ServeHTTP(rec, req)
	return rec
}

// refreshCookie persists a valid refresh-token row for user and returns the
// matching cookie (raw token in the value, the way the browser sends it).
// This is the credential link/start resolves a top-level navigation against.
func (f *oauthFixture) refreshCookie(user *models.User) *http.Cookie {
	f.t.Helper()
	return f.refreshCookieExpiring(user, time.Now().Add(24*time.Hour))
}

// refreshCookieExpiring is refreshCookie with an explicit expiry so tests can
// exercise the expired/invalid branch.
func (f *oauthFixture) refreshCookieExpiring(user *models.User, expiresAt time.Time) *http.Cookie {
	f.t.Helper()
	raw, tokenHash, err := models.GenerateRefreshToken()
	if err != nil {
		f.t.Fatalf("generate refresh token: %v", err)
	}
	rt := models.RefreshToken{
		TenantUserAwareEntityID: models.TenantUserAwareEntityID{
			TenantID: user.TenantID,
			UserID:   user.ID,
		},
		TokenHash: tokenHash,
		ExpiresAt: expiresAt,
	}
	if _, err := f.refreshTokenReg.Create(context.Background(), rt); err != nil {
		f.t.Fatalf("create refresh token: %v", err)
	}
	// #nosec G124 -- test-only cookie added to a httptest request; transport security is irrelevant here.
	return &http.Cookie{Name: appctx.RefreshTokenCookieName, Value: raw}
}

// callUnlink issues DELETE /auth/oauth/{provider} as the supplied user.
func (f *oauthFixture) callUnlink(provider models.OAuthProvider, bearer string) *httptest.ResponseRecorder {
	f.t.Helper()
	req := httptest.NewRequest(http.MethodDelete, "/auth/oauth/"+string(provider), nil)
	if bearer != "" {
		req.Header.Set("Authorization", "Bearer "+bearer)
	}
	rec := httptest.NewRecorder()
	f.router.ServeHTTP(rec, req)
	return rec
}

// loginEvents lists every login_event row written during the test.
func (f *oauthFixture) loginEvents() []*models.LoginEvent {
	rows, err := f.loginEventRegistry.List(context.Background())
	if err != nil {
		f.t.Fatalf("list login events: %v", err)
	}
	return rows
}

// listIdentities returns every identity row currently linked to user.
func (f *oauthFixture) listIdentities(user *models.User) []*models.OAuthIdentity {
	f.t.Helper()
	rows, err := f.identityRegistry.ListByUser(context.Background(), user.TenantID, user.ID)
	if err != nil {
		f.t.Fatalf("list identities: %v", err)
	}
	return rows
}

// =============================================================================
// Sign-in branch coverage
// =============================================================================

func TestOAuthCallback_ExistingIdentity_SignsIn(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	user := f.seedUser("alice@example.com", true)
	f.seedIdentity(user, models.OAuthProviderGoogle, "google-sub-1", "alice@example.com")

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-1", state)

	// Existing identity: handler 302s the user back to the FE app root and
	// mints a refresh cookie. No tokens are written into the body — the
	// FE picks them up on the next /auth/me round-trip.
	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	c.Assert(rec.Header().Get("Location"), qt.Equals, "/")

	cookies := rec.Result().Cookies()
	hasRefresh := false
	for _, cookie := range cookies {
		if cookie.Name == "refresh_token" && cookie.Value != "" {
			hasRefresh = true
		}
	}
	c.Assert(hasRefresh, qt.IsTrue)

	// login_events: one row, outcome=ok, method=oauth_google.
	events := f.loginEvents()
	c.Assert(events, qt.HasLen, 1)
	c.Assert(events[0].Outcome, qt.Equals, models.LoginOutcomeOK)
	c.Assert(events[0].Method, qt.Equals, models.LoginMethodOAuthGoogle)
}

func TestOAuthCallback_EmailVerifiedMatch_AutoLinks(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	user := f.seedUser("alice@example.com", true)

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-2", state)

	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	c.Assert(rec.Header().Get("Location"), qt.Equals, "/")

	// Identity row was auto-linked to the existing user.
	rows := f.listIdentities(user)
	c.Assert(rows, qt.HasLen, 1)
	c.Assert(rows[0].Provider, qt.Equals, models.OAuthProviderGoogle)
	c.Assert(rows[0].ProviderUserID, qt.Equals, "google-sub-1")
}

func TestOAuthCallback_EmailUnverified_RedirectsToLinkRequired(t *testing.T) {
	c := qt.New(t)
	profile := oauthsvc.Profile{
		ProviderUserID: "google-sub-unverified",
		Email:          "bob@example.com",
		EmailVerified:  false,
		DisplayName:    "Bob",
	}
	f := newOAuthFixture(t, oauthFixtureOpts{stubProfile: &profile})

	user := f.seedUser("bob@example.com", true)

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-3", state)

	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	loc, err := url.Parse(rec.Header().Get("Location"))
	c.Assert(err, qt.IsNil)
	c.Assert(loc.Path, qt.Equals, "/login")
	c.Assert(loc.Query().Get("oauth_link_required"), qt.Equals, "1")
	c.Assert(loc.Query().Get("email"), qt.Equals, "bob@example.com")
	c.Assert(loc.Query().Get("provider"), qt.Equals, "google") // REV-3

	// No identity row created.
	rows := f.listIdentities(user)
	c.Assert(rows, qt.HasLen, 0)

	// login_events captured the email_not_verified branch.
	events := f.loginEvents()
	c.Assert(events, qt.HasLen, 1)
	c.Assert(events[0].Outcome, qt.Equals, models.LoginOutcomeEmailNotVerified)
	c.Assert(events[0].Method, qt.Equals, models.LoginMethodOAuthGoogle)
}

func TestOAuthCallback_DeactivatedUserEmailMatch_Refused(t *testing.T) {
	// SEC-2: a local user matching the verified provider email but
	// IsActive=false must not be auto-linked. Handler 302s to /login with
	// oauth_error=account_disabled and records account_disabled.
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	user := f.seedUser("disabled@example.com", false)
	// Override stub profile to match the disabled user's email.
	f.stub.profile = oauthsvc.Profile{
		ProviderUserID: "google-sub-disabled",
		Email:          "disabled@example.com",
		EmailVerified:  true,
		DisplayName:    "Disabled",
	}

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-disabled", state)

	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	loc, err := url.Parse(rec.Header().Get("Location"))
	c.Assert(err, qt.IsNil)
	c.Assert(loc.Path, qt.Equals, "/login")
	c.Assert(loc.Query().Get("oauth_error"), qt.Equals, "account_disabled")

	// No identity row was created.
	rows := f.listIdentities(user)
	c.Assert(rows, qt.HasLen, 0)

	// login_events captured the disabled branch.
	events := f.loginEvents()
	c.Assert(events, qt.HasLen, 1)
	c.Assert(events[0].Outcome, qt.Equals, models.LoginOutcomeAccountDisabled)
}

func TestOAuthCallback_MFAEnrolled_RefusesOAuthOnlySignIn(t *testing.T) {
	// SEC-1: a user with TOTP enrolled cannot be signed in via OAuth-only
	// — the callback 302s to /login?mfa_required=1 and never mints a
	// refresh cookie.
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	user := f.seedUser("alice@example.com", true)
	f.seedIdentity(user, models.OAuthProviderGoogle, "google-sub-1", "alice@example.com")
	f.enableMFA(user)

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-mfa", state)

	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	loc, err := url.Parse(rec.Header().Get("Location"))
	c.Assert(err, qt.IsNil)
	c.Assert(loc.Path, qt.Equals, "/login")
	c.Assert(loc.Query().Get("mfa_required"), qt.Equals, "1")
	c.Assert(loc.Query().Get("oauth_provider"), qt.Equals, "google")
	// Email is masked: keep the first char, then "...", then the domain.
	c.Assert(loc.Query().Get("email"), qt.Equals, "a...@example.com")

	// No refresh cookie issued — token-issue path was skipped.
	for _, cookie := range rec.Result().Cookies() {
		c.Assert(cookie.Name, qt.Not(qt.Equals), "refresh_token")
	}

	// login_events row with outcome=mfa_required + method=oauth_google.
	events := f.loginEvents()
	c.Assert(events, qt.HasLen, 1)
	c.Assert(events[0].Outcome, qt.Equals, models.LoginOutcomeMFARequired)
	c.Assert(events[0].Method, qt.Equals, models.LoginMethodOAuthGoogle)

	// Audit row written (the "oauth_login_mfa_required" verb).
	actions := f.auditLogger.actions()
	c.Assert(actions, qt.Contains, "oauth_login_mfa_required")
}

func TestOAuthCallback_NoMatch_ProvisionsNewUser(t *testing.T) {
	c := qt.New(t)
	profile := oauthsvc.Profile{
		ProviderUserID: "google-sub-new",
		Email:          "newuser@example.com",
		EmailVerified:  true,
		DisplayName:    "New User",
	}
	f := newOAuthFixture(t, oauthFixtureOpts{stubProfile: &profile, registrationMode: models.RegistrationModeOpen})

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-new", state)

	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	c.Assert(rec.Header().Get("Location"), qt.Equals, "/")

	// User provisioned: no password hash, active, identity linked.
	created, err := f.userRegistry.GetByEmail(context.Background(), oauthTestTenantID, "newuser@example.com")
	c.Assert(err, qt.IsNil)
	c.Assert(created.PasswordHash, qt.Equals, "")
	c.Assert(created.IsActive, qt.IsTrue)
	c.Assert(created.Email, qt.Equals, "newuser@example.com")

	rows := f.listIdentities(created)
	c.Assert(rows, qt.HasLen, 1)
	c.Assert(rows[0].Provider, qt.Equals, models.OAuthProviderGoogle)

	c.Assert(f.auditLogger.actions(), qt.Contains, "oauth_register")
}

// A provider's display name is whatever its user typed there. A name the
// account could not keep as it is (a control character, more than 100
// characters, nothing but control characters) is made to fit, so the sign-up
// goes through instead of failing on the name.
func TestOAuthCallback_NoMatch_ProvisionsUserWithAFittingName(t *testing.T) {
	for _, tc := range []struct {
		name        string
		displayName string
		want        string
	}{
		{name: "a NUL", displayName: "New\x00User", want: "New User"},
		{name: "line breaks and a tab", displayName: " New\r\n\tUser\n", want: "New User"},
		{name: "over 100 characters", displayName: strings.Repeat("ž", 101), want: strings.Repeat("ž", 100)},
		{name: "only control characters", displayName: "\x00\x01", want: "fitting-name"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			profile := oauthsvc.Profile{
				ProviderUserID: "google-sub-fitting-name",
				Email:          "fitting-name@example.com",
				EmailVerified:  true,
				DisplayName:    tc.displayName,
			}
			f := newOAuthFixture(t, oauthFixtureOpts{stubProfile: &profile, registrationMode: models.RegistrationModeOpen})

			state := f.signState(models.OAuthProviderGoogle, "")
			rec := f.callCallback(models.OAuthProviderGoogle, state, "code-fitting-name", state)

			c.Assert(rec.Code, qt.Equals, http.StatusFound)
			c.Assert(rec.Header().Get("Location"), qt.Equals, "/")
			created, err := f.userRegistry.GetByEmail(context.Background(), oauthTestTenantID, "fitting-name@example.com")
			c.Assert(err, qt.IsNil)
			c.Assert(created.Name, qt.Equals, tc.want)
		})
	}
}

// =============================================================================
// Registration mode on OAuth sign-up
// =============================================================================

func TestOAuthCallback_NoMatch_RegistrationNotAccepted_Refused(t *testing.T) {
	// A tenant that does not accept sign-ups must not get a new account
	// through OAuth either. An empty or unknown mode fails closed, as it
	// does on POST /register.
	modes := []struct {
		name string
		mode models.RegistrationMode
	}{
		{name: "closed", mode: models.RegistrationModeClosed},
		{name: "empty mode", mode: ""},
		{name: "unknown mode", mode: models.RegistrationMode("bogus")},
	}
	for _, tc := range modes {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			profile := oauthsvc.Profile{
				ProviderUserID: "google-sub-stranger",
				Email:          "stranger@example.com",
				EmailVerified:  true,
				DisplayName:    "Stranger",
			}
			f := newOAuthFixture(t, oauthFixtureOpts{stubProfile: &profile, registrationMode: tc.mode})

			state := f.signState(models.OAuthProviderGoogle, "")
			rec := f.callCallback(models.OAuthProviderGoogle, state, "code-stranger", state)

			c.Assert(rec.Code, qt.Equals, http.StatusFound)
			loc, err := url.Parse(rec.Header().Get("Location"))
			c.Assert(err, qt.IsNil)
			c.Assert(loc.Path, qt.Equals, "/login")
			c.Assert(loc.Query().Get("oauth_error"), qt.Equals, "registration_closed")

			// No session, no user, no identity.
			for _, cookie := range rec.Result().Cookies() {
				c.Assert(cookie.Name, qt.Not(qt.Equals), "refresh_token")
			}
			_, err = f.userRegistry.GetByEmail(context.Background(), oauthTestTenantID, "stranger@example.com")
			c.Assert(err, qt.IsNotNil)
			all, err := f.identityRegistry.List(context.Background())
			c.Assert(err, qt.IsNil)
			c.Assert(all, qt.HasLen, 0)

			// The refusal is audited as a failed oauth_register.
			events := f.auditLogger.snapshotEvents()
			c.Assert(events, qt.HasLen, 1)
			c.Assert(events[0].Action, qt.Equals, "oauth_register")
			c.Assert(events[0].Success, qt.IsFalse)
			c.Assert(events[0].UserID, qt.IsNil)
		})
	}
}

func TestOAuthCallback_ClosedMode_ExistingUsersStillSignIn(t *testing.T) {
	// The mode only gates new accounts. An existing identity signs in and a
	// verified email match auto-links, both in a closed tenant.
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{registrationMode: models.RegistrationModeClosed})

	user := f.seedUser("alice@example.com", true)

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-closed-1", state)
	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	c.Assert(rec.Header().Get("Location"), qt.Equals, "/")
	c.Assert(f.listIdentities(user), qt.HasLen, 1)

	state = f.signState(models.OAuthProviderGoogle, "")
	rec = f.callCallback(models.OAuthProviderGoogle, state, "code-closed-2", state)
	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	c.Assert(rec.Header().Get("Location"), qt.Equals, "/")
}

func TestOAuthCallback_NoMatch_ApprovalMode_CreatesInactiveUser(t *testing.T) {
	// Approval mode: the account is created inactive with the identity
	// linked, no session is issued, and the browser lands on the login page
	// with the pending_approval banner.
	c := qt.New(t)
	profile := oauthsvc.Profile{
		ProviderUserID: "google-sub-pending",
		Email:          "pending@example.com",
		EmailVerified:  true,
		DisplayName:    "Pending",
	}
	f := newOAuthFixture(t, oauthFixtureOpts{stubProfile: &profile, registrationMode: models.RegistrationModeApproval})

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-pending", state)

	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	loc, err := url.Parse(rec.Header().Get("Location"))
	c.Assert(err, qt.IsNil)
	c.Assert(loc.Path, qt.Equals, "/login")
	c.Assert(loc.Query().Get("oauth_error"), qt.Equals, "pending_approval")

	for _, cookie := range rec.Result().Cookies() {
		c.Assert(cookie.Name, qt.Not(qt.Equals), "refresh_token")
	}

	created, err := f.userRegistry.GetByEmail(context.Background(), oauthTestTenantID, "pending@example.com")
	c.Assert(err, qt.IsNil)
	c.Assert(created.IsActive, qt.IsFalse)
	rows := f.listIdentities(created)
	c.Assert(rows, qt.HasLen, 1)
	c.Assert(rows[0].ProviderUserID, qt.Equals, "google-sub-pending")

	c.Assert(f.auditLogger.actions(), qt.Contains, "oauth_register")

	// Signing in again before approval goes through the existing-identity
	// branch and is refused with the account_disabled banner.
	state = f.signState(models.OAuthProviderGoogle, "")
	rec = f.callCallback(models.OAuthProviderGoogle, state, "code-pending-again", state)
	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	loc, err = url.Parse(rec.Header().Get("Location"))
	c.Assert(err, qt.IsNil)
	c.Assert(loc.Query().Get("oauth_error"), qt.Equals, "account_disabled")

	// Once an administrator activates the account, the same identity signs in.
	created.IsActive = true
	_, err = f.userRegistry.Update(context.Background(), *created)
	c.Assert(err, qt.IsNil)
	state = f.signState(models.OAuthProviderGoogle, "")
	rec = f.callCallback(models.OAuthProviderGoogle, state, "code-approved", state)
	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	c.Assert(rec.Header().Get("Location"), qt.Equals, "/")
}

func TestOAuthCallback_ExistingIdentity_InactiveUser_Refused(t *testing.T) {
	// A deactivated user with a linked identity gets the account_disabled
	// banner and a login event, not a bare 403 page.
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	user := f.seedUser("alice@example.com", false)
	f.seedIdentity(user, models.OAuthProviderGoogle, "google-sub-1", "alice@example.com")

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-inactive", state)

	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	loc, err := url.Parse(rec.Header().Get("Location"))
	c.Assert(err, qt.IsNil)
	c.Assert(loc.Path, qt.Equals, "/login")
	c.Assert(loc.Query().Get("oauth_error"), qt.Equals, "account_disabled")

	for _, cookie := range rec.Result().Cookies() {
		c.Assert(cookie.Name, qt.Not(qt.Equals), "refresh_token")
	}

	events := f.loginEvents()
	c.Assert(events, qt.HasLen, 1)
	c.Assert(events[0].Outcome, qt.Equals, models.LoginOutcomeAccountDisabled)
	c.Assert(*events[0].UserID, qt.Equals, user.ID)
}

func TestOAuthCallback_MixedCaseEmail_MatchesExistingUser(t *testing.T) {
	// REV-1: the provider returns "User@Example.com"; the local user is
	// stored as "user@example.com" (lowercased on insert). Without REV-1
	// the email-match branch would never fire and the callback would
	// provision a duplicate row.
	c := qt.New(t)
	profile := oauthsvc.Profile{
		ProviderUserID: "google-sub-mixed",
		Email:          "User@Example.com",
		EmailVerified:  true,
		DisplayName:    "Mixed Case",
	}
	f := newOAuthFixture(t, oauthFixtureOpts{stubProfile: &profile})

	user := f.seedUser("user@example.com", true)

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-mixed", state)

	c.Assert(rec.Code, qt.Equals, http.StatusFound)

	// Exactly one user; identity attached to the original lowercase row.
	all, err := f.userRegistry.List(context.Background())
	c.Assert(err, qt.IsNil)
	c.Assert(all, qt.HasLen, 1)

	rows := f.listIdentities(user)
	c.Assert(rows, qt.HasLen, 1)
	c.Assert(rows[0].UserID, qt.Equals, user.ID)
	// The persisted identity email is the lowercased form too.
	c.Assert(rows[0].Email, qt.Equals, "user@example.com")
}

// =============================================================================
// State / cookie checks
// =============================================================================

func TestOAuthCallback_CookieMissing_Rejects(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-x", "")

	c.Assert(rec.Code, qt.Equals, http.StatusBadRequest)
	c.Assert(rec.Body.String(), qt.Contains, "cookie")
}

func TestOAuthCallback_CookieMismatch_Rejects(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-y", "different-cookie-value")

	c.Assert(rec.Code, qt.Equals, http.StatusBadRequest)
}

func TestOAuthCallback_ProviderMismatchOnState_Rejects(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	// State minted for google; callback URL is /github/callback. The
	// state.Provider != URL provider branch fires. We also need a github
	// provider in the registry so the URL doesn't 404 before the state
	// check runs.
	githubStub := &stubProvider{name: models.OAuthProviderGitHub}
	c.Assert(f.providers.Register(githubStub), qt.IsNil, qt.Commentf("register github stub"))

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGitHub, state, "code-z", state)

	c.Assert(rec.Code, qt.Equals, http.StatusBadRequest)
	c.Assert(rec.Body.String(), qt.Contains, "provider mismatch")
}

// =============================================================================
// Link flow
// =============================================================================

func TestOAuthLinkStart_NoSession_RedirectsToLogin(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	// A top-level browser navigation with no credential at all (neither the
	// Authorization header — which such a navigation can't carry — nor a
	// refresh cookie) bounces to /login rather than rendering a bare 401.
	rec := f.callLinkStart(models.OAuthProviderGoogle, "")
	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	c.Assert(rec.Header().Get("Location"), qt.Contains, "/login")
}

func TestOAuthLinkStart_RefreshCookie_StartsFlow(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	// The realistic production path: the FE does window.location.assign, so the
	// only credential on the request is the SameSite=Strict refresh cookie. The
	// handler must resolve the user from it and 302 to the provider.
	user := f.seedUser("linker@example.com", true)
	rec := f.callLinkStart(models.OAuthProviderGoogle, "", f.refreshCookie(user))

	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	c.Assert(rec.Header().Get("Location"), qt.Contains, "example-provider.test/authorize")

	// The signed-state cookie is written so the callback can bind state to this
	// browser — proof the link flow actually started.
	hasState := false
	for _, cookie := range rec.Result().Cookies() {
		if cookie.Name == "oauth_state" && cookie.Value != "" {
			hasState = true
		}
	}
	c.Assert(hasState, qt.IsTrue)
}

func TestOAuthLinkStart_BearerToken_StartsFlow(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	// The Bearer fast path (API clients / tests) still works after the route
	// stopped relying on the header-only RequireAuth middleware.
	user := f.seedUser("bearer-linker@example.com", true)
	rec := f.callLinkStart(models.OAuthProviderGoogle, f.bearerToken(user))

	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	c.Assert(rec.Header().Get("Location"), qt.Contains, "example-provider.test/authorize")
}

func TestOAuthLinkStart_ExpiredRefreshCookie_RedirectsToLogin(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	user := f.seedUser("stale@example.com", true)
	expired := f.refreshCookieExpiring(user, time.Now().Add(-time.Hour))
	rec := f.callLinkStart(models.OAuthProviderGoogle, "", expired)

	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	c.Assert(rec.Header().Get("Location"), qt.Contains, "/login")
}

func TestOAuthLinkStart_ImpersonationCookie_RefusesLink(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	// An impersonation session plants an "imp:" marker on the refresh cookie.
	// The link handler must refuse it (an operator borrowing an identity may
	// not bind providers to it, #1750) and bounce to /login — never to the
	// provider. The literal mirrors apiserver's unexported
	// impersonationRefreshCookieMarker, which the external test package can't
	// reference directly.
	// #nosec G124 -- test-only cookie; transport security is irrelevant here.
	impCookie := &http.Cookie{Name: appctx.RefreshTokenCookieName, Value: "imp:operator-marker"}
	rec := f.callLinkStart(models.OAuthProviderGoogle, "", impCookie)

	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	c.Assert(rec.Header().Get("Location"), qt.Contains, "/login")
	c.Assert(rec.Header().Get("Location"), qt.Not(qt.Contains), "example-provider.test")
}

func TestOAuthLinkCallback_ProviderAccountOnDifferentUser_Conflicts(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	alice := f.seedUser("alice@example.com", true)
	bob := f.seedUser("bob@example.com", true)
	// Bob already linked google-sub-1.
	f.seedIdentity(bob, models.OAuthProviderGoogle, "google-sub-1", "bob@example.com")
	// Alice tries to link the same google account.
	state := f.signState(models.OAuthProviderGoogle, alice.ID)
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-link-conflict", state)

	c.Assert(rec.Code, qt.Equals, http.StatusConflict)

	// Bob still owns the identity row.
	bobRows := f.listIdentities(bob)
	c.Assert(bobRows, qt.HasLen, 1)
	aliceRows := f.listIdentities(alice)
	c.Assert(aliceRows, qt.HasLen, 0)
}

func TestOAuthLinkCallback_SecondAccountOfTheProvider_Conflicts(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})
	alice := f.seedUser("alice@example.com", true)
	f.seedIdentity(alice, models.OAuthProviderGoogle, "google-sub-other", "alice@example.com")

	state := f.signState(models.OAuthProviderGoogle, alice.ID)
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-second-account", state)

	c.Assert(rec.Code, qt.Equals, http.StatusConflict)
	c.Assert(rec.Body.String(), qt.Contains, "Unlink it first")
	rows := f.listIdentities(alice)
	c.Assert(rows, qt.HasLen, 1)
	c.Assert(rows[0].ProviderUserID, qt.Equals, "google-sub-other")
}

func TestOAuthLinkCallback_Success_WritesAuditAndLoginEvent(t *testing.T) {
	// SEC-3 + REV-8: the link success path emits an audit row
	// (oauth_link_added) and a login_event with outcome=identity_linked.
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	user := f.seedUser("link@example.com", true)
	state := f.signState(models.OAuthProviderGoogle, user.ID)
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-link-ok", state)

	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	// #1395: the success redirect carries oauth_linked=<provider> so the FE
	// Connected Accounts card can fire its "Linked …" confirmation toast.
	c.Assert(rec.Header().Get("Location"), qt.Contains, "oauth_linked=google")

	rows := f.listIdentities(user)
	c.Assert(rows, qt.HasLen, 1)

	// REV-8: outcome=identity_linked.
	events := f.loginEvents()
	c.Assert(events, qt.HasLen, 1)
	c.Assert(events[0].Outcome, qt.Equals, models.LoginOutcomeIdentityLinked)
	c.Assert(events[0].Method, qt.Equals, models.LoginMethodOAuthGoogle)

	// SEC-3: audit row written with action=oauth_link_added.
	c.Assert(f.auditLogger.actions(), qt.Contains, "oauth_link_added")
}

// =============================================================================
// Unlink flow
// =============================================================================

func TestOAuthUnlink_LastMethod_Conflicts(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	// OAuth-only user with a single linked provider — unlinking it would
	// lock them out.
	user := f.seedOAuthOnlyUser("oo@example.com", true)
	f.seedIdentity(user, models.OAuthProviderGoogle, "google-sub-oo", "oo@example.com")

	bearer := f.bearerToken(user)
	rec := f.callUnlink(models.OAuthProviderGoogle, bearer)

	c.Assert(rec.Code, qt.Equals, http.StatusConflict)

	rows := f.listIdentities(user)
	c.Assert(rows, qt.HasLen, 1)
}

func TestOAuthUnlink_WithPassword_Succeeds(t *testing.T) {
	// SEC-3 also fires here — every unlink writes oauth_link_removed.
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	user := f.seedUser("withpw@example.com", true) // seedUser sets a password
	f.seedIdentity(user, models.OAuthProviderGoogle, "google-sub-pw", "withpw@example.com")

	bearer := f.bearerToken(user)
	rec := f.callUnlink(models.OAuthProviderGoogle, bearer)

	c.Assert(rec.Code, qt.Equals, http.StatusNoContent)

	rows := f.listIdentities(user)
	c.Assert(rows, qt.HasLen, 0)

	c.Assert(f.auditLogger.actions(), qt.Contains, "oauth_link_removed")
}

func TestOAuthUnlink_TwoIdentities_AllowedWithoutPassword(t *testing.T) {
	// Two linked providers + no password → unlinking one is safe because
	// the second one is still a working sign-in method.
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	user := f.seedOAuthOnlyUser("two@example.com", true)
	f.seedIdentity(user, models.OAuthProviderGoogle, "google-sub-two", "two@example.com")
	f.seedIdentity(user, models.OAuthProviderGitHub, "github-id-two", "two@example.com")

	bearer := f.bearerToken(user)
	rec := f.callUnlink(models.OAuthProviderGoogle, bearer)

	c.Assert(rec.Code, qt.Equals, http.StatusNoContent)

	rows := f.listIdentities(user)
	c.Assert(rows, qt.HasLen, 1)
	c.Assert(rows[0].Provider, qt.Equals, models.OAuthProviderGitHub)

	c.Assert(f.auditLogger.actions(), qt.Contains, "oauth_link_removed")
}

// (maskEmail is covered indirectly via TestOAuthCallback_MFAEnrolled_RefusesOAuthOnlySignIn,
// which asserts the masked email lands in the redirect URL.)

// =============================================================================
// SEC: cross-tenant guard (#1394)
// =============================================================================

// seedUserInTenant stores a user under a caller-specified tenant ID so a
// test can seed a user that belongs to a tenant DIFFERENT from the one the
// callback's router is bound to. Returns the persisted row.
func (f *oauthFixture) seedUserInTenant(tenantID, email string, isActive bool) *models.User {
	f.t.Helper()
	u := models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			TenantID: tenantID,
		},
		Email:    strings.ToLower(strings.TrimSpace(email)),
		Name:     "Cross Tenant",
		IsActive: isActive,
	}
	if err := u.SetPassword("Lantern-Pebble-42"); err != nil {
		f.t.Fatalf("seed user in tenant: set password: %v", err)
	}
	created, err := f.userRegistry.Create(context.Background(), u)
	if err != nil {
		f.t.Fatalf("seed user in tenant: create: %v", err)
	}
	return created
}

func TestOAuthCallback_ExistingIdentity_CrossTenant_Refused(t *testing.T) {
	// The (provider, provider_user_id) index is globally unique, so a user
	// on tenant A can be matched on a callback running under tenant B.
	// SEC: refuse — 302 to /login?oauth_error=tenant_mismatch and write a
	// tenant_mismatch login_events row. Never mint a session.
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	// User belongs to a foreign tenant; identity row carries the foreign
	// tenant_id but the same global (provider, provider_user_id) pair the
	// callback's stub returns.
	foreignTenantID := "other-tenant-id"
	user := f.seedUserInTenant(foreignTenantID, "foreign@example.com", true)
	identity := models.OAuthIdentity{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: foreignTenantID},
		UserID:              user.ID,
		Provider:            models.OAuthProviderGoogle,
		ProviderUserID:      "google-sub-1",
		Email:               "foreign@example.com",
	}
	_, err := f.identityRegistry.Create(context.Background(), identity)
	c.Assert(err, qt.IsNil, qt.Commentf("seed foreign identity"))

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-cross-tenant", state)

	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	loc, err := url.Parse(rec.Header().Get("Location"))
	c.Assert(err, qt.IsNil)
	c.Assert(loc.Path, qt.Equals, "/login")
	c.Assert(loc.Query().Get("oauth_error"), qt.Equals, "tenant_mismatch")

	// No refresh cookie issued — the token-issue path was skipped.
	for _, cookie := range rec.Result().Cookies() {
		c.Assert(cookie.Name, qt.Not(qt.Equals), "refresh_token")
	}

	// login_events captures the tenant_mismatch outcome under the
	// callback's tenant (not the foreign tenant).
	events := f.loginEvents()
	c.Assert(events, qt.HasLen, 1)
	c.Assert(events[0].Outcome, qt.Equals, models.LoginOutcomeTenantMismatch)
	c.Assert(events[0].TenantID, qt.Equals, oauthTestTenantID)
}

func TestOAuthLinkCallback_BlockedUser_Refused(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})
	user := f.seedUser("blocked@example.com", false)

	state := f.signState(models.OAuthProviderGoogle, user.ID)
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-link-blocked", state)

	c.Assert(rec.Code, qt.Equals, http.StatusForbidden)
	c.Assert(f.listIdentities(user), qt.HasLen, 0)
}

func TestOAuthLinkCallback_CrossTenant_Refused(t *testing.T) {
	// Link state mints LinkUserID pointing at a user on a foreign tenant.
	// Even though the user row exists and is active, the callback's tenant
	// context differs — refuse to write the identity row.
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})

	foreignTenantID := "other-tenant-id"
	user := f.seedUserInTenant(foreignTenantID, "linkme@example.com", true)

	state := f.signState(models.OAuthProviderGoogle, user.ID)
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-link-cross", state)

	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	loc, err := url.Parse(rec.Header().Get("Location"))
	c.Assert(err, qt.IsNil)
	c.Assert(loc.Path, qt.Equals, "/login")
	c.Assert(loc.Query().Get("oauth_error"), qt.Equals, "tenant_mismatch")

	// No identity row was created for the foreign user.
	rows := f.listIdentities(user)
	c.Assert(rows, qt.HasLen, 0)

	// login_events: tenant_mismatch under the callback's tenant.
	events := f.loginEvents()
	c.Assert(events, qt.HasLen, 1)
	c.Assert(events[0].Outcome, qt.Equals, models.LoginOutcomeTenantMismatch)
	c.Assert(events[0].TenantID, qt.Equals, oauthTestTenantID)
}

// =============================================================================
// SEC: unverified email new-user provision (#1394)
// =============================================================================

func TestOAuthCallback_NoMatch_UnverifiedEmail_Refused(t *testing.T) {
	// Provider sent an unverified email AND no local user matches → the
	// new-user-provisioning branch MUST refuse. Without this, an attacker
	// could squat someone else's email at the provider and have us mint a
	// fresh active Inventario account keyed on it.
	c := qt.New(t)
	profile := oauthsvc.Profile{
		ProviderUserID: "google-sub-unverified-new",
		Email:          "claimed@example.com",
		EmailVerified:  false,
		DisplayName:    "Claimed",
	}
	f := newOAuthFixture(t, oauthFixtureOpts{stubProfile: &profile})

	state := f.signState(models.OAuthProviderGoogle, "")
	rec := f.callCallback(models.OAuthProviderGoogle, state, "code-new-unverified", state)

	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	loc, err := url.Parse(rec.Header().Get("Location"))
	c.Assert(err, qt.IsNil)
	c.Assert(loc.Path, qt.Equals, "/login")
	c.Assert(loc.Query().Get("oauth_error"), qt.Equals, "email_unverified")

	// No user was created.
	_, err = f.userRegistry.GetByEmail(context.Background(), oauthTestTenantID, "claimed@example.com")
	c.Assert(err, qt.IsNotNil)

	// No identity row was created either.
	all, err := f.identityRegistry.List(context.Background())
	c.Assert(err, qt.IsNil)
	c.Assert(all, qt.HasLen, 0)

	// login_events captures the unverified-email outcome with no user ID.
	events := f.loginEvents()
	c.Assert(events, qt.HasLen, 1)
	c.Assert(events[0].Outcome, qt.Equals, models.LoginOutcomeEmailNotVerified)
	c.Assert(events[0].UserID, qt.IsNil)
}

func TestOAuthCallback_SignUp_IdentityWriteFails_RemovesTheUser(t *testing.T) {
	// The account and its identity are written one after the other. When
	// the identity write fails, the account is removed again, so the next
	// attempt is a clean sign-up rather than an unlinked (and, in approval
	// mode, inactive) account the email-match branch would refuse.
	for _, mode := range []models.RegistrationMode{models.RegistrationModeOpen, models.RegistrationModeApproval} {
		t.Run(string(mode), func(t *testing.T) {
			c := qt.New(t)
			profile := oauthsvc.Profile{
				ProviderUserID: "google-sub-flaky",
				Email:          "flaky@example.com",
				EmailVerified:  true,
				DisplayName:    "Flaky",
			}
			f := newOAuthFixture(t, oauthFixtureOpts{
				stubProfile:        &profile,
				registrationMode:   mode,
				failIdentityCreate: true,
			})

			state := f.signState(models.OAuthProviderGoogle, "")
			rec := f.callCallback(models.OAuthProviderGoogle, state, "code-flaky", state)

			c.Assert(rec.Code, qt.Equals, http.StatusInternalServerError)
			_, err := f.userRegistry.GetByEmail(context.Background(), oauthTestTenantID, "flaky@example.com")
			c.Assert(err, qt.IsNotNil)
			for _, cookie := range rec.Result().Cookies() {
				c.Assert(cookie.Name, qt.Not(qt.Equals), "refresh_token")
			}
		})
	}
}
