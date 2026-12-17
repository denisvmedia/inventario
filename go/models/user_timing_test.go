package models_test

import (
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"
	"golang.org/x/crypto/bcrypt"

	"go.5x5.cz/inventario/models"
)

// BcryptRunsForTesting is how handler tests check that two answers a caller
// must not tell apart paid the same hashing work, so it has to count each
// computation exactly once, and only the ones that ran.
func TestBcryptRunsForTesting(t *testing.T) {
	c := qt.New(t)
	models.SetBcryptCostForTesting(t, bcrypt.MinCost)
	var user models.User

	before := models.BcryptRunsForTesting()
	c.Assert(user.SetPassword("Password123"), qt.IsNil)
	c.Assert(models.BcryptRunsForTesting()-before, qt.Equals, int64(1), qt.Commentf("SetPassword"))

	before = models.BcryptRunsForTesting()
	c.Assert(user.CheckPassword("Password123"), qt.IsTrue)
	c.Assert(models.BcryptRunsForTesting()-before, qt.Equals, int64(1), qt.Commentf("CheckPassword"))

	before = models.BcryptRunsForTesting()
	models.EqualizePasswordTiming("Password123")
	c.Assert(models.BcryptRunsForTesting()-before, qt.Equals, int64(1), qt.Commentf("EqualizePasswordTiming"))
}

// A password SetPassword refuses is never hashed, so it must not count as
// work. That includes one over the 72 bytes bcrypt can hash: validation
// refuses it before bcrypt sees it.
func TestBcryptRunsForTesting_RefusedPasswordCountsNothing(t *testing.T) {
	for _, tc := range []struct {
		name     string
		password string
	}{
		{name: "too weak", password: "password"},
		{name: "over 72 bytes", password: "Password1" + strings.Repeat("x", 64)},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			models.SetBcryptCostForTesting(t, bcrypt.MinCost)
			var user models.User

			before := models.BcryptRunsForTesting()
			c.Assert(user.SetPassword(tc.password), qt.IsNotNil)
			c.Assert(models.BcryptRunsForTesting(), qt.Equals, before)
			c.Assert(user.PasswordHash, qt.Equals, "")
		})
	}
}

// An OAuth-only account (#1394) has no password hash, and bcrypt rejects an
// empty hash without hashing anything. Sign-in must still pay a comparison
// for it, or a fast "Invalid credentials" marks the email as an account
// without a password (#2246).
func TestCheckPassword_NoPasswordHashPaysOneComparison(t *testing.T) {
	c := qt.New(t)
	models.SetBcryptCostForTesting(t, bcrypt.MinCost)
	user := models.User{Email: "oauth-only@example.com"}

	before := models.BcryptRunsForTesting()
	c.Assert(user.CheckPassword("Password123"), qt.IsFalse)
	c.Assert(models.BcryptRunsForTesting()-before, qt.Equals, int64(1))
}
