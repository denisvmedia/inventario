package users_test

import (
	"bytes"
	"context"
	"fmt"
	"regexp"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/cmd/inventario/shared"
	"go.5x5.cz/inventario/cmd/inventario/users"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
)

const (
	testDSN   = "postgres://test:test@localhost/test"
	testEmail = "admin@acme.test"
)

// seedUser registers a memory registry under the "postgres" name, holding
// the user testEmail of the tenant "acme" as the registry stores it, and
// returns the stored user. The admin service each command opens gets the same
// registry.
func seedUser(c *qt.C) (*registry.FactorySet, *models.User) {
	ctx := context.Background()
	fs := memory.NewFactorySet()
	tenant, err := fs.TenantRegistry.Create(ctx, models.Tenant{
		Name:   "Acme",
		Slug:   "acme",
		Status: models.TenantStatusActive,
	})
	c.Assert(err, qt.IsNil)
	user, err := fs.UserRegistry.Create(ctx, models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: tenant.ID},
		Email:               testEmail,
		Name:                "Acme Admin",
		IsActive:            true,
	})
	c.Assert(err, qt.IsNil)

	registry.Register("postgres", func(registry.Config) (*registry.FactorySet, error) { return fs, nil })
	c.Cleanup(func() {
		registry.Unregister("postgres")
	})
	return fs, user
}

// seedUserWithoutCreationTime seeds testEmail with a created_at that holds
// the zero time, as a row does when it records no creation time.
func seedUserWithoutCreationTime(c *qt.C) {
	fs, user := seedUser(c)
	user.CreatedAt = time.Time{}
	_, err := fs.UserRegistry.Update(context.Background(), *user)
	c.Assert(err, qt.IsNil)
}

func runUsers(c *qt.C, args ...string) string {
	c.Helper()
	var out bytes.Buffer
	cmd := users.New(&shared.DatabaseConfig{DBDSN: testDSN})
	cmd.SetOut(&out)
	cmd.SetErr(&out)
	cmd.SetArgs(args)
	c.Assert(cmd.Execute(), qt.IsNil, qt.Commentf("output:\n%s", out.String()))
	return out.String()
}

func TestUserCommands_PrintTheStoredCreationTime(t *testing.T) {
	tests := []struct {
		name string
		args []string
		// line is the output line that shows the creation time, with %s for it.
		line   string
		layout string
	}{
		{name: "get", args: []string{"get", testEmail}, line: `(?m)^Created\s+%s$`, layout: "2006-01-02 15:04:05"},
		{name: "list", args: []string{"list"}, line: `(?m)\s` + regexp.QuoteMeta(testEmail) + `\s.*\s%s$`, layout: "2006-01-02 15:04"},
		{name: "delete dry run", args: []string{"delete", testEmail, "--dry-run"}, line: `(?m)^Created: %s$`, layout: "2006-01-02 15:04:05"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			_, user := seedUser(c)
			c.Assert(user.CreatedAt.IsZero(), qt.IsFalse)

			out := runUsers(c, tt.args...)

			want := fmt.Sprintf(tt.line, regexp.QuoteMeta(user.CreatedAt.Format(tt.layout)))
			c.Assert(regexp.MustCompile(want).MatchString(out), qt.IsTrue, qt.Commentf("want %s in output:\n%s", want, out))
		})
	}
}

func TestUserCommands_PrintUnknownForAMissingCreationTime(t *testing.T) {
	tests := []struct {
		name string
		args []string
		line string
	}{
		{name: "get", args: []string{"get", testEmail}, line: `(?m)^Created\s+<unknown>$`},
		{name: "list", args: []string{"list"}, line: `(?m)\s` + regexp.QuoteMeta(testEmail) + `\s.*\s<unknown>$`},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			seedUserWithoutCreationTime(c)

			out := runUsers(c, tt.args...)

			c.Assert(regexp.MustCompile(tt.line).MatchString(out), qt.IsTrue, qt.Commentf("output:\n%s", out))
		})
	}
}

func TestUserDelete_LeavesOutAMissingCreationTime(t *testing.T) {
	c := qt.New(t)
	seedUserWithoutCreationTime(c)

	out := runUsers(c, "delete", testEmail, "--dry-run")

	c.Assert(out, qt.Not(qt.Contains), "Created:")
}
