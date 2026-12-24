package registrytest

import (
	"context"
	"fmt"
	"slices"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// GroupActorEnv is a group for RunGroupActorContract.
type GroupActorEnv struct {
	Ctx         context.Context
	Memberships registry.GroupMembershipRegistry
	// Join adds a new user to the group and returns their membership.
	Join func(role models.GroupRole) *models.GroupMembership
	// JoinAnother adds a new user to another group of the tenant.
	JoinAnother func(role models.GroupRole) *models.GroupMembership
}

var groupRoles = []models.GroupRole{
	models.GroupRoleViewer, models.GroupRoleUser, models.GroupRoleAdmin, models.GroupRoleOwner,
}

// groupActorRefusal is what a backend answers an actor with the role
// actorRole who manages a member through each of roles.
func groupActorRefusal(actorRole models.GroupRole, roles ...models.GroupRole) error {
	switch actorRole {
	case models.GroupRoleOwner:
		return nil
	case models.GroupRoleAdmin:
		if slices.Contains(roles, models.GroupRoleOwner) {
			return registry.ErrGroupOwnerRequired
		}
		return nil
	default:
		return registry.ErrGroupAdminRequired
	}
}

// RunGroupActorContract checks who may change and remove the members of a
// group: an owner every member, an administrator every member who is not an
// owner and up to the administrator role, the back office every member, and
// anybody else nobody but themselves. newEnv is called once per subtest and
// must return a group without members.
func RunGroupActorContract(t *testing.T, newEnv func(t *testing.T) GroupActorEnv) {
	t.Run("members by their role", func(t *testing.T) { runGroupActorRoles(t, newEnv(t)) })
	t.Run("a member's own row", func(t *testing.T) { runGroupActorOwnRow(t, newEnv(t)) })
	t.Run("the server administrator", func(t *testing.T) { runGroupActorServerAdmin(t, newEnv(t)) })
	t.Run("an actor without a role in the group", func(t *testing.T) { runGroupActorOutsiders(t, newEnv(t)) })
	t.Run("the rule comes before the last owner", func(t *testing.T) { runGroupActorLastOwner(t, newEnv(t)) })
}

func runGroupActorRoles(t *testing.T, env GroupActorEnv) {
	// Keeps an owner in the group whatever the cases do.
	env.Join(models.GroupRoleOwner)
	for _, actorRole := range groupRoles {
		actor := registry.ActingMember(env.Join(actorRole).MemberUserID)
		for _, targetRole := range groupRoles {
			for _, newRole := range groupRoles {
				t.Run(fmt.Sprintf("%s changes %s to %s", actorRole, targetRole, newRole), func(t *testing.T) {
					c := qt.New(t)
					target := env.Join(targetRole)
					_, err := env.Memberships.UpdateRoleWithMemberInvariants(env.Ctx, actor, target.ID, newRole)
					want := groupActorRefusal(actorRole, targetRole, newRole)
					stored := newRole
					if want != nil {
						stored = targetRole
					}
					assertRefusal(c, err, want)
					assertStoredRole(c, env, target.ID, stored)
				})
			}
			t.Run(fmt.Sprintf("%s removes %s", actorRole, targetRole), func(t *testing.T) {
				c := qt.New(t)
				target := env.Join(targetRole)
				err := env.Memberships.DeleteWithMemberInvariants(env.Ctx, actor, target.ID)
				want := groupActorRefusal(actorRole, targetRole)
				assertRefusal(c, err, want)
				if want != nil {
					assertStoredRole(c, env, target.ID, targetRole)
					return
				}
				_, err = env.Memberships.Get(env.Ctx, target.ID)
				c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
			})
		}
	}
}

func runGroupActorOwnRow(t *testing.T, env GroupActorEnv) {
	env.Join(models.GroupRoleOwner)
	for _, role := range groupRoles {
		for _, newRole := range groupRoles {
			t.Run(fmt.Sprintf("%s takes the role %s", role, newRole), func(t *testing.T) {
				c := qt.New(t)
				own := env.Join(role)
				_, err := env.Memberships.UpdateRoleWithMemberInvariants(env.Ctx, registry.ActingMember(own.MemberUserID), own.ID, newRole)
				want := groupActorRefusal(role, role, newRole)
				stored := newRole
				if want != nil {
					stored = role
				}
				assertRefusal(c, err, want)
				assertStoredRole(c, env, own.ID, stored)
			})
		}
		t.Run(string(role)+" leaves", func(t *testing.T) {
			c := qt.New(t)
			own := env.Join(role)
			c.Assert(env.Memberships.DeleteWithMemberInvariants(env.Ctx, registry.ActingMember(own.MemberUserID), own.ID), qt.IsNil)
			_, err := env.Memberships.Get(env.Ctx, own.ID)
			c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
		})
	}
}

func runGroupActorServerAdmin(t *testing.T, env GroupActorEnv) {
	env.Join(models.GroupRoleOwner)
	for _, targetRole := range groupRoles {
		t.Run(string(targetRole), func(t *testing.T) {
			c := qt.New(t)
			for _, newRole := range groupRoles {
				target := env.Join(targetRole)
				_, err := env.Memberships.UpdateRoleWithMemberInvariants(env.Ctx, registry.ActingServerAdmin(), target.ID, newRole)
				c.Assert(err, qt.IsNil)
				assertStoredRole(c, env, target.ID, newRole)
			}
			target := env.Join(targetRole)
			c.Assert(env.Memberships.DeleteWithMemberInvariants(env.Ctx, registry.ActingServerAdmin(), target.ID), qt.IsNil)
		})
	}
}

func runGroupActorOutsiders(t *testing.T, env GroupActorEnv) {
	env.Join(models.GroupRoleOwner)
	target := env.Join(models.GroupRoleUser)
	formerOwner := env.Join(models.GroupRoleOwner)
	qt.New(t).Assert(env.Memberships.DeleteWithMemberInvariants(env.Ctx, registry.ActingServerAdmin(), formerOwner.ID), qt.IsNil)

	cases := []struct {
		name  string
		actor registry.GroupActor
		want  error
	}{
		{"an owner of another group", registry.ActingMember(env.JoinAnother(models.GroupRoleOwner).MemberUserID), registry.ErrGroupAdminRequired},
		{"an owner who left", registry.ActingMember(formerOwner.MemberUserID), registry.ErrGroupAdminRequired},
		{"nobody", registry.GroupActor{}, registry.ErrFieldRequired},
		{"a member without an ID", registry.ActingMember(""), registry.ErrFieldRequired},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			_, err := env.Memberships.UpdateRoleWithMemberInvariants(env.Ctx, tc.actor, target.ID, models.GroupRoleViewer)
			c.Assert(err, qt.ErrorIs, tc.want)
			err = env.Memberships.DeleteWithMemberInvariants(env.Ctx, tc.actor, target.ID)
			c.Assert(err, qt.ErrorIs, tc.want)
			assertStoredRole(c, env, target.ID, models.GroupRoleUser)
		})
	}
}

func runGroupActorLastOwner(t *testing.T, env GroupActorEnv) {
	c := qt.New(t)
	owner := env.Join(models.GroupRoleOwner)
	admin := registry.ActingMember(env.Join(models.GroupRoleAdmin).MemberUserID)

	_, err := env.Memberships.UpdateRoleWithMemberInvariants(env.Ctx, admin, owner.ID, models.GroupRoleUser)
	c.Assert(err, qt.ErrorIs, registry.ErrGroupOwnerRequired)
	err = env.Memberships.DeleteWithMemberInvariants(env.Ctx, admin, owner.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrGroupOwnerRequired)

	self := registry.ActingMember(owner.MemberUserID)
	_, err = env.Memberships.UpdateRoleWithMemberInvariants(env.Ctx, self, owner.ID, models.GroupRoleUser)
	c.Assert(err, qt.ErrorIs, registry.ErrLastOwner)
	err = env.Memberships.DeleteWithMemberInvariants(env.Ctx, self, owner.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrLastOwner)
	assertStoredRole(c, env, owner.ID, models.GroupRoleOwner)
}

// assertRefusal checks that err is the refusal want, or no error when want
// is nil.
func assertRefusal(c *qt.C, err, want error) {
	c.Helper()
	if want == nil {
		c.Assert(err, qt.IsNil)
		return
	}
	c.Assert(err, qt.ErrorIs, want)
}

func assertStoredRole(c *qt.C, env GroupActorEnv, membershipID string, want models.GroupRole) {
	c.Helper()
	stored, err := env.Memberships.Get(env.Ctx, membershipID)
	c.Assert(err, qt.IsNil)
	c.Assert(stored.Role, qt.Equals, want)
}
