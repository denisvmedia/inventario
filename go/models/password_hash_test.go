package models_test

import (
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"
	"golang.org/x/crypto/bcrypt"

	"go.5x5.cz/inventario/models"
)

func TestHashPassword_ComparePassword(t *testing.T) {
	testCases := []struct {
		name     string
		password string
	}{
		{name: "ASCII", password: "correct horse battery staple"},
		{name: "Russian", password: "пароль из нескольких слов"},
		{name: "Czech", password: "příliš žluťoučký kůň"},
		{
			// 256 characters, 512 bytes: far past the 72 bytes bcrypt reads.
			name:     "256 characters outside ASCII",
			password: strings.Repeat("ж", 256),
		},
	}

	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			hash, err := models.HashPassword(tc.password, bcrypt.MinCost)
			c.Assert(err, qt.IsNil)
			c.Assert(hash, qt.Matches, `hmac-sha256:\$2a\$04\$.*`)

			c.Assert(models.ComparePassword(hash, tc.password), qt.IsNil)
			c.Assert(models.ComparePassword(hash, tc.password+"x"), qt.ErrorIs, bcrypt.ErrMismatchedHashAndPassword)
		})
	}
}

func TestComparePassword_EveryCharacterCounts(t *testing.T) {
	c := qt.New(t)
	// Both passwords share their first 100 bytes, more than bcrypt reads.
	prefix := strings.Repeat("ж", 50)
	hash, err := models.HashPassword(prefix+"a", bcrypt.MinCost)
	c.Assert(err, qt.IsNil)

	c.Assert(models.ComparePassword(hash, prefix+"a"), qt.IsNil)
	c.Assert(models.ComparePassword(hash, prefix+"b"), qt.ErrorIs, bcrypt.ErrMismatchedHashAndPassword)
}

func TestComparePassword_NormalizesUnicode(t *testing.T) {
	c := qt.New(t)
	composed := "heslo s \u010d"    // č as one code point
	decomposed := "heslo s c\u030c" // c and a combining caron
	hash, err := models.HashPassword(composed, bcrypt.MinCost)
	c.Assert(err, qt.IsNil)

	c.Assert(models.ComparePassword(hash, decomposed), qt.IsNil)
}

func TestComparePassword_BareBcryptHash(t *testing.T) {
	c := qt.New(t)
	// The form a password had before HashPassword: bcrypt of the password
	// itself. It must keep verifying.
	legacy, err := bcrypt.GenerateFromPassword([]byte("OldPassword1"), bcrypt.MinCost)
	c.Assert(err, qt.IsNil)

	c.Assert(models.ComparePassword(string(legacy), "OldPassword1"), qt.IsNil)
	c.Assert(models.ComparePassword(string(legacy), "OldPassword2"), qt.ErrorIs, bcrypt.ErrMismatchedHashAndPassword)

	user := &models.User{PasswordHash: string(legacy)}
	c.Assert(user.CheckPassword("OldPassword1"), qt.IsTrue)
	c.Assert(user.CheckPassword("OldPassword2"), qt.IsFalse)
}

func TestUser_SetPassword_LongPassword(t *testing.T) {
	models.SetBcryptCostForTesting(t, bcrypt.MinCost)
	c := qt.New(t)
	// 156 characters, 285 bytes.
	password := "длинная фраза из простых русских слов, которую трудно угадать, но легко запомнить, если повторять её каждый день по дороге на работу и обратно домой вечером"
	user := &models.User{}

	c.Assert(user.SetPassword(password), qt.IsNil)
	c.Assert(user.CheckPassword(password), qt.IsTrue)
	c.Assert(user.CheckPassword(password[:len(password)-1]), qt.IsFalse)
}
