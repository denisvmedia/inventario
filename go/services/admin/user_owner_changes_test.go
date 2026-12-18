package admin_test

import (
	"context"
	"sync"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services/admin"
)

// passwordSetAfterRead stores a new password hash for one account right
// after the first read of it returns, the way the owner's password change
// that commits between an administrator's read and write does.
type passwordSetAfterRead struct {
	registry.UserRegistry
	userID string
	hash   string
	once   sync.Once
	err    error
}

func (r *passwordSetAfterRead) Get(ctx context.Context, id string) (*models.User, error) {
	user, err := r.UserRegistry.Get(ctx, id)
	if err == nil && id == r.userID {
		r.once.Do(func() {
			owner := *user
			owner.PasswordHash = r.hash
			_, r.err = r.UserRegistry.UpdateFields(ctx, owner, registry.UserFieldPasswordHash)
		})
	}
	return user, err
}

func TestService_UpdateUser_KeepsAPasswordTheOwnerSetAfterTheRead(t *testing.T) {
	testCases := []struct {
		name string
		req  admin.UserUpdateRequest
	}{
		{name: "deactivate", req: admin.UserUpdateRequest{IsActive: new(false)}},
		{name: "rename", req: admin.UserUpdateRequest{Name: new("Renamed by an administrator")}},
		{name: "change the email", req: admin.UserUpdateRequest{Email: new("new-address@example.com")}},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			ctx := context.Background()
			fs := memory.NewFactorySet()
			user, err := fs.UserRegistry.Create(ctx, models.User{
				TenantAwareEntityID: models.TenantAwareEntityID{TenantID: "tenant-1"},
				Email:               "owner@example.com",
				Name:                "Owner",
				PasswordHash:        "hash-before",
				IsActive:            true,
			})
			c.Assert(err, qt.IsNil)
			users := fs.UserRegistry
			gate := &passwordSetAfterRead{UserRegistry: users, userID: user.ID, hash: "hash-the-owner-set"}
			fs.UserRegistry = gate

			_, err = admin.NewServiceWithFactorySet(fs).UpdateUser(ctx, user.ID, tc.req)
			c.Assert(err, qt.IsNil)
			c.Assert(gate.err, qt.IsNil)

			stored, err := users.Get(ctx, user.ID)
			c.Assert(err, qt.IsNil)
			c.Assert(stored.PasswordHash, qt.Equals, "hash-the-owner-set")
		})
	}
}
