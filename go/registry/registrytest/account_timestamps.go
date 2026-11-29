package registrytest

import (
	"context"
	"fmt"
	"sync/atomic"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// AccountTimestampEnv is what RunAccountTimestampContract needs from a
// backend: its tenant and user registries and a context to call them with.
type AccountTimestampEnv struct {
	Ctx     context.Context
	Tenants registry.TenantRegistry
	Users   registry.UserRegistry
}

// timestampSlack covers PostgreSQL storing a TIMESTAMP to the microsecond
// while the Go clock reads nanoseconds.
const timestampSlack = time.Millisecond

// accountSeq makes the slugs and emails of one test binary unique, so a
// backend that keeps its rows between subtests refuses none of them.
var accountSeq atomic.Int64

func nextAccountName(prefix string) string {
	return fmt.Sprintf("%s-%d-%d", prefix, time.Now().UnixNano(), accountSeq.Add(1))
}

// timestampedAccount drives one registry of the contract: create writes a row
// with the given created_at (the zero time leaves it to the registry), read
// returns the stored timestamps, and update rewrites the row.
type timestampedAccount struct {
	name   string
	create func(c *qt.C, env AccountTimestampEnv, createdAt time.Time) string
	read   func(c *qt.C, env AccountTimestampEnv, id string) (createdAt, updatedAt time.Time)
	update func(c *qt.C, env AccountTimestampEnv, id string)
}

func createTimestampTenant(c *qt.C, env AccountTimestampEnv, createdAt time.Time) string {
	slug := nextAccountName("timestamps")
	tenant, err := env.Tenants.Create(env.Ctx, models.Tenant{
		Name:      "Timestamps " + slug,
		Slug:      slug,
		Status:    models.TenantStatusActive,
		CreatedAt: createdAt,
	})
	c.Assert(err, qt.IsNil)
	return tenant.ID
}

var timestampedAccounts = []timestampedAccount{
	{
		name:   "tenant",
		create: createTimestampTenant,
		read: func(c *qt.C, env AccountTimestampEnv, id string) (time.Time, time.Time) {
			tenant, err := env.Tenants.Get(env.Ctx, id)
			c.Assert(err, qt.IsNil)
			return tenant.CreatedAt, tenant.UpdatedAt
		},
		update: func(c *qt.C, env AccountTimestampEnv, id string) {
			tenant, err := env.Tenants.Get(env.Ctx, id)
			c.Assert(err, qt.IsNil)
			tenant.Name += " renamed"
			_, err = env.Tenants.Update(env.Ctx, *tenant)
			c.Assert(err, qt.IsNil)
		},
	},
	{
		name: "user",
		create: func(c *qt.C, env AccountTimestampEnv, createdAt time.Time) string {
			tenantID := createTimestampTenant(c, env, time.Time{})
			user, err := env.Users.Create(env.Ctx, models.User{
				TenantAwareEntityID: models.TenantAwareEntityID{TenantID: tenantID},
				Email:               nextAccountName("timestamps") + "@example.com",
				Name:                "Timestamps",
				IsActive:            true,
				CreatedAt:           createdAt,
			})
			c.Assert(err, qt.IsNil)
			return user.ID
		},
		read: func(c *qt.C, env AccountTimestampEnv, id string) (time.Time, time.Time) {
			user, err := env.Users.Get(env.Ctx, id)
			c.Assert(err, qt.IsNil)
			return user.CreatedAt, user.UpdatedAt
		},
		update: func(c *qt.C, env AccountTimestampEnv, id string) {
			user, err := env.Users.Get(env.Ctx, id)
			c.Assert(err, qt.IsNil)
			user.Name += " renamed"
			_, err = env.Users.Update(env.Ctx, *user)
			c.Assert(err, qt.IsNil)
		},
	},
}

// RunAccountTimestampContract checks that the tenant and user registries keep
// created_at and updated_at: Create records the time of the write unless the
// caller set one, and Update moves updated_at to the time of the write and
// keeps created_at.
func RunAccountTimestampContract(t *testing.T, newEnv func(t *testing.T) AccountTimestampEnv) {
	t.Helper()

	for _, account := range timestampedAccounts {
		t.Run(account.name+" create records the time of the write", func(t *testing.T) {
			c := qt.New(t)
			env := newEnv(t)

			before := time.Now()
			id := account.create(c, env, time.Time{})
			after := time.Now()

			createdAt, updatedAt := account.read(c, env, id)
			checkWithin(c, "created_at", createdAt, before, after)
			c.Check(updatedAt.Equal(createdAt), qt.IsTrue, qt.Commentf("updated_at %s, created_at %s", updatedAt, createdAt))
		})

		t.Run(account.name+" create keeps a created_at the caller set", func(t *testing.T) {
			c := qt.New(t)
			env := newEnv(t)
			set := time.Date(2020, time.March, 4, 5, 6, 7, 0, time.UTC)

			id := account.create(c, env, set)

			createdAt, _ := account.read(c, env, id)
			c.Check(createdAt.Equal(set), qt.IsTrue, qt.Commentf("created_at %s", createdAt))
		})

		t.Run(account.name+" update moves updated_at and keeps created_at", func(t *testing.T) {
			c := qt.New(t)
			env := newEnv(t)
			set := time.Date(2020, time.March, 4, 5, 6, 7, 0, time.UTC)
			id := account.create(c, env, set)

			before := time.Now()
			account.update(c, env, id)
			after := time.Now()

			createdAt, updatedAt := account.read(c, env, id)
			c.Check(createdAt.Equal(set), qt.IsTrue, qt.Commentf("created_at %s", createdAt))
			checkWithin(c, "updated_at", updatedAt, before, after)
		})
	}
}

// checkWithin checks that got lies between before and after, give or take
// timestampSlack.
func checkWithin(c *qt.C, field string, got, before, after time.Time) {
	c.Helper()
	c.Check(got.Before(before.Add(-timestampSlack)), qt.IsFalse, qt.Commentf("%s %s, write started %s", field, got, before))
	c.Check(got.After(after.Add(timestampSlack)), qt.IsFalse, qt.Commentf("%s %s, write ended %s", field, got, after))
}
