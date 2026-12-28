package apiserver_test

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"html"
	"net/http"
	"net/http/httptest"
	"net/url"
	"regexp"
	"sync/atomic"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/golang-jwt/jwt/v5"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/models"
	oauthsvc "go.5x5.cz/inventario/services/oauth"
)

type singleUseOIDC struct {
	stubOIDCProvider
	verifier string
	redeemed atomic.Bool
}

func (p *singleUseOIDC) Exchange(_ context.Context, code, verifier string) (oauthsvc.Profile, error) {
	if code != "provider-issued-code" || verifier != p.verifier || !p.redeemed.CompareAndSwap(false, true) {
		return oauthsvc.Profile{}, errors.New("invalid or used code")
	}
	return p.profile, nil
}

func startMobileOAuth(c *qt.C, f *oauthFixture, purpose ...string) (oauthsvc.PKCE, string, *url.URL, *http.Cookie, *singleUseOIDC) {
	c.Helper()
	return startMobileOAuthWithOptions(c, f, url.Values{"purpose": purpose})
}

func startMobileOAuthWithOptions(c *qt.C, f *oauthFixture, query url.Values) (oauthsvc.PKCE, string, *url.URL, *http.Cookie, *singleUseOIDC) {
	c.Helper()
	pkce, err := oauthsvc.NewPKCE()
	c.Assert(err, qt.IsNil)
	state, err := oauthsvc.NewPKCE()
	c.Assert(err, qt.IsNil)
	provider := &singleUseOIDC{
		stubOIDCProvider: stubOIDCProvider{
			stubProvider: stubProvider{
				name: models.OAuthProviderOIDC,
				profile: oauthsvc.Profile{
					ProviderUserID: "authelia-member",
					Email:          "alice@example.com",
					EmailVerified:  true,
				},
			},
			displayName: "Authelia",
		},
		verifier: pkce.Verifier,
	}
	c.Assert(f.providers.Register(provider), qt.IsNil)
	providers := f.get("/auth/oauth/mobile/providers")
	c.Assert(providers.Code, qt.Equals, http.StatusOK)
	c.Assert(providers.Body.String(), qt.Contains, `"display_name":"Authelia"`)
	c.Assert(providers.Body.String(), qt.Contains, `"can_link":true`)
	query.Set("code_challenge", pkce.Challenge)
	query.Set("state", state.Verifier)
	start := f.get("/auth/oauth/mobile/oidc/start?" + query.Encode())
	c.Assert(start.Code, qt.Equals, http.StatusFound)
	loc, err := url.Parse(start.Header().Get("Location"))
	c.Assert(err, qt.IsNil)
	c.Assert(loc.Query().Get("code_challenge"), qt.Equals, pkce.Challenge)
	c.Assert(loc.Query().Get("code_challenge_method"), qt.Equals, "S256")
	cookies := start.Result().Cookies()
	c.Assert(cookies, qt.HasLen, 1)
	c.Assert(cookies[0].HttpOnly, qt.IsTrue)
	c.Assert(cookies[0].Name, qt.Equals, "oauth_mobile_state")
	c.Assert(cookies[0].Value, qt.Equals, loc.Query().Get("state"))
	return pkce, state.Verifier, loc, cookies[0], provider
}

func mobileReturnQuery(c *qt.C, rec *httptest.ResponseRecorder, appState string) url.Values {
	c.Helper()
	c.Assert(rec.Code, qt.Equals, http.StatusOK)
	c.Assert(rec.Header().Get("Cache-Control"), qt.Equals, "no-store")
	c.Assert(rec.Header().Get("Referrer-Policy"), qt.Equals, "no-referrer")
	c.Assert(rec.Body.String(), qt.Not(qt.Contains), "provider-issued-code")
	match := regexp.MustCompile(`href="([^"]+)"`).FindStringSubmatch(rec.Body.String())
	c.Assert(match, qt.HasLen, 2)
	loc, err := url.Parse(html.UnescapeString(match[1]))
	c.Assert(err, qt.IsNil)
	c.Assert(loc.Scheme, qt.Equals, "uk.vojt.denis.inventario")
	c.Assert(loc.Path, qt.Equals, "/oauth2redirect")
	c.Assert(loc.Query().Get("state"), qt.Equals, appState)
	return loc.Query()
}

func mobileExchange(f *oauthFixture, grant, verifier string) *httptest.ResponseRecorder {
	f.t.Helper()
	return mobileRedeem(f, "/auth/oauth/mobile/exchange", grant, verifier, "")
}

func mobileLink(f *oauthFixture, grant, verifier, bearer string, cookies ...*http.Cookie) *httptest.ResponseRecorder {
	f.t.Helper()
	return mobileRedeem(f, "/auth/oauth/mobile/link", grant, verifier, bearer, cookies...)
}

func mobileRedeem(f *oauthFixture, path, grant, verifier, bearer string, cookies ...*http.Cookie) *httptest.ResponseRecorder {
	f.t.Helper()
	data, err := json.Marshal(map[string]string{"grant": grant, "code_verifier": verifier})
	if err != nil {
		f.t.Fatal(err)
	}
	req := httptest.NewRequest(http.MethodPost, path, bytes.NewReader(data))
	req.Header.Set("Content-Type", "application/json")
	if bearer != "" {
		req.Header.Set("Authorization", "Bearer "+bearer)
	}
	for _, cookie := range cookies {
		req.AddCookie(cookie)
	}
	rec := httptest.NewRecorder()
	f.router.ServeHTTP(rec, req)
	return rec
}

func TestOAuthMobileHandoffRequiresBrowserAndVerifierAndConsumesCode(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})
	user := f.seedUser("alice@example.com", true)
	pkce, appState, loc, cookie, provider := startMobileOAuth(c, f)

	query := url.Values{"state": {loc.Query().Get("state")}, "code": {"provider-issued-code"}}
	callback := "/auth/oauth/oidc/callback?" + query.Encode()
	c.Assert(f.get(callback).Code, qt.Equals, http.StatusBadRequest)
	c.Assert(f.get("/auth/oauth/google/callback?"+query.Encode(), cookie).Code, qt.Equals, http.StatusBadRequest)
	f.tenant.ID = "other-tenant"
	c.Assert(f.get(callback, cookie).Code, qt.Equals, http.StatusBadRequest)
	f.tenant.ID = oauthTestTenantID

	webStart := f.get("/auth/oauth/google/start", cookie)
	c.Assert(webStart.Code, qt.Equals, http.StatusFound)
	webCookies := webStart.Result().Cookies()
	c.Assert(webCookies, qt.HasLen, 1)
	c.Assert(webCookies[0].Name, qt.Equals, "oauth_state")

	result := f.get(callback, cookie, webCookies[0])
	grant := mobileReturnQuery(c, result, appState).Get("grant")
	c.Assert(grant, qt.Not(qt.Equals), "")
	c.Assert(provider.redeemed.Load(), qt.IsFalse)
	for _, callbackCookie := range result.Result().Cookies() {
		c.Assert(callbackCookie.Name, qt.Not(qt.Equals), "refresh_token")
	}
	other, err := oauthsvc.NewPKCE()
	c.Assert(err, qt.IsNil)
	f.tenant.ID = "other-tenant"
	c.Assert(mobileExchange(f, grant, pkce.Verifier).Code, qt.Equals, http.StatusUnauthorized)
	f.tenant.ID = oauthTestTenantID
	c.Assert(mobileExchange(f, grant, other.Verifier).Code, qt.Equals, http.StatusUnauthorized)
	c.Assert(provider.redeemed.Load(), qt.IsFalse)

	rec := mobileExchange(f, grant, pkce.Verifier)
	c.Assert(rec.Code, qt.Equals, http.StatusOK)
	c.Assert(rec.Header().Get("Cache-Control"), qt.Equals, "no-store")
	var login apiserver.LoginResponse
	c.Assert(json.Unmarshal(rec.Body.Bytes(), &login), qt.IsNil)
	c.Assert(login.User.ID, qt.Equals, user.ID)
	c.Assert(login.AccessToken, qt.Not(qt.Equals), "")
	c.Assert(login.CSRFToken, qt.Not(qt.Equals), "")
	c.Assert(rec.Header().Get("Set-Cookie"), qt.Contains, "refresh_token=")
	c.Assert(mobileExchange(f, grant, pkce.Verifier).Code, qt.Equals, http.StatusUnauthorized)

	webQuery := url.Values{"state": {webCookies[0].Value}, "code": {"web-provider-code"}}
	webResult := f.get("/auth/oauth/google/callback?"+webQuery.Encode(), webCookies[0])
	c.Assert(webResult.Code, qt.Equals, http.StatusFound)
	c.Assert(webResult.Header().Get("Location"), qt.Equals, "/")
}

func TestOAuthMobileMFARequiresSecondFactorAndDoesNotSetSessionCookie(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})
	user := f.seedUser("alice@example.com", true)
	f.enableMFA(user)
	pkce, appState, loc, cookie, _ := startMobileOAuth(c, f)
	query := url.Values{"state": {loc.Query().Get("state")}, "code": {"provider-issued-code"}}

	grant := mobileReturnQuery(c, f.get("/auth/oauth/oidc/callback?"+query.Encode(), cookie), appState).Get("grant")
	rec := mobileExchange(f, grant, pkce.Verifier)
	c.Assert(rec.Code, qt.Equals, http.StatusOK)
	var mfa apiserver.LoginMFARequiredResponse
	c.Assert(json.Unmarshal(rec.Body.Bytes(), &mfa), qt.IsNil)
	c.Assert(mfa.MFARequired, qt.IsTrue)
	c.Assert(mfa.MFAToken, qt.Not(qt.Equals), "")
	c.Assert(rec.Header().Get("Set-Cookie"), qt.Equals, "")
	c.Assert(rec.Body.String(), qt.Not(qt.Contains), "access_token")
}

func TestOAuthMobileRedirect(t *testing.T) {
	for _, tt := range []struct {
		name, providerError, wantError string
		debugLink                      bool
	}{
		{name: "sign in"},
		{name: "link in debug app", debugLink: true},
		{name: "canceled", providerError: "access_denied", wantError: "canceled"},
		{name: "unavailable", providerError: "server_error", wantError: "provider_unavailable"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			f := newOAuthFixture(t, oauthFixtureOpts{})
			options := url.Values{"return": {"redirect"}}
			scheme := "uk.vojt.denis.inventario"
			if tt.debugLink {
				options.Set("client", "debug")
				options.Set("purpose", "link")
				scheme += ".debug"
			}
			pkce, appState, loc, cookie, _ := startMobileOAuthWithOptions(c, f, options)
			query := url.Values{"state": {loc.Query().Get("state")}}
			if tt.providerError != "" {
				query.Set("error", tt.providerError)
				query.Set("error_description", "provider-private-details")
			} else {
				query.Set("code", "provider-issued-code")
			}
			callback := "/auth/oauth/oidc/callback?" + query.Encode()
			missingCookie := f.get(callback)
			c.Assert(missingCookie.Code, qt.Equals, http.StatusBadRequest)
			c.Assert(missingCookie.Header().Get("Location"), qt.Equals, "")

			rec := f.get(callback, cookie)
			c.Assert(rec.Code, qt.Equals, http.StatusFound)
			c.Assert(rec.Header().Get("Cache-Control"), qt.Equals, "no-store")
			c.Assert(rec.Header().Get("Referrer-Policy"), qt.Equals, "no-referrer")
			c.Assert(rec.Body.Len(), qt.Equals, 0)
			prefix := scheme + ":/oauth2redirect?state=" + appState
			location := rec.Header().Get("Location")
			if tt.wantError != "" {
				c.Assert(location, qt.Equals, prefix+"&error="+tt.wantError)
				return
			}
			target, err := url.Parse(location)
			c.Assert(err, qt.IsNil)
			grant := target.Query().Get("grant")
			c.Assert(location, qt.Equals, prefix+"&grant="+grant)
			c.Assert(mobileExchange(f, grant, appState).Code, qt.Equals, http.StatusUnauthorized)
			if tt.debugLink {
				user := f.seedUser("bob@example.com", true)
				c.Assert(mobileExchange(f, grant, pkce.Verifier).Code, qt.Equals, http.StatusUnauthorized)
				rec = mobileLink(f, grant, pkce.Verifier, f.bearerToken(user), f.refreshCookie(user))
			} else {
				f.seedUser("alice@example.com", true)
				rec = mobileExchange(f, grant, pkce.Verifier)
			}
			c.Assert(rec.Code, qt.Equals, http.StatusOK)
		})
	}
}

func TestOAuthMobileUnavailableAtStart(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})
	pkce, appState, _, _, provider := startMobileOAuth(c, f)
	provider.prepareErr = errors.New("provider unavailable")
	query := url.Values{"state": {appState}, "code_challenge": {pkce.Challenge}}
	start := "/auth/oauth/mobile/oidc/start?" + query.Encode()
	page := mobileReturnQuery(c, f.get(start), appState)
	c.Assert(page.Get("error"), qt.Equals, "provider_unavailable")

	rec := f.get(start + "&return=redirect")
	c.Assert(rec.Code, qt.Equals, http.StatusFound)
	c.Assert(rec.Header().Get("Location"), qt.Equals,
		"uk.vojt.denis.inventario:/oauth2redirect?state="+appState+"&error=provider_unavailable")
	c.Assert(rec.Header().Get("Cache-Control"), qt.Equals, "no-store")
	c.Assert(rec.Header().Get("Referrer-Policy"), qt.Equals, "no-referrer")
}

func TestOAuthMobileInvalidReturn(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})
	pkce, appState, _, _, _ := startMobileOAuth(c, f)
	for _, mode := range []string{"page", "", "redirect&return=other"} {
		c.Run("return="+mode, func(c *qt.C) {
			query := url.Values{"state": {appState}, "code_challenge": {pkce.Challenge}}
			rec := f.get("/auth/oauth/mobile/oidc/start?" + query.Encode() + "&return=" + mode)
			c.Assert(rec.Code, qt.Equals, http.StatusBadRequest)
			c.Assert(rec.Header().Get("Location"), qt.Equals, "")
		})
	}
}

func TestOAuthMobileProviderCancellationAndExpiredGrant(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})
	pkce, appState, loc, cookie, provider := startMobileOAuth(c, f)
	query := url.Values{
		"state": {loc.Query().Get("state")}, "error": {"access_denied"},
		"error_description": {"provider-private-details"},
	}
	rec := f.get("/auth/oauth/oidc/callback?"+query.Encode(), cookie)
	result := mobileReturnQuery(c, rec, appState)
	c.Assert(result.Get("error"), qt.Equals, "canceled")
	c.Assert(result.Has("grant"), qt.IsFalse)
	c.Assert(rec.Body.String(), qt.Not(qt.Contains), "provider-private-details")
	c.Assert(provider.redeemed.Load(), qt.IsFalse)

	expired := oauthsvc.MobileState{
		Provider: "oidc", Tenant: oauthTestTenantID, Challenge: pkce.Challenge,
		AppState: appState, ExpiresAt: time.Now().Add(-time.Minute).Unix(),
	}
	grant, err := f.stateSigner.SealMobileGrant(expired, "provider-issued-code", f.providers)
	c.Assert(err, qt.IsNil)
	c.Assert(mobileExchange(f, grant, pkce.Verifier).Code, qt.Equals, http.StatusUnauthorized)
	c.Assert(provider.redeemed.Load(), qt.IsFalse)
}

func TestOAuthMobileExchangeRequiresSameSiteJSONOrNativeClient(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})
	for _, tt := range []struct {
		contentType string
		fetchSite   string
		status      int
	}{
		{"text/plain", "", http.StatusUnsupportedMediaType},
		{"application/json", "cross-site", http.StatusForbidden},
		{"application/json; charset=utf-8", "", http.StatusUnauthorized},
	} {
		req := httptest.NewRequest(http.MethodPost, "/auth/oauth/mobile/exchange", bytes.NewBufferString(`{}`))
		req.Header.Set("Content-Type", tt.contentType)
		req.Header.Set("Sec-Fetch-Site", tt.fetchSite)
		rec := httptest.NewRecorder()
		f.router.ServeHTTP(rec, req)
		c.Assert(rec.Code, qt.Equals, tt.status)
	}
}

// impersonationToken mints the access token of an operator who acts as user.
func (f *oauthFixture) impersonationToken(user *models.User) string {
	f.t.Helper()
	token := jwt.NewWithClaims(jwt.SigningMethodHS256, jwt.MapClaims{
		"jti":             "impersonation-session",
		"user_id":         user.ID,
		"token_type":      "access",
		"imp":             true,
		"impersonator_id": "operator",
		"iat":             time.Now().Unix(),
		"exp":             time.Now().Add(5 * time.Minute).Unix(),
	})
	signed, err := token.SignedString(f.jwtSecret)
	if err != nil {
		f.t.Fatalf("sign impersonation token: %v", err)
	}
	return signed
}

// mobileLinkGrant walks the browser part of a link and returns the grant that
// the app receives.
func mobileLinkGrant(c *qt.C, f *oauthFixture) (grant, verifier string, provider *singleUseOIDC) {
	c.Helper()
	pkce, appState, loc, cookie, provider := startMobileOAuth(c, f, "link")
	query := url.Values{"state": {loc.Query().Get("state")}, "code": {"provider-issued-code"}}
	rec := f.get("/auth/oauth/oidc/callback?"+query.Encode(), cookie)
	c.Assert(rec.Body.String(), qt.Contains, "connect the account")
	return mobileReturnQuery(c, rec, appState).Get("grant"), pkce.Verifier, provider
}

func TestOAuthMobileLinkConnectsProviderWithAnotherEmail(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})
	user := f.seedUser("bob@example.com", true)
	grant, verifier, provider := mobileLinkGrant(c, f)
	provider.profile.EmailVerified = false

	rec := mobileLink(f, grant, verifier, f.bearerToken(user), f.refreshCookie(user))
	c.Assert(rec.Code, qt.Equals, http.StatusOK)
	c.Assert(rec.Header().Get("Cache-Control"), qt.Equals, "no-store")
	c.Assert(rec.Header().Get("Set-Cookie"), qt.Equals, "")
	c.Assert(rec.Body.String(), qt.Not(qt.Contains), "access_token")
	var linked struct {
		Provider string `json:"provider"`
		Email    string `json:"email"`
	}
	c.Assert(json.Unmarshal(rec.Body.Bytes(), &linked), qt.IsNil)
	c.Assert(linked.Provider, qt.Equals, "oidc")
	c.Assert(linked.Email, qt.Equals, "alice@example.com")

	rows := f.listIdentities(user)
	c.Assert(rows, qt.HasLen, 1)
	c.Assert(rows[0].ProviderUserID, qt.Equals, "authelia-member")
	events := f.loginEvents()
	c.Assert(events, qt.HasLen, 1)
	c.Assert(events[0].Outcome, qt.Equals, models.LoginOutcomeIdentityLinked)

	c.Assert(mobileLink(f, grant, verifier, f.bearerToken(user), f.refreshCookie(user)).Code, qt.Equals, http.StatusBadRequest)
}

func TestOAuthMobileLinkNeedsTheWholeSession(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})
	user := f.seedUser("bob@example.com", true)
	other := f.seedUser("carol@example.com", true)
	grant, verifier, provider := mobileLinkGrant(c, f)
	marker := &http.Cookie{Name: "refresh_token", Value: "imp:session"} // #nosec G124 -- test-only request cookie.

	for _, tt := range []struct {
		name    string
		bearer  string
		cookies []*http.Cookie
		status  int
	}{
		{"nothing", "", nil, http.StatusUnauthorized},
		{"refresh cookie only", "", []*http.Cookie{f.refreshCookie(user)}, http.StatusUnauthorized},
		{"access token only", f.bearerToken(user), nil, http.StatusUnauthorized},
		{"another user's cookie", f.bearerToken(user), []*http.Cookie{f.refreshCookie(other)}, http.StatusForbidden},
		{"expired cookie", f.bearerToken(user), []*http.Cookie{f.refreshCookieExpiring(user, time.Now().Add(-time.Minute))}, http.StatusUnauthorized},
		{"impersonation token", f.impersonationToken(user), []*http.Cookie{f.refreshCookie(user)}, http.StatusForbidden},
		{"impersonation cookie", f.bearerToken(user), []*http.Cookie{marker}, http.StatusForbidden},
	} {
		c.Run(tt.name, func(c *qt.C) {
			c.Assert(mobileLink(f, grant, verifier, tt.bearer, tt.cookies...).Code, qt.Equals, tt.status)
		})
	}
	c.Assert(provider.redeemed.Load(), qt.IsFalse)
	c.Assert(f.listIdentities(user), qt.HasLen, 0)
	c.Assert(f.listIdentities(other), qt.HasLen, 0)
}

func TestOAuthMobileGrantServesOnePurpose(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})
	user := f.seedUser("alice@example.com", true)

	grant, verifier, provider := mobileLinkGrant(c, f)
	c.Assert(mobileExchange(f, grant, verifier).Code, qt.Equals, http.StatusUnauthorized)
	c.Assert(provider.redeemed.Load(), qt.IsFalse)

	signIn := newOAuthFixture(t, oauthFixtureOpts{})
	user = signIn.seedUser(user.Email, true)
	pkce, appState, loc, cookie, provider := startMobileOAuth(c, signIn)
	query := url.Values{"state": {loc.Query().Get("state")}, "code": {"provider-issued-code"}}
	grant = mobileReturnQuery(c, signIn.get("/auth/oauth/oidc/callback?"+query.Encode(), cookie), appState).Get("grant")
	rec := mobileLink(signIn, grant, pkce.Verifier, signIn.bearerToken(user), signIn.refreshCookie(user))
	c.Assert(rec.Code, qt.Equals, http.StatusBadRequest)
	c.Assert(rec.Body.String(), qt.Contains, "invalid_grant")
	c.Assert(provider.redeemed.Load(), qt.IsFalse)

	bad := signIn.get("/auth/oauth/mobile/oidc/start?" + url.Values{
		"code_challenge": {pkce.Challenge}, "state": {appState}, "purpose": {"other"},
	}.Encode())
	c.Assert(bad.Code, qt.Equals, http.StatusBadRequest)
}

func TestOAuthMobileLinkRefusesTakenAccounts(t *testing.T) {
	c := qt.New(t)
	for _, tt := range []struct {
		name   string
		reason string
		seed   func(f *oauthFixture, user *models.User)
	}{
		{"linked to another user", "already_linked", func(f *oauthFixture, _ *models.User) {
			f.seedIdentity(f.seedUser("carol@example.com", true), models.OAuthProviderOIDC, "authelia-member", "alice@example.com")
		}},
		{"another account of the provider", "second_account", func(f *oauthFixture, user *models.User) {
			f.seedIdentity(user, models.OAuthProviderOIDC, "authelia-other", "bob@example.com")
		}},
	} {
		c.Run(tt.name, func(c *qt.C) {
			f := newOAuthFixture(t, oauthFixtureOpts{})
			user := f.seedUser("bob@example.com", true)
			tt.seed(f, user)
			before := len(f.listIdentities(user))
			grant, verifier, _ := mobileLinkGrant(c, f)
			rec := mobileLink(f, grant, verifier, f.bearerToken(user), f.refreshCookie(user))
			c.Assert(rec.Code, qt.Equals, http.StatusConflict)
			c.Assert(rec.Body.String(), qt.Contains, tt.reason)
			c.Assert(f.listIdentities(user), qt.HasLen, before)
		})
	}
}

// A lost answer makes the app start again, and the provider names the account
// that is linked by now.
func TestOAuthMobileLinkAcceptsTheSameAccountAgain(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})
	user := f.seedUser("bob@example.com", true)
	f.seedIdentity(user, models.OAuthProviderOIDC, "authelia-member", "alice@example.com")
	grant, verifier, _ := mobileLinkGrant(c, f)

	rec := mobileLink(f, grant, verifier, f.bearerToken(user), f.refreshCookie(user))
	c.Assert(rec.Code, qt.Equals, http.StatusOK)
	c.Assert(f.listIdentities(user), qt.HasLen, 1)
}

func TestOAuthMobileLinkRefusesUnusableAccounts(t *testing.T) {
	c := qt.New(t)
	for _, tt := range []struct {
		name string
		seed func(f *oauthFixture) *models.User
	}{
		{"blocked", func(f *oauthFixture) *models.User { return f.seedUser("bob@example.com", false) }},
		{"another tenant", func(f *oauthFixture) *models.User {
			return f.seedUserInTenant("other-tenant-id", "bob@example.com", true)
		}},
	} {
		c.Run(tt.name, func(c *qt.C) {
			f := newOAuthFixture(t, oauthFixtureOpts{})
			user := tt.seed(f)
			grant, verifier, _ := mobileLinkGrant(c, f)
			rec := mobileLink(f, grant, verifier, f.bearerToken(user), f.refreshCookie(user))
			c.Assert(rec.Code, qt.Equals, http.StatusForbidden)
			c.Assert(f.listIdentities(user), qt.HasLen, 0)
		})
	}
}
