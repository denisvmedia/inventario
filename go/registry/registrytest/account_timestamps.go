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

// timestampSlack covers a TIMESTAMP column storing a time to the microsecond
// while the Go clock reads nanoseconds.
const timestampSlack = time.Millisecond

// accountSeq makes the slugs and emails of one test binary unique, so a
// backend that keeps its rows between subtests refuses none of them.
var accountSeq atomic.Int64

func nextAccountName(prefix string) string {
	return fmt.Sprintf("%s-%d-%d", prefix, time.Now().UnixNano(), accountSeq.Add(1))
}

// accountTimes are the created_at and updated_at of a row.
type accountTimes struct {
	createdAt, updatedAt time.Time
}

// written is what a Create or Update returned.
type written struct {
	id    string
	times accountTimes
	// clear zeroes the timestamps of the value the registry returned.
	clear func()
}

// timestampedAccount drives one registry of the contract.
type timestampedAccount struct {
	name string
	// create writes a row with the given timestamps, where a zero one is
	// left to the registry.
	create func(c *qt.C, env AccountTimestampEnv, set accountTimes) written
	// read returns the stored timestamps.
	read func(c *qt.C, env AccountTimestampEnv, id string) accountTimes
	// update renames the row from a copy whose created_at is cleared, as a
	// caller that never read it would send.
	update func(c *qt.C, env AccountTimestampEnv, id string) written
}

func tenantWritten(tenant *models.Tenant) written {
	return written{
		id:    tenant.ID,
		times: accountTimes{tenant.CreatedAt, tenant.UpdatedAt},
		clear: func() { tenant.CreatedAt, tenant.UpdatedAt = time.Time{}, time.Time{} },
	}
}

func userWritten(user *models.User) written {
	return written{
		id:    user.ID,
		times: accountTimes{user.CreatedAt, user.UpdatedAt},
		clear: func() { user.CreatedAt, user.UpdatedAt = time.Time{}, time.Time{} },
	}
}

func createTimestampTenant(c *qt.C, env AccountTimestampEnv, set accountTimes) written {
	slug := nextAccountName("timestamps")
	tenant, err := env.Tenants.Create(env.Ctx, models.Tenant{
		Name:      "Timestamps " + slug,
		Slug:      slug,
		Status:    models.TenantStatusActive,
		CreatedAt: set.createdAt,
		UpdatedAt: set.updatedAt,
	})
	c.Assert(err, qt.IsNil)
	return tenantWritten(tenant)
}

var timestampedAccounts = []timestampedAccount{
	{
		name:   "tenant",
		create: createTimestampTenant,
		read: func(c *qt.C, env AccountTimestampEnv, id string) accountTimes {
			tenant, err := env.Tenants.Get(env.Ctx, id)
			c.Assert(err, qt.IsNil)
			return accountTimes{tenant.CreatedAt, tenant.UpdatedAt}
		},
		update: func(c *qt.C, env AccountTimestampEnv, id string) written {
			tenant, err := env.Tenants.Get(env.Ctx, id)
			c.Assert(err, qt.IsNil)
			tenant.Name += " renamed"
			tenant.CreatedAt = time.Time{}
			updated, err := env.Tenants.Update(env.Ctx, *tenant)
			c.Assert(err, qt.IsNil)
			return tenantWritten(updated)
		},
	},
	{
		name: "user",
		create: func(c *qt.C, env AccountTimestampEnv, set accountTimes) written {
			tenant := createTimestampTenant(c, env, accountTimes{})
			user, err := env.Users.Create(env.Ctx, models.User{
				TenantAwareEntityID: models.TenantAwareEntityID{TenantID: tenant.id},
				Email:               nextAccountName("timestamps") + "@example.com",
				Name:                "Timestamps",
				IsActive:            true,
				CreatedAt:           set.createdAt,
				UpdatedAt:           set.updatedAt,
			})
			c.Assert(err, qt.IsNil)
			return userWritten(user)
		},
		read: func(c *qt.C, env AccountTimestampEnv, id string) accountTimes {
			user, err := env.Users.Get(env.Ctx, id)
			c.Assert(err, qt.IsNil)
			return accountTimes{user.CreatedAt, user.UpdatedAt}
		},
		update: func(c *qt.C, env AccountTimestampEnv, id string) written {
			user, err := env.Users.Get(env.Ctx, id)
			c.Assert(err, qt.IsNil)
			user.Name += " renamed"
			user.CreatedAt = time.Time{}
			updated, err := env.Users.Update(env.Ctx, *user)
			c.Assert(err, qt.IsNil)
			return userWritten(updated)
		},
	},
}

// RunAccountTimestampContract checks that the tenant and user registries keep
// created_at and updated_at: Create records the time of the write unless the
// caller set one, stores a time in UTC to the microsecond and returns what it
// stored, and Update keeps the stored created_at and moves updated_at to the
// time of the write. What Create and Update return is the caller's copy: a
// change to it leaves the stored row as it was.
func RunAccountTimestampContract(t *testing.T, newEnv func(t *testing.T) AccountTimestampEnv) {
	t.Helper()

	for _, account := range timestampedAccounts {
		t.Run(account.name+" create records the time of the write", func(t *testing.T) {
			c := qt.New(t)
			env := newEnv(t)

			before := time.Now()
			created := account.create(c, env, accountTimes{})
			after := time.Now()

			stored := account.read(c, env, created.id)
			checkWithin(c, "created_at", stored.createdAt, before, after)
			checkSameTime(c, "updated_at", stored.updatedAt, stored.createdAt)
			checkSameTime(c, "returned created_at", created.times.createdAt, stored.createdAt)
			checkSameTime(c, "returned updated_at", created.times.updatedAt, stored.updatedAt)
		})

		t.Run(account.name+" create keeps the timestamps the caller set", func(t *testing.T) {
			sets := []struct {
				name string
				at   time.Time
			}{
				{name: "in UTC", at: time.Date(2020, time.March, 4, 5, 6, 7, 0, time.UTC)},
				{name: "in another zone, to the nanosecond", at: time.Date(2020, time.March, 4, 7, 6, 7, 123456789, time.FixedZone("UTC+2", 2*60*60))},
			}
			for _, set := range sets {
				t.Run(set.name, func(t *testing.T) {
					c := qt.New(t)
					env := newEnv(t)
					want := set.at.Truncate(time.Microsecond)

					created := account.create(c, env, accountTimes{set.at, set.at})

					stored := account.read(c, env, created.id)
					checkSameTime(c, "created_at", stored.createdAt, want)
					checkSameTime(c, "updated_at", stored.updatedAt, want)
					checkSameTime(c, "returned created_at", created.times.createdAt, stored.createdAt)
				})
			}
		})

		t.Run(account.name+" update keeps created_at and moves updated_at", func(t *testing.T) {
			c := qt.New(t)
			env := newEnv(t)
			set := time.Date(2020, time.March, 4, 5, 6, 7, 0, time.UTC)
			created := account.create(c, env, accountTimes{set, set})

			before := time.Now()
			updated := account.update(c, env, created.id)
			after := time.Now()

			stored := account.read(c, env, created.id)
			checkSameTime(c, "created_at", stored.createdAt, set)
			checkWithin(c, "updated_at", stored.updatedAt, before, after)
			checkSameTime(c, "returned created_at", updated.times.createdAt, set)
		})

		t.Run(account.name+" create and update return a copy of the row", func(t *testing.T) {
			c := qt.New(t)
			env := newEnv(t)

			created := account.create(c, env, accountTimes{})
			created.clear()
			stored := account.read(c, env, created.id)
			checkSameTime(c, "created_at after clearing what Create returned", stored.createdAt, created.times.createdAt)
			checkSameTime(c, "updated_at after clearing what Create returned", stored.updatedAt, created.times.updatedAt)

			updated := account.update(c, env, created.id)
			updated.clear()
			stored = account.read(c, env, created.id)
			checkSameTime(c, "created_at after clearing what Update returned", stored.createdAt, updated.times.createdAt)
			checkSameTime(c, "updated_at after clearing what Update returned", stored.updatedAt, updated.times.updatedAt)
		})
	}
}

// checkSameTime checks that got is the instant want is.
func checkSameTime(c *qt.C, field string, got, want time.Time) {
	c.Helper()
	c.Check(got.Equal(want), qt.IsTrue, qt.Commentf("%s %s, want %s", field, got, want))
}

// checkWithin checks that got lies between before and after, give or take
// timestampSlack.
func checkWithin(c *qt.C, field string, got, before, after time.Time) {
	c.Helper()
	c.Check(got.Before(before.Add(-timestampSlack)), qt.IsFalse, qt.Commentf("%s %s, write started %s", field, got, before))
	c.Check(got.After(after.Add(timestampSlack)), qt.IsFalse, qt.Commentf("%s %s, write ended %s", field, got, after))
}
