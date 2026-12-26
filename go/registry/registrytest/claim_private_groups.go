package registrytest

import (
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// RunClaimPrivateGroupsContract checks that
// GroupMembershipRegistry.ClaimPrivateGroups moves the groups of a user to
// pending_deletion only when nobody else is a member of any of them, and that
// nobody joins a group from then on. newEnv returns two empty active groups.
func RunClaimPrivateGroupsContract(t *testing.T, newEnv func(t *testing.T) (GroupActorEnv, *registry.FactorySet)) {
	t.Helper()

	status := func(c *qt.C, env GroupActorEnv, fs *registry.FactorySet, groupID string) models.LocationGroupStatus {
		c.Helper()
		group, err := fs.LocationGroupRegistry.Get(env.Ctx, groupID)
		c.Assert(err, qt.IsNil)
		return group.Status
	}
	// addTo makes the member of one group a member of another one, too.
	addTo := func(env GroupActorEnv, member *models.GroupMembership, groupID string) error {
		_, err := env.Memberships.Create(env.Ctx, models.GroupMembership{
			TenantAwareEntityID: models.TenantAwareEntityID{TenantID: member.TenantID},
			GroupID:             groupID, MemberUserID: member.MemberUserID, Role: models.GroupRoleUser,
			JoinedAt: models.DBTime(time.Now()),
		})
		return err
	}
	addUnderCapTo := func(env GroupActorEnv, member *models.GroupMembership, groupID string) error {
		_, _, err := env.Memberships.CreateUnderCap(env.Ctx, models.GroupMembership{
			TenantAwareEntityID: models.TenantAwareEntityID{TenantID: member.TenantID},
			GroupID:             groupID, MemberUserID: member.MemberUserID, Role: models.GroupRoleUser,
			JoinedAt: models.DBTime(time.Now()),
		}, 100)
		return err
	}

	t.Run("the user is the only member of all", func(t *testing.T) {
		c := qt.New(t)
		env, fs := newEnv(t)
		first, second := env.Join(models.GroupRoleOwner), env.JoinAnother(models.GroupRoleOwner)
		c.Assert(addTo(env, first, second.GroupID), qt.IsNil)
		must.Assert(env.Memberships.Delete(env.Ctx, second.ID))
		groupIDs := []string{first.GroupID, second.GroupID}

		c.Assert(env.Memberships.ClaimPrivateGroups(env.Ctx, first.TenantID, first.MemberUserID, groupIDs), qt.IsNil)
		for _, groupID := range groupIDs {
			c.Assert(status(c, env, fs, groupID), qt.Equals, models.LocationGroupStatusPendingDeletion)
			c.Assert(addTo(env, second, groupID), qt.ErrorIs, registry.ErrGroupNotActive)
			c.Assert(addUnderCapTo(env, second, groupID), qt.ErrorIs, registry.ErrGroupNotActive)
		}

		// A deletion that starts again claims the same groups.
		c.Assert(env.Memberships.ClaimPrivateGroups(env.Ctx, first.TenantID, first.MemberUserID, groupIDs), qt.IsNil)
	})

	t.Run("somebody else is in one of them", func(t *testing.T) {
		c := qt.New(t)
		env, fs := newEnv(t)
		first, second := env.Join(models.GroupRoleOwner), env.JoinAnother(models.GroupRoleViewer)
		c.Assert(addTo(env, first, second.GroupID), qt.IsNil)

		err := env.Memberships.ClaimPrivateGroups(env.Ctx, first.TenantID, first.MemberUserID, []string{first.GroupID, second.GroupID})
		c.Assert(err, qt.ErrorIs, registry.ErrGroupHasOtherMembers)
		c.Assert(registry.RefusedGroupID(err), qt.Equals, second.GroupID)
		c.Assert(status(c, env, fs, first.GroupID), qt.Equals, models.LocationGroupStatusActive)
		c.Assert(status(c, env, fs, second.GroupID), qt.Equals, models.LocationGroupStatusActive)
		c.Assert(addUnderCapTo(env, second, first.GroupID), qt.IsNil)
	})

	t.Run("one of them is gone", func(t *testing.T) {
		c := qt.New(t)
		env, fs := newEnv(t)
		first, second := env.Join(models.GroupRoleOwner), env.JoinAnother(models.GroupRoleOwner)
		must.Assert(env.Memberships.Delete(env.Ctx, second.ID))
		must.Assert(fs.LocationGroupRegistry.Delete(env.Ctx, second.GroupID))

		err := env.Memberships.ClaimPrivateGroups(env.Ctx, first.TenantID, first.MemberUserID, []string{second.GroupID, first.GroupID})
		c.Assert(err, qt.IsNil)
		c.Assert(status(c, env, fs, first.GroupID), qt.Equals, models.LocationGroupStatusPendingDeletion)
		c.Assert(addTo(env, first, second.GroupID), qt.ErrorIs, registry.ErrNotFound)
	})
}
