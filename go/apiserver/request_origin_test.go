package apiserver_test

import (
	"bytes"
	"context"
	"crypto/tls"
	"encoding/json"
	"maps"
	"net"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/apiserver"
	csrfinmemory "go.5x5.cz/inventario/csrf/inmemory"
	"go.5x5.cz/inventario/jsonapi"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services"
)

// The scheme and host a request arrived on decide the Secure flag of the
// cookies, the HSTS header and the links the server builds. Behind a proxy
// that terminated TLS only the proxy knows them, so X-Forwarded-Proto and
// X-Forwarded-Host count only when the TCP peer is a trusted proxy. With no
// trusted list at all, X-Forwarded-Proto: https still counts: it can only add
// protections to the response it asked for.

const (
	untrustedOriginPeer = "198.51.100.9:1234"
	hstsValue           = "max-age=31536000; includeSubDomains"
)

// TestAPIServer_SecureCookieAndHSTSFollowTrustedProxies signs out through the
// full router, which clears the refresh-token cookie, and reads the Secure
// flag of that cookie and the HSTS header of the response.
func TestAPIServer_SecureCookieAndHSTSFollowTrustedProxies(t *testing.T) {
	tests := []struct {
		name    string
		trusted []*net.IPNet
		peer    string
		tls     *tls.ConnectionState
		header  http.Header
		secure  bool
		hsts    string
	}{
		{
			name:    "a trusted proxy's X-Forwarded-Proto: https",
			trusted: trustedProxyNets(),
			peer:    trustedProxyPeer,
			header:  http.Header{"X-Forwarded-Proto": {"https"}},
			secure:  true,
			hsts:    hstsValue,
		},
		{
			name:    "a trusted proxy that sends no X-Forwarded-Proto over plain HTTP",
			trusted: trustedProxyNets(),
			peer:    trustedProxyPeer,
			header:  http.Header{},
			secure:  false,
		},
		{
			name:    "an untrusted peer's X-Forwarded-Proto: https is ignored",
			trusted: trustedProxyNets(),
			peer:    untrustedOriginPeer,
			header:  http.Header{"X-Forwarded-Proto": {"https"}},
			secure:  false,
		},
		{
			name:    "an untrusted peer that connects over TLS",
			trusted: trustedProxyNets(),
			peer:    untrustedOriginPeer,
			tls:     &tls.ConnectionState{},
			header:  http.Header{"X-Forwarded-Proto": {"http"}},
			secure:  true,
			hsts:    hstsValue,
		},
		{
			name:   "no trusted list: X-Forwarded-Proto: https still counts",
			peer:   untrustedOriginPeer,
			header: http.Header{"X-Forwarded-Proto": {"https"}},
			secure: true,
			hsts:   hstsValue,
		},
		{
			name:   "no trusted list: plain HTTP without the header",
			peer:   untrustedOriginPeer,
			header: http.Header{},
			secure: false,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			params, _, _ := newParamsAreaRegistryOnly()
			params.TrustedProxyNets = tt.trusted
			handler := apiserver.APIServer(params, &mockRestoreWorker{})

			req := httptest.NewRequest(http.MethodPost, "/api/v1/auth/logout", nil)
			req.RemoteAddr = tt.peer
			req.TLS = tt.tls
			maps.Copy(req.Header, tt.header)
			rec := httptest.NewRecorder()
			handler.ServeHTTP(rec, req)
			c.Assert(rec.Code, qt.Equals, http.StatusOK, qt.Commentf(rec.Body.String()))

			var refresh *http.Cookie
			for _, cookie := range rec.Result().Cookies() {
				if cookie.Name == "refresh_token" && cookie.Path == "/api/v1" {
					refresh = cookie
				}
			}
			c.Assert(refresh, qt.IsNotNil)
			c.Assert(refresh.Secure, qt.Equals, tt.secure)
			c.Assert(rec.Header().Get("Strict-Transport-Security"), qt.Equals, tt.hsts)
		})
	}
}

// inviteURLRecorder is an email service that hands the link of every group
// invite email to the test.
type inviteURLRecorder struct {
	*services.StubEmailService
	urls chan string
}

func (r *inviteURLRecorder) SendGroupInviteEmail(_ context.Context, _, _, _, _, inviteURL string, _ time.Time) error {
	r.urls <- inviteURL
	return nil
}

// TestAPIServer_InviteURLFallbackFollowsTrustedProxies creates an email
// invite without --public-url, so the emailed link is built from the request,
// and checks the scheme and host it carries.
func TestAPIServer_InviteURLFallbackFollowsTrustedProxies(t *testing.T) {
	forwarded := http.Header{
		"X-Forwarded-Proto": {"https"},
		"X-Forwarded-Host":  {"inventory.example.org"},
	}
	tests := []struct {
		name    string
		trusted []*net.IPNet
		peer    string
		want    string
	}{
		{
			name:    "a trusted proxy's scheme and host",
			trusted: trustedProxyNets(),
			peer:    trustedProxyPeer,
			want:    "https://inventory.example.org/invite/",
		},
		{
			name:    "an untrusted peer's headers are ignored",
			trusted: trustedProxyNets(),
			peer:    untrustedOriginPeer,
			want:    "http://example.com/invite/",
		},
		{
			name: "no trusted list: https counts, X-Forwarded-Host does not",
			peer: untrustedOriginPeer,
			want: "https://example.com/invite/",
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			params, user, group := newParams()
			c.Assert(params.PublicURL, qt.Equals, "")
			csrfSvc := csrfinmemory.New()
			params.CSRFService = csrfSvc
			params.TrustedProxyNets = tt.trusted
			recorder := &inviteURLRecorder{StubEmailService: services.NewStubEmailService(), urls: make(chan string, 1)}
			params.EmailService = recorder
			handler := apiserver.APIServer(params, &mockRestoreWorker{})

			body := must.Must(json.Marshal(jsonapi.GroupInviteCreateRequest{
				Data: &jsonapi.GroupInviteCreateData{Attributes: &jsonapi.GroupInviteCreateAttrs{
					Email: "invitee@example.com",
					Role:  models.GroupRoleUser,
				}},
			}))
			req := httptest.NewRequest(http.MethodPost, "/api/v1/groups/"+group.ID+"/invites", bytes.NewReader(body))
			req.RemoteAddr = tt.peer
			req.Header.Set("Content-Type", "application/json")
			req.Header.Set("Authorization", "Bearer "+createTestJWTToken(user.ID))
			req.Header.Set("X-CSRF-Token", must.Must(csrfSvc.GenerateToken(context.Background(), user.ID)))
			maps.Copy(req.Header, forwarded)
			rec := httptest.NewRecorder()
			handler.ServeHTTP(rec, req)
			c.Assert(rec.Code, qt.Equals, http.StatusCreated, qt.Commentf(rec.Body.String()))

			var created struct {
				Data struct {
					Attributes struct {
						Token string `json:"token"`
					} `json:"attributes"`
				} `json:"data"`
			}
			c.Assert(json.Unmarshal(rec.Body.Bytes(), &created), qt.IsNil)

			select {
			case got := <-recorder.urls:
				c.Assert(got, qt.Equals, tt.want+created.Data.Attributes.Token)
			case <-time.After(10 * time.Second):
				c.Fatal("no invite email was sent")
			}
		})
	}
}
