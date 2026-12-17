package users_test

import (
	"context"
	"encoding/json"
	"regexp"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
)

const unconfirmedEmail = "unconfirmed@acme.test"

// seedUnconfirmedUser adds, next to the active testEmail, an account that
// signed up in open mode and has not confirmed its email address yet.
func seedUnconfirmedUser(c *qt.C) {
	fs, admin := seedUser(c)
	_, err := fs.UserRegistry.Create(context.Background(), models.User{
		TenantAwareEntityID:      models.TenantAwareEntityID{TenantID: admin.TenantID},
		Email:                    unconfirmedEmail,
		Name:                     "New Sign-up",
		PendingEmailVerification: true,
	})
	c.Assert(err, qt.IsNil)
}

func TestUserGet_ShowsWhetherTheAccountAwaitsItsEmailConfirmation(t *testing.T) {
	tests := []struct {
		email string
		want  string
	}{
		{email: unconfirmedEmail, want: "true"},
		{email: testEmail, want: "false"},
	}
	for _, tt := range tests {
		t.Run(tt.email, func(t *testing.T) {
			c := qt.New(t)
			seedUnconfirmedUser(c)

			out := runUsers(c, "get", tt.email)
			c.Assert(out, qt.Matches, `(?s).*\nAwaits Email Confirmation\s+`+tt.want+`\n.*`)

			var got struct {
				AwaitsEmailConfirmation bool `json:"awaits_email_confirmation"`
			}
			c.Assert(json.Unmarshal([]byte(runUsers(c, "get", tt.email, "-o", "json")), &got), qt.IsNil)
			c.Assert(got.AwaitsEmailConfirmation, qt.Equals, tt.want == "true")
		})
	}
}

func TestUserList_ShowsWhetherEachAccountAwaitsItsEmailConfirmation(t *testing.T) {
	c := qt.New(t)
	seedUnconfirmedUser(c)

	out := runUsers(c, "list")
	c.Assert(out, qt.Matches, `(?s)\S+\s+EMAIL\s+NAME\s+ACTIVE\s+AWAITS EMAIL CONFIRMATION\s+TENANT\s+CREATED\n.*`)
	// Columns: email, name, active, awaits email confirmation.
	c.Assert(regexp.MustCompile(`(?m)\s`+regexp.QuoteMeta(unconfirmedEmail)+`\s+New Sign-up\s+false\s+true\s`).MatchString(out), qt.IsTrue, qt.Commentf("output:\n%s", out))
	c.Assert(regexp.MustCompile(`(?m)\s`+regexp.QuoteMeta(testEmail)+`\s+Acme Admin\s+true\s+false\s`).MatchString(out), qt.IsTrue, qt.Commentf("output:\n%s", out))

	var got struct {
		Users []struct {
			Email                   string `json:"email"`
			AwaitsEmailConfirmation bool   `json:"awaits_email_confirmation"`
			Tenant                  struct {
				Slug string `json:"slug"`
			} `json:"tenant"`
		} `json:"users"`
	}
	c.Assert(json.Unmarshal([]byte(runUsers(c, "list", "-o", "json")), &got), qt.IsNil)
	awaits := map[string]bool{}
	for _, u := range got.Users {
		awaits[u.Email] = u.AwaitsEmailConfirmation
		c.Assert(u.Tenant.Slug, qt.Equals, "acme", qt.Commentf("tenant of %s", u.Email))
	}
	c.Assert(awaits, qt.DeepEquals, map[string]bool{unconfirmedEmail: true, testEmail: false})
}
