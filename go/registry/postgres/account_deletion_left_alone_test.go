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
	"gocloud.dev/blob"

	_ "go.5x5.cz/inventario/internal/fileblob" // register file:// driver
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres"
	"go.5x5.cz/inventario/registry/registrytest"
	"go.5x5.cz/inventario/services"
	"go.5x5.cz/inventario/services/admin"
)

// leftAloneFixture is a group of two owners, with a file that neither of the
// two uploaded.
type leftAloneFixture struct {
	env            registrytest.GroupActorEnv
	fs             *registry.FactorySet
	db             *sqlx.DB
	dsn            string
	uploadLocation string
	group          *models.LocationGroup
	// other leaves the group, deleted is the owner whose account goes.
	other, deleted *models.GroupMembership
	user           *models.User
	blobPath       string
}

func newLeftAloneFixture(t *testing.T) *leftAloneFixture {
	t.Helper()
	c := qt.New(t)
	env, fs, groupID := newGroupActorEnv(t)
	dsn := skipIfNoPostgreSQL(t)
	pool, err := getOrCreatePool(dsn)
	c.Assert(err, qt.IsNil)
	f := &leftAloneFixture{
		env: env, fs: fs, dsn: dsn,
		db:             sqlx.NewDb(stdlib.OpenDBFromPool(pool), "pgx"),
		uploadLocation: newPostgresFileUploadLocation(c),
		other:          env.Join(models.GroupRoleOwner),
		deleted:        env.Join(models.GroupRoleOwner),
	}
	f.group = must.Must(fs.LocationGroupRegistry.Get(env.Ctx, groupID))
	f.user = must.Must(fs.UserRegistry.Get(env.Ctx, f.deleted.MemberUserID))
	f.blobPath = f.storeFile(c, groupID, f.group.CreatedBy)
	return f
}

// storeFile puts a file of the group, uploaded by userID, into the storage
// and returns the path of its blob.
func (f *leftAloneFixture) storeFile(c *qt.C, groupID, userID string) string {
	c.Helper()
	path := groupID + "/file.txt"
	b, err := blob.OpenBucket(f.env.Ctx, f.uploadLocation)
	c.Assert(err, qt.IsNil)
	defer b.Close()
	c.Assert(b.WriteAll(f.env.Ctx, path, []byte("payload"), nil), qt.IsNil)
	uploader := must.Must(f.fs.UserRegistry.Get(f.env.Ctx, userID))
	set := postgres.NewRegistrySetWithUserAndGroupID(f.db, uploader.ID, uploader.TenantID, groupID)
	_, err = set.FileRegistry.Create(loanCtxFor(uploader, groupID), models.FileEntity{
		Title:    "file",
		Type:     models.FileTypeDocument,
		Category: models.FileCategoryDocuments,
		File:     &models.File{Path: "file", OriginalPath: path, Ext: ".txt", MIMEType: "text/plain"},
	})
	c.Assert(err, qt.IsNil)
	return path
}

func (f *leftAloneFixture) blobExists(c *qt.C, path string) bool {
	c.Helper()
	b, err := blob.OpenBucket(f.env.Ctx, f.uploadLocation)
	c.Assert(err, qt.IsNil)
	defer b.Close()
	return must.Must(b.Exists(f.env.Ctx, path))
}

// deleteAccount is what the user asks for in the settings, on the
// connections of fs.
func (f *leftAloneFixture) deleteAccount(fs *registry.FactorySet, user *models.User) error {
	purge := services.NewGroupPurgeService(fs, services.NewFileService(fs, f.uploadLocation))
	return services.NewAccountDeletionService(fs, purge, nil).DeleteAccount(context.Background(), user.TenantID, user.ID)
}

// whileTheOtherLeaves runs deleteAccount while the other owner leaves the
// group: the change is made and not committed until the deletion waits for
// the lock of the group. The deletion runs on connections whose transactions
// default to REPEATABLE READ.
func (f *leftAloneFixture) whileTheOtherLeaves(c *qt.C, deleteAccount func(fs *registry.FactorySet) error) error {
	c.Helper()
	leaving, err := f.db.BeginTxx(f.env.Ctx, nil)
	c.Assert(err, qt.IsNil)
	defer func() { _ = leaving.Rollback() }()
	_, err = leaving.ExecContext(f.env.Ctx, `SELECT pg_advisory_xact_lock(hashtext('group_membership_leave'), hashtext($1))`, f.group.ID)
	c.Assert(err, qt.IsNil)
	_, err = leaving.ExecContext(f.env.Ctx, `DELETE FROM group_memberships WHERE id = $1`, f.other.ID)
	c.Assert(err, qt.IsNil)

	fs := postgres.NewFactorySet(repeatableReadDB(c, f.dsn))
	answer := make(chan error, 1)
	go func() { answer <- deleteAccount(fs) }()
	waitForLockWaiters(c, f.db, 1, answer)
	c.Assert(leaving.Commit(), qt.IsNil)
	select {
	case err := <-answer:
		return err
	case <-time.After(30 * time.Second):
		c.Fatal("the deletion did not return after the other owner left")
		return nil
	}
}

func (f *leftAloneFixture) setCreator(c *qt.C, userID string) {
	c.Helper()
	_, err := f.db.ExecContext(f.env.Ctx, `UPDATE location_groups SET created_by = $1 WHERE id = $2`, userID, f.group.ID)
	c.Assert(err, qt.IsNil)
}

// leftAloneCreators are the users who can have created the group.
var leftAloneCreators = map[string]func(f *leftAloneFixture) string{
	"the deleted user":    func(f *leftAloneFixture) string { return f.deleted.MemberUserID },
	"the other owner":     func(f *leftAloneFixture) string { return f.other.MemberUserID },
	"a user who left ago": func(f *leftAloneFixture) string { return f.group.CreatedBy },
}

// The other owner of a group leaves it while the user deletes their account.
// The group is deleted with the account and its files, whoever created it.
func TestAccountDeletion_Postgres_DeletesAGroupTheOtherOwnerLeavesMeanwhile(t *testing.T) {
	for name, creator := range leftAloneCreators {
		t.Run("created by "+name, func(t *testing.T) {
			c := qt.New(t)
			f := newLeftAloneFixture(t)
			f.setCreator(c, creator(f))

			err := f.whileTheOtherLeaves(c, func(fs *registry.FactorySet) error { return f.deleteAccount(fs, f.user) })
			c.Assert(err, qt.IsNil)

			_, err = f.fs.UserRegistry.Get(f.env.Ctx, f.user.ID)
			c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
			_, err = f.fs.LocationGroupRegistry.Get(f.env.Ctx, f.group.ID)
			c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
			c.Assert(f.blobExists(c, f.blobPath), qt.IsFalse)
		})
	}
}

// The other owner of a group leaves it while an operator deletes the user.
// The operator is told which group keeps the user, and nothing changes.
func TestAdminDeleteUser_Postgres_RefusesWhenTheOtherOwnerLeavesMeanwhile(t *testing.T) {
	for name, creator := range leftAloneCreators {
		t.Run("created by "+name, func(t *testing.T) {
			c := qt.New(t)
			f := newLeftAloneFixture(t)
			f.setCreator(c, creator(f))

			err := f.whileTheOtherLeaves(c, func(fs *registry.FactorySet) error {
				return admin.NewServiceWithFactorySet(fs).DeleteUser(context.Background(), f.user.ID)
			})
			c.Assert(err, qt.ErrorIs, admin.ErrUserOnlyMemberOfGroup)
			c.Assert(err.Error(), qt.Contains, fmt.Sprintf("the only member of the group %q (%s)", f.group.Name, f.group.ID))

			_, err = f.fs.UserRegistry.Get(f.env.Ctx, f.user.ID)
			c.Assert(err, qt.IsNil)
			kept, err := f.fs.GroupMembershipRegistry.Get(f.env.Ctx, f.deleted.ID)
			c.Assert(err, qt.IsNil)
			c.Assert(kept.Role, qt.Equals, models.GroupRoleOwner)
			c.Assert(f.blobExists(c, f.blobPath), qt.IsTrue)
		})
	}
}

// The only two members of several groups, both owners, delete their accounts
// at the same time. Both accounts go, and so do the groups and their files.
func TestAccountDeletion_Postgres_TheLastTwoMembersAtOnce(t *testing.T) {
	connections := map[string]func(c *qt.C, f *leftAloneFixture) *registry.FactorySet{
		"read committed": func(_ *qt.C, f *leftAloneFixture) *registry.FactorySet { return f.fs },
		"repeatable read": func(c *qt.C, f *leftAloneFixture) *registry.FactorySet {
			return postgres.NewFactorySet(repeatableReadDB(c, f.dsn))
		},
	}
	for name, connect := range connections {
		t.Run(name, func(t *testing.T) {
			c := qt.New(t)
			f := newLeftAloneFixture(t)
			fs := connect(c, f)
			for round := range 10 {
				f.deleteTwoMembersAtOnce(c, fs, round)
			}
		})
	}
}

func (f *leftAloneFixture) deleteTwoMembersAtOnce(c *qt.C, fs *registry.FactorySet, round int) {
	c.Helper()
	ctx, tenantID := f.env.Ctx, f.user.TenantID
	owners := [2]*models.User{}
	for i := range owners {
		owners[i] = createPGTenantUser(c, f.fs, tenantID, fmt.Sprintf("last-%d-%d@test-org.com", round, i))
	}
	var groupIDs, blobPaths []string
	for i := range 4 {
		groupID := mustCreateActiveGroup(c, ctx, f.fs, tenantID, owners[i%2].ID)
		for _, owner := range owners {
			must.Must(f.fs.GroupMembershipRegistry.Create(ctx, membershipFor(tenantID, groupID, owner.ID, models.GroupRoleOwner)))
			_, err := f.db.ExecContext(ctx, `UPDATE users SET default_group_id = $1 WHERE id = $2`, groupID, owner.ID)
			c.Assert(err, qt.IsNil)
		}
		groupIDs = append(groupIDs, groupID)
		blobPaths = append(blobPaths, f.storeFile(c, groupID, f.group.CreatedBy))
	}

	var errs [2]error
	start := make(chan struct{})
	var wg sync.WaitGroup
	for i, owner := range owners {
		wg.Go(func() {
			<-start
			errs[i] = f.deleteAccount(fs, owner)
		})
	}
	close(start)
	wg.Wait()

	for i, owner := range owners {
		c.Assert(errs[i], qt.IsNil)
		_, err := f.fs.UserRegistry.Get(ctx, owner.ID)
		c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
	}
	for i, groupID := range groupIDs {
		_, err := f.fs.LocationGroupRegistry.Get(ctx, groupID)
		c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
		c.Assert(f.blobExists(c, blobPaths[i]), qt.IsFalse)
	}
}
