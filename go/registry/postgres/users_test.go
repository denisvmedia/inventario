package postgres_test

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// TestUserRegistry_GetByEmail looks users up by email within a tenant. Two
// tenants each have a user with the same email, and each lookup must return
// its own tenant's user, equal to the stored row field by field.
func TestUserRegistry_GetByEmail(t *testing.T) {
	c := qt.New(t)

	set, cleanup := setupTestRegistrySet(t)
	defer cleanup()
	admin := getTestUser(c, set)
	groupA := getTestGroupID(c, set, admin)

	fs := testFactorySet(t)
	ctx := context.Background()
	tenantB := mustCreateTenant(c, ctx, fs, "tenant-b-users")
	ownerB := mustCreateUser(c, ctx, fs, tenantB, "owner@tenant-b.example")
	groupB := mustCreateActiveGroup(c, ctx, fs, tenantB, ownerB.ID)

	create := func(seed models.User) *models.User {
		c.Helper()
		c.Assert(seed.SetPassword("Password1 of "+seed.Name), qt.IsNil)
		created, err := fs.UserRegistry.Create(ctx, seed)
		c.Assert(err, qt.IsNil)
		got, err := fs.UserRegistry.Get(ctx, created.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(got.TenantID, qt.Equals, seed.TenantID)
		c.Assert(got.Email, qt.Equals, seed.Email)
		c.Assert(got.PasswordHash, qt.Equals, seed.PasswordHash)
		c.Assert(got.Name, qt.Equals, seed.Name)
		c.Assert(got.IsActive, qt.Equals, seed.IsActive)
		c.Assert(got.PendingEmailVerification, qt.Equals, seed.PendingEmailVerification)
		c.Assert(got.LastLoginAt, qt.DeepEquals, new(models.DBTime(*seed.LastLoginAt)))
		c.Assert(got.DefaultGroupID, qt.DeepEquals, seed.DefaultGroupID)
		c.Assert(got.AvatarPath, qt.DeepEquals, seed.AvatarPath)
		return got
	}

	janeA := create(models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: admin.TenantID},
		Email:               "jane@example.com",
		Name:                "Jane in tenant A",
		IsActive:            true,
		LastLoginAt:         new(time.Date(2026, 3, 4, 5, 6, 7, 891234567, time.UTC)),
		DefaultGroupID:      new(groupA),
		AvatarPath:          new("avatars/jane-a.png"),
	})
	janeB := create(models.User{
		TenantAwareEntityID:      models.TenantAwareEntityID{TenantID: tenantB},
		Email:                    "jane@example.com",
		Name:                     "Jane in tenant B",
		IsActive:                 false,
		PendingEmailVerification: true,
		LastLoginAt:              new(time.Date(2025, 9, 8, 7, 6, 5, 432198765, time.UTC)),
		DefaultGroupID:           new(groupB),
		AvatarPath:               new("avatars/jane-b.png"),
	})

	t.Run("found", func(t *testing.T) {
		testCases := []struct {
			name     string
			tenantID string
			want     *models.User
		}{
			{name: "tenant A", tenantID: admin.TenantID, want: janeA},
			{name: "tenant B", tenantID: tenantB, want: janeB},
		}
		for _, tc := range testCases {
			t.Run(tc.name, func(t *testing.T) {
				c := qt.New(t)
				got, err := fs.UserRegistry.GetByEmail(ctx, tc.tenantID, "jane@example.com")
				c.Assert(err, qt.IsNil)
				c.Assert(got, qt.DeepEquals, tc.want)
			})
		}
	})

	t.Run("not found", func(t *testing.T) {
		testCases := []struct {
			name     string
			tenantID string
			email    string
		}{
			{name: "email of another tenant's user", tenantID: tenantB, email: admin.Email},
			{name: "no such email", tenantID: admin.TenantID, email: "nobody@example.com"},
		}
		for _, tc := range testCases {
			t.Run(tc.name, func(t *testing.T) {
				c := qt.New(t)
				got, err := fs.UserRegistry.GetByEmail(ctx, tc.tenantID, tc.email)
				c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
				c.Assert(got, qt.IsNil)
			})
		}
	})
}

// TestUserRegistry_UpdateWritesPendingEmailVerification: activating an account
// that waited for its email confirmation clears the flag in the stored row.
func TestUserRegistry_UpdateWritesPendingEmailVerification(t *testing.T) {
	c := qt.New(t)
	set, cleanup := setupTestRegistrySet(t)
	defer cleanup()
	admin := getTestUser(c, set)
	fs := testFactorySet(t)
	ctx := context.Background()
	seed := models.User{
		TenantAwareEntityID:      models.TenantAwareEntityID{TenantID: admin.TenantID},
		Email:                    "pending@example.com",
		Name:                     "Pending",
		PendingEmailVerification: true,
	}
	c.Assert(seed.SetPassword("Password1 of Pending"), qt.IsNil)
	created, err := fs.UserRegistry.Create(ctx, seed)
	c.Assert(err, qt.IsNil)

	created.SetActive(true)
	_, err = fs.UserRegistry.Update(ctx, *created)
	c.Assert(err, qt.IsNil)

	got, err := fs.UserRegistry.Get(ctx, created.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.IsActive, qt.IsTrue)
	c.Assert(got.PendingEmailVerification, qt.IsFalse)
}
