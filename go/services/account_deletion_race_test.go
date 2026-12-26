package services_test

import (
	"context"
	"fmt"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"
	"gocloud.dev/blob"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// meanwhilePurger runs meanwhile before each purge, which is after the
// deletion decided which groups are private and before the purge takes the
// locks of the groups.
type meanwhilePurger struct {
	registry.UserPurger
	meanwhile func()
}

func (p meanwhilePurger) PurgeUserDependents(ctx context.Context, tenantID, userID string) error {
	p.meanwhile()
	return p.UserPurger.PurgeUserDependents(ctx, tenantID, userID)
}

// meanwhileChecker runs meanwhile before each content check, which is right
// after the deletion decided which groups are private.
type meanwhileChecker struct {
	registry.UserContentOwnershipChecker
	meanwhile func()
}

func (p meanwhileChecker) HasRetainedOwnedContent(ctx context.Context, tenantID, userID string, purgedGroupIDs []string) (bool, error) {
	p.meanwhile()
	return p.UserContentOwnershipChecker.HasRetainedOwnedContent(ctx, tenantID, userID, purgedGroupIDs)
}

// accountDeletionMoments are the moments of a deletion at which a member can
// leave a group that the deletion found shared.
var accountDeletionMoments = map[string]func(fs *registry.FactorySet, meanwhile func()){
	"before the content check": func(fs *registry.FactorySet, meanwhile func()) {
		fs.UserContentOwnershipChecker = meanwhileChecker{fs.UserContentOwnershipChecker, meanwhile}
	},
	"before the purge": func(fs *registry.FactorySet, meanwhile func()) {
		fs.UserPurger = meanwhilePurger{fs.UserPurger, meanwhile}
	},
}

func addAccountGroupMember(c *qt.C, ctx context.Context, fs *registry.FactorySet, group *models.LocationGroup, userID string) *models.GroupMembership {
	c.Helper()
	return must.Must(fs.GroupMembershipRegistry.Create(ctx, models.GroupMembership{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: group.TenantID},
		GroupID:             group.ID,
		MemberUserID:        userID,
		Role:                models.GroupRoleOwner,
	}))
}

// seedAccountGroupFile stores a file of the group, uploaded by userID, and
// returns the path of its blob.
func seedAccountGroupFile(c *qt.C, ctx context.Context, fs *registry.FactorySet, uploadLocation string, group *models.LocationGroup, userID string) string {
	c.Helper()
	path := group.ID + "/file.txt"
	b, err := blob.OpenBucket(ctx, uploadLocation)
	c.Assert(err, qt.IsNil)
	defer b.Close()
	c.Assert(b.WriteAll(ctx, path, []byte("payload"), nil), qt.IsNil)
	_, err = fs.FileRegistryFactory.CreateServiceRegistry().Create(ctx, models.FileEntity{
		TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{TenantID: group.TenantID, GroupID: group.ID, CreatedByUserID: userID},
		Title:                    "file",
		Type:                     models.FileTypeDocument,
		File:                     &models.File{Path: "file", OriginalPath: path, Ext: ".txt", MIMEType: "text/plain"},
	})
	c.Assert(err, qt.IsNil)
	return path
}

func accountBlobExists(c *qt.C, ctx context.Context, uploadLocation, path string) bool {
	c.Helper()
	b, err := blob.OpenBucket(ctx, uploadLocation)
	c.Assert(err, qt.IsNil)
	defer b.Close()
	return must.Must(b.Exists(ctx, path))
}

// The other owner of a group leaves it while the account is being deleted.
// The group is private by then, and is deleted with its files, whoever
// created it.
func TestAccountDeletionService_DeleteAccount_TheOtherMemberLeavesMeanwhile(t *testing.T) {
	for moment, at := range accountDeletionMoments {
		for _, createdByUser := range []bool{true, false} {
			t.Run(fmt.Sprintf("%s, the user created the group: %t", moment, createdByUser), func(t *testing.T) {
				c := qt.New(t)
				ctx, fs, svc, uploadLocation := newAccountDeletionService(c)
				user := seedAccountUser(c, ctx, fs, "deleted@example.com")
				other := seedAccountUser(c, ctx, fs, "leaving@example.com")
				creator := other
				if createdByUser {
					creator = user
				}
				group := seedAccountGroupCreatedBy(c, ctx, fs, "shared-group-slug-00000000000", creator.ID, user.ID, models.GroupRoleOwner)
				leaving := addAccountGroupMember(c, ctx, fs, group, other.ID)
				path := seedAccountGroupFile(c, ctx, fs, uploadLocation, group, other.ID)
				at(fs, sync.OnceFunc(func() {
					c.Assert(fs.GroupMembershipRegistry.DeleteWithMemberInvariants(ctx, registry.ActingMember(other.ID), leaving.ID), qt.IsNil)
				}))

				c.Assert(svc.DeleteAccount(ctx, user.TenantID, user.ID), qt.IsNil)

				_, err := fs.UserRegistry.Get(ctx, user.ID)
				c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
				_, err = fs.LocationGroupRegistry.Get(ctx, group.ID)
				c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
				c.Assert(must.Must(fs.FileRegistryFactory.CreateServiceRegistry().List(ctx)), qt.HasLen, 0)
				c.Assert(accountBlobExists(c, ctx, uploadLocation, path), qt.IsFalse)
				_, err = fs.UserRegistry.Get(ctx, other.ID)
				c.Assert(err, qt.IsNil)
			})
		}
	}
}

// Shared groups keep becoming private while the account is being deleted.
// The deletion gives up after a few attempts, and the account still signs in
// and is a member of the groups that remain, so the user can try again.
func TestAccountDeletionService_DeleteAccount_GivesUpWhenGroupsKeepChanging(t *testing.T) {
	c := qt.New(t)
	ctx, fs, svc, _ := newAccountDeletionService(c)
	user := seedAccountUser(c, ctx, fs, "deleted@example.com")
	other := seedAccountUser(c, ctx, fs, "leaving@example.com")
	_, err := fs.RefreshTokenRegistry.Create(ctx, models.RefreshToken{
		TenantUserAwareEntityID: models.TenantUserAwareEntityID{TenantID: user.TenantID, UserID: user.ID},
		TokenHash:               "session-hash",
		ExpiresAt:               time.Now().Add(time.Hour),
	})
	c.Assert(err, qt.IsNil)
	var leaving []string
	for i := range 20 {
		group := seedAccountGroupCreatedBy(c, ctx, fs, fmt.Sprintf("shared-group-slug-%011d", i), user.ID, user.ID, models.GroupRoleOwner)
		leaving = append(leaving, addAccountGroupMember(c, ctx, fs, group, other.ID).ID)
	}
	purger := fs.UserPurger
	fs.UserPurger = meanwhilePurger{purger, func() {
		c.Assert(fs.GroupMembershipRegistry.DeleteWithMemberInvariants(ctx, registry.ActingMember(other.ID), leaving[0]), qt.IsNil)
		leaving = leaving[1:]
	}}

	c.Assert(svc.DeleteAccount(ctx, user.TenantID, user.ID), qt.ErrorIs, services.ErrAccountGroupsChanged)

	_, err = fs.UserRegistry.Get(ctx, user.ID)
	c.Assert(err, qt.IsNil)
	_, err = fs.RefreshTokenRegistry.GetByTokenHash(ctx, "session-hash")
	c.Assert(err, qt.IsNil)
	// The groups the other owner is still in, and the one they left last.
	c.Assert(must.Must(fs.GroupMembershipRegistry.ListByUser(ctx, user.TenantID, user.ID)), qt.HasLen, len(leaving)+1)
	c.Assert(must.Must(fs.LocationGroupRegistry.List(ctx)), qt.HasLen, len(leaving)+1)

	fs.UserPurger = purger
	c.Assert(svc.DeleteAccount(ctx, user.TenantID, user.ID), qt.IsNil)
	_, err = fs.UserRegistry.Get(ctx, user.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
	c.Assert(must.Must(fs.LocationGroupRegistry.List(ctx)), qt.HasLen, len(leaving))
}

// The only two members of a group, both owners, delete their accounts at the
// same time. Both accounts go, and the group goes with the second one.
func TestAccountDeletionService_DeleteAccount_TheLastTwoMembersAtOnce(t *testing.T) {
	c := qt.New(t)
	ctx, fs, svc, uploadLocation := newAccountDeletionService(c)
	for round := range 20 {
		owners := [2]*models.User{
			seedAccountUser(c, ctx, fs, fmt.Sprintf("first-%d@example.com", round)),
			seedAccountUser(c, ctx, fs, fmt.Sprintf("second-%d@example.com", round)),
		}
		group := seedAccountGroupWithMember(c, ctx, fs, fmt.Sprintf("shared-group-slug-%011d", round), owners[0].ID, models.GroupRoleOwner)
		addAccountGroupMember(c, ctx, fs, group, owners[1].ID)
		path := seedAccountGroupFile(c, ctx, fs, uploadLocation, group, "a user who left ago")

		var errs [2]error
		start := make(chan struct{})
		var wg sync.WaitGroup
		for i, owner := range owners {
			wg.Go(func() {
				<-start
				errs[i] = svc.DeleteAccount(ctx, owner.TenantID, owner.ID)
			})
		}
		close(start)
		wg.Wait()

		for i, owner := range owners {
			c.Assert(errs[i], qt.IsNil)
			_, err := fs.UserRegistry.Get(ctx, owner.ID)
			c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
		}
		_, err := fs.LocationGroupRegistry.Get(ctx, group.ID)
		c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
		c.Assert(accountBlobExists(c, ctx, uploadLocation, path), qt.IsFalse)
	}
}
