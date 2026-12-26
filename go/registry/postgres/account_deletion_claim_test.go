package postgres_test

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres"
	"go.5x5.cz/inventario/services"
)

// newClaimFixture is newLeftAloneFixture after the other owner has left: the
// user is the only member of the group. It also returns somebody who can join.
func newClaimFixture(t *testing.T) (*leftAloneFixture, *models.User) {
	t.Helper()
	c := qt.New(t)
	f := newLeftAloneFixture(t)
	c.Assert(f.fs.GroupMembershipRegistry.DeleteWithMemberInvariants(
		f.env.Ctx, registry.ActingMember(f.other.MemberUserID), f.other.ID), qt.IsNil)
	return f, createPGTenantUser(c, f.fs, f.user.TenantID, "newcomer@test-org.com")
}

func (f *leftAloneFixture) groupService(fs *registry.FactorySet) *services.GroupService {
	svc := services.NewGroupService(fs.LocationGroupRegistry, fs.GroupMembershipRegistry, fs.GroupInviteRegistry)
	svc.SetUserRegistry(fs.UserRegistry)
	return svc
}

// answerOf waits for a call that runs in another goroutine.
func answerOf(c *qt.C, answer <-chan error) error {
	c.Helper()
	select {
	case err := <-answer:
		return err
	case <-time.After(30 * time.Second):
		c.Fatal("the call did not return after the other transaction ended")
		return nil
	}
}

// Somebody joins the group after the deletion found it private: the
// membership is inserted and not committed when the deletion claims the
// group. The claim waits for it and counts it, also when the insert did not
// take the membership lock, as in a release that does not know the claim. The
// deletion runs on connections whose transactions default to REPEATABLE READ.
func TestAccountDeletion_Postgres_KeepsAGroupSomebodyJoinsMeanwhile(t *testing.T) {
	for name, locks := range map[string]bool{
		"under the membership lock":   true,
		"without the membership lock": false,
	} {
		t.Run(name, func(t *testing.T) {
			c := qt.New(t)
			f, newcomer := newClaimFixture(t)
			joining, err := f.db.BeginTxx(f.env.Ctx, nil)
			c.Assert(err, qt.IsNil)
			defer func() { _ = joining.Rollback() }()
			if locks {
				_, err = joining.ExecContext(f.env.Ctx, `SELECT pg_advisory_xact_lock(hashtext('group_membership_leave'), hashtext($1))`, f.group.ID)
				c.Assert(err, qt.IsNil)
			}
			_, err = joining.ExecContext(f.env.Ctx,
				`INSERT INTO group_memberships (id, uuid, tenant_id, group_id, member_user_id, role, joined_at)
				 VALUES (gen_random_uuid()::text, gen_random_uuid()::text, $1, $2, $3, $4, now())`,
				f.user.TenantID, f.group.ID, newcomer.ID, models.GroupRoleUser)
			c.Assert(err, qt.IsNil)

			fs := postgres.NewFactorySet(repeatableReadDB(c, f.dsn))
			answer := make(chan error, 1)
			go func() { answer <- f.deleteAccount(fs, f.user) }()
			waitForLockWaiters(c, f.db, 1, answer)
			c.Assert(joining.Commit(), qt.IsNil)
			c.Assert(answerOf(c, answer), qt.ErrorIs, services.ErrAccountSoleOwnerOfSharedGroup)

			kept, err := f.fs.LocationGroupRegistry.Get(f.env.Ctx, f.group.ID)
			c.Assert(err, qt.IsNil)
			c.Assert(kept.Status, qt.Equals, models.LocationGroupStatusActive)
			c.Assert(must.Must(f.fs.GroupMembershipRegistry.ListByGroup(f.env.Ctx, f.group.ID)), qt.HasLen, 2)
			c.Assert(f.blobExists(c, f.blobPath), qt.IsTrue)
			_, err = f.fs.UserRegistry.Get(f.env.Ctx, f.user.ID)
			c.Assert(err, qt.IsNil)
		})
	}
}

// Whoever joins a group while it is being claimed waits for the claim and is
// refused, with and without a limit on the groups of a user. The join runs on
// connections whose transactions default to REPEATABLE READ.
func TestGroupMembershipRegistry_Postgres_NobodyJoinsAGroupBeingClaimed(t *testing.T) {
	joins := map[string]func(ctx context.Context, fs *registry.FactorySet, membership models.GroupMembership) error{
		"Create": func(ctx context.Context, fs *registry.FactorySet, membership models.GroupMembership) error {
			_, err := fs.GroupMembershipRegistry.Create(ctx, membership)
			return err
		},
		"CreateUnderCap": func(ctx context.Context, fs *registry.FactorySet, membership models.GroupMembership) error {
			_, _, err := fs.GroupMembershipRegistry.CreateUnderCap(ctx, membership, 100)
			return err
		},
	}
	for name, join := range joins {
		t.Run(name, func(t *testing.T) {
			c := qt.New(t)
			f, newcomer := newClaimFixture(t)
			claim, err := f.db.BeginTxx(f.env.Ctx, nil)
			c.Assert(err, qt.IsNil)
			defer func() { _ = claim.Rollback() }()
			_, err = claim.ExecContext(f.env.Ctx, `SELECT pg_advisory_xact_lock(hashtext('group_membership_leave'), hashtext($1))`, f.group.ID)
			c.Assert(err, qt.IsNil)
			_, err = claim.ExecContext(f.env.Ctx, `UPDATE location_groups SET status = 'pending_deletion' WHERE id = $1`, f.group.ID)
			c.Assert(err, qt.IsNil)

			fs := postgres.NewFactorySet(repeatableReadDB(c, f.dsn))
			answer := make(chan error, 1)
			go func() {
				answer <- join(context.Background(), fs, membershipFor(f.user.TenantID, f.group.ID, newcomer.ID, models.GroupRoleUser))
			}()
			waitForLockWaiters(c, f.db, 1, answer)
			c.Assert(claim.Commit(), qt.IsNil)
			c.Assert(answerOf(c, answer), qt.ErrorIs, registry.ErrGroupNotActive)
			c.Assert(must.Must(f.fs.GroupMembershipRegistry.ListByGroup(f.env.Ctx, f.group.ID)), qt.HasLen, 1)
		})
	}
}

// aroundGroupPurge runs before and after around the deletion of the rows of a
// group.
type aroundGroupPurge struct {
	registry.GroupPurger
	before, after func()
}

func (p aroundGroupPurge) PurgeGroupDependents(ctx context.Context, tenantID, groupID string) error {
	p.before()
	if err := p.GroupPurger.PurgeGroupDependents(ctx, tenantID, groupID); err != nil {
		return err
	}
	p.after()
	return nil
}

// Somebody tries to join the group before its rows are deleted, and again
// between them and the row of the group. Both are refused, and the group goes
// with the account.
func TestAccountDeletion_Postgres_NobodyJoinsDuringThePurge(t *testing.T) {
	c := qt.New(t)
	f, newcomer := newClaimFixture(t)
	fs := postgres.NewFactorySet(f.db)
	asked := 0
	join := func() {
		asked++
		_, err := f.groupService(f.fs).AddMember(f.env.Ctx, newcomer.TenantID, f.group.ID, newcomer.ID, models.GroupRoleUser)
		c.Assert(err, qt.ErrorIs, services.ErrGroupNotActive)
	}
	fs.GroupPurger = aroundGroupPurge{fs.GroupPurger, join, join}

	c.Assert(f.deleteAccount(fs, f.user), qt.IsNil)
	c.Assert(asked, qt.Equals, 2)

	_, err := f.fs.LocationGroupRegistry.Get(f.env.Ctx, f.group.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
	_, err = f.fs.UserRegistry.Get(f.env.Ctx, f.user.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
	c.Assert(f.blobExists(c, f.blobPath), qt.IsFalse)
}

// The request is canceled after the rows of the group are deleted and before
// the row of the group is. The next attempt deletes the account, before and
// after the group purge worker finished the group. An emptied group that
// somebody else created does not hold it up and is left to the worker.
func TestAccountDeletion_Postgres_AgainAfterACanceledPurge(t *testing.T) {
	for name, creator := range map[string]func(f *leftAloneFixture) string{
		"created by the deleted user": leftAloneCreators["the deleted user"],
		"created by somebody else":    leftAloneCreators["a user who left ago"],
	} {
		for _, workerRuns := range []bool{false, true} {
			if workerRuns {
				name += ", then the worker runs"
			}
			t.Run(name, func(t *testing.T) {
				c := qt.New(t)
				f, _ := newClaimFixture(t)
				f.setCreator(c, creator(f))
				ctx, cancel := context.WithCancel(f.env.Ctx)
				defer cancel()
				fs := postgres.NewFactorySet(f.db)
				fs.GroupPurger = aroundGroupPurge{fs.GroupPurger, func() {}, cancel}
				purge := services.NewGroupPurgeService(fs, services.NewFileService(fs, f.uploadLocation))

				err := services.NewAccountDeletionService(fs, purge, nil).DeleteAccount(ctx, f.user.TenantID, f.user.ID)
				c.Assert(err, qt.ErrorIs, context.Canceled)
				left, err := f.fs.LocationGroupRegistry.Get(f.env.Ctx, f.group.ID)
				c.Assert(err, qt.IsNil)
				c.Assert(left.Status, qt.Equals, models.LocationGroupStatusPendingDeletion)
				c.Assert(must.Must(f.fs.GroupMembershipRegistry.ListByGroup(f.env.Ctx, f.group.ID)), qt.HasLen, 0)

				runWorker := func() {
					worker := services.NewGroupPurgeService(f.fs, services.NewFileService(f.fs, f.uploadLocation))
					_, failed, err := worker.PurgeOnce(f.env.Ctx)
					c.Assert(err, qt.IsNil)
					c.Assert(failed, qt.Equals, 0)
				}
				if workerRuns {
					runWorker()
				}

				c.Assert(f.deleteAccount(f.fs, f.user), qt.IsNil)
				_, err = f.fs.UserRegistry.Get(f.env.Ctx, f.user.ID)
				c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
				runWorker()
				_, err = f.fs.LocationGroupRegistry.Get(f.env.Ctx, f.group.ID)
				c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
			})
		}
	}
}
