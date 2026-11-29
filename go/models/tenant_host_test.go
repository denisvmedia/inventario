package models_test

import (
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
)

func TestNormalizeTenantHost(t *testing.T) {
	tests := []struct {
		host string
		want string
	}{
		{host: "acme.example.test", want: "acme.example.test"},
		{host: "ACME.Example.Test", want: "acme.example.test"},
		{host: "acme.example.test:8443", want: "acme.example.test"},
		{host: "acme.example.test.", want: "acme.example.test"},
		{host: "ACME.EXAMPLE.TEST.:443", want: "acme.example.test"},
		{host: "", want: ""},
	}
	for _, tt := range tests {
		t.Run(tt.host, func(t *testing.T) {
			c := qt.New(t)
			c.Assert(models.NormalizeTenantHost(tt.host), qt.Equals, tt.want)
		})
	}
}

func TestTenantSlugFromHost(t *testing.T) {
	tests := []struct {
		name       string
		host       string
		baseDomain string
		wantSlug   string
		wantOK     bool
	}{
		{name: "a slug host", host: "acme.example.test", baseDomain: "example.test", wantSlug: "acme", wantOK: true},
		{name: "a slug host with a port, mixed case and a trailing dot", host: "ACME.Example.Test.:8443", baseDomain: "example.test", wantSlug: "acme", wantOK: true},
		{name: "the base domain is normalized too", host: "acme.example.test", baseDomain: "Example.Test.", wantSlug: "acme", wantOK: true},
		{name: "everything before the base domain is the slug", host: "a.b.example.test", baseDomain: "example.test", wantSlug: "a.b", wantOK: true},
		{name: "the base domain names no slug", host: "example.test", baseDomain: "example.test", wantSlug: "", wantOK: true},
		{name: "www names no slug", host: "www.example.test", baseDomain: "example.test", wantSlug: "", wantOK: true},
		{name: "www with a port names no slug", host: "WWW.example.test:443", baseDomain: "example.test", wantSlug: "", wantOK: true},
		{name: "an empty label names no slug", host: ".example.test", baseDomain: "example.test", wantSlug: "", wantOK: true},
		{name: "another domain", host: "acme.other.test", baseDomain: "example.test", wantOK: false},
		{name: "a name that only ends like the base domain", host: "notexample.test", baseDomain: "example.test", wantOK: false},
		{name: "the base domain inside another domain", host: "acme.example.test.evil.test", baseDomain: "example.test", wantOK: false},
		{name: "no host", host: "", baseDomain: "example.test", wantOK: false},
		{name: "no base domain", host: "acme.example.test", baseDomain: "", wantOK: false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			slug, ok := models.TenantSlugFromHost(tt.host, tt.baseDomain)
			c.Assert(ok, qt.Equals, tt.wantOK)
			c.Assert(slug, qt.Equals, tt.wantSlug)
		})
	}
}

func TestTenantServedOnHost(t *testing.T) {
	acme := &models.Tenant{Slug: "acme"}
	defaultTenant := &models.Tenant{Slug: "main", IsDefault: true}
	tests := []struct {
		name   string
		tenant *models.Tenant
		host   string
		want   bool
	}{
		{name: "a tenant on its slug host", tenant: acme, host: "acme.example.test", want: true},
		{name: "a tenant on its slug host with a port", tenant: acme, host: "acme.example.test:8443", want: true},
		{name: "a tenant on another tenant's slug host", tenant: acme, host: "main.example.test", want: false},
		{name: "a tenant that is not the default on the base domain", tenant: acme, host: "example.test", want: false},
		{name: "a tenant that is not the default on www", tenant: acme, host: "www.example.test", want: false},
		{name: "the default tenant on the base domain", tenant: defaultTenant, host: "example.test", want: true},
		{name: "the default tenant on www", tenant: defaultTenant, host: "www.example.test", want: true},
		{name: "the default tenant on its slug host", tenant: defaultTenant, host: "main.example.test", want: true},
		{name: "a host outside the base domain", tenant: defaultTenant, host: "app.other.test", want: false},
		{name: "no tenant", tenant: nil, host: "acme.example.test", want: false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			c.Assert(models.TenantServedOnHost(tt.tenant, tt.host, "example.test"), qt.Equals, tt.want)
		})
	}
}

func TestTenantSubdomainHost(t *testing.T) {
	tests := []struct {
		name       string
		tenant     *models.Tenant
		baseDomain string
		want       string
	}{
		{name: "a slug", tenant: &models.Tenant{Slug: "acme"}, baseDomain: "example.test", want: "acme.example.test"},
		{name: "a slug with an inner hyphen", tenant: &models.Tenant{Slug: "acme-corp"}, baseDomain: "example.test", want: "acme-corp.example.test"},
		{name: "a slug as long as a label can be", tenant: &models.Tenant{Slug: strings.Repeat("a", 63)}, baseDomain: "example.test", want: strings.Repeat("a", 63) + ".example.test"},
		{name: "the base domain is normalized", tenant: &models.Tenant{Slug: "acme"}, baseDomain: "Example.Test.", want: "acme.example.test"},
		{name: "the default tenant with the slug www", tenant: &models.Tenant{Slug: "www", IsDefault: true}, baseDomain: "example.test", want: "www.example.test"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			host, ok := models.TenantSubdomainHost(tt.tenant, tt.baseDomain)
			c.Assert(ok, qt.IsTrue)
			c.Assert(host, qt.Equals, tt.want)
			// The host resolves back to the slug it was built from, or to the
			// default tenant for www.
			c.Assert(models.TenantServedOnHost(tt.tenant, host, tt.baseDomain), qt.IsTrue)
		})
	}
}

func TestTenantSubdomainHost_NoHost(t *testing.T) {
	tests := []struct {
		name       string
		tenant     *models.Tenant
		baseDomain string
	}{
		{name: "no base domain", tenant: &models.Tenant{Slug: "acme"}, baseDomain: ""},
		{name: "no tenant", tenant: nil, baseDomain: "example.test"},
		{name: "no slug", tenant: &models.Tenant{}, baseDomain: "example.test"},
		{name: "www serves the default tenant, not this one", tenant: &models.Tenant{Slug: "www"}, baseDomain: "example.test"},
		{name: "a slug in uppercase", tenant: &models.Tenant{Slug: "Acme"}, baseDomain: "example.test"},
		{name: "a slug with a leading hyphen", tenant: &models.Tenant{Slug: "-acme"}, baseDomain: "example.test"},
		{name: "a slug with a trailing hyphen", tenant: &models.Tenant{Slug: "acme-"}, baseDomain: "example.test"},
		{name: "a slug with a dot", tenant: &models.Tenant{Slug: "a.b"}, baseDomain: "example.test"},
		{name: "a slug longer than a label", tenant: &models.Tenant{Slug: strings.Repeat("a", 64)}, baseDomain: "example.test"},
		{name: "a slug with a slash", tenant: &models.Tenant{Slug: "acme/evil"}, baseDomain: "example.test"},
		{name: "a slug with userinfo", tenant: &models.Tenant{Slug: "evil.test@acme"}, baseDomain: "example.test"},
		{name: "a slug with a port", tenant: &models.Tenant{Slug: "acme:8443"}, baseDomain: "example.test"},
		{name: "a base domain that is not a hostname", tenant: &models.Tenant{Slug: "acme"}, baseDomain: "example.test/x"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			host, ok := models.TenantSubdomainHost(tt.tenant, tt.baseDomain)
			c.Assert(ok, qt.IsFalse)
			c.Assert(host, qt.Equals, "")
		})
	}
}
