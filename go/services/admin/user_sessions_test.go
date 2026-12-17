package admin_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"
	"golang.org/x/crypto/bcrypt"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services/admin"
)

// `inventario users update --active=false` and `--password` end every
// session of the user, as the back office's block does. The command wires no
// access-token blacklist, so neither does the test. The other users of the
// tenant stay signed in.
func TestService_UpdateUser_DeactivatingOrSettingThePasswordEndsTheSessions(t *testing.T) {
	models.SetBcryptCostForTesting(t, bcrypt.MinCost)
	testCases := []struct {
		name string
		req  admin.UserUpdateRequest
	}{
		{name: "deactivate", req: admin.UserUpdateRequest{IsActive: new(false)}},
		{name: "set the password", req: admin.UserUpdateRequest{Password: new("BrandNewPassword123")}},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			ctx := context.Background()
			env := newSessionEnv(c)
			env.svc.SetTokenBlacklist(nil, 0)
			user := env.members[0]

			_, err := env.svc.UpdateUser(ctx, user.ID, tc.req)

			c.Assert(err, qt.IsNil)
			refresh, err := env.fs.RefreshTokenRegistry.GetByTokenHash(ctx, "refresh-"+user.ID)
			c.Assert(err, qt.IsNil)
			c.Assert(refresh.IsValid(), qt.IsFalse)
			apiToken, err := env.fs.APITokenRegistry.GetByTokenHash(ctx, "api-"+user.ID)
			c.Assert(err, qt.IsNil)
			c.Assert(apiToken.IsRevoked(), qt.IsTrue)
			c.Assert(env.signedIn(c, env.members[1]), qt.IsTrue)
		})
	}
}

// Other changes of the user row leave the sessions alone.
func TestService_UpdateUser_OtherChangesKeepTheSessions(t *testing.T) {
	testCases := []struct {
		name string
		req  admin.UserUpdateRequest
	}{
		{name: "rename", req: admin.UserUpdateRequest{Name: new("Renamed")}},
		{name: "change the email", req: admin.UserUpdateRequest{Email: new("renamed@acme.test")}},
		{name: "activate", req: admin.UserUpdateRequest{IsActive: new(true)}},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			env := newSessionEnv(c)

			_, err := env.svc.UpdateUser(context.Background(), env.members[0].ID, tc.req)

			c.Assert(err, qt.IsNil)
			c.Assert(env.signedIn(c, env.members[0]), qt.IsTrue)
		})
	}
}
