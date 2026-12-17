package registrytest

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// UserActivationEnv is what RunUserActivationContract needs from a backend:
// the user registry, the tenant mover, and two active tenants that have no
// user with the addresses the contract uses.
type UserActivationEnv struct {
	Ctx     context.Context
	Users   registry.UserRegistry
	Mover   registry.UserTenantMover
	TenantA string
	TenantB string
}

// RunUserActivationContract checks how a backend keeps
// models.User.PendingEmailVerification: ActivatePendingEmailVerification
// activates only an account that still awaits its confirmation at the
// confirmed address, Update never sets a cleared flag again, and a move to
// another tenant clears it.
func RunUserActivationContract(t *testing.T, newEnv func(t *testing.T) UserActivationEnv) {
	t.Helper()

	t.Run("activates an account that awaits its confirmation once", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		user := createActivationUser(c, env, models.User{PendingEmailVerification: true})

		activated, err := env.Users.ActivatePendingEmailVerification(env.Ctx, user.ID, user.Email)
		c.Assert(err, qt.IsNil)
		c.Assert(activated, qt.IsTrue)
		got := mustGetActivationUser(c, env, user.ID)
		c.Assert(got.IsActive, qt.IsTrue)
		c.Assert(got.PendingEmailVerification, qt.IsFalse)

		activated, err = env.Users.ActivatePendingEmailVerification(env.Ctx, user.ID, user.Email)
		c.Assert(err, qt.IsNil)
		c.Assert(activated, qt.IsFalse)
	})

	t.Run("leaves an account alone that does not await its confirmation", func(t *testing.T) {
		testCases := []struct {
			name  string
			seed  models.User
			email string
		}{
			{name: "no flag", seed: models.User{}, email: activationEmail},
			{name: "already active", seed: models.User{IsActive: true, PendingEmailVerification: true}, email: activationEmail},
			{
				name:  "signed in before",
				seed:  models.User{PendingEmailVerification: true, LastLoginAt: new(time.Date(2026, 1, 2, 3, 4, 5, 0, time.UTC))},
				email: activationEmail,
			},
			{name: "another address", seed: models.User{PendingEmailVerification: true}, email: "old-address@example.com"},
		}
		for _, tc := range testCases {
			t.Run(tc.name, func(t *testing.T) {
				c := qt.New(t)
				env := newEnv(t)
				user := createActivationUser(c, env, tc.seed)

				activated, err := env.Users.ActivatePendingEmailVerification(env.Ctx, user.ID, tc.email)
				c.Assert(err, qt.IsNil)
				c.Assert(activated, qt.IsFalse)
				got := mustGetActivationUser(c, env, user.ID)
				c.Assert(got.IsActive, qt.Equals, tc.seed.IsActive)
				c.Assert(got.PendingEmailVerification, qt.Equals, tc.seed.PendingEmailVerification)
			})
		}
	})

	t.Run("update clears the flag and never sets it again", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		user := createActivationUser(c, env, models.User{PendingEmailVerification: true})
		staleCopy := *mustGetActivationUser(c, env, user.ID)

		cleared := staleCopy
		cleared.SetActive(false)
		_, err := env.Users.Update(env.Ctx, cleared)
		c.Assert(err, qt.IsNil)
		c.Assert(mustGetActivationUser(c, env, user.ID).PendingEmailVerification, qt.IsFalse)

		staleCopy.Name = "Renamed from a stale copy"
		_, err = env.Users.Update(env.Ctx, staleCopy)
		c.Assert(err, qt.IsNil)
		got := mustGetActivationUser(c, env, user.ID)
		c.Assert(got.Name, qt.Equals, "Renamed from a stale copy")
		c.Assert(got.PendingEmailVerification, qt.IsFalse)
	})

	t.Run("update keeps a flag that is still set", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		user := createActivationUser(c, env, models.User{PendingEmailVerification: true})

		user.Name = "Renamed"
		_, err := env.Users.Update(env.Ctx, *user)
		c.Assert(err, qt.IsNil)
		c.Assert(mustGetActivationUser(c, env, user.ID).PendingEmailVerification, qt.IsTrue)
	})

	t.Run("a move to another tenant clears the flag", func(t *testing.T) {
		c := qt.New(t)
		env := newEnv(t)
		user := createActivationUser(c, env, models.User{PendingEmailVerification: true})

		_, err := env.Mover.MoveUserToTenant(env.Ctx, registry.UserTenantMove{
			UserID: user.ID, FromTenantID: env.TenantA, ToTenantID: env.TenantB,
		})
		c.Assert(err, qt.IsNil)
		got := mustGetActivationUser(c, env, user.ID)
		c.Assert(got.TenantID, qt.Equals, env.TenantB)
		c.Assert(got.IsActive, qt.IsFalse)
		c.Assert(got.PendingEmailVerification, qt.IsFalse)
	})
}

// activationEmail is the address of every user the contract creates.
const activationEmail = "activation@example.com"

// createActivationUser stores seed as a user of TenantA with activationEmail
// and a fixed name.
func createActivationUser(c *qt.C, env UserActivationEnv, seed models.User) *models.User {
	c.Helper()
	seed.TenantID = env.TenantA
	seed.Email = activationEmail
	seed.Name = "Activation"
	c.Assert(seed.SetPassword("Password1 of Activation"), qt.IsNil)
	created, err := env.Users.Create(env.Ctx, seed)
	c.Assert(err, qt.IsNil)
	return created
}

func mustGetActivationUser(c *qt.C, env UserActivationEnv, id string) *models.User {
	c.Helper()
	got, err := env.Users.Get(env.Ctx, id)
	c.Assert(err, qt.IsNil)
	return got
}
