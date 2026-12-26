package oauth_test

import (
	"encoding/json"
	"net/url"
	"os"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services/oauth"
)

const (
	hostMarker     = "h1-"
	hostMarkLength = len(hostMarker) + 43
	callbackPath   = "/api/v1/auth/oauth/oidc/callback"
)

// grantOfServer returns the grant of a server whose provider returns to
// redirectURL, and the verifier for it.
func grantOfServer(c *qt.C, redirectURL string) (grant, verifier string, err error) {
	c.Helper()
	signer, err := oauth.NewStateSigner([]byte("0123456789abcdef0123456789abcdef"))
	c.Assert(err, qt.IsNil)
	pkce, err := oauth.NewPKCE()
	c.Assert(err, qt.IsNil)
	raw, err := signer.SealMobileState(oauth.MobileState{Provider: "oidc", Tenant: "home", Challenge: pkce.Challenge})
	c.Assert(err, qt.IsNil)
	state, err := signer.OpenMobileState(raw)
	c.Assert(err, qt.IsNil)
	providers := oauth.NewRegistry()
	c.Assert(providers.Register(&stubProvider{name: models.OAuthProviderOIDC, redirectURL: redirectURL}), qt.IsNil)
	grant, err = signer.SealMobileGrant(state, "code", providers)
	return grant, pkce.Verifier, err
}

// The apps decide with the same cases whether they send a grant.
func TestMobileGrantNamesTheServerThatTheAppsExpect(t *testing.T) {
	c := qt.New(t)
	data, err := os.ReadFile("../../../apps/parity/vectors/oauth-return.json")
	c.Assert(err, qt.IsNil)
	var file struct {
		Cases []struct {
			Name  string `json:"name"`
			Input struct {
				Address string `json:"address"`
				Server  string `json:"server"`
			} `json:"input"`
			Expect *struct {
				Grant string `json:"grant"`
			} `json:"expect"`
		} `json:"cases"`
	}
	c.Assert(json.Unmarshal(data, &file), qt.IsNil)

	compared := 0
	for _, vector := range file.Cases {
		_, query, _ := strings.Cut(vector.Input.Address, "?")
		values, err := url.ParseQuery(query)
		c.Assert(err, qt.IsNil)
		named := values.Get("grant")
		if vector.Input.Server == "" || !strings.HasPrefix(named, hostMarker) {
			continue
		}
		compared++
		c.Run(vector.Name, func(c *qt.C) {
			grant, _, err := grantOfServer(c, strings.TrimRight(vector.Input.Server, "/")+callbackPath)
			c.Assert(err, qt.IsNil)
			c.Assert(vector.Expect, qt.IsNotNil)
			c.Assert(strings.HasPrefix(named, grant[:hostMarkLength]), qt.Equals, vector.Expect.Grant == named,
				qt.Commentf("the server writes %s", grant[:hostMarkLength]))
		})
	}
	c.Assert(compared > 0, qt.IsTrue)
}

func TestMobileGrantNamesAnIPv4AddressInOneWay(t *testing.T) {
	c := qt.New(t)
	short, _, err := grantOfServer(c, "http://192.168.1.20:3333"+callbackPath)
	c.Assert(err, qt.IsNil)
	mapped, _, err := grantOfServer(c, "http://[::ffff:192.168.1.20]:3333"+callbackPath)
	c.Assert(err, qt.IsNil)
	c.Assert(mapped[:hostMarkLength], qt.Equals, short[:hostMarkLength])
}

func TestMobileGrantWithoutItsMarkCannotLookMarked(t *testing.T) {
	c := qt.New(t)
	grant, _, err := grantOfServer(c, "https://home.example.test"+callbackPath)
	c.Assert(err, qt.IsNil)
	c.Assert(grant, qt.Matches, `h1-[A-Za-z0-9_-]{43}A[A-Za-z0-9_-]+`)
}

func TestMobileGrantNeedsTheHostOfTheServer(t *testing.T) {
	c := qt.New(t)
	for _, redirectURL := range []string{
		"", callbackPath, "home.example.test" + callbackPath, "https://" + callbackPath, "https://." + callbackPath,
		"https://home.example.test:port" + callbackPath, "https://a\u200d.example" + callbackPath,
	} {
		c.Run(redirectURL, func(c *qt.C) {
			grant, _, err := grantOfServer(c, redirectURL)
			c.Assert(err, qt.IsNotNil)
			c.Assert(grant, qt.Equals, "")
		})
	}
}

func TestMobileGrantNeedsItsProvider(t *testing.T) {
	c := qt.New(t)
	grant, verifier, err := grantOfServer(c, "https://home.example.test"+callbackPath)
	c.Assert(err, qt.IsNil)
	signer, err := oauth.NewStateSigner(newKey(t))
	c.Assert(err, qt.IsNil)

	for _, providers := range []*oauth.Registry{nil, oauth.NewRegistry()} {
		_, _, err = signer.OpenMobileGrant(grant, verifier, providers)
		c.Assert(err, qt.ErrorIs, oauth.ErrStateInvalid)
		_, err = signer.SealMobileGrant(oauth.MobileState{Provider: "oidc"}, "code", providers)
		c.Assert(err, qt.IsNotNil)
	}
}

func TestProvidersReturnToTheirRedirectURL(t *testing.T) {
	c := qt.New(t)
	const redirectURL = "https://home.example.test" + callbackPath
	google, err := oauth.NewGoogleProvider(oauth.GoogleProviderConfig{ClientID: "id", ClientSecret: "secret", RedirectURL: redirectURL})
	c.Assert(err, qt.IsNil)
	github, err := oauth.NewGitHubProvider(oauth.GitHubProviderConfig{ClientID: "id", ClientSecret: "secret", RedirectURL: redirectURL})
	c.Assert(err, qt.IsNil)
	oidc, err := oauth.NewOIDCProvider(oauth.OIDCProviderConfig{
		IssuerURL: "https://login.example.test", ClientID: "id", ClientSecret: "secret", RedirectURL: redirectURL,
	})
	c.Assert(err, qt.IsNil)
	for _, provider := range []oauth.Provider{google, github, oidc} {
		c.Assert(provider.RedirectURL(), qt.Equals, redirectURL)
	}
}
