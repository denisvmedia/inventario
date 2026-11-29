package services_test

import (
	"context"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
)

// storedTenant hands back one tenant row, whatever its domain holds, so the
// tests can read rows that validation would refuse to write.
type storedTenant struct {
	registry.TenantRegistry
	tenant *models.Tenant
}

func (s storedTenant) Get(context.Context, string) (*models.Tenant, error) {
	return s.tenant, nil
}

func TestTenantLinks_BaseFor(t *testing.T) {
	tests := []struct {
		name      string
		publicURL string
		domain    *string
		want      string
	}{
		{
			name:      "a tenant with its own domain",
			publicURL: "https://inventario.example.com",
			domain:    new("inventory.acme.test"),
			want:      "https://inventory.acme.test",
		},
		{
			name:      "the scheme follows the public URL",
			publicURL: "http://inventario.example.com",
			domain:    new("inventory.acme.test"),
			want:      "http://inventory.acme.test",
		},
		{
			name:      "an uppercase scheme in the public URL",
			publicURL: "HTTPS://inventario.example.com",
			domain:    new("inventory.acme.test"),
			want:      "https://inventory.acme.test",
		},
		{
			name:      "the port and the path of the public URL stay with the public URL",
			publicURL: "https://inventario.example.com:8443/inventario",
			domain:    new("inventory.acme.test"),
			want:      "https://inventory.acme.test",
		},
		{
			name:      "a tenant without a domain",
			publicURL: "https://inventario.example.com",
			want:      "https://inventario.example.com",
		},
		{
			name:      "a tenant with an empty domain",
			publicURL: "https://inventario.example.com",
			domain:    new(""),
			want:      "https://inventario.example.com",
		},
		{
			name:      "a stored domain in uppercase is not served, so it is not used",
			publicURL: "https://inventario.example.com",
			domain:    new("Inventory.Acme.test"),
			want:      "https://inventario.example.com",
		},
		{
			name:      "a stored domain with a path",
			publicURL: "https://inventario.example.com",
			domain:    new("evil.test/x"),
			want:      "https://inventario.example.com",
		},
		{
			name:      "a stored domain with a port",
			publicURL: "https://inventario.example.com",
			domain:    new("inventory.acme.test:8443"),
			want:      "https://inventario.example.com",
		},
		{
			name:      "a stored domain with userinfo",
			publicURL: "https://inventario.example.com",
			domain:    new("inventory.acme.test@evil.test"),
			want:      "https://inventario.example.com",
		},
		{
			name:      "no public URL: no link base, domain or not",
			publicURL: "",
			domain:    new("inventory.acme.test"),
			want:      "",
		},
		{
			name:      "a public URL that is not http(s) turns tenant domains off",
			publicURL: "ftp://inventario.example.com",
			domain:    new("inventory.acme.test"),
			want:      "ftp://inventario.example.com",
		},
		{
			name:      "a public URL without a host turns tenant domains off",
			publicURL: "inventario.example.com",
			domain:    new("inventory.acme.test"),
			want:      "inventario.example.com",
		},
		{
			name:      "the public URL is trimmed",
			publicURL: "  https://inventario.example.com  ",
			want:      "https://inventario.example.com",
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			links := services.NewTenantLinks(tt.publicURL, "", nil)
			tenant := &models.Tenant{Slug: "acme", Domain: tt.domain, Status: models.TenantStatusActive}
			c.Assert(links.BaseFor(context.Background(), tenant), qt.Equals, tt.want)
		})
	}
}

// With a tenant base domain, a tenant without its own domain is served on its
// slug host, and the public URL serves the default tenant or none.
func TestTenantLinks_BaseForSlugHost(t *testing.T) {
	tests := []struct {
		name       string
		publicURL  string
		baseDomain string
		tenant     models.Tenant
		want       string
	}{
		{
			name:       "a tenant without a domain gets its slug host",
			publicURL:  "https://inventario.test",
			baseDomain: "inventario.test",
			tenant:     models.Tenant{Slug: "acme"},
			want:       "https://acme.inventario.test",
		},
		{
			name:       "the slug host keeps the port of the public URL",
			publicURL:  "https://inventario.test:8443",
			baseDomain: "inventario.test",
			tenant:     models.Tenant{Slug: "acme"},
			want:       "https://acme.inventario.test:8443",
		},
		{
			name:       "the default port of the scheme is left out",
			publicURL:  "https://inventario.test:443",
			baseDomain: "inventario.test",
			tenant:     models.Tenant{Slug: "acme"},
			want:       "https://acme.inventario.test",
		},
		{
			name:       "the scheme follows the public URL, and the path stays with it",
			publicURL:  "HTTP://inventario.test:3333/inventario",
			baseDomain: "inventario.test",
			tenant:     models.Tenant{Slug: "acme"},
			want:       "http://acme.inventario.test:3333",
		},
		{
			name:       "a public URL outside the base domain",
			publicURL:  "https://app.example.org",
			baseDomain: "inventario.test",
			tenant:     models.Tenant{Slug: "acme"},
			want:       "https://acme.inventario.test",
		},
		{
			name:       "the base domain is normalized",
			publicURL:  "https://inventario.test",
			baseDomain: "Inventario.Test.",
			tenant:     models.Tenant{Slug: "acme"},
			want:       "https://acme.inventario.test",
		},
		{
			name:       "its own domain wins over the slug host",
			publicURL:  "https://inventario.test",
			baseDomain: "inventario.test",
			tenant:     models.Tenant{Slug: "acme", Domain: new("inventory.acme.test")},
			want:       "https://inventory.acme.test",
		},
		{
			name:       "a stored domain that is not served gives way to the slug host",
			publicURL:  "https://inventario.test",
			baseDomain: "inventario.test",
			tenant:     models.Tenant{Slug: "acme", Domain: new("Inventory.Acme.test")},
			want:       "https://acme.inventario.test",
		},
		{
			name:       "the public URL already serves its slug host",
			publicURL:  "https://acme.inventario.test:8443/x",
			baseDomain: "inventario.test",
			tenant:     models.Tenant{Slug: "acme"},
			want:       "https://acme.inventario.test:8443/x",
		},
		{
			name:       "the default tenant keeps a public URL on the base domain",
			publicURL:  "https://inventario.test:8443",
			baseDomain: "inventario.test",
			tenant:     models.Tenant{Slug: "main", IsDefault: true},
			want:       "https://inventario.test:8443",
		},
		{
			name:       "the default tenant keeps a public URL on www",
			publicURL:  "https://www.inventario.test",
			baseDomain: "inventario.test",
			tenant:     models.Tenant{Slug: "main", IsDefault: true},
			want:       "https://www.inventario.test",
		},
		{
			name:       "the default tenant gets its slug host when the public URL names another slug",
			publicURL:  "https://app.inventario.test",
			baseDomain: "inventario.test",
			tenant:     models.Tenant{Slug: "main", IsDefault: true},
			want:       "https://main.inventario.test",
		},
		{
			name:       "the default tenant with the slug www is served on www",
			publicURL:  "https://app.inventario.test",
			baseDomain: "inventario.test",
			tenant:     models.Tenant{Slug: "www", IsDefault: true},
			want:       "https://www.inventario.test",
		},
		{
			name:       "no tenant base domain: the public URL",
			publicURL:  "https://inventario.test",
			baseDomain: "",
			tenant:     models.Tenant{Slug: "acme"},
			want:       "https://inventario.test",
		},
		{
			name:       "no public URL: no link base",
			publicURL:  "",
			baseDomain: "inventario.test",
			tenant:     models.Tenant{Slug: "acme"},
			want:       "",
		},
		{
			name:       "a public URL that is not http(s) turns slug hosts off",
			publicURL:  "ftp://inventario.test",
			baseDomain: "inventario.test",
			tenant:     models.Tenant{Slug: "acme"},
			want:       "ftp://inventario.test",
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			links := services.NewTenantLinks(tt.publicURL, tt.baseDomain, nil)
			tt.tenant.Status = models.TenantStatusActive
			c.Assert(links.BaseFor(context.Background(), &tt.tenant), qt.Equals, tt.want)
		})
	}
}

// A slug that makes no host serving the tenant keeps the public URL: a link
// to such a host would reach the default tenant or nothing.
func TestTenantLinks_BaseForSlugWithoutAHost(t *testing.T) {
	for _, slug := range []string{"www", "Acme", "-acme", "acme-", "a.b", "acme/evil", strings.Repeat("a", 64)} {
		t.Run(slug, func(t *testing.T) {
			c := qt.New(t)
			links := services.NewTenantLinks("https://inventario.test:8443", "inventario.test", nil)
			tenant := &models.Tenant{Slug: slug, Status: models.TenantStatusActive}
			c.Assert(links.BaseFor(context.Background(), tenant), qt.Equals, "https://inventario.test:8443")
		})
	}
}

func TestTenantLinks_BaseForNoTenant(t *testing.T) {
	c := qt.New(t)
	links := services.NewTenantLinks("https://inventario.example.com", "", nil)
	c.Assert(links.BaseFor(context.Background(), nil), qt.Equals, "https://inventario.example.com")
}

func TestTenantLinks_NilResolverGivesNoBase(t *testing.T) {
	c := qt.New(t)
	var links *services.TenantLinks
	c.Assert(links.PublicURL(), qt.Equals, "")
	c.Assert(links.BaseFor(context.Background(), &models.Tenant{Domain: new("inventory.acme.test")}), qt.Equals, "")
	c.Assert(links.Base(context.Background(), "tenant-1"), qt.Equals, "")
	c.Assert(links.CommodityURL(context.Background(), "tenant-1", "slug", "item"), qt.Equals, "")
}

// Base reads the tenant from the registry: the path a worker takes, with no
// request to look at.
func TestTenantLinks_Base(t *testing.T) {
	tests := []struct {
		name     string
		domain   *string
		tenantID func(created *models.Tenant) string
		want     string
	}{
		{
			name:     "a tenant with its own domain",
			domain:   new("inventory.acme.test"),
			tenantID: func(created *models.Tenant) string { return created.ID },
			want:     "https://inventory.acme.test",
		},
		{
			name:     "a tenant without a domain",
			tenantID: func(created *models.Tenant) string { return created.ID },
			want:     "https://inventario.example.com",
		},
		{
			name:     "a tenant the registry does not have",
			domain:   new("inventory.acme.test"),
			tenantID: func(*models.Tenant) string { return "no-such-tenant" },
			want:     "https://inventario.example.com",
		},
		{
			name:     "no tenant id",
			domain:   new("inventory.acme.test"),
			tenantID: func(*models.Tenant) string { return "" },
			want:     "https://inventario.example.com",
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			fs := memory.NewFactorySet()
			created, err := fs.TenantRegistry.Create(context.Background(), models.Tenant{
				Name:   "Acme",
				Slug:   "acme",
				Domain: tt.domain,
				Status: models.TenantStatusActive,
			})
			c.Assert(err, qt.IsNil)

			links := services.NewTenantLinks("https://inventario.example.com", "", fs.TenantRegistry)
			c.Assert(links.Base(context.Background(), tt.tenantID(created)), qt.Equals, tt.want)
		})
	}
}

// A worker reads the tenant from the registry and gets its slug host too.
func TestTenantLinks_BaseSlugHost(t *testing.T) {
	c := qt.New(t)
	fs := memory.NewFactorySet()
	created, err := fs.TenantRegistry.Create(context.Background(), models.Tenant{
		Name:   "Acme",
		Slug:   "acme",
		Status: models.TenantStatusActive,
	})
	c.Assert(err, qt.IsNil)

	links := services.NewTenantLinks("https://inventario.example.com", "inventario.example.com", fs.TenantRegistry)
	c.Assert(links.Base(context.Background(), created.ID), qt.Equals, "https://acme.inventario.example.com")
	c.Assert(links.Base(context.Background(), "no-such-tenant"), qt.Equals, "https://inventario.example.com")
}

func TestTenantLinks_BaseWhenTheTenantCannotBeRead(t *testing.T) {
	c := qt.New(t)
	links := services.NewTenantLinks("https://inventario.example.com", "", tenantUnreadable{})
	c.Assert(links.Base(context.Background(), "tenant-1"), qt.Equals, "https://inventario.example.com")
}

func TestTenantLinks_BaseWithoutARegistry(t *testing.T) {
	c := qt.New(t)
	links := services.NewTenantLinks("https://inventario.example.com", "", nil)
	c.Assert(links.Base(context.Background(), "tenant-1"), qt.Equals, "https://inventario.example.com")
}

// A row written around validation is read back as it is; one that is not a
// bare hostname must not become a link host.
func TestTenantLinks_BaseIgnoresAStoredDomainThatIsNotAHostname(t *testing.T) {
	c := qt.New(t)
	links := services.NewTenantLinks("https://inventario.example.com", "", storedTenant{
		tenant: &models.Tenant{Slug: "acme", Domain: new("evil.test/inventory.acme.test"), Status: models.TenantStatusActive},
	})
	c.Assert(links.Base(context.Background(), "tenant-1"), qt.Equals, "https://inventario.example.com")
}

func TestTenantLinks_PageURLs(t *testing.T) {
	type builder func(links *services.TenantLinks, tenantID string) string
	pages := []struct {
		name  string
		build builder
		path  string
	}{
		{
			name: "commodity",
			build: func(l *services.TenantLinks, id string) string {
				return l.CommodityURL(context.Background(), id, "grp", "item-1")
			},
			path: "/g/grp/commodities/item-1",
		},
		{
			name:  "group",
			build: func(l *services.TenantLinks, id string) string { return l.GroupURL(context.Background(), id, "grp") },
			path:  "/g/grp",
		},
		{
			name: "group files",
			build: func(l *services.TenantLinks, id string) string {
				return l.GroupFilesURL(context.Background(), id, "grp")
			},
			path: "/g/grp/files",
		},
		{
			name: "group settings",
			build: func(l *services.TenantLinks, id string) string {
				return l.GroupSettingsURL(context.Background(), id, "grp")
			},
			path: "/g/grp/settings",
		},
		{
			name: "group notification settings",
			build: func(l *services.TenantLinks, id string) string {
				return l.GroupNotificationSettingsURL(context.Background(), id, "grp")
			},
			path: "/g/grp/settings/notifications",
		},
	}
	tenants := []struct {
		name       string
		publicURL  string
		baseDomain string
		domain     *string
		wantBase   string
	}{
		{name: "own domain", publicURL: "https://inventario.example.com", domain: new("inventory.acme.test"), wantBase: "https://inventory.acme.test"},
		{name: "no domain", publicURL: "https://inventario.example.com", wantBase: "https://inventario.example.com"},
		{name: "public URL with a trailing slash", publicURL: "https://inventario.example.com/", wantBase: "https://inventario.example.com"},
		{name: "slug host", publicURL: "https://inventario.example.com/", baseDomain: "inventario.example.com", wantBase: "https://acme.inventario.example.com"},
	}
	for _, page := range pages {
		for _, tenant := range tenants {
			t.Run(page.name+"/"+tenant.name, func(t *testing.T) {
				c := qt.New(t)
				fs := memory.NewFactorySet()
				created, err := fs.TenantRegistry.Create(context.Background(), models.Tenant{
					Name:   "Acme",
					Slug:   "acme",
					Domain: tenant.domain,
					Status: models.TenantStatusActive,
				})
				c.Assert(err, qt.IsNil)

				links := services.NewTenantLinks(tenant.publicURL, tenant.baseDomain, fs.TenantRegistry)
				c.Assert(page.build(links, created.ID), qt.Equals, tenant.wantBase+page.path)
			})
		}
		t.Run(page.name+"/no public URL", func(t *testing.T) {
			c := qt.New(t)
			c.Assert(page.build(services.NewTenantLinks("", "", nil), "tenant-1"), qt.Equals, "")
		})
	}
}

func TestTenantLinks_PageURLsNeedASlug(t *testing.T) {
	c := qt.New(t)
	links := services.NewTenantLinks("https://inventario.example.com", "", nil)
	ctx := context.Background()
	c.Assert(links.CommodityURL(ctx, "tenant-1", "", "item-1"), qt.Equals, "")
	c.Assert(links.CommodityURL(ctx, "tenant-1", "grp", ""), qt.Equals, "")
	c.Assert(links.GroupURL(ctx, "tenant-1", ""), qt.Equals, "")
	c.Assert(links.GroupFilesURL(ctx, "tenant-1", ""), qt.Equals, "")
	c.Assert(links.GroupSettingsURL(ctx, "tenant-1", ""), qt.Equals, "")
	c.Assert(links.GroupNotificationSettingsURL(ctx, "tenant-1", ""), qt.Equals, "")
}
