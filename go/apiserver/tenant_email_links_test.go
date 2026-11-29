package apiserver_test

import (
	"bytes"
	"context"
	"encoding/json"
	"maps"
	"net/http"
	"net/http/httptest"
	"net/url"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/csrf"
	csrfinmemory "go.5x5.cz/inventario/csrf/inmemory"
	"go.5x5.cz/inventario/jsonapi"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services"
)

// The links in mail sent on behalf of a tenant go to the host that serves the
// tenant: its own domain when it has one, --public-url otherwise. The host
// comes from the tenant row, never from the request, so these drive the full
// router with the request arriving on the tenant's domain, on the public host
// and on a crafted host that a trusted proxy vouches for.

const (
	tenantLinksPublicURL = "https://app.example.com"
	tenantLinksDomain    = "inventory.acme.test"
)

// emailLinkRecorder hands the link of every link-bearing account email to
// the test.
type emailLinkRecorder struct {
	*services.StubEmailService
	links chan string
}

func (r *emailLinkRecorder) SendVerificationEmail(_ context.Context, _, _, verificationURL string) error {
	r.links <- verificationURL
	return nil
}

func (r *emailLinkRecorder) SendPasswordResetEmail(_ context.Context, _, _, resetURL string) error {
	r.links <- resetURL
	return nil
}

func (r *emailLinkRecorder) SendMagicLinkEmail(_ context.Context, _, _, signInURL string) error {
	r.links <- signInURL
	return nil
}

func (r *emailLinkRecorder) SendGroupInviteEmail(_ context.Context, _, _, _, _, inviteURL string, _ time.Time) error {
	r.links <- inviteURL
	return nil
}

// next waits for the link of the one email a request sends.
func (r *emailLinkRecorder) next(c *qt.C) string {
	c.Helper()
	select {
	case got := <-r.links:
		return got
	case <-time.After(10 * time.Second):
		c.Fatal("no email was sent")
		return ""
	}
}

// linkRequestOrigin is where a request comes from: the Host it names, the TCP
// peer, and the forwarding headers it carries.
type linkRequestOrigin struct {
	host   string
	peer   string
	header http.Header
}

type tenantLinkEnv struct {
	c       *qt.C
	handler http.Handler
	csrf    csrf.Service
	user    *models.User
	group   *models.LocationGroup
	emails  *emailLinkRecorder
}

// newTenantLinkEnv is a full API server whose default tenant has the given
// domain (nil for none) and open registration. 10.0.0.0/8 is the trusted proxy
// range, so X-Forwarded-Host from trustedProxyPeer is honored by
// ClientIPMiddleware.
func newTenantLinkEnv(c *qt.C, domain *string) *tenantLinkEnv {
	c.Helper()
	params, user, group := newParams()
	csrfSvc := csrfinmemory.New()
	params.CSRFService = csrfSvc
	params.PublicURL = tenantLinksPublicURL
	params.MagicLinkLoginEnabled = true
	params.TrustedProxyNets = trustedProxyNets()
	emails := &emailLinkRecorder{StubEmailService: services.NewStubEmailService(), links: make(chan string, 2)}
	params.EmailService = emails

	tenant := must.Must(params.FactorySet.TenantRegistry.Get(context.Background(), user.TenantID))
	tenant.Domain = domain
	tenant.RegistrationMode = models.RegistrationModeOpen
	must.Must(params.FactorySet.TenantRegistry.Update(context.Background(), *tenant))

	return &tenantLinkEnv{
		c:       c,
		handler: apiserver.APIServer(params, &mockRestoreWorker{}),
		csrf:    csrfSvc,
		user:    user,
		group:   group,
		emails:  emails,
	}
}

// do sends an unauthenticated JSON request from origin.
func (e *tenantLinkEnv) do(origin linkRequestOrigin, method, path string, body any) *httptest.ResponseRecorder {
	e.c.Helper()
	return e.send(origin, method, path, body, nil)
}

// doSession sends a JSON request from origin as the user's browser session: a
// JWT access token and a valid CSRF token.
func (e *tenantLinkEnv) doSession(origin linkRequestOrigin, method, path string, body any) *httptest.ResponseRecorder {
	e.c.Helper()
	return e.send(origin, method, path, body, http.Header{
		"Authorization": {"Bearer " + createTestJWTToken(e.user.ID)},
		"X-Csrf-Token":  {must.Must(e.csrf.GenerateToken(context.Background(), e.user.ID))},
	})
}

func (e *tenantLinkEnv) send(origin linkRequestOrigin, method, path string, body any, header http.Header) *httptest.ResponseRecorder {
	e.c.Helper()
	req := httptest.NewRequest(method, path, bytes.NewReader(must.Must(json.Marshal(body))))
	req.Host = origin.host
	req.RemoteAddr = origin.peer
	maps.Copy(req.Header, origin.header)
	maps.Copy(req.Header, header)
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	e.handler.ServeHTTP(rec, req)
	return rec
}

// inviteCreated is the part of an invite response the tests read.
type inviteCreated struct {
	Data struct {
		ID         string `json:"id"`
		Attributes struct {
			Token string `json:"token"`
		} `json:"attributes"`
	} `json:"data"`
}

func (e *tenantLinkEnv) createInvite(origin linkRequestOrigin) inviteCreated {
	e.c.Helper()
	rec := e.doSession(origin, http.MethodPost, "/api/v1/groups/"+e.group.ID+"/invites", jsonapi.GroupInviteCreateRequest{
		Data: &jsonapi.GroupInviteCreateData{Attributes: &jsonapi.GroupInviteCreateAttrs{
			Email: "invitee@example.com",
			Role:  models.GroupRoleUser,
		}},
	})
	e.c.Assert(rec.Code, qt.Equals, http.StatusCreated, qt.Commentf(rec.Body.String()))
	var created inviteCreated
	e.c.Assert(json.Unmarshal(rec.Body.Bytes(), &created), qt.IsNil)
	return created
}

// tenantLinkFlow sends one link-bearing email and returns the link it must
// carry after the base: the path, and for an invite the token as well.
type tenantLinkFlow struct {
	name string
	send func(e *tenantLinkEnv, origin linkRequestOrigin) (gotURL, wantPath string)
}

var tenantLinkFlows = []tenantLinkFlow{
	{
		name: "email verification",
		send: func(e *tenantLinkEnv, origin linkRequestOrigin) (string, string) {
			rec := e.do(origin, http.MethodPost, "/api/v1/register", map[string]string{
				"email":    "new-user@example.com",
				"name":     "New User",
				"password": "Password123",
			})
			e.c.Assert(rec.Code, qt.Equals, http.StatusOK, qt.Commentf(rec.Body.String()))
			return e.emails.next(e.c), "/verify-email"
		},
	},
	{
		name: "password reset",
		send: func(e *tenantLinkEnv, origin linkRequestOrigin) (string, string) {
			rec := e.do(origin, http.MethodPost, "/api/v1/forgot-password", apiserver.ForgotPasswordRequest{Email: e.user.Email})
			e.c.Assert(rec.Code, qt.Equals, http.StatusOK, qt.Commentf(rec.Body.String()))
			return e.emails.next(e.c), "/reset-password"
		},
	},
	{
		name: "magic link",
		send: func(e *tenantLinkEnv, origin linkRequestOrigin) (string, string) {
			rec := e.do(origin, http.MethodPost, "/api/v1/auth/magic-link/request", map[string]string{"email": e.user.Email})
			e.c.Assert(rec.Code, qt.Equals, http.StatusOK, qt.Commentf(rec.Body.String()))
			return e.emails.next(e.c), "/magic-link"
		},
	},
	{
		name: "group invite",
		send: func(e *tenantLinkEnv, origin linkRequestOrigin) (string, string) {
			created := e.createInvite(origin)
			return e.emails.next(e.c), "/invite/" + created.Data.Attributes.Token
		},
	},
	{
		name: "group invite resend",
		send: func(e *tenantLinkEnv, origin linkRequestOrigin) (string, string) {
			created := e.createInvite(origin)
			e.emails.next(e.c)
			rec := e.doSession(origin, http.MethodPost, "/api/v1/groups/"+e.group.ID+"/invites/"+created.Data.ID+"/resend", nil)
			e.c.Assert(rec.Code, qt.Equals, http.StatusOK, qt.Commentf(rec.Body.String()))
			var resent inviteCreated
			e.c.Assert(json.Unmarshal(rec.Body.Bytes(), &resent), qt.IsNil)
			return e.emails.next(e.c), "/invite/" + resent.Data.Attributes.Token
		},
	},
}

func TestAPIServer_EmailLinksUseTheTenantsHost(t *testing.T) {
	// A host the client chose, and forwarding headers that a trusted proxy
	// passed on. ClientIPMiddleware honors them; no link may.
	crafted := linkRequestOrigin{
		host: "evil.test",
		peer: trustedProxyPeer,
		header: http.Header{
			"X-Forwarded-Host":  {"evil.test"},
			"X-Forwarded-Proto": {"http"},
		},
	}
	tests := []struct {
		name     string
		domain   *string
		origin   linkRequestOrigin
		wantBase string
	}{
		{
			name:     "a tenant with its own domain, asked on that domain",
			domain:   new(tenantLinksDomain),
			origin:   linkRequestOrigin{host: tenantLinksDomain, peer: untrustedOriginPeer},
			wantBase: "https://" + tenantLinksDomain,
		},
		{
			name:     "a tenant with its own domain, asked on the public host",
			domain:   new(tenantLinksDomain),
			origin:   linkRequestOrigin{host: "app.example.com", peer: untrustedOriginPeer},
			wantBase: "https://" + tenantLinksDomain,
		},
		{
			name:     "a tenant with its own domain, asked on a crafted host",
			domain:   new(tenantLinksDomain),
			origin:   crafted,
			wantBase: "https://" + tenantLinksDomain,
		},
		{
			name:     "a tenant without a domain",
			origin:   linkRequestOrigin{host: "app.example.com", peer: untrustedOriginPeer},
			wantBase: tenantLinksPublicURL,
		},
		{
			name:     "a tenant without a domain, asked on a crafted host",
			origin:   crafted,
			wantBase: tenantLinksPublicURL,
		},
	}
	for _, flow := range tenantLinkFlows {
		for _, tt := range tests {
			t.Run(flow.name+"/"+tt.name, func(t *testing.T) {
				c := qt.New(t)
				env := newTenantLinkEnv(c, tt.domain)

				got, wantPath := flow.send(env, tt.origin)
				link, err := url.Parse(got)
				c.Assert(err, qt.IsNil)
				c.Assert(link.Scheme+"://"+link.Host, qt.Equals, tt.wantBase, qt.Commentf("link %s", got))
				c.Assert(link.Path, qt.Equals, wantPath, qt.Commentf("link %s", got))
			})
		}
	}
}
