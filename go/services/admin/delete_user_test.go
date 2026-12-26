package admin_test

import (
	"context"
	"fmt"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
	"go.5x5.cz/inventario/services/admin"
)

// Deleting a user from the CLI deletes their profile photo too (#2894): a
// photo left in storage after the users row is gone is a personal image
// nobody can see or remove.
func TestService_DeleteUser_DeletesTheProfilePhoto(t *testing.T) {
	c := qt.New(t)
	env := newMoveEnv(c)
	photo := env.storePhoto(c)
	c.Assert(env.blobExists(c, photo), qt.IsTrue)

	c.Assert(env.svc.DeleteUser(env.ctx, env.user.Email), qt.IsNil)

	_, err := env.fs.UserRegistry.Get(env.ctx, env.user.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
	c.Assert(env.blobExists(c, photo), qt.IsFalse)
}

// A user who still owns an item is refused before anything changes: they
// stay a member of their group, keep their sessions, and the item stays
// theirs.
func TestService_DeleteUser_RefusesAUserWhoOwnsAnItem(t *testing.T) {
	c := qt.New(t)
	env := newMoveEnv(c)
	group := env.otherOwnersGroup(c)
	env.addMember(c, group, group.CreatedBy, models.GroupRoleOwner)
	membership, err := env.fs.GroupMembershipRegistry.Create(env.ctx, models.GroupMembership{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: env.from},
		GroupID:             group.ID,
		MemberUserID:        env.user.ID,
		Role:                models.GroupRoleUser,
	})
	c.Assert(err, qt.IsNil)
	item := env.seedCommodity(c, group)

	err = env.svc.DeleteUser(env.ctx, env.user.Email)
	c.Assert(err, qt.ErrorIs, admin.ErrUserOwnsContent)

	_, err = env.fs.UserRegistry.Get(env.ctx, env.user.ID)
	c.Assert(err, qt.IsNil)
	_, err = env.fs.GroupMembershipRegistry.Get(env.ctx, membership.ID)
	c.Assert(err, qt.IsNil, qt.Commentf("a refused delete must leave the user in their group"))
	_, err = env.fs.RefreshTokenRegistry.GetByTokenHash(env.ctx, "session-hash")
	c.Assert(err, qt.IsNil, qt.Commentf("a refused delete must leave the user's sessions"))
	stored, err := env.fs.CommodityRegistryFactory.CreateServiceRegistry().Get(env.ctx, item.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(stored.CreatedByUserID, qt.Equals, env.user.ID)
}

// A user who is the only owner of a group that has other members is refused
// before anything changes, as self-service account deletion refuses them:
// the group would keep its members and have no owner. The group's creator
// left it after handing it over.
func TestService_DeleteUser_RefusesTheOnlyOwnerOfASharedGroup(t *testing.T) {
	c := qt.New(t)
	env := newMoveEnv(c)
	group := env.otherOwnersGroup(c)
	ownership := env.addMember(c, group, env.user.ID, models.GroupRoleOwner)
	env.addMember(c, group, env.otherUser(c, "member@example.com").ID, models.GroupRoleUser)

	err := env.svc.DeleteUser(env.ctx, env.user.Email)
	c.Assert(err, qt.ErrorIs, admin.ErrUserSoleOwnerOfSharedGroup)
	c.Assert(err, qt.ErrorIs, services.ErrAccountSoleOwnerOfSharedGroup)
	c.Assert(err.Error(), qt.Contains, fmt.Sprintf("the group %q (%s)", group.Name, group.ID))

	_, err = env.fs.UserRegistry.Get(env.ctx, env.user.ID)
	c.Assert(err, qt.IsNil)
	_, err = env.fs.GroupMembershipRegistry.Get(env.ctx, ownership.ID)
	c.Assert(err, qt.IsNil, qt.Commentf("a refused delete must leave the group its owner"))
	_, err = env.fs.RefreshTokenRegistry.GetByTokenHash(env.ctx, "session-hash")
	c.Assert(err, qt.IsNil, qt.Commentf("a refused delete must leave the user's sessions"))
}

// One of two owners of a shared group is deleted: the group keeps an owner.
func TestService_DeleteUser_DeletesACoOwner(t *testing.T) {
	c := qt.New(t)
	env := newMoveEnv(c)
	group := env.otherOwnersGroup(c)
	env.addMember(c, group, env.user.ID, models.GroupRoleOwner)
	env.addMember(c, group, env.otherUser(c, "co-owner@example.com").ID, models.GroupRoleOwner)

	c.Assert(env.svc.DeleteUser(env.ctx, env.user.Email), qt.IsNil)

	_, err := env.fs.UserRegistry.Get(env.ctx, env.user.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
}

func (e *moveEnv) addMember(c *qt.C, group *models.LocationGroup, userID string, role models.GroupRole) *models.GroupMembership {
	c.Helper()
	m, err := e.fs.GroupMembershipRegistry.Create(e.ctx, models.GroupMembership{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: group.TenantID},
		GroupID:             group.ID,
		MemberUserID:        userID,
		Role:                role,
	})
	c.Assert(err, qt.IsNil)
	return m
}

func (e *moveEnv) otherUser(c *qt.C, email string) *models.User {
	c.Helper()
	u, err := e.fs.UserRegistry.Create(e.ctx, models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: e.from},
		Email:               email,
		Name:                email,
		IsActive:            true,
	})
	c.Assert(err, qt.IsNil)
	return u
}

// A user who is the only member of a group is refused before anything
// changes, whoever created the group: an operator's delete deletes no group,
// and this one would stay without members.
func TestService_DeleteUser_RefusesTheOnlyMemberOfAGroup(t *testing.T) {
	for creator, newGroup := range groupsByCreator {
		t.Run("created by "+creator, func(t *testing.T) {
			c := qt.New(t)
			env := newMoveEnv(c)
			group := newGroup(env, c)
			membership := env.addMember(c, group, env.user.ID, models.GroupRoleOwner)

			err := env.svc.DeleteUser(env.ctx, env.user.Email)

			env.assertRefusedAsOnlyMember(c, err, group, membership)
		})
	}
}

// The other owner of a group leaves it while the user is being deleted. The
// delete is refused as if they had left before it started.
func TestService_DeleteUser_RefusesWhenTheOtherMemberLeavesMeanwhile(t *testing.T) {
	moments := map[string]func(fs *registry.FactorySet, meanwhile func()){
		"before the content check": func(fs *registry.FactorySet, meanwhile func()) {
			fs.UserContentOwnershipChecker = meanwhileChecker{fs.UserContentOwnershipChecker, meanwhile}
		},
		"before the purge": func(fs *registry.FactorySet, meanwhile func()) {
			fs.UserPurger = meanwhilePurger{fs.UserPurger, meanwhile}
		},
	}
	for moment, at := range moments {
		for creator, newGroup := range groupsByCreator {
			t.Run(fmt.Sprintf("%s, created by %s", moment, creator), func(t *testing.T) {
				c := qt.New(t)
				env := newMoveEnv(c)
				group := newGroup(env, c)
				membership := env.addMember(c, group, env.user.ID, models.GroupRoleOwner)
				other := env.otherUser(c, "leaving@example.com")
				leaving := env.addMember(c, group, other.ID, models.GroupRoleOwner)
				at(env.fs, func() {
					c.Assert(env.fs.GroupMembershipRegistry.DeleteWithMemberInvariants(env.ctx, registry.ActingMember(other.ID), leaving.ID), qt.IsNil)
				})

				err := env.svc.DeleteUser(env.ctx, env.user.Email)

				env.assertRefusedAsOnlyMember(c, err, group, membership)
			})
		}
	}
}

// The other owner of a group with a third member leaves it while the user is
// being deleted. The refusal names the group the user now owns alone.
func TestService_DeleteUser_RefusesWhenTheOtherOwnerLeavesMeanwhile(t *testing.T) {
	c := qt.New(t)
	env := newMoveEnv(c)
	group := env.otherOwnersGroup(c)
	env.addMember(c, group, env.user.ID, models.GroupRoleOwner)
	env.addMember(c, group, env.otherUser(c, "member@example.com").ID, models.GroupRoleUser)
	other := env.otherUser(c, "leaving@example.com")
	leaving := env.addMember(c, group, other.ID, models.GroupRoleOwner)
	env.fs.UserPurger = meanwhilePurger{env.fs.UserPurger, func() {
		c.Assert(env.fs.GroupMembershipRegistry.DeleteWithMemberInvariants(env.ctx, registry.ActingMember(other.ID), leaving.ID), qt.IsNil)
	}}

	err := env.svc.DeleteUser(env.ctx, env.user.Email)
	c.Assert(err, qt.ErrorIs, admin.ErrUserSoleOwnerOfSharedGroup)
	c.Assert(err.Error(), qt.Contains, fmt.Sprintf("the group %q (%s)", group.Name, group.ID))
}

// meanwhilePurger runs meanwhile before the purge, which is after the delete
// checked the groups of the user and before the purge takes their locks.
type meanwhilePurger struct {
	registry.UserPurger
	meanwhile func()
}

func (p meanwhilePurger) PurgeUserDependents(ctx context.Context, tenantID, userID string) error {
	p.meanwhile()
	return p.UserPurger.PurgeUserDependents(ctx, tenantID, userID)
}

// meanwhileChecker runs meanwhile before the content check.
type meanwhileChecker struct {
	registry.UserContentOwnershipChecker
	meanwhile func()
}

func (p meanwhileChecker) HasRetainedOwnedContent(ctx context.Context, tenantID, userID string, purgedGroupIDs []string) (bool, error) {
	p.meanwhile()
	return p.UserContentOwnershipChecker.HasRetainedOwnedContent(ctx, tenantID, userID, purgedGroupIDs)
}

// groupsByCreator returns a group without members yet, by who created it.
var groupsByCreator = map[string]func(e *moveEnv, c *qt.C) *models.LocationGroup{
	"the user":      (*moveEnv).ownGroup,
	"somebody else": (*moveEnv).otherOwnersGroup,
}

func (e *moveEnv) ownGroup(c *qt.C) *models.LocationGroup {
	c.Helper()
	group := e.otherOwnersGroup(c)
	group.CreatedBy = e.user.ID
	updated, err := e.fs.LocationGroupRegistry.Update(e.ctx, *group)
	c.Assert(err, qt.IsNil)
	return updated
}

func (e *moveEnv) assertRefusedAsOnlyMember(c *qt.C, err error, group *models.LocationGroup, membership *models.GroupMembership) {
	c.Helper()
	c.Assert(err, qt.ErrorIs, admin.ErrUserOnlyMemberOfGroup)
	c.Assert(err.Error(), qt.Contains, fmt.Sprintf("the only member of the group %q (%s)", group.Name, group.ID))

	_, err = e.fs.UserRegistry.Get(e.ctx, e.user.ID)
	c.Assert(err, qt.IsNil)
	_, err = e.fs.GroupMembershipRegistry.Get(e.ctx, membership.ID)
	c.Assert(err, qt.IsNil, qt.Commentf("a refused delete must leave the user in their group"))
	_, err = e.fs.RefreshTokenRegistry.GetByTokenHash(e.ctx, "session-hash")
	c.Assert(err, qt.IsNil, qt.Commentf("a refused delete must leave the user's sessions"))
	_, err = e.fs.LocationGroupRegistry.Get(e.ctx, group.ID)
	c.Assert(err, qt.IsNil, qt.Commentf("an operator's delete must not delete a group"))
}
