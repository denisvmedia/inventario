package postgres_test

import (
	"context"
	"fmt"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"
	"github.com/jackc/pgx/v5/stdlib"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres"
	"go.5x5.cz/inventario/registry/registrytest"
	"go.5x5.cz/inventario/services"
)

// newGroupActorEnv returns a group without members in a clean database.
func newGroupActorEnv(t *testing.T) (env registrytest.GroupActorEnv, fs *registry.FactorySet, groupID string) {
	t.Helper()
	c := qt.New(t)
	ctx := context.Background()
	fs = setupCleanPostgresFactorySet(t)
	tenant := must.Must(fs.TenantRegistry.Create(ctx, models.Tenant{Name: "Roles", Slug: "roles", Status: models.TenantStatusActive}))
	creator := createPGTenantUser(c, fs, tenant.ID, "creator@test-org.com")
	groupID = mustCreateActiveGroup(c, ctx, fs, tenant.ID, creator.ID)
	anotherID := mustCreateActiveGroup(c, ctx, fs, tenant.ID, creator.ID)

	users := 0
	join := func(groupID string) func(models.GroupRole) *models.GroupMembership {
		return func(role models.GroupRole) *models.GroupMembership {
			users++
			user := createPGTenantUser(c, fs, tenant.ID, fmt.Sprintf("member-%d@test-org.com", users))
			return must.Must(fs.GroupMembershipRegistry.Create(ctx, membershipFor(tenant.ID, groupID, user.ID, role)))
		}
	}
	env = registrytest.GroupActorEnv{
		Ctx: ctx, Memberships: fs.GroupMembershipRegistry, Join: join(groupID), JoinAnother: join(anotherID),
	}
	return env, fs, groupID
}

func TestGroupActorContract_Postgres(t *testing.T) {
	registrytest.RunGroupActorContract(t, func(t *testing.T) registrytest.GroupActorEnv {
		env, _, _ := newGroupActorEnv(t)
		return env
	})
}

func TestUserPurgeOwnerContract_Postgres(t *testing.T) {
	registrytest.RunUserPurgeOwnerContract(t, func(t *testing.T) (registrytest.GroupActorEnv, *registry.FactorySet) {
		env, fs, _ := newGroupActorEnv(t)
		return env, fs
	})
}

func TestUserPurgeRefusalOrderContract_Postgres(t *testing.T) {
	registrytest.RunUserPurgeRefusalOrderContract(t, func(t *testing.T) (registrytest.GroupActorEnv, *registry.FactorySet) {
		env, fs, _ := newGroupActorEnv(t)
		return env, fs
	})
}

func TestClaimPrivateGroupsContract_Postgres(t *testing.T) {
	registrytest.RunClaimPrivateGroupsContract(t, func(t *testing.T) (registrytest.GroupActorEnv, *registry.FactorySet) {
		env, fs, _ := newGroupActorEnv(t)
		return env, fs
	})
}

// A role that changes while a request waits for the lock of the group counts
// as it is when the request gets the lock, for the caller and for the member
// the request is about. That holds whatever default_transaction_isolation
// says, so the requests run on connections whose default is REPEATABLE READ.
func TestGroupMemberRoles_Postgres_RoleChangesWhileARequestWaits(t *testing.T) {
	type members struct{ caller, target *models.GroupMembership }
	changeTo := func(role models.GroupRole) func(context.Context, *services.GroupService, string, members) error {
		return func(ctx context.Context, svc *services.GroupService, groupID string, m members) error {
			_, err := svc.UpdateMemberRole(ctx, registry.ActingMember(m.caller.MemberUserID), groupID, m.target.MemberUserID, role)
			return err
		}
	}
	remove := func(ctx context.Context, svc *services.GroupService, groupID string, m members) error {
		return svc.RemoveMember(ctx, registry.ActingMember(m.caller.MemberUserID), groupID, m.target.MemberUserID)
	}
	callerOf := func(m members) *models.GroupMembership { return m.caller }
	targetOf := func(m members) *models.GroupMembership { return m.target }

	cases := []struct {
		name string
		// The roles when the request starts.
		caller, target models.GroupRole
		request        func(context.Context, *services.GroupService, string, members) error
		// The change that commits while the request waits.
		changed func(members) *models.GroupMembership
		role    models.GroupRole
		want    error
		// The role the target has at the end.
		wantRole models.GroupRole
	}{
		{"an owner becomes an admin and makes an owner", models.GroupRoleOwner, models.GroupRoleUser,
			changeTo(models.GroupRoleOwner), callerOf, models.GroupRoleAdmin, services.ErrGroupOwnerRequired, models.GroupRoleUser},
		{"an owner becomes an admin and removes an owner", models.GroupRoleOwner, models.GroupRoleOwner,
			remove, callerOf, models.GroupRoleAdmin, services.ErrGroupOwnerRequired, models.GroupRoleOwner},
		{"a user becomes an owner and an admin changes them", models.GroupRoleAdmin, models.GroupRoleUser,
			changeTo(models.GroupRoleViewer), targetOf, models.GroupRoleOwner, services.ErrGroupOwnerRequired, models.GroupRoleOwner},
		{"a user becomes an owner and an admin removes them", models.GroupRoleAdmin, models.GroupRoleUser,
			remove, targetOf, models.GroupRoleOwner, services.ErrGroupOwnerRequired, models.GroupRoleOwner},
		{"an admin becomes a user and changes a member", models.GroupRoleAdmin, models.GroupRoleUser,
			changeTo(models.GroupRoleViewer), callerOf, models.GroupRoleUser, services.ErrNotGroupAdmin, models.GroupRoleUser},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			env, fs, groupID := newGroupActorEnv(t)
			ctx := env.Ctx
			env.Join(models.GroupRoleOwner)
			m := members{caller: env.Join(tc.caller), target: env.Join(tc.target)}
			dsn := skipIfNoPostgreSQL(t)
			requests := postgres.NewFactorySet(repeatableReadDB(c, dsn))
			svc := services.NewGroupService(requests.LocationGroupRegistry, requests.GroupMembershipRegistry, requests.GroupInviteRegistry)

			pool, err := getOrCreatePool(dsn)
			c.Assert(err, qt.IsNil)
			db := sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx")
			change, err := db.BeginTxx(ctx, nil)
			c.Assert(err, qt.IsNil)
			defer func() { _ = change.Rollback() }()
			_, err = change.ExecContext(ctx, `SELECT pg_advisory_xact_lock(hashtext('group_membership_leave'), hashtext($1))`, groupID)
			c.Assert(err, qt.IsNil)
			_, err = change.ExecContext(ctx, `UPDATE group_memberships SET role = $1 WHERE id = $2`, string(tc.role), tc.changed(m).ID)
			c.Assert(err, qt.IsNil)

			answer := make(chan error, 1)
			go func() { answer <- tc.request(ctx, svc, groupID, m) }()
			waitForLockWaiters(c, db, 1, answer)

			c.Assert(change.Commit(), qt.IsNil)
			select {
			case err := <-answer:
				c.Assert(err, qt.ErrorIs, tc.want)
			case <-time.After(30 * time.Second):
				c.Fatal("the request did not return after the change committed")
			}
			stored, err := fs.GroupMembershipRegistry.Get(ctx, m.target.ID)
			c.Assert(err, qt.IsNil)
			c.Assert(stored.Role, qt.Equals, tc.wantRole)
		})
	}
}

// Two owners change each other to admin at the same time. The second change
// is one of an administrator about an owner, so exactly one goes through.
func TestGroupMemberRoles_Postgres_TwoOwnersChangeEachOtherAtOnce(t *testing.T) {
	c := qt.New(t)
	env, fs, groupID := newGroupActorEnv(t)
	env.Join(models.GroupRoleOwner)
	svc := services.NewGroupService(fs.LocationGroupRegistry, fs.GroupMembershipRegistry, fs.GroupInviteRegistry)

	for range 10 {
		pair := [2]*models.GroupMembership{env.Join(models.GroupRoleOwner), env.Join(models.GroupRoleOwner)}
		var errs [2]error
		start := make(chan struct{})
		var wg sync.WaitGroup
		for i := range pair {
			wg.Go(func() {
				<-start
				_, errs[i] = svc.UpdateMemberRole(env.Ctx, registry.ActingMember(pair[i].MemberUserID), groupID, pair[1-i].MemberUserID, models.GroupRoleAdmin)
			})
		}
		close(start)
		wg.Wait()

		winner := 0
		if errs[0] != nil {
			winner = 1
		}
		c.Assert(errs[winner], qt.IsNil)
		c.Assert(errs[1-winner], qt.ErrorIs, services.ErrGroupOwnerRequired)
		kept, err := fs.GroupMembershipRegistry.Get(env.Ctx, pair[winner].ID)
		c.Assert(err, qt.IsNil)
		c.Assert(kept.Role, qt.Equals, models.GroupRoleOwner)
	}
}
