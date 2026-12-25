package apiserver_test

import (
	"crypto/sha256"
	"encoding/base64"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"
)

const (
	homeHost  = "home.example.test"
	otherHost = "other.example.test"
	// markLength is the length of "h1-" and of a SHA-256 in base64url.
	markLength = 46
)

// appSends follows the rule of the mobile apps: a grant that names a server
// goes only to the host it names.
func appSends(grant, connected string) bool {
	host := sha256.Sum256([]byte(connected))
	return !strings.HasPrefix(grant, "h1-") ||
		strings.HasPrefix(grant, "h1-"+base64.RawURLEncoding.EncodeToString(host[:]))
}

// mobileGrantAt walks the browser part at a server whose providers return to
// host. The requests of the test carry another host, as behind a proxy that
// rewrites the Host header.
func mobileGrantAt(c *qt.C, f *oauthFixture, host string, purpose ...string) (grant, verifier string, provider *singleUseOIDC) {
	c.Helper()
	pkce, appState, loc, cookie, provider := startMobileOAuth(c, f, purpose...)
	provider.redirectURL = "https://" + host + ":8443/api/v1/auth/oauth/oidc/callback"
	query := url.Values{"state": {loc.Query().Get("state")}, "code": {"provider-issued-code"}}
	result := mobileReturnQuery(c, f.get("/auth/oauth/oidc/callback?"+query.Encode(), cookie), appState)
	c.Assert(result, qt.HasLen, 2)
	c.Assert(result.Get("grant"), qt.Matches, `[A-Za-z0-9_-]+`)
	return result.Get("grant"), pkce.Verifier, provider
}

func TestOAuthMobileGrantFinishesAtTheServerItWasStartedOn(t *testing.T) {
	c := qt.New(t)
	for _, tt := range []struct {
		name    string
		purpose []string
		refused int
		redeem  func(f *oauthFixture, grant, verifier string) *httptest.ResponseRecorder
	}{
		{"sign-in", nil, http.StatusUnauthorized, mobileExchange},
		{"link", []string{"link"}, http.StatusBadRequest, func(f *oauthFixture, grant, verifier string) *httptest.ResponseRecorder {
			user := f.seedUser("bob@example.com", true)
			return mobileLink(f, grant, verifier, f.bearerToken(user), f.refreshCookie(user))
		}},
	} {
		c.Run(tt.name, func(c *qt.C) {
			// Both fixtures have the same state key, so only the host tells the servers apart.
			home, other := newOAuthFixture(t, oauthFixtureOpts{}), newOAuthFixture(t, oauthFixtureOpts{})
			home.seedUser("alice@example.com", true)
			other.seedUser("alice@example.com", true)
			grant, verifier, _ := mobileGrantAt(c, home, homeHost, tt.purpose...)
			_, _, elsewhere := mobileGrantAt(c, other, otherHost, tt.purpose...)
			elsewhere.verifier = verifier

			c.Assert(appSends(grant, homeHost), qt.IsTrue)
			c.Assert(appSends(grant, otherHost), qt.IsFalse)

			refused := tt.redeem(other, grant, verifier)
			c.Assert(refused.Code, qt.Equals, tt.refused)
			c.Assert(refused.Body.String(), qt.Contains, "invalid_grant")
			c.Assert(elsewhere.redeemed.Load(), qt.IsFalse)

			c.Assert(tt.redeem(home, grant, verifier).Code, qt.Equals, http.StatusOK)
		})
	}
}

func TestOAuthMobileGrantWithoutAHostIsRedeemed(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})
	f.seedUser("alice@example.com", true)
	grant, verifier, _ := mobileGrantAt(c, f, homeHost)

	sealed := grant[markLength:]
	c.Assert(appSends(sealed, homeHost), qt.IsTrue)
	c.Assert(mobileExchange(f, sealed, verifier).Code, qt.Equals, http.StatusOK)
}

func TestOAuthMobileGrantWithADamagedHostIsRefused(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})
	grant, verifier, provider := mobileGrantAt(c, f, homeHost)
	mark, sealed := grant[:markLength], grant[markLength:]

	for _, tt := range []struct{ name, grant string }{
		{"marker alone", "h1-"},
		{"host cut off", mark[:markLength-1]},
		{"host without a grant", mark},
		{"no host after the marker", "h1-" + sealed},
		{"one character of the host missing", mark[:markLength-1] + sealed},
		{"another host", mark[:3] + strings.Repeat("A", 43) + sealed},
		{"another marker", "h2-" + mark[3:] + sealed},
	} {
		c.Run(tt.name, func(c *qt.C) {
			c.Assert(mobileExchange(f, tt.grant, verifier).Code, qt.Equals, http.StatusUnauthorized)
		})
	}
	c.Assert(provider.redeemed.Load(), qt.IsFalse)
}

// The apps read a grant of up to 7000 characters, the mark included. Each "<"
// of the code adds 8 characters to the grant.
func TestOAuthMobileGrantKeepsTheLengthThatTheAppsRead(t *testing.T) {
	c := qt.New(t)
	f := newOAuthFixture(t, oauthFixtureOpts{})
	_, appState, loc, cookie, _ := startMobileOAuth(c, f)

	longest, reason := 0, ""
	for length := 800; length < 1000 && reason == ""; length++ {
		query := url.Values{"state": {loc.Query().Get("state")}, "code": {strings.Repeat("<", length)}}
		result := mobileReturnQuery(c, f.get("/auth/oauth/oidc/callback?"+query.Encode(), cookie), appState)
		longest, reason = max(longest, len(result.Get("grant"))), result.Get("error")
	}
	c.Assert(reason, qt.Equals, "provider_unavailable")
	c.Assert(longest <= 7000, qt.IsTrue, qt.Commentf("the longest grant has %d characters", longest))
	c.Assert(longest > 7000-8, qt.IsTrue, qt.Commentf("the longest grant has %d characters", longest))
}
