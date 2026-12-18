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
// session of the user, as the back office's block does. Without a shared
// access-token blacklist the command wires none, and neither does the test.
// The other users of the tenant stay signed in.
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
			c.Assert(tc.req.EndsSessions(), qt.IsTrue)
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
			c.Assert(tc.req.EndsSessions(), qt.IsFalse)
		})
	}
}

// `inventario users mfa-reset` ends every session of the user, as turning
// two-factor authentication off in the app does: refresh tokens and API
// tokens are revoked and, with a blacklist wired, access tokens are refused.
// The other users stay signed in.
func TestService_ResetUserMFA_EndsTheSessions(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()
	env := newSessionEnv(c)
	user := env.members[0]
	_, err := env.fs.UserMFASecretRegistry.Create(ctx, models.UserMFASecret{
		TenantUserAwareEntityID: models.TenantUserAwareEntityID{TenantID: user.TenantID, UserID: user.ID},
		SecretEncrypted:         "cipher",
	})
	c.Assert(err, qt.IsNil)

	_, hadEnrollment, err := env.svc.ResetUserMFA(ctx, user.Email)

	c.Assert(err, qt.IsNil)
	c.Assert(hadEnrollment, qt.IsTrue)
	c.Assert(env.signedIn(c, user), qt.IsFalse)
	c.Assert(env.signedIn(c, env.members[1]), qt.IsTrue)
	c.Assert(env.signedIn(c, env.outsider), qt.IsTrue)
}
