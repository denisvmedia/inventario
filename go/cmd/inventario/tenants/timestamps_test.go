package tenants_test

import (
	"bytes"
	"context"
	"fmt"
	"regexp"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/cmd/inventario/tenants"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
)

const testDSN = "postgres://test:test@localhost/test"

// seedTenant registers a memory registry under the "postgres" name, holding
// the tenant "acme" as the registry stores it, and returns the stored tenant.
// The admin service each command opens gets the same registry.
func seedTenant(c *qt.C) (*registry.FactorySet, *models.Tenant) {
	fs := memory.NewFactorySet()
	tenant, err := fs.TenantRegistry.Create(context.Background(), models.Tenant{
		Name:   "Acme",
		Slug:   "acme",
		Status: models.TenantStatusActive,
	})
	c.Assert(err, qt.IsNil)

	registry.Register("postgres", func(registry.Config) (*registry.FactorySet, error) { return fs, nil })
	c.Cleanup(func() {
		registry.Unregister("postgres")
	})
	return fs, tenant
}

// tenantsWithoutCreationTime returns every tenant with a zero created_at, as
// a row that records no creation time reads. It covers the reads the admin
// service makes for the tenant commands; a read it misses shows the stored
// time, and the test that expects none fails.
type tenantsWithoutCreationTime struct {
	registry.TenantRegistry
}

func withoutCreationTime(tenant *models.Tenant) *models.Tenant {
	read := new(*tenant)
	read.CreatedAt = time.Time{}
	return read
}

func (r tenantsWithoutCreationTime) Get(ctx context.Context, id string) (*models.Tenant, error) {
	tenant, err := r.TenantRegistry.Get(ctx, id)
	if err != nil {
		return nil, err
	}
	return withoutCreationTime(tenant), nil
}

func (r tenantsWithoutCreationTime) GetBySlug(ctx context.Context, slug string) (*models.Tenant, error) {
	tenant, err := r.TenantRegistry.GetBySlug(ctx, slug)
	if err != nil {
		return nil, err
	}
	return withoutCreationTime(tenant), nil
}

func (r tenantsWithoutCreationTime) List(ctx context.Context) ([]*models.Tenant, error) {
	stored, err := r.TenantRegistry.List(ctx)
	if err != nil {
		return nil, err
	}
	read := make([]*models.Tenant, 0, len(stored))
	for _, tenant := range stored {
		read = append(read, withoutCreationTime(tenant))
	}
	return read, nil
}

// seedTenantWithoutCreationTime seeds "acme" and reads it back with a zero
// created_at, as a row reads when it records no creation time.
func seedTenantWithoutCreationTime(c *qt.C) {
	fs, _ := seedTenant(c)
	fs.TenantRegistry = tenantsWithoutCreationTime{fs.TenantRegistry}
}

func runTenants(c *qt.C, args ...string) string {
	c.Helper()
	var out bytes.Buffer
	cmd := tenants.New(&shared.DatabaseConfig{DBDSN: testDSN})
	cmd.SetOut(&out)
	cmd.SetErr(&out)
	cmd.SetArgs(args)
	c.Assert(cmd.Execute(), qt.IsNil, qt.Commentf("output:\n%s", out.String()))
	return out.String()
}

func TestTenantCommands_PrintTheStoredCreationTime(t *testing.T) {
	tests := []struct {
		name string
		args []string
		// line is the output line that shows the creation time, with %s for it.
		line   string
		layout string
	}{
		{name: "get", args: []string{"get", "acme"}, line: `(?m)^Created\s+%s$`, layout: "2006-01-02 15:04:05"},
		{name: "list", args: []string{"list"}, line: `(?m)\sacme\s.*\s%s$`, layout: "2006-01-02 15:04"},
		{name: "delete dry run", args: []string{"delete", "acme", "--dry-run"}, line: `(?m)^Created: %s$`, layout: "2006-01-02 15:04:05"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			_, tenant := seedTenant(c)
			c.Assert(tenant.CreatedAt.IsZero(), qt.IsFalse)

			out := runTenants(c, tt.args...)

			want := fmt.Sprintf(tt.line, regexp.QuoteMeta(tenant.CreatedAt.Format(tt.layout)))
			c.Assert(regexp.MustCompile(want).MatchString(out), qt.IsTrue, qt.Commentf("want %s in output:\n%s", want, out))
		})
	}
}

func TestTenantCommands_PrintUnknownForAMissingCreationTime(t *testing.T) {
	tests := []struct {
		name string
		args []string
		line string
	}{
		{name: "get", args: []string{"get", "acme"}, line: `(?m)^Created\s+<unknown>$`},
		{name: "list", args: []string{"list"}, line: `(?m)\sacme\s.*\s<unknown>$`},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			seedTenantWithoutCreationTime(c)

			out := runTenants(c, tt.args...)

			c.Assert(regexp.MustCompile(tt.line).MatchString(out), qt.IsTrue, qt.Commentf("output:\n%s", out))
		})
	}
}

func TestTenantDelete_LeavesOutAMissingCreationTime(t *testing.T) {
	c := qt.New(t)
	seedTenantWithoutCreationTime(c)

	out := runTenants(c, "delete", "acme", "--dry-run")

	c.Assert(out, qt.Not(qt.Contains), "Created:")
}
