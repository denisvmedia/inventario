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

func startMobileOAuth(c *qt.C, f *oauthFixture) (oauthsvc.PKCE, string, *url.URL, *http.Cookie, *singleUseOIDC) {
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
	query := url.Values{"code_challenge": {pkce.Challenge}, "state": {state.Verifier}}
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
	data, err := json.Marshal(map[string]string{"grant": grant, "code_verifier": verifier})
	if err != nil {
		f.t.Fatal(err)
	}
	req := httptest.NewRequest(http.MethodPost, "/auth/oauth/mobile/exchange", bytes.NewReader(data))
	req.Header.Set("Content-Type", "application/json")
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
	grant, err := f.stateSigner.SealMobileGrant(expired, "provider-issued-code")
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
