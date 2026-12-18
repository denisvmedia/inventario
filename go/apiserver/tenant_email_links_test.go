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
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
)

// The links in mail sent on behalf of a tenant go to the host that serves the
// tenant: its own domain when it has one, its slug host under
// --tenant-base-domain when that is set, --public-url otherwise. The host
// comes from the tenant row, never from the request, so these drive the full
// router with the request arriving on the tenant's host, on the public host
// and on a crafted host that a trusted proxy vouches for.

const (
	tenantLinksPublicURL = "https://app.example.com"
	tenantLinksDomain    = "inventory.acme.test"

	// In subdomain mode the public URL is the base domain, which serves the
	// default tenant, on a port the slug hosts share.
	slugLinksPublicURL  = "https://inventario.test:8443"
	slugLinksBaseDomain = "inventario.test"
	slugLinksTenantBase = "https://acme.inventario.test:8443"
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
	c        *qt.C
	handler  http.Handler
	csrf     csrf.Service
	user     *models.User
	group    *models.LocationGroup
	emails   *emailLinkRecorder
	resolver apiserver.TenantResolver
	tenants  registry.TenantRegistry
}

// newTenantLinkEnv is a full API server in single-tenant mode whose default
// tenant has the given domain (nil for none).
func newTenantLinkEnv(c *qt.C, domain *string) *tenantLinkEnv {
	c.Helper()
	return newTenantLinkEnvFor(c, tenantLinksPublicURL, &apiserver.HostTenantResolver{}, func(tenant *models.Tenant) {
		tenant.Domain = domain
	})
}

// newSlugTenantLinkEnv is a full API server in subdomain mode. The user's
// tenant, acme, has no domain of its own and is reached as
// acme.inventario.test; another tenant is the default one, served on the base
// domain the public URL names.
func newSlugTenantLinkEnv(c *qt.C) *tenantLinkEnv {
	c.Helper()
	env := newTenantLinkEnvFor(c, slugLinksPublicURL, &apiserver.HostTenantResolver{BaseDomain: slugLinksBaseDomain}, func(tenant *models.Tenant) {
		tenant.Slug = "acme"
		tenant.IsDefault = false
	})
	must.Must(env.tenants.Create(context.Background(), models.Tenant{
		Name:      "Main",
		Slug:      "main",
		Status:    models.TenantStatusActive,
		IsDefault: true,
	}))
	return env
}

// newTenantLinkEnvFor is a full API server on publicURL that resolves tenants
// with resolver. update edits the user's tenant, which has open registration.
// 10.0.0.0/8 is the trusted proxy range, so X-Forwarded-Host from
// trustedProxyPeer is honored by ClientIPMiddleware.
func newTenantLinkEnvFor(c *qt.C, publicURL string, resolver apiserver.TenantResolver, update func(*models.Tenant)) *tenantLinkEnv {
	c.Helper()
	params, user, group := newParams()
	csrfSvc := csrfinmemory.New()
	params.CSRFService = csrfSvc
	params.PublicURL = publicURL
	params.TenantResolver = resolver
	params.MagicLinkLoginEnabled = true
	params.TrustedProxyNets = trustedProxyNets()
	emails := &emailLinkRecorder{StubEmailService: services.NewStubEmailService(), links: make(chan string, 2)}
	params.EmailService = emails

	tenant := must.Must(params.FactorySet.TenantRegistry.Get(context.Background(), user.TenantID))
	tenant.RegistrationMode = models.RegistrationModeOpen
	update(tenant)
	must.Must(params.FactorySet.TenantRegistry.Update(context.Background(), *tenant))

	return &tenantLinkEnv{
		c:        c,
		handler:  apiserver.APIServer(params, &mockRestoreWorker{}),
		csrf:     csrfSvc,
		user:     user,
		group:    group,
		emails:   emails,
		resolver: resolver,
		tenants:  params.FactorySet.TenantRegistry,
	}
}

// tenantServedOn returns the ID of the tenant that the server's tenant
// resolution (PublicTenantMiddleware with the server's resolver and tenant
// registry) serves on host, or "" when it serves none.
func tenantServedOn(resolver apiserver.TenantResolver, tenants registry.TenantRegistry, host string) string {
	var served string
	handler := apiserver.PublicTenantMiddleware(resolver, tenants, "")(http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) {
		served = apiserver.TenantIDFromContext(r.Context())
	}))
	req := httptest.NewRequest(http.MethodGet, "/", nil)
	req.Host = host
	handler.ServeHTTP(httptest.NewRecorder(), req)
	return served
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
				"password": "Lantern-Pebble-42",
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

// A tenant reached by its slug host under the base domain gets its links on
// that host, and the link host resolves back to the tenant through the
// server's tenant resolution. On the public URL the links would reach the
// default tenant, where the magic link and the invite fail the tenant check.
func TestAPIServer_EmailLinksOfASlugTenantResolveBackToIt(t *testing.T) {
	origins := []struct {
		name   string
		origin linkRequestOrigin
	}{
		{
			name:   "asked on its slug host",
			origin: linkRequestOrigin{host: "acme.inventario.test:8443", peer: untrustedOriginPeer},
		},
		{
			// A trusted proxy forwards another tenant's host; no link may
			// follow it.
			name: "asked on its slug host with a forwarded host of another tenant",
			origin: linkRequestOrigin{
				host: "acme.inventario.test",
				peer: trustedProxyPeer,
				header: http.Header{
					"X-Forwarded-Host":  {"main.inventario.test"},
					"X-Forwarded-Proto": {"http"},
				},
			},
		},
	}
	for _, flow := range tenantLinkFlows {
		for _, tt := range origins {
			t.Run(flow.name+"/"+tt.name, func(t *testing.T) {
				c := qt.New(t)
				env := newSlugTenantLinkEnv(c)

				got, wantPath := flow.send(env, tt.origin)
				link, err := url.Parse(got)
				c.Assert(err, qt.IsNil)
				c.Assert(link.Scheme+"://"+link.Host, qt.Equals, slugLinksTenantBase, qt.Commentf("link %s", got))
				c.Assert(link.Path, qt.Equals, wantPath, qt.Commentf("link %s", got))
				c.Assert(tenantServedOn(env.resolver, env.tenants, link.Host), qt.Equals, env.user.TenantID, qt.Commentf("link %s", got))
			})
		}
	}
}

// In subdomain mode the default tenant is served on the base domain, so its
// links stay on a public URL that names the base domain.
func TestAPIServer_EmailLinksOfTheDefaultTenantInSubdomainMode(t *testing.T) {
	for _, flow := range tenantLinkFlows {
		t.Run(flow.name, func(t *testing.T) {
			c := qt.New(t)
			env := newTenantLinkEnvFor(c, slugLinksPublicURL, &apiserver.HostTenantResolver{BaseDomain: slugLinksBaseDomain}, func(*models.Tenant) {})

			got, wantPath := flow.send(env, linkRequestOrigin{host: "inventario.test:8443", peer: untrustedOriginPeer})
			link, err := url.Parse(got)
			c.Assert(err, qt.IsNil)
			c.Assert(link.Scheme+"://"+link.Host, qt.Equals, slugLinksPublicURL, qt.Commentf("link %s", got))
			c.Assert(link.Path, qt.Equals, wantPath, qt.Commentf("link %s", got))
			c.Assert(tenantServedOn(env.resolver, env.tenants, link.Host), qt.Equals, env.user.TenantID, qt.Commentf("link %s", got))
		})
	}
}

// The worker emails (reminders, the weekly digest, the storage quota warning,
// the personal data export email) take their links from these builders. In
// subdomain mode every one of them resolves back to the tenant it was built
// for.
func TestTenantLinks_WorkerLinksResolveBackToTheTenant(t *testing.T) {
	builders := []struct {
		name  string
		build func(l *services.TenantLinks, tenantID string) string
	}{
		{name: "item", build: func(l *services.TenantLinks, id string) string {
			return l.CommodityURL(context.Background(), id, "grp", "item-1")
		}},
		{name: "group", build: func(l *services.TenantLinks, id string) string {
			return l.GroupURL(context.Background(), id, "grp")
		}},
		{name: "group files", build: func(l *services.TenantLinks, id string) string {
			return l.GroupFilesURL(context.Background(), id, "grp")
		}},
		{name: "group settings", build: func(l *services.TenantLinks, id string) string {
			return l.GroupSettingsURL(context.Background(), id, "grp")
		}},
		{name: "group notification settings", build: func(l *services.TenantLinks, id string) string {
			return l.GroupNotificationSettingsURL(context.Background(), id, "grp")
		}},
		{name: "account settings", build: func(l *services.TenantLinks, id string) string {
			return l.Base(context.Background(), id) + services.AccountSettingsPath
		}},
	}
	tenants := []struct {
		name     string
		tenant   models.Tenant
		wantBase string
	}{
		{name: "a slug tenant", tenant: models.Tenant{Name: "Acme", Slug: "acme"}, wantBase: slugLinksTenantBase},
		{name: "the default tenant", tenant: models.Tenant{Name: "Main", Slug: "main", IsDefault: true}, wantBase: slugLinksPublicURL},
	}
	for _, builder := range builders {
		for _, tt := range tenants {
			t.Run(builder.name+"/"+tt.name, func(t *testing.T) {
				c := qt.New(t)
				fs := memory.NewFactorySet()
				tt.tenant.Status = models.TenantStatusActive
				created := must.Must(fs.TenantRegistry.Create(context.Background(), tt.tenant))
				// The other tenant of the two, so that each host has a
				// tenant it could wrongly resolve to.
				must.Must(fs.TenantRegistry.Create(context.Background(), models.Tenant{
					Name: "Other", Slug: "other", Status: models.TenantStatusActive, IsDefault: !tt.tenant.IsDefault,
				}))
				resolver := &apiserver.HostTenantResolver{BaseDomain: slugLinksBaseDomain}
				links := services.NewTenantLinks(slugLinksPublicURL, slugLinksBaseDomain, fs.TenantRegistry)

				got := builder.build(links, created.ID)
				link, err := url.Parse(got)
				c.Assert(err, qt.IsNil)
				c.Assert(link.Scheme+"://"+link.Host, qt.Equals, tt.wantBase, qt.Commentf("link %s", got))
				c.Assert(tenantServedOn(resolver, fs.TenantRegistry, link.Host), qt.Equals, created.ID, qt.Commentf("link %s", got))
			})
		}
	}
}
