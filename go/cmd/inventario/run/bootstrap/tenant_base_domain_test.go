package bootstrap_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/cmd/inventario/run/bootstrap"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/memory"
)

// #1036: subdomain-per-tenant resolution is opt-in. Left unset the server stays
// in single-tenant mode, which is what every self-hosted install behind one
// hostname wants — and what the redirect to a tenant's custom domain must not
// fire in, since that host is somebody's localhost.
func TestWireTenantBaseDomain(t *testing.T) {
	c := qt.New(t)

	c.Run("unset leaves the resolver alone", func(c *qt.C) {
		var params apiserver.Params
		bootstrap.WireTenantBaseDomain(&bootstrap.Config{}, &params)
		c.Assert(params.TenantResolver, qt.IsNil,
			qt.Commentf("a nil resolver is what selects single-tenant mode"))
	})

	c.Run("whitespace only is still unset", func(c *qt.C) {
		var params apiserver.Params
		bootstrap.WireTenantBaseDomain(&bootstrap.Config{TenantBaseDomain: "   "}, &params)
		c.Assert(params.TenantResolver, qt.IsNil)
	})

	// The resolver compares a lowercased, port-stripped host against this
	// value, so a base domain that is not lowercase would match nothing.
	for _, tc := range []struct{ in, want string }{
		{in: "inventario.com", want: "inventario.com"},
		{in: "  Inventario.COM  ", want: "inventario.com"},
	} {
		c.Run(tc.in, func(c *qt.C) {
			var params apiserver.Params
			bootstrap.WireTenantBaseDomain(&bootstrap.Config{TenantBaseDomain: tc.in}, &params)
			resolver, ok := params.TenantResolver.(*apiserver.HostTenantResolver)
			c.Assert(ok, qt.IsTrue, qt.Commentf("got %T", params.TenantResolver))
			c.Assert(resolver.BaseDomain, qt.Equals, tc.want)
		})
	}
}

// The worker emails and the personal data export email take their links from
// the base domain in cfg, the same value the request resolver is given: a
// tenant without its own domain gets its slug host, and without a base domain
// the public URL (#3124).
func TestNewTenantLinks(t *testing.T) {
	tests := []struct {
		name       string
		baseDomain string
		want       string
	}{
		{name: "a base domain gives the slug host", baseDomain: "inventario.test", want: "https://acme.inventario.test"},
		{name: "the base domain is trimmed and lowercased", baseDomain: "  Inventario.TEST  ", want: "https://acme.inventario.test"},
		{name: "no base domain gives the public URL", baseDomain: "", want: "https://inventario.test"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			fs := memory.NewFactorySet()
			tenant, err := fs.TenantRegistry.Create(context.Background(), models.Tenant{
				Name:   "Acme",
				Slug:   "acme",
				Status: models.TenantStatusActive,
			})
			c.Assert(err, qt.IsNil)

			cfg := &bootstrap.Config{PublicURL: "https://inventario.test", TenantBaseDomain: tt.baseDomain}
			links := bootstrap.NewTenantLinks(cfg, fs.TenantRegistry)
			c.Assert(links.Base(context.Background(), tenant.ID), qt.Equals, tt.want)
		})
	}
}
