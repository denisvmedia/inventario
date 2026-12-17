package registrytest

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// UserFieldsEnv is what RunUserFieldsContract needs from a backend: the user
// registry, the tenant mover, two active tenants that have no user with the
// address the contract uses, and a group in TenantA that a user's default
// group can name.
type UserFieldsEnv struct {
	Ctx     context.Context
	Users   registry.UserRegistry
	Mover   registry.UserTenantMover
	TenantA string
	TenantB string
	GroupID string
}

// RunUserFieldsContract checks UserRegistry.UpdateFields: a write built from
// a copy read before the row changed stores the named field and leaves every
// other column as the row holds it, whether an administrator or the owner
// changed the row, the write keeps created_at and moves updated_at, and a
// user who moved to another tenant, an unknown user and a field outside the
// registry.UserField set are refused.
func RunUserFieldsContract(t *testing.T, newEnv func(t *testing.T) UserFieldsEnv) {
	t.Helper()

	t.Run("writes only the named field over a row changed since it was read", func(t *testing.T) {
		for _, change := range userRowChanges {
			for _, write := range fieldWrites {
				t.Run(change.name+", then "+string(write.field), func(t *testing.T) {
					c := qt.New(t)
					env := newEnv(t)
					// stale is the copy a sign-in, a profile edit or an
					// administrator's action read before the change below
					// committed.
					stale := *createUserFieldsUser(c, env, change.seed)
					changed := stale
					change.apply(&changed, env.GroupID)
					_, err := env.Users.Update(env.Ctx, changed)
					c.Assert(err, qt.IsNil)
					want := mustGetUserFieldsUser(c, env, stale.ID)
					write.set(want)

					// The caller's copy differs from the stored row in every
					// column; only the named one may reach the row.
					caller := stale
					for _, w := range fieldWrites {
						w.set(&caller)
					}
					got, err := env.Users.UpdateFields(env.Ctx, caller, write.field)
					c.Assert(err, qt.IsNil)

					stored := mustGetUserFieldsUser(c, env, stale.ID)
					c.Assert(userColumnsOf(stored), qt.DeepEquals, userColumnsOf(want))
					c.Assert(userColumnsOf(got), qt.DeepEquals, userColumnsOf(stored))
				})
			}
		}
	})

	t.Run("keeps created_at and moves updated_at to the time of the write", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		set := time.Date(2020, time.March, 4, 5, 6, 7, 0, time.UTC)
		user := createUserFieldsUser(c, env, models.User{IsActive: true, CreatedAt: set, UpdatedAt: set})

		user.Name = "Renamed"
		// The caller's copy carries other times; the row keeps its own
		// created_at and takes updated_at from the write.
		user.CreatedAt = set.Add(time.Hour)
		user.UpdatedAt = set.Add(time.Hour)
		before := time.Now()
		got, err := env.Users.UpdateFields(env.Ctx, *user, registry.UserFieldName)
		after := time.Now()
		c.Assert(err, qt.IsNil)

		stored := mustGetUserFieldsUser(c, env, user.ID)
		checkSameTime(c, "created_at", stored.CreatedAt, set)
		checkWithin(c, "updated_at", stored.UpdatedAt, before, after)
		checkUTC(c, "updated_at", stored.UpdatedAt)
		checkSameTime(c, "returned updated_at", got.UpdatedAt, stored.UpdatedAt)
	})

	t.Run("ends the wait for the email confirmation when it writes the active flag", func(t *testing.T) {
		for _, active := range []bool{true, false} {
			t.Run(map[bool]string{true: "activate", false: "deactivate"}[active], func(t *testing.T) {
				c := qt.New(t)
				env := newEnv(t)
				user := createUserFieldsUser(c, env, models.User{PendingEmailVerification: true})

				// The caller's copy still waits for the confirmation; the
				// write clears the flag whatever the copy carries.
				user.IsActive = active
				got, err := env.Users.UpdateFields(env.Ctx, *user, registry.UserFieldIsActive)
				c.Assert(err, qt.IsNil)

				stored := mustGetUserFieldsUser(c, env, user.ID)
				c.Assert(stored.IsActive, qt.Equals, active)
				c.Assert(stored.PendingEmailVerification, qt.IsFalse)
				c.Assert(userColumnsOf(got), qt.DeepEquals, userColumnsOf(stored))
			})
		}
	})

	t.Run("refuses a user who moved to another tenant since the read", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		stale := *createUserFieldsUser(c, env, models.User{IsActive: true})
		_, err := env.Mover.MoveUserToTenant(env.Ctx, registry.UserTenantMove{
			UserID: stale.ID, FromTenantID: env.TenantA, ToTenantID: env.TenantB,
		})
		c.Assert(err, qt.IsNil)

		stale.Name = "Renamed from a stale copy"
		_, err = env.Users.UpdateFields(env.Ctx, stale, registry.UserFieldName)
		c.Assert(err, qt.ErrorIs, registry.ErrUserTenantChanged)
		c.Assert(mustGetUserFieldsUser(c, env, stale.ID).Name, qt.Equals, userFieldsName)
	})

	t.Run("refuses a user that does not exist", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		missing := models.User{
			TenantAwareEntityID: models.TenantAwareEntityID{
				EntityID: models.EntityID{ID: "00000000-0000-4000-8000-000000000000"},
				TenantID: env.TenantA,
			},
			Name: "Nobody",
		}
		_, err := env.Users.UpdateFields(env.Ctx, missing, registry.UserFieldName)
		c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
	})

	t.Run("refuses a write it cannot store and changes nothing", func(t *testing.T) {
		testCases := []struct {
			name    string
			edit    func(u *models.User)
			fields  []registry.UserField
			wantErr error
		}{
			{name: "no field", edit: func(*models.User) {}, wantErr: registry.ErrFieldRequired},
			{
				name:    "a column outside the set",
				edit:    func(u *models.User) { u.PendingEmailVerification = true },
				fields:  []registry.UserField{"pending_email_verification"},
				wantErr: registry.ErrInvalidInput,
			},
			{
				name:    "an empty email",
				edit:    func(u *models.User) { u.Email = "" },
				fields:  []registry.UserField{registry.UserFieldEmail},
				wantErr: registry.ErrFieldRequired,
			},
			{
				name:    "an empty name",
				edit:    func(u *models.User) { u.Name = "" },
				fields:  []registry.UserField{registry.UserFieldName},
				wantErr: registry.ErrFieldRequired,
			},
			{
				name:    "an empty password hash",
				edit:    func(u *models.User) { u.PasswordHash = "" },
				fields:  []registry.UserField{registry.UserFieldPasswordHash},
				wantErr: registry.ErrFieldRequired,
			},
		}
		for _, tc := range testCases {
			t.Run(tc.name, func(t *testing.T) {
				c := qt.New(t)
				env := newEnv(t)
				user := createUserFieldsUser(c, env, models.User{IsActive: true})
				before := userColumnsOf(user)

				tc.edit(user)
				_, err := env.Users.UpdateFields(env.Ctx, *user, tc.fields...)
				c.Assert(err, qt.ErrorIs, tc.wantErr)
				c.Assert(userColumnsOf(mustGetUserFieldsUser(c, env, user.ID)), qt.DeepEquals, before)
			})
		}
	})
}

// userRowChanges are writes that commit between a caller's read of a user
// and its UpdateFields: an administrator's change of the account state, made
// together with a new value in every other column, and the owner's change of
// every column they own, so that a column the caller's write carries over
// from its read shows.
var userRowChanges = []struct {
	name  string
	seed  models.User
	apply func(u *models.User, groupID string)
}{
	{
		name: "an administrator blocked the account",
		seed: models.User{IsActive: true},
		apply: func(u *models.User, groupID string) {
			u.SetActive(false)
			u.Email = "changed-" + userFieldsEmail
			changeEveryOwnerColumn(u, groupID)
		},
	},
	{
		name: "an administrator activated an account that awaited its confirmation",
		seed: models.User{PendingEmailVerification: true},
		apply: func(u *models.User, groupID string) {
			u.SetActive(true)
			u.Email = "changed-" + userFieldsEmail
			changeEveryOwnerColumn(u, groupID)
		},
	},
	{
		name:  "the owner signed in and set a password, a name, a photo and a default group",
		seed:  models.User{IsActive: true},
		apply: changeEveryOwnerColumn,
	},
}

func changeEveryOwnerColumn(u *models.User, groupID string) {
	u.Name = "Changed meanwhile"
	u.PasswordHash = "hash-set-meanwhile"
	u.LastLoginAt = new(time.Date(2026, time.February, 3, 4, 5, 6, 0, time.UTC))
	u.DefaultGroupID = new(groupID)
	u.AvatarPath = new("avatars/meanwhile.jpg")
}

// fieldWrites give each field of the registry.UserField set the value a
// caller's write stores. Every value but the active flag's differs from what
// any seed or change in userRowChanges stores.
var fieldWrites = []struct {
	field registry.UserField
	set   func(u *models.User)
}{
	{field: registry.UserFieldName, set: func(u *models.User) { u.Name = "The caller's name" }},
	{field: registry.UserFieldPasswordHash, set: func(u *models.User) { u.PasswordHash = "hash-the-caller-set" }},
	{field: registry.UserFieldLastLoginAt, set: func(u *models.User) {
		u.LastLoginAt = new(time.Date(2026, time.May, 6, 7, 8, 9, 123456000, time.UTC))
	}},
	{field: registry.UserFieldDefaultGroupID, set: func(u *models.User) { u.DefaultGroupID = nil }},
	{field: registry.UserFieldAvatarPath, set: func(u *models.User) { u.AvatarPath = new("avatars/caller.jpg") }},
	{field: registry.UserFieldEmail, set: func(u *models.User) { u.Email = "caller-" + userFieldsEmail }},
	{field: registry.UserFieldIsActive, set: func(u *models.User) { u.SetActive(false) }},
}

// userColumns are the stored columns of a user apart from updated_at, in a
// form that compares equal across backends.
type userColumns struct {
	ID, TenantID, Email, Name, PasswordHash string
	IsActive, PendingEmailVerification      bool
	LastLoginAt, CreatedAt                  string
	DefaultGroupID, AvatarPath              string
}

func userColumnsOf(u *models.User) userColumns {
	return userColumns{
		ID:                       u.ID,
		TenantID:                 u.TenantID,
		Email:                    u.Email,
		Name:                     u.Name,
		PasswordHash:             u.PasswordHash,
		IsActive:                 u.IsActive,
		PendingEmailVerification: u.PendingEmailVerification,
		LastLoginAt:              formatUserTime(u.LastLoginAt),
		CreatedAt:                formatUserTime(&u.CreatedAt),
		DefaultGroupID:           derefOrEmpty(u.DefaultGroupID),
		AvatarPath:               derefOrEmpty(u.AvatarPath),
	}
}

func formatUserTime(t *time.Time) string {
	if t == nil {
		return ""
	}
	return t.UTC().Format(time.RFC3339Nano)
}

func derefOrEmpty(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}

const (
	userFieldsEmail = "user-fields@example.com"
	userFieldsName  = "User Fields"
)

// createUserFieldsUser stores seed as a user of TenantA with userFieldsEmail,
// userFieldsName and a placeholder password hash.
func createUserFieldsUser(c *qt.C, env UserFieldsEnv, seed models.User) *models.User {
	c.Helper()
	seed.TenantID = env.TenantA
	seed.Email = userFieldsEmail
	seed.Name = userFieldsName
	seed.PasswordHash = "hash-before"
	created, err := env.Users.Create(env.Ctx, seed)
	c.Assert(err, qt.IsNil)
	return created
}

func mustGetUserFieldsUser(c *qt.C, env UserFieldsEnv, id string) *models.User {
	c.Helper()
	got, err := env.Users.Get(env.Ctx, id)
	c.Assert(err, qt.IsNil)
	return got
}
