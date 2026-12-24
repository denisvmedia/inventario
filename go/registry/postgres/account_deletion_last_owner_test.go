package postgres_test

import (
	"context"
	"fmt"
	"slices"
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
	"go.5x5.cz/inventario/services"
	"go.5x5.cz/inventario/services/admin"
)

// accountDeletions are the ways an account is deleted: by the user and by an
// operator.
var accountDeletions = map[string]func(c *qt.C, fs *registry.FactorySet, user *models.User) error{
	"the user": func(c *qt.C, fs *registry.FactorySet, user *models.User) error {
		purge := services.NewGroupPurgeService(fs, services.NewFileService(fs, newPostgresFileUploadLocation(c)))
		return services.NewAccountDeletionService(fs, purge, nil).DeleteAccount(context.Background(), user.TenantID, user.ID)
	},
	"an operator": func(_ *qt.C, fs *registry.FactorySet, user *models.User) error {
		return admin.NewServiceWithFactorySet(fs).DeleteUser(context.Background(), user.ID)
	},
}

// One of two owners stops being an owner while the account of the other is
// being deleted. The deletion counts the owners again under the lock of the
// group and is refused, so the group keeps an owner. That holds whatever
// default_transaction_isolation says, so the deletion runs on connections
// whose default is REPEATABLE READ.
func TestAccountDeletion_Postgres_TheOtherOwnerGoesMeanwhile(t *testing.T) {
	changes := map[string]string{
		"leaves":           `DELETE FROM group_memberships WHERE id = $1`,
		"becomes an admin": `UPDATE group_memberships SET role = 'admin' WHERE id = $1`,
	}
	for by, deleteAccount := range accountDeletions {
		for change, query := range changes {
			t.Run(fmt.Sprintf("the other owner %s, deleted by %s", change, by), func(t *testing.T) {
				c := qt.New(t)
				env, fs, groupID := newGroupActorEnv(t)
				ctx := env.Ctx
				other, deleted := env.Join(models.GroupRoleOwner), env.Join(models.GroupRoleOwner)
				env.Join(models.GroupRoleUser)
				user := must.Must(fs.UserRegistry.Get(ctx, deleted.MemberUserID))

				dsn := skipIfNoPostgreSQL(t)
				pool, err := getOrCreatePool(dsn)
				c.Assert(err, qt.IsNil)
				db := sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx")
				going, err := db.BeginTxx(ctx, nil)
				c.Assert(err, qt.IsNil)
				defer func() { _ = going.Rollback() }()
				_, err = going.ExecContext(ctx, `SELECT pg_advisory_xact_lock(hashtext('group_membership_leave'), hashtext($1))`, groupID)
				c.Assert(err, qt.IsNil)
				_, err = going.ExecContext(ctx, query, other.ID)
				c.Assert(err, qt.IsNil)

				answer := make(chan error, 1)
				go func() { answer <- deleteAccount(c, postgres.NewFactorySet(repeatableReadDB(c, dsn)), user) }()
				waitForLockWaiters(c, db, 1, answer)
				c.Assert(going.Commit(), qt.IsNil)

				select {
				case err := <-answer:
					c.Assert(err, qt.ErrorIs, services.ErrAccountSoleOwnerOfSharedGroup)
				case <-time.After(30 * time.Second):
					c.Fatal("the deletion did not return after the change committed")
				}
				kept, err := fs.GroupMembershipRegistry.Get(ctx, deleted.ID)
				c.Assert(err, qt.IsNil)
				c.Assert(kept.Role, qt.Equals, models.GroupRoleOwner)
			})
		}
	}
}

// The accounts of the two owners of several groups are deleted at the same
// time. One deletion goes through, the other is refused, and neither waits
// for the other forever.
func TestAccountDeletion_Postgres_BothOwnersAtOnce(t *testing.T) {
	c := qt.New(t)
	env, fs, _ := newGroupActorEnv(t)
	ctx := env.Ctx
	creator := env.Join(models.GroupRoleOwner)
	tenantID := creator.TenantID

	for round := range 5 {
		owners := [2]*models.User{}
		for i := range owners {
			owners[i] = createPGTenantUser(c, fs, tenantID, fmt.Sprintf("owner-%d-%d@test-org.com", round, i))
		}
		var groupIDs []string
		for range 4 {
			groupID := mustCreateActiveGroup(c, ctx, fs, tenantID, creator.MemberUserID)
			must.Must(fs.GroupMembershipRegistry.Create(ctx, membershipFor(tenantID, groupID, creator.MemberUserID, models.GroupRoleUser)))
			groupIDs = append(groupIDs, groupID)
		}
		// The second owner joins the groups in the opposite order.
		for i, owner := range owners {
			for _, groupID := range groupIDs {
				must.Must(fs.GroupMembershipRegistry.Create(ctx, membershipFor(tenantID, groupID, owner.ID, models.GroupRoleOwner)))
			}
			if i == 0 {
				slices.Reverse(groupIDs)
			}
		}

		var errs [2]error
		start := make(chan struct{})
		var wg sync.WaitGroup
		for i, owner := range owners {
			wg.Go(func() {
				<-start
				errs[i] = accountDeletions["the user"](c, fs, owner)
			})
		}
		close(start)
		wg.Wait()

		deleted := 0
		if errs[0] != nil {
			deleted = 1
		}
		c.Assert(errs[deleted], qt.IsNil)
		c.Assert(errs[1-deleted], qt.ErrorIs, services.ErrAccountSoleOwnerOfSharedGroup)
		for _, groupID := range groupIDs {
			kept, err := fs.GroupMembershipRegistry.GetByGroupAndUser(ctx, groupID, owners[1-deleted].ID)
			c.Assert(err, qt.IsNil)
			c.Assert(kept.Role, qt.Equals, models.GroupRoleOwner)
		}
	}
}
