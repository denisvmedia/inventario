package apiserver_test

import (
	"net/http"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
)

// The sign-in page recognizes this exact answer (isAccountDisabledError in
// frontend/src/lib/server-error.ts) and offers a new verification link. The
// answer is the same whatever keeps the account inactive, so the page tells
// the owner nothing beyond the refusal itself.
func TestLogin_RefusesEveryInactiveAccountWithTheSameAnswer(t *testing.T) {
	c := qt.New(t)
	open := newActivationEnv(c, models.RegistrationModeOpen)
	awaiting := open.register(c, "awaiting@example.com")
	blocked := open.register(c, "blocked@example.com")
	open.adminAction(c, blocked, "block", blockBody("policy violation", false))
	approval := newActivationEnv(c, models.RegistrationModeApproval)
	pending := approval.register(c, "pending@example.com")

	tests := []struct {
		name  string
		env   activationEnv
		email string
	}{
		{name: "awaits its email confirmation", env: open, email: awaiting.Email},
		{name: "blocked by an administrator", env: open, email: blocked.Email},
		{name: "waits for an administrator's approval", env: approval, email: pending.Email},
	}
	for _, tc := range tests {
		c.Run(tc.name, func(c *qt.C) {
			rr := postLogin(c.TB.(*testing.T), tc.env.handler,
				map[string]any{"email": tc.email, "password": activationTestPassword})
			c.Assert(rr.Code, qt.Equals, http.StatusForbidden)
			c.Assert(rr.Body.String(), qt.Equals, "User account disabled\n")
		})
	}
}
