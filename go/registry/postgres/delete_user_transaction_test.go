package postgres_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres"
	"go.5x5.cz/inventario/services"
	"go.5x5.cz/inventario/services/admin"
)

// whileTheUserWrites runs deleteUser while a request of the user inserts a
// row: the insert is made and not committed until the deletion, which has
// checked the user's content by then, waits for it. The deletion runs on
// connections whose transactions default to REPEATABLE READ.
func (f *leftAloneFixture) whileTheUserWrites(c *qt.C, deleteUser func(fs *registry.FactorySet) error, insert string, args ...any) error {
	c.Helper()
	writing, err := f.db.BeginTxx(f.env.Ctx, nil)
	c.Assert(err, qt.IsNil)
	defer func() { _ = writing.Rollback() }()
	_, err = writing.ExecContext(f.env.Ctx, insert, args...)
	c.Assert(err, qt.IsNil)

	fs := postgres.NewFactorySet(repeatableReadDB(c, f.dsn))
	answer := make(chan error, 1)
	go func() { answer <- deleteUser(fs) }()
	waitForLockWaiters(c, f.db, 1, answer)
	c.Assert(writing.Commit(), qt.IsNil)
	return answerOf(c, answer)
}

func (f *leftAloneFixture) sessions(c *qt.C) int {
	c.Helper()
	return len(must.Must(f.fs.RefreshTokenRegistry.GetByUserID(f.env.Ctx, f.user.ID)))
}

const (
	insertSession = `INSERT INTO refresh_tokens (id, uuid, tenant_id, user_id, token_hash, expires_at, ip_address, user_agent)
		VALUES (gen_random_uuid()::text, gen_random_uuid()::text, $1, $2, $3, now() + interval '1 hour', '', '')`
	insertLocation = `INSERT INTO locations (id, uuid, tenant_id, created_by_user_id, group_id, name, address)
		VALUES (gen_random_uuid()::text, gen_random_uuid()::text, $1, $2, $3, 'Garage', 'addr')`
)

// deletionsOfAUser are the two ways in which a user is deleted, with the
// answer to a user who still owns content.
var deletionsOfAUser = map[string]struct {
	run         func(f *leftAloneFixture, fs *registry.FactorySet) error
	ownsContent error
}{
	"by the user": {func(f *leftAloneFixture, fs *registry.FactorySet) error {
		return f.deleteAccount(fs, f.user)
	}, services.ErrAccountStillOwnsContent},
	"by an operator": {func(f *leftAloneFixture, fs *registry.FactorySet) error {
		return admin.NewServiceWithFactorySet(fs).DeleteUser(context.Background(), f.user.ID)
	}, admin.ErrUserOwnsContent},
}

// The user creates a place after the deletion checked their content. The
// deletion is refused, and the user keeps their membership and their session.
func TestDeleteUser_Postgres_ContentCreatedMeanwhile(t *testing.T) {
	for name, deletion := range deletionsOfAUser {
		t.Run(name, func(t *testing.T) {
			c := qt.New(t)
			f := newLeftAloneFixture(t)
			_, err := f.db.ExecContext(f.env.Ctx, insertSession, f.user.TenantID, f.user.ID, "session")
			c.Assert(err, qt.IsNil)

			err = f.whileTheUserWrites(c, func(fs *registry.FactorySet) error { return deletion.run(f, fs) },
				insertLocation, f.user.TenantID, f.user.ID, f.group.ID)
			c.Assert(err, qt.ErrorIs, deletion.ownsContent)

			_, err = f.fs.UserRegistry.Get(f.env.Ctx, f.user.ID)
			c.Assert(err, qt.IsNil)
			_, err = f.fs.GroupMembershipRegistry.Get(f.env.Ctx, f.deleted.ID)
			c.Assert(err, qt.IsNil)
			c.Assert(f.sessions(c), qt.Equals, 1)
		})
	}
}

// The user signs in on another device while the deletion runs. The new
// session goes with the user.
func TestDeleteUser_Postgres_SessionCreatedMeanwhile(t *testing.T) {
	for name, deletion := range deletionsOfAUser {
		t.Run(name, func(t *testing.T) {
			c := qt.New(t)
			f := newLeftAloneFixture(t)

			err := f.whileTheUserWrites(c, func(fs *registry.FactorySet) error { return deletion.run(f, fs) },
				insertSession, f.user.TenantID, f.user.ID, "new-session")
			c.Assert(err, qt.IsNil)

			_, err = f.fs.UserRegistry.Get(f.env.Ctx, f.user.ID)
			c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
			c.Assert(f.sessions(c), qt.Equals, 0)
		})
	}
}
