package registrytest

import (
	"context"
	"encoding/json"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// TenantFieldsEnv is what RunTenantFieldsContract needs from a backend: the
// tenant registry, with no tenant using the slugs and domains the contract
// uses.
type TenantFieldsEnv struct {
	Ctx     context.Context
	Tenants registry.TenantRegistry
}

// RunTenantFieldsContract checks TenantRegistry.UpdateFields: a write built
// from a copy read before the row changed stores the named field and leaves
// every other column as the row holds it, whether a suspension or an edit
// changed the row; the write keeps created_at and moves updated_at; a slug or
// a domain another tenant has, an unknown tenant and a field outside the
// registry.TenantField set are refused.
func RunTenantFieldsContract(t *testing.T, newEnv func(t *testing.T) TenantFieldsEnv) {
	t.Helper()

	t.Run("writes only the named field over a row changed since it was read", func(t *testing.T) {
		for _, change := range tenantRowChanges {
			for _, write := range tenantFieldWrites {
				t.Run(change.name+", then "+string(write.field), func(t *testing.T) {
					c := qt.New(t)
					env := newEnv(t)
					// stale is the copy an edit or a status change read
					// before the change below committed.
					stale := *createFieldsTenant(c, env, fieldsTenantSeed())
					changed := stale
					change.apply(&changed)
					_, err := env.Tenants.Update(env.Ctx, changed)
					c.Assert(err, qt.IsNil)
					want := mustGetFieldsTenant(c, env, stale.ID)
					write.set(want)

					// The caller's copy differs from the stored row in every
					// column; only the named one may reach the row.
					caller := stale
					for _, w := range tenantFieldWrites {
						w.set(&caller)
					}
					got, err := env.Tenants.UpdateFields(env.Ctx, caller, write.field)
					c.Assert(err, qt.IsNil)

					stored := mustGetFieldsTenant(c, env, stale.ID)
					c.Assert(tenantColumnsOf(c, stored), qt.DeepEquals, tenantColumnsOf(c, want))
					c.Assert(tenantColumnsOf(c, got), qt.DeepEquals, tenantColumnsOf(c, stored))
				})
			}
		}
	})

	t.Run("keeps created_at and moves updated_at to the time of the write", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		set := time.Date(2020, time.March, 4, 5, 6, 7, 0, time.UTC)
		seed := fieldsTenantSeed()
		seed.CreatedAt = set
		seed.UpdatedAt = set
		tenant := createFieldsTenant(c, env, seed)

		tenant.Name = "Renamed"
		// The caller's copy carries other times; the row keeps its own
		// created_at and takes updated_at from the write.
		tenant.CreatedAt = set.Add(time.Hour)
		tenant.UpdatedAt = set.Add(time.Hour)
		before := time.Now()
		got, err := env.Tenants.UpdateFields(env.Ctx, *tenant, registry.TenantFieldName)
		after := time.Now()
		c.Assert(err, qt.IsNil)

		stored := mustGetFieldsTenant(c, env, tenant.ID)
		checkSameTime(c, "created_at", stored.CreatedAt, set)
		checkWithin(c, "updated_at", stored.UpdatedAt, before, after)
		checkUTC(c, "updated_at", stored.UpdatedAt)
		checkSameTime(c, "returned updated_at", got.UpdatedAt, stored.UpdatedAt)
	})

	t.Run("keeps its own slug and domain and clears the domain", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		tenant := createFieldsTenant(c, env, fieldsTenantSeed())

		tenant.Name = "Renamed"
		_, err := env.Tenants.UpdateFields(env.Ctx, *tenant,
			registry.TenantFieldName, registry.TenantFieldSlug, registry.TenantFieldDomain)
		c.Assert(err, qt.IsNil)

		tenant.Domain = nil
		got, err := env.Tenants.UpdateFields(env.Ctx, *tenant, registry.TenantFieldDomain)
		c.Assert(err, qt.IsNil)
		c.Assert(got.Domain, qt.IsNil)
		stored := mustGetFieldsTenant(c, env, tenant.ID)
		c.Assert(stored.Domain, qt.IsNil)
		c.Assert(stored.Name, qt.Equals, "Renamed")
		c.Assert(stored.Slug, qt.Equals, fieldsTenantSlug)
	})

	t.Run("refuses a slug or a domain another tenant has and changes nothing", func(t *testing.T) {
		testCases := []struct {
			name    string
			edit    func(tenant *models.Tenant)
			field   registry.TenantField
			wantErr error
		}{
			{
				name:    "slug",
				edit:    func(tenant *models.Tenant) { tenant.Slug = otherTenantSlug },
				field:   registry.TenantFieldSlug,
				wantErr: registry.ErrSlugAlreadyExists,
			},
			{
				name:    "domain",
				edit:    func(tenant *models.Tenant) { tenant.Domain = new(otherTenantDomain) },
				field:   registry.TenantFieldDomain,
				wantErr: registry.ErrDomainAlreadyExists,
			},
		}
		for _, tc := range testCases {
			t.Run(tc.name, func(t *testing.T) {
				c := qt.New(t)
				env := newEnv(t)
				other := fieldsTenantSeed()
				other.Name = "Other"
				other.Slug = otherTenantSlug
				other.Domain = new(otherTenantDomain)
				createFieldsTenant(c, env, other)
				tenant := createFieldsTenant(c, env, fieldsTenantSeed())
				before := tenantColumnsOf(c, tenant)

				tc.edit(tenant)
				_, err := env.Tenants.UpdateFields(env.Ctx, *tenant, tc.field)
				c.Assert(err, qt.ErrorIs, tc.wantErr)
				c.Assert(tenantColumnsOf(c, mustGetFieldsTenant(c, env, tenant.ID)), qt.DeepEquals, before)
			})
		}
	})

	t.Run("refuses a tenant that does not exist", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		missing := fieldsTenantSeed()
		missing.ID = "00000000-0000-4000-8000-000000000000"
		_, err := env.Tenants.UpdateFields(env.Ctx, missing, registry.TenantFieldName)
		c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
	})

	t.Run("refuses a tenant that does not exist before the slug it names", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		taken := createFieldsTenant(c, env, fieldsTenantSeed())
		missing := fieldsTenantSeed()
		missing.ID = "00000000-0000-4000-8000-000000000000"
		missing.Slug = taken.Slug
		_, err := env.Tenants.UpdateFields(env.Ctx, missing, registry.TenantFieldSlug)
		c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
	})

	t.Run("refuses a write it cannot store and changes nothing", func(t *testing.T) {
		testCases := []struct {
			name    string
			edit    func(tenant *models.Tenant)
			fields  []registry.TenantField
			wantErr error
		}{
			{name: "no field", edit: func(*models.Tenant) {}, wantErr: registry.ErrFieldRequired},
			{
				name:    "a column outside the set",
				edit:    func(tenant *models.Tenant) { tenant.IsDefault = true },
				fields:  []registry.TenantField{"is_default"},
				wantErr: registry.ErrInvalidInput,
			},
			{
				name:    "an empty name",
				edit:    func(tenant *models.Tenant) { tenant.Name = "" },
				fields:  []registry.TenantField{registry.TenantFieldName},
				wantErr: registry.ErrFieldRequired,
			},
			{
				name:    "an empty slug",
				edit:    func(tenant *models.Tenant) { tenant.Slug = "" },
				fields:  []registry.TenantField{registry.TenantFieldSlug},
				wantErr: registry.ErrFieldRequired,
			},
			{
				name:    "an empty status",
				edit:    func(tenant *models.Tenant) { tenant.Status = "" },
				fields:  []registry.TenantField{registry.TenantFieldStatus},
				wantErr: registry.ErrFieldRequired,
			},
			{
				name:    "an empty registration mode",
				edit:    func(tenant *models.Tenant) { tenant.RegistrationMode = "" },
				fields:  []registry.TenantField{registry.TenantFieldRegistrationMode},
				wantErr: registry.ErrFieldRequired,
			},
		}
		for _, tc := range testCases {
			t.Run(tc.name, func(t *testing.T) {
				c := qt.New(t)
				env := newEnv(t)
				tenant := createFieldsTenant(c, env, fieldsTenantSeed())
				before := tenantColumnsOf(c, tenant)

				tc.edit(tenant)
				_, err := env.Tenants.UpdateFields(env.Ctx, *tenant, tc.fields...)
				c.Assert(err, qt.ErrorIs, tc.wantErr)
				c.Assert(tenantColumnsOf(c, mustGetFieldsTenant(c, env, tenant.ID)), qt.DeepEquals, before)
			})
		}
	})
}

// tenantRowChanges are writes that commit between a caller's read of a
// tenant and its UpdateFields: a suspension made together with a new value
// in every other column, and an edit of every column but the status, so that
// a column the caller's write carries over from its read shows.
var tenantRowChanges = []struct {
	name  string
	apply func(tenant *models.Tenant)
}{
	{
		name: "an administrator suspended the tenant",
		apply: func(tenant *models.Tenant) {
			tenant.Status = models.TenantStatusSuspended
			changeEveryTenantColumn(tenant)
		},
	},
	{
		name:  "an administrator edited every column but the status",
		apply: changeEveryTenantColumn,
	},
}

func changeEveryTenantColumn(tenant *models.Tenant) {
	tenant.Name = "Changed meanwhile"
	tenant.Slug = "fields-meanwhile"
	tenant.Domain = new("meanwhile.fields.test")
	tenant.Settings = models.TenantSettings{"theme": "meanwhile"}
	tenant.RegistrationMode = models.RegistrationModeOpen
	tenant.PlanID = "pro"
}

// tenantFieldWrites give each field of the registry.TenantField set the value
// a caller's write stores. Every value differs from what the seed or any
// change in tenantRowChanges stores.
var tenantFieldWrites = []struct {
	field registry.TenantField
	set   func(tenant *models.Tenant)
}{
	{field: registry.TenantFieldName, set: func(tenant *models.Tenant) { tenant.Name = "The caller's name" }},
	{field: registry.TenantFieldSlug, set: func(tenant *models.Tenant) { tenant.Slug = "fields-caller" }},
	{field: registry.TenantFieldDomain, set: func(tenant *models.Tenant) { tenant.Domain = new("caller.fields.test") }},
	{field: registry.TenantFieldStatus, set: func(tenant *models.Tenant) { tenant.Status = models.TenantStatusInactive }},
	{field: registry.TenantFieldSettings, set: func(tenant *models.Tenant) {
		tenant.Settings = models.TenantSettings{"theme": "caller"}
	}},
	{field: registry.TenantFieldRegistrationMode, set: func(tenant *models.Tenant) {
		tenant.RegistrationMode = models.RegistrationModeApproval
	}},
}

// tenantColumns are the stored columns of a tenant apart from updated_at, in
// a form that compares equal across backends.
type tenantColumns struct {
	ID, Name, Slug, Domain, Status string
	RegistrationMode, PlanID       string
	Settings, CreatedAt            string
	IsDefault                      bool
}

func tenantColumnsOf(c *qt.C, tenant *models.Tenant) tenantColumns {
	c.Helper()
	settings, err := json.Marshal(tenant.Settings)
	c.Assert(err, qt.IsNil)
	return tenantColumns{
		ID:               tenant.ID,
		Name:             tenant.Name,
		Slug:             tenant.Slug,
		Domain:           derefOrEmpty(tenant.Domain),
		Status:           string(tenant.Status),
		RegistrationMode: string(tenant.RegistrationMode),
		PlanID:           tenant.PlanID,
		Settings:         string(settings),
		CreatedAt:        formatUserTime(&tenant.CreatedAt),
		IsDefault:        tenant.IsDefault,
	}
}

const (
	fieldsTenantSlug  = "fields-tenant"
	otherTenantSlug   = "fields-other"
	otherTenantDomain = "other.fields.test"
)

func fieldsTenantSeed() models.Tenant {
	return models.Tenant{
		Name:             "Tenant Fields",
		Slug:             fieldsTenantSlug,
		Domain:           new("seed.fields.test"),
		Status:           models.TenantStatusActive,
		RegistrationMode: models.RegistrationModeClosed,
		Settings:         models.TenantSettings{"theme": "seed"},
		PlanID:           models.PlanUnlimited.ID,
	}
}

func createFieldsTenant(c *qt.C, env TenantFieldsEnv, seed models.Tenant) *models.Tenant {
	c.Helper()
	created, err := env.Tenants.Create(env.Ctx, seed)
	c.Assert(err, qt.IsNil)
	return created
}

func mustGetFieldsTenant(c *qt.C, env TenantFieldsEnv, id string) *models.Tenant {
	c.Helper()
	got, err := env.Tenants.Get(env.Ctx, id)
	c.Assert(err, qt.IsNil)
	return got
}
