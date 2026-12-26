package services_test

import (
	"context"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// meanwhileClaims runs before and after around each claim of the private
// groups of a deleted account.
type meanwhileClaims struct {
	registry.GroupMembershipRegistry
	before, after func()
}

func (r meanwhileClaims) ClaimPrivateGroups(ctx context.Context, tenantID, userID string, groupIDs []string) error {
	r.before()
	if err := r.GroupMembershipRegistry.ClaimPrivateGroups(ctx, tenantID, userID, groupIDs); err != nil {
		return err
	}
	r.after()
	return nil
}

// meanwhileGroupPurger runs around each deletion of the rows of a group. An
// error of before keeps the rows, and one of after comes when they are gone.
type meanwhileGroupPurger struct {
	registry.GroupPurger
	before, after func() error
}

func (p meanwhileGroupPurger) PurgeGroupDependents(ctx context.Context, tenantID, groupID string) error {
	if err := p.before(); err != nil {
		return err
	}
	if err := p.GroupPurger.PurgeGroupDependents(ctx, tenantID, groupID); err != nil {
		return err
	}
	return p.after()
}

// canceledOnce returns context.Canceled to the first call only.
func canceledOnce() func() error {
	canceled := false
	return func() error {
		if canceled {
			return nil
		}
		canceled = true
		return context.Canceled
	}
}

func seedAccountInvite(c *qt.C, ctx context.Context, fs *registry.FactorySet, group *models.LocationGroup) *models.GroupInvite {
	c.Helper()
	return must.Must(fs.GroupInviteRegistry.Create(ctx, models.GroupInvite{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: group.TenantID},
		GroupID:             group.ID,
		Token:               must.Must(models.GenerateInviteToken()),
		CreatedBy:           group.CreatedBy,
		ExpiresAt:           time.Now().Add(time.Hour),
		Role:                models.GroupRoleUser,
	}))
}

// newAccountGroupService returns the service through which people join groups.
func newAccountGroupService(fs *registry.FactorySet) *services.GroupService {
	svc := services.NewGroupService(fs.LocationGroupRegistry, fs.GroupMembershipRegistry, fs.GroupInviteRegistry)
	svc.SetUserRegistry(fs.UserRegistry)
	return svc
}

// becomesPrivate are the ways in which the deletion finds a group private.
var becomesPrivate = map[string]func(c *qt.C, ctx context.Context, fs *registry.FactorySet, group *models.LocationGroup) (isPrivate func() bool){
	"private from the start": func(*qt.C, context.Context, *registry.FactorySet, *models.LocationGroup) func() bool {
		return func() bool { return true }
	},
	"private since the other owner left": func(c *qt.C, ctx context.Context, fs *registry.FactorySet, group *models.LocationGroup) func() bool {
		other := seedAccountUser(c, ctx, fs, "leaving@example.com")
		leaving, left := addAccountGroupMember(c, ctx, fs, group, other.ID), false
		fs.UserPurger = meanwhilePurger{fs.UserPurger, sync.OnceFunc(func() {
			c.Assert(fs.GroupMembershipRegistry.DeleteWithMemberInvariants(ctx, registry.ActingMember(other.ID), leaving.ID), qt.IsNil)
			left = true
		})}
		return func() bool { return left }
	},
}

// Somebody accepts an invitation after the deletion found the group private
// and before it claims the group. The group, its files and its new member
// stay, and the user, who is now the only owner of a shared group, is refused.
func TestAccountDeletionService_DeleteAccount_SomebodyJoinsBeforeTheClaim(t *testing.T) {
	for name, become := range becomesPrivate {
		t.Run(name, func(t *testing.T) {
			c := qt.New(t)
			ctx, fs, svc, uploadLocation := newAccountDeletionService(c)
			user := seedAccountUser(c, ctx, fs, "deleted@example.com")
			newcomer := seedAccountUser(c, ctx, fs, "newcomer@example.com")
			group := seedAccountGroupWithMember(c, ctx, fs, "claimed-group-slug-0000000000", user.ID, models.GroupRoleOwner)
			path := seedAccountGroupFile(c, ctx, fs, uploadLocation, group, "a user who left ago")
			invite := seedAccountInvite(c, ctx, fs, group)
			isPrivate := become(c, ctx, fs, group)
			join, joined := newAccountGroupService(fs), false
			fs.GroupMembershipRegistry = meanwhileClaims{fs.GroupMembershipRegistry, func() {
				if joined || !isPrivate() {
					return
				}
				joined = true
				_, err := join.AcceptInvite(ctx, invite.Token, newcomer.ID, newcomer.Email, newcomer.TenantID)
				c.Assert(err, qt.IsNil)
			}, func() {}}

			err := svc.DeleteAccount(ctx, user.TenantID, user.ID)
			c.Assert(err, qt.ErrorIs, services.ErrAccountSoleOwnerOfSharedGroup)
			c.Assert(joined, qt.IsTrue)

			kept, err := fs.LocationGroupRegistry.Get(ctx, group.ID)
			c.Assert(err, qt.IsNil)
			c.Assert(kept.Status, qt.Equals, models.LocationGroupStatusActive)
			c.Assert(must.Must(fs.GroupMembershipRegistry.ListByGroup(ctx, group.ID)), qt.HasLen, 2)
			c.Assert(must.Must(fs.FileRegistryFactory.CreateServiceRegistry().List(ctx)), qt.HasLen, 1)
			c.Assert(accountBlobExists(c, ctx, uploadLocation, path), qt.IsTrue)
			_, err = fs.UserRegistry.Get(ctx, user.ID)
			c.Assert(err, qt.IsNil)
		})
	}
}

// A user has two private groups, and somebody becomes an owner of one of them
// before the claim. Only the other group is deleted with the account.
func TestAccountDeletionService_DeleteAccount_AnOwnerJoinsOneOfTheGroupsBeforeTheClaim(t *testing.T) {
	c := qt.New(t)
	ctx, fs, svc, uploadLocation := newAccountDeletionService(c)
	user := seedAccountUser(c, ctx, fs, "deleted@example.com")
	newcomer := seedAccountUser(c, ctx, fs, "newcomer@example.com")
	private := seedAccountGroupWithMember(c, ctx, fs, "private-group-slug-0000000000", user.ID, models.GroupRoleOwner)
	joined := seedAccountGroupWithMember(c, ctx, fs, "joined-group-slug-00000000000", user.ID, models.GroupRoleOwner)
	path := seedAccountGroupFile(c, ctx, fs, uploadLocation, joined, newcomer.ID)
	join := newAccountGroupService(fs)
	fs.GroupMembershipRegistry = meanwhileClaims{fs.GroupMembershipRegistry, sync.OnceFunc(func() {
		_, err := join.AdminAddMember(ctx, joined.ID, joined.TenantID, newcomer.ID, newcomer.TenantID, models.GroupRoleOwner)
		c.Assert(err, qt.IsNil)
	}), func() {}}

	c.Assert(svc.DeleteAccount(ctx, user.TenantID, user.ID), qt.IsNil)

	_, err := fs.LocationGroupRegistry.Get(ctx, private.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
	kept, err := fs.LocationGroupRegistry.Get(ctx, joined.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(kept.Status, qt.Equals, models.LocationGroupStatusActive)
	members := must.Must(fs.GroupMembershipRegistry.ListByGroup(ctx, joined.ID))
	c.Assert(members, qt.HasLen, 1)
	c.Assert(members[0].MemberUserID, qt.Equals, newcomer.ID)
	c.Assert(accountBlobExists(c, ctx, uploadLocation, path), qt.IsTrue)
}

// Nobody joins a claimed group: not before its rows are deleted, and not
// between them and the row of the group.
func TestAccountDeletionService_DeleteAccount_NobodyJoinsAClaimedGroup(t *testing.T) {
	moments := map[string]func(fs *registry.FactorySet, meanwhile func()){
		"between the claim and the purge": func(fs *registry.FactorySet, meanwhile func()) {
			fs.GroupMembershipRegistry = meanwhileClaims{fs.GroupMembershipRegistry, func() {}, meanwhile}
		},
		"during the purge": func(fs *registry.FactorySet, meanwhile func()) {
			fs.GroupPurger = meanwhileGroupPurger{
				fs.GroupPurger, func() error { return nil }, func() error { meanwhile(); return nil },
			}
		},
	}
	for name, at := range moments {
		t.Run(name, func(t *testing.T) {
			c := qt.New(t)
			ctx, fs, svc, uploadLocation := newAccountDeletionService(c)
			user := seedAccountUser(c, ctx, fs, "deleted@example.com")
			newcomer := seedAccountUser(c, ctx, fs, "newcomer@example.com")
			group := seedAccountGroupWithMember(c, ctx, fs, "claimed-group-slug-0000000000", user.ID, models.GroupRoleOwner)
			path := seedAccountGroupFile(c, ctx, fs, uploadLocation, group, "a user who left ago")
			join, asked := newAccountGroupService(fs), false
			at(fs, func() {
				asked = true
				_, err := join.AddMember(ctx, newcomer.TenantID, group.ID, newcomer.ID, models.GroupRoleUser)
				c.Assert(err, qt.ErrorIs, services.ErrGroupNotActive)
				_, err = join.AdminAddMember(ctx, group.ID, group.TenantID, newcomer.ID, newcomer.TenantID, models.GroupRoleUser)
				c.Assert(err, qt.ErrorIs, services.ErrGroupNotActive)
			})

			c.Assert(svc.DeleteAccount(ctx, user.TenantID, user.ID), qt.IsNil)
			c.Assert(asked, qt.IsTrue)

			_, err := fs.LocationGroupRegistry.Get(ctx, group.ID)
			c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
			_, err = fs.UserRegistry.Get(ctx, user.ID)
			c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
			c.Assert(must.Must(fs.GroupMembershipRegistry.ListByUser(ctx, newcomer.TenantID, newcomer.ID)), qt.HasLen, 0)
			c.Assert(accountBlobExists(c, ctx, uploadLocation, path), qt.IsFalse)
		})
	}
}

// The request ends while the only group of the user is being purged. The user
// can delete the account again at once, and also after the group purge worker
// has finished the group.
func TestAccountDeletionService_DeleteAccount_AgainAfterAnInterruptedPurge(t *testing.T) {
	interruptions := map[string]func(fs *registry.FactorySet){
		"before the rows of the group are deleted": func(fs *registry.FactorySet) {
			fs.GroupPurger = meanwhileGroupPurger{fs.GroupPurger, canceledOnce(), func() error { return nil }}
		},
		"after the rows of the group are deleted": func(fs *registry.FactorySet) {
			fs.GroupPurger = meanwhileGroupPurger{fs.GroupPurger, func() error { return nil }, canceledOnce()}
		},
	}
	for interruption, interrupt := range interruptions {
		for _, workerRuns := range []bool{false, true} {
			name := interruption
			if workerRuns {
				name += ", then the worker runs"
			}
			t.Run(name, func(t *testing.T) {
				c := qt.New(t)
				ctx, fs, svc, uploadLocation := newAccountDeletionService(c)
				user := seedAccountUser(c, ctx, fs, "deleted@example.com")
				group := seedAccountGroupWithMember(c, ctx, fs, "claimed-group-slug-0000000000", user.ID, models.GroupRoleOwner)
				path := seedAccountGroupFile(c, ctx, fs, uploadLocation, group, "a user who left ago")
				interrupt(fs)

				c.Assert(svc.DeleteAccount(ctx, user.TenantID, user.ID), qt.ErrorIs, context.Canceled)
				left, err := fs.LocationGroupRegistry.Get(ctx, group.ID)
				c.Assert(err, qt.IsNil)
				c.Assert(left.Status, qt.Equals, models.LocationGroupStatusPendingDeletion)
				_, err = fs.UserRegistry.Get(ctx, user.ID)
				c.Assert(err, qt.IsNil)

				if workerRuns {
					purged, failed, err := services.NewGroupPurgeService(fs, services.NewFileService(fs, uploadLocation)).PurgeOnce(ctx)
					c.Assert(err, qt.IsNil)
					c.Assert(purged, qt.Equals, 1)
					c.Assert(failed, qt.Equals, 0)
				}

				c.Assert(svc.DeleteAccount(ctx, user.TenantID, user.ID), qt.IsNil)
				_, err = fs.LocationGroupRegistry.Get(ctx, group.ID)
				c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
				_, err = fs.UserRegistry.Get(ctx, user.ID)
				c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
				c.Assert(accountBlobExists(c, ctx, uploadLocation, path), qt.IsFalse)
			})
		}
	}
}

// A group that somebody else created and that is being deleted does not hold
// up the account of a user who is not in it.
func TestAccountDeletionService_DeleteAccount_LeavesTheClaimedGroupsOfOthers(t *testing.T) {
	c := qt.New(t)
	ctx, fs, svc, _ := newAccountDeletionService(c)
	user := seedAccountUser(c, ctx, fs, "deleted@example.com")
	other := seedAccountUser(c, ctx, fs, "other@example.com")
	group := seedAccountGroupWithMember(c, ctx, fs, "others-group-slug-00000000000", other.ID, models.GroupRoleOwner)
	c.Assert(fs.GroupMembershipRegistry.ClaimPrivateGroups(ctx, other.TenantID, other.ID, []string{group.ID}), qt.IsNil)

	c.Assert(svc.DeleteAccount(ctx, user.TenantID, user.ID), qt.IsNil)

	_, err := fs.LocationGroupRegistry.Get(ctx, group.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(must.Must(fs.GroupMembershipRegistry.ListByGroup(ctx, group.ID)), qt.HasLen, 1)
}

// meanwhileInvites runs meanwhile right before an invitation is marked used,
// which is after AcceptInvite looked at the group.
type meanwhileInvites struct {
	registry.GroupInviteRegistry
	meanwhile func()
}

func (r meanwhileInvites) MarkUsed(ctx context.Context, id, usedBy string, usedAt time.Time) (bool, error) {
	r.meanwhile()
	return r.GroupInviteRegistry.MarkUsed(ctx, id, usedBy, usedAt)
}

// An invitation to a group that is being deleted is refused and stays unused,
// also when the deletion starts while the invitation is being accepted.
func TestGroupService_AcceptInvite_GroupBeingDeleted(t *testing.T) {
	moments := map[string]func(fs *registry.FactorySet, claim func()){
		"before": func(_ *registry.FactorySet, claim func()) { claim() },
		"meanwhile": func(fs *registry.FactorySet, claim func()) {
			fs.GroupInviteRegistry = meanwhileInvites{fs.GroupInviteRegistry, claim}
		},
	}
	for name, at := range moments {
		t.Run(name, func(t *testing.T) {
			c := qt.New(t)
			ctx, fs, _, _ := newAccountDeletionService(c)
			owner := seedAccountUser(c, ctx, fs, "owner@example.com")
			newcomer := seedAccountUser(c, ctx, fs, "newcomer@example.com")
			group := seedAccountGroupWithMember(c, ctx, fs, "claimed-group-slug-0000000000", owner.ID, models.GroupRoleOwner)
			invite := seedAccountInvite(c, ctx, fs, group)
			at(fs, func() {
				c.Assert(fs.GroupMembershipRegistry.ClaimPrivateGroups(ctx, owner.TenantID, owner.ID, []string{group.ID}), qt.IsNil)
			})

			_, err := newAccountGroupService(fs).AcceptInvite(ctx, invite.Token, newcomer.ID, newcomer.Email, newcomer.TenantID)
			c.Assert(err, qt.ErrorIs, services.ErrGroupNotActive)
			c.Assert(must.Must(fs.GroupInviteRegistry.Get(ctx, invite.ID)).IsUsed(), qt.IsFalse)
			c.Assert(must.Must(fs.GroupMembershipRegistry.ListByGroup(ctx, group.ID)), qt.HasLen, 1)
		})
	}
}
