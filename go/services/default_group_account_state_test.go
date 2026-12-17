package services_test

import (
	"context"
	"sync"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
)

// blockAfterUserRead deactivates the account right after the first read of
// it returns, the way an administrator's block that commits between a
// service's read of the user and its write does. The read hands out the
// account as it was, still active.
type blockAfterUserRead struct {
	registry.UserRegistry
	once sync.Once
}

func (r *blockAfterUserRead) Get(ctx context.Context, id string) (*models.User, error) {
	user, err := r.UserRegistry.Get(ctx, id)
	if err == nil {
		r.once.Do(func() {
			blocked := *user
			blocked.SetActive(false)
			must.Must(r.UserRegistry.Update(ctx, blocked))
		})
	}
	return user, err
}

func TestGroupService_EnsureDefaultGroup_KeepsABlockMadeAfterItsRead(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	users := memory.NewUserRegistry()
	memberships := memory.NewGroupMembershipRegistry()
	memberships.SetUserRegistry(users)
	svc := services.NewGroupService(memory.NewLocationGroupRegistry(), memberships, memory.NewGroupInviteRegistry())
	svc.SetUserRegistry(&blockAfterUserRead{UserRegistry: users})
	user := seedUser(c, users, "tenant-1", "alice@example.com")

	group, err := svc.CreateGroup(ctx, "tenant-1", user.ID, "First", "", "", "")
	c.Assert(err, qt.IsNil)

	stored, err := users.Get(ctx, user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(stored.DefaultGroupID, qt.DeepEquals, &group.ID)
	c.Assert(stored.IsActive, qt.IsFalse)
}
