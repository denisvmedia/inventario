package registrytest

import (
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// RunUserPurgeOwnerContract checks that a purge of a user never leaves the
// other members of a group without an owner: it is refused as a whole when
// the user is the only owner of one of their groups that has other members.
// newEnv is called once per subtest and must return a group without members
// and the factory set it is in.
func RunUserPurgeOwnerContract(t *testing.T, newEnv func(t *testing.T) (GroupActorEnv, *registry.FactorySet)) {
	t.Helper()

	cases := []struct {
		name   string
		role   models.GroupRole
		others []models.GroupRole
		want   error
	}{
		{"the only owner of a group with an admin", models.GroupRoleOwner, []models.GroupRole{models.GroupRoleAdmin}, registry.ErrLastOwner},
		{"the only owner of a group with a viewer", models.GroupRoleOwner, []models.GroupRole{models.GroupRoleViewer}, registry.ErrLastOwner},
		{"one of two owners", models.GroupRoleOwner, []models.GroupRole{models.GroupRoleOwner, models.GroupRoleUser}, nil},
		{"an owner who is alone", models.GroupRoleOwner, nil, nil},
		{"an admin", models.GroupRoleAdmin, []models.GroupRole{models.GroupRoleOwner}, nil},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			env, fs := newEnv(t)
			member := env.Join(tc.role)
			for _, role := range tc.others {
				env.Join(role)
			}
			// The user is in a second group too, which has an owner.
			second := env.JoinAnother(models.GroupRoleOwner)
			_, err := env.Memberships.Create(env.Ctx, models.GroupMembership{
				TenantAwareEntityID: models.TenantAwareEntityID{TenantID: second.TenantID},
				GroupID:             second.GroupID,
				MemberUserID:        member.MemberUserID,
				Role:                models.GroupRoleUser,
			})
			c.Assert(err, qt.IsNil)
			_, err = fs.RefreshTokenRegistry.Create(env.Ctx, models.RefreshToken{
				TenantUserAwareEntityID: models.WithTenantUserAwareEntityID("", member.TenantID, member.MemberUserID),
				TokenHash:               "purged-member",
				ExpiresAt:               time.Now().Add(time.Hour),
			})
			c.Assert(err, qt.IsNil)

			err = fs.UserPurger.PurgeUserDependents(env.Ctx, member.TenantID, member.MemberUserID)
			memberships, listErr := env.Memberships.ListByUser(env.Ctx, member.TenantID, member.MemberUserID)
			c.Assert(listErr, qt.IsNil)
			sessions, listErr := fs.RefreshTokenRegistry.GetByUserID(env.Ctx, member.MemberUserID)
			c.Assert(listErr, qt.IsNil)
			if tc.want != nil {
				c.Assert(err, qt.ErrorIs, tc.want)
				c.Assert(memberships, qt.HasLen, 2)
				c.Assert(sessions, qt.HasLen, 1)
				return
			}
			c.Assert(err, qt.IsNil)
			c.Assert(memberships, qt.HasLen, 0)
			c.Assert(sessions, qt.HasLen, 0)
		})
	}
}
