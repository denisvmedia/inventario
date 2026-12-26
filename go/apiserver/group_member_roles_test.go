package apiserver_test

import (
	"context"
	"net/http"
	"net/http/httptest"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/models"
)

// Only an owner of a group makes a member an owner, changes the role of an
// owner or removes an owner; an administrator manages everybody else
// (docs/site, "Change a member's role"). These tests drive the real router
// for every pair of caller and target.

var allGroupRoles = []models.GroupRole{
	models.GroupRoleViewer, models.GroupRoleUser, models.GroupRoleAdmin, models.GroupRoleOwner,
}

// memberRolesEnv is a group with an owner nobody touches, so that no change
// in these tests is about the last owner of the group.
type memberRolesEnv struct {
	*groupsAuthzEnv

	params apiserver.Params
	group  *models.LocationGroup
	users  int
}

type roleMember struct {
	user         *models.User
	membershipID string
	token        string
}

func newMemberRolesEnv(c *qt.C) *memberRolesEnv {
	c.Helper()
	params, _, group := newParams()
	env := &memberRolesEnv{
		groupsAuthzEnv: &groupsAuthzEnv{
			handler: apiserver.APIServer(params, &mockRestoreWorker{}),
			groupID: group.ID,
		},
		params: params,
		group:  group,
	}
	env.join(c, models.GroupRoleOwner)
	return env
}

// join adds a new user to the group with role.
func (e *memberRolesEnv) join(c *qt.C, role models.GroupRole) roleMember {
	c.Helper()
	e.users++
	user := createTestUserDirect(c, e.params, e.group.TenantID, string(role)+"-"+string(rune('a'+e.users%26))+"-"+time.Now().Format("150405.000000000")+"@example.com", true, false)
	membership := must.Must(e.params.FactorySet.GroupMembershipRegistry.Create(context.Background(), models.GroupMembership{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: e.group.TenantID},
		GroupID:             e.group.ID,
		MemberUserID:        user.ID,
		Role:                role,
	}))
	return roleMember{user: user, membershipID: membership.ID, token: createTestJWTToken(user.ID)}
}

func (e *memberRolesEnv) changeRole(caller, target roleMember, role models.GroupRole) *httptest.ResponseRecorder {
	return e.do(http.MethodPatch, "/members/"+target.user.ID, caller.token, map[string]any{
		"data": map[string]any{"type": "memberships", "attributes": map[string]any{"role": role}},
	})
}

func (e *memberRolesEnv) remove(caller, target roleMember) *httptest.ResponseRecorder {
	return e.do(http.MethodDelete, "/members/"+target.user.ID, caller.token, nil)
}

// role returns the stored role of member, or "" when they are not a member.
func (e *memberRolesEnv) role(member roleMember) models.GroupRole {
	membership, err := e.params.FactorySet.GroupMembershipRegistry.Get(context.Background(), member.membershipID)
	if err != nil {
		return ""
	}
	return membership.Role
}

func TestGroupMemberRoles_OwnerManagesEveryMember(t *testing.T) {
	c := qt.New(t)
	env := newMemberRolesEnv(c)
	owner := env.join(c, models.GroupRoleOwner)

	for _, targetRole := range allGroupRoles {
		for _, newRole := range allGroupRoles {
			t.Run("change "+string(targetRole)+" to "+string(newRole), func(t *testing.T) {
				c := qt.New(t)
				target := env.join(c, targetRole)
				rr := env.changeRole(owner, target, newRole)
				c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf("body=%s", rr.Body.String()))
				c.Assert(env.role(target), qt.Equals, newRole)
			})
		}
		t.Run("remove "+string(targetRole), func(t *testing.T) {
			c := qt.New(t)
			target := env.join(c, targetRole)
			rr := env.remove(owner, target)
			c.Assert(rr.Code, qt.Equals, http.StatusNoContent, qt.Commentf("body=%s", rr.Body.String()))
			c.Assert(env.role(target), qt.Equals, models.GroupRole(""))
		})
	}
}

func TestGroupMemberRoles_AdminManagesEveryMemberButOwners(t *testing.T) {
	c := qt.New(t)
	env := newMemberRolesEnv(c)
	admin := env.join(c, models.GroupRoleAdmin)
	belowOwner := []models.GroupRole{models.GroupRoleViewer, models.GroupRoleUser, models.GroupRoleAdmin}

	for _, targetRole := range belowOwner {
		for _, newRole := range belowOwner {
			t.Run("change "+string(targetRole)+" to "+string(newRole), func(t *testing.T) {
				c := qt.New(t)
				target := env.join(c, targetRole)
				rr := env.changeRole(admin, target, newRole)
				c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf("body=%s", rr.Body.String()))
				c.Assert(env.role(target), qt.Equals, newRole)
			})
		}
		t.Run("remove "+string(targetRole), func(t *testing.T) {
			c := qt.New(t)
			target := env.join(c, targetRole)
			rr := env.remove(admin, target)
			c.Assert(rr.Code, qt.Equals, http.StatusNoContent, qt.Commentf("body=%s", rr.Body.String()))
			c.Assert(env.role(target), qt.Equals, models.GroupRole(""))
		})
	}
}

func TestGroupMemberRoles_AdminDoesNotMakeAnOwner(t *testing.T) {
	c := qt.New(t)
	env := newMemberRolesEnv(c)
	admin := env.join(c, models.GroupRoleAdmin)

	cases := []struct {
		name   string
		target roleMember
	}{
		{"viewer", env.join(c, models.GroupRoleViewer)},
		{"user", env.join(c, models.GroupRoleUser)},
		{"another admin", env.join(c, models.GroupRoleAdmin)},
		{"themselves", admin},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			before := env.role(tc.target)
			rr := env.changeRole(admin, tc.target, models.GroupRoleOwner)
			c.Assert(rr.Code, qt.Equals, http.StatusForbidden)
			assertErrorCode(t, c, rr.Body.Bytes(), "group.owner_required")
			c.Assert(env.role(tc.target), qt.Equals, before)
		})
	}
}

func TestGroupMemberRoles_AdminDoesNotManageAnOwner(t *testing.T) {
	c := qt.New(t)
	env := newMemberRolesEnv(c)
	admin := env.join(c, models.GroupRoleAdmin)
	owner := env.join(c, models.GroupRoleOwner)

	for _, newRole := range allGroupRoles {
		t.Run("change to "+string(newRole), func(t *testing.T) {
			c := qt.New(t)
			rr := env.changeRole(admin, owner, newRole)
			c.Assert(rr.Code, qt.Equals, http.StatusForbidden)
			assertErrorCode(t, c, rr.Body.Bytes(), "group.owner_required")
			c.Assert(env.role(owner), qt.Equals, models.GroupRoleOwner)
		})
	}
	t.Run("remove", func(t *testing.T) {
		c := qt.New(t)
		rr := env.remove(admin, owner)
		c.Assert(rr.Code, qt.Equals, http.StatusForbidden)
		assertErrorCode(t, c, rr.Body.Bytes(), "group.owner_required")
		c.Assert(env.role(owner), qt.Equals, models.GroupRoleOwner)
	})
}

// Who may ask comes before what the group needs: an administrator who acts
// on the only owner is told that an owner has to do it, not that the owner
// is the last one.
func TestGroupMemberRoles_AdminAndTheOnlyOwner(t *testing.T) {
	c := qt.New(t)
	env := newGroupsAuthzEnv(c)
	members := env.do(http.MethodGet, "/members", env.ownerToken, nil)
	c.Assert(members.Code, qt.Equals, http.StatusOK)
	ownerPath := "/members/" + env.ownerUserID

	rr := env.do(http.MethodDelete, ownerPath, env.adminToken, nil)
	c.Assert(rr.Code, qt.Equals, http.StatusForbidden)
	assertErrorCode(t, c, rr.Body.Bytes(), "group.owner_required")

	rr = env.do(http.MethodPatch, ownerPath, env.adminToken, map[string]any{
		"data": map[string]any{"attributes": map[string]any{"role": models.GroupRoleUser}},
	})
	c.Assert(rr.Code, qt.Equals, http.StatusForbidden)
	assertErrorCode(t, c, rr.Body.Bytes(), "group.owner_required")
}

func TestGroupMemberRoles_ViewerAndUserManageNobody(t *testing.T) {
	c := qt.New(t)
	env := newMemberRolesEnv(c)

	for _, callerRole := range []models.GroupRole{models.GroupRoleViewer, models.GroupRoleUser} {
		caller := env.join(c, callerRole)
		for _, targetRole := range allGroupRoles {
			t.Run(string(callerRole)+" and "+string(targetRole), func(t *testing.T) {
				c := qt.New(t)
				target := env.join(c, targetRole)
				for _, newRole := range allGroupRoles {
					c.Assert(env.changeRole(caller, target, newRole).Code, qt.Equals, http.StatusForbidden)
				}
				c.Assert(env.remove(caller, target).Code, qt.Equals, http.StatusForbidden)
				c.Assert(env.role(target), qt.Equals, targetRole)
			})
		}
	}
}

// A member who has left or was removed meanwhile, and a user who never was in
// the group.
func TestGroupMemberRoles_NotAMember(t *testing.T) {
	c := qt.New(t)
	env := newMemberRolesEnv(c)
	removed := env.join(c, models.GroupRoleUser)
	c.Assert(env.remove(env.join(c, models.GroupRoleOwner), removed).Code, qt.Equals, http.StatusNoContent)
	unknown := roleMember{user: &models.User{TenantAwareEntityID: models.WithTenantAwareEntityID("no-such-user", env.group.TenantID)}}

	for _, callerRole := range []models.GroupRole{models.GroupRoleAdmin, models.GroupRoleOwner} {
		caller := env.join(c, callerRole)
		for name, target := range map[string]roleMember{"removed": removed, "unknown": unknown} {
			t.Run(string(callerRole)+" and a user who is "+name, func(t *testing.T) {
				c := qt.New(t)
				for _, rr := range []*httptest.ResponseRecorder{
					env.changeRole(caller, target, models.GroupRoleViewer),
					env.changeRole(caller, target, models.GroupRoleOwner),
					env.remove(caller, target),
				} {
					c.Assert(rr.Code, qt.Equals, http.StatusNotFound, qt.Commentf("body=%s", rr.Body.String()))
					assertErrorCode(t, c, rr.Body.Bytes(), "group.member_not_found")
				}
			})
		}
	}
}

func TestGroupMemberRoles_OwnRow(t *testing.T) {
	c := qt.New(t)
	env := newMemberRolesEnv(c)

	t.Run("an owner steps down", func(t *testing.T) {
		c := qt.New(t)
		owner := env.join(c, models.GroupRoleOwner)
		c.Assert(env.changeRole(owner, owner, models.GroupRoleAdmin).Code, qt.Equals, http.StatusOK)
		c.Assert(env.role(owner), qt.Equals, models.GroupRoleAdmin)

		rr := env.changeRole(owner, owner, models.GroupRoleOwner)
		c.Assert(rr.Code, qt.Equals, http.StatusForbidden)
		assertErrorCode(t, c, rr.Body.Bytes(), "group.owner_required")
		c.Assert(env.role(owner), qt.Equals, models.GroupRoleAdmin)
	})

	t.Run("an admin steps down", func(t *testing.T) {
		c := qt.New(t)
		admin := env.join(c, models.GroupRoleAdmin)
		c.Assert(env.changeRole(admin, admin, models.GroupRoleUser).Code, qt.Equals, http.StatusOK)
		c.Assert(env.role(admin), qt.Equals, models.GroupRoleUser)
	})

	for _, role := range allGroupRoles {
		t.Run("a member with the role "+string(role)+" leaves", func(t *testing.T) {
			c := qt.New(t)
			member := env.join(c, role)
			c.Assert(env.do(http.MethodPost, "/leave", member.token, nil).Code, qt.Equals, http.StatusNoContent)
			c.Assert(env.role(member), qt.Equals, models.GroupRole(""))
		})
	}
}

// Two owners change each other to admin at the same time. The request that
// comes second is one of an administrator about an owner, whatever its
// caller was when it arrived.
func TestGroupMemberRoles_TwoOwnersChangeEachOtherAtOnce(t *testing.T) {
	c := qt.New(t)
	env := newMemberRolesEnv(c)

	for range 20 {
		first, second := env.join(c, models.GroupRoleOwner), env.join(c, models.GroupRoleOwner)
		responses := make([]*httptest.ResponseRecorder, 2)
		start := make(chan struct{})
		var wg sync.WaitGroup
		wg.Go(func() {
			<-start
			responses[0] = env.changeRole(first, second, models.GroupRoleAdmin)
		})
		wg.Go(func() {
			<-start
			responses[1] = env.changeRole(second, first, models.GroupRoleAdmin)
		})
		close(start)
		wg.Wait()

		winner, loser := responses[0], responses[1]
		if winner.Code != http.StatusOK {
			winner, loser = loser, winner
		}
		c.Assert(winner.Code, qt.Equals, http.StatusOK, qt.Commentf("body=%s", winner.Body.String()))
		c.Assert(loser.Code, qt.Equals, http.StatusForbidden, qt.Commentf("body=%s", loser.Body.String()))
		assertErrorCode(t, c, loser.Body.Bytes(), "group.owner_required")
	}
}

// An invitation gives any role below owner. The create route refuses the
// owner role, and one that is stored with it anyway is neither sent again
// nor accepted.
func TestGroupInvites_DoNotGiveTheOwnerRole(t *testing.T) {
	c := qt.New(t)
	env := newMemberRolesEnv(c)
	ctx := context.Background()
	invites := env.params.FactorySet.GroupInviteRegistry
	owner, admin := env.join(c, models.GroupRoleOwner), env.join(c, models.GroupRoleAdmin)
	guest := createTestUserDirect(c, env.params, env.group.TenantID, "guest@example.com", true, false)

	for name, caller := range map[string]roleMember{"owner": owner, "admin": admin} {
		t.Run(name+" creates", func(t *testing.T) {
			c := qt.New(t)
			rr := env.do(http.MethodPost, "/invites", caller.token, map[string]any{
				"data": map[string]any{"type": "invites", "attributes": map[string]any{"role": models.GroupRoleOwner}},
			})
			c.Assert(rr.Code, qt.Equals, http.StatusUnprocessableEntity)
			stored := must.Must(invites.ListActiveByGroup(ctx, env.group.ID))
			c.Assert(stored, qt.HasLen, 0)
		})
	}

	invite := must.Must(invites.Create(ctx, models.GroupInvite{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: env.group.TenantID},
		GroupID:             env.group.ID,
		Token:               must.Must(models.GenerateInviteToken()),
		CreatedBy:           admin.user.ID,
		ExpiresAt:           time.Now().Add(time.Hour),
		Role:                models.GroupRoleOwner,
		InviteeEmail:        new(guest.Email),
	}))

	t.Run("resend", func(t *testing.T) {
		c := qt.New(t)
		rr := env.do(http.MethodPost, "/invites/"+invite.ID+"/resend", admin.token, nil)
		c.Assert(rr.Code, qt.Equals, http.StatusUnprocessableEntity)
		assertErrorCode(t, c, rr.Body.Bytes(), "invite.owner_role")
		c.Assert(must.Must(invites.Get(ctx, invite.ID)).Token, qt.Equals, invite.Token)
	})

	t.Run("accept", func(t *testing.T) {
		c := qt.New(t)
		req := httptest.NewRequest(http.MethodPost, "/api/v1/invites/"+invite.Token+"/accept", http.NoBody)
		req.Header.Set("Authorization", "Bearer "+createTestJWTToken(guest.ID))
		rr := httptest.NewRecorder()
		env.handler.ServeHTTP(rr, req)
		c.Assert(rr.Code, qt.Equals, http.StatusUnprocessableEntity, qt.Commentf("body=%s", rr.Body.String()))
		assertErrorCode(t, c, rr.Body.Bytes(), "invite.owner_role")
		c.Assert(must.Must(invites.Get(ctx, invite.ID)).IsUsed(), qt.IsFalse)
		memberships := must.Must(env.params.FactorySet.GroupMembershipRegistry.ListByUser(ctx, guest.TenantID, guest.ID))
		c.Assert(memberships, qt.HasLen, 0)
	})
}

// Whoever accepts an invitation to a group that is being deleted is told so,
// and the invitation stays unused.
func TestAcceptInvite_GroupBeingDeleted(t *testing.T) {
	c := qt.New(t)
	env := newMemberRolesEnv(c)
	ctx := context.Background()
	groups, invites := env.params.FactorySet.LocationGroupRegistry, env.params.FactorySet.GroupInviteRegistry
	owner := env.join(c, models.GroupRoleOwner)
	guest := createTestUserDirect(c, env.params, env.group.TenantID, "guest@example.com", true, false)
	invite := must.Must(invites.Create(ctx, models.GroupInvite{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: env.group.TenantID},
		GroupID:             env.group.ID,
		Token:               must.Must(models.GenerateInviteToken()),
		CreatedBy:           owner.user.ID,
		ExpiresAt:           time.Now().Add(time.Hour),
		Role:                models.GroupRoleUser,
	}))
	_, _, err := groups.MarkPendingDeletion(ctx, env.group.ID, time.Now())
	c.Assert(err, qt.IsNil)

	req := httptest.NewRequest(http.MethodPost, "/api/v1/invites/"+invite.Token+"/accept", http.NoBody)
	req.Header.Set("Authorization", "Bearer "+createTestJWTToken(guest.ID))
	rr := httptest.NewRecorder()
	env.handler.ServeHTTP(rr, req)

	c.Assert(rr.Code, qt.Equals, http.StatusUnprocessableEntity, qt.Commentf("body=%s", rr.Body.String()))
	assertErrorCode(t, c, rr.Body.Bytes(), "group.not_active")
	c.Assert(must.Must(invites.Get(ctx, invite.ID)).IsUsed(), qt.IsFalse)
}
