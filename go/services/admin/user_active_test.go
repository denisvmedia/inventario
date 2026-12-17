package admin_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services/admin"
)

// An operator who sets the active flag decides the account's state, so a
// later email confirmation must not change it.
func TestService_UpdateUser_ActiveFlagEndsPendingEmailVerification(t *testing.T) {
	for _, tc := range []struct {
		name   string
		active bool
	}{
		{name: "deactivate", active: false},
		{name: "activate", active: true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			ctx := context.Background()
			fs := memory.NewFactorySet()
			user, err := fs.UserRegistry.Create(ctx, models.User{
				TenantAwareEntityID:      models.TenantAwareEntityID{TenantID: "tenant-1"},
				Email:                    "pending@example.com",
				Name:                     "Pending",
				PendingEmailVerification: true,
			})
			c.Assert(err, qt.IsNil)

			updated, err := admin.NewServiceWithFactorySet(fs).UpdateUser(ctx, user.Email, admin.UserUpdateRequest{IsActive: new(tc.active)})
			c.Assert(err, qt.IsNil)
			c.Assert(updated.IsActive, qt.Equals, tc.active)

			stored, err := fs.UserRegistry.Get(ctx, user.ID)
			c.Assert(err, qt.IsNil)
			c.Assert(stored.IsActive, qt.Equals, tc.active)
			c.Assert(stored.PendingEmailVerification, qt.IsFalse)
		})
	}
}

// A change that leaves the active flag alone keeps the account waiting for
// its email confirmation.
func TestService_UpdateUser_OtherFieldsKeepPendingEmailVerification(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	fs := memory.NewFactorySet()
	user, err := fs.UserRegistry.Create(ctx, models.User{
		TenantAwareEntityID:      models.TenantAwareEntityID{TenantID: "tenant-1"},
		Email:                    "pending@example.com",
		Name:                     "Pending",
		PendingEmailVerification: true,
	})
	c.Assert(err, qt.IsNil)

	_, err = admin.NewServiceWithFactorySet(fs).UpdateUser(ctx, user.Email, admin.UserUpdateRequest{Name: new("Renamed")})
	c.Assert(err, qt.IsNil)

	stored, err := fs.UserRegistry.Get(ctx, user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(stored.IsActive, qt.IsFalse)
	c.Assert(stored.PendingEmailVerification, qt.IsTrue)
}
