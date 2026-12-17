package models_test

import (
	"context"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
)

func TestUser_ValidateWithContext(t *testing.T) {
	// Happy path tests
	t.Run("valid user", func(t *testing.T) {
		c := qt.New(t)
		user := &models.User{
			TenantAwareEntityID: models.TenantAwareEntityID{
				TenantID: "tenant-123",
			},
			Email: "test@example.com",
			Name:  "Test User",
		}

		err := user.ValidateWithContext(context.Background())
		c.Assert(err, qt.IsNil)
	})

	t.Run("valid admin user", func(t *testing.T) {
		c := qt.New(t)
		user := &models.User{
			TenantAwareEntityID: models.TenantAwareEntityID{
				TenantID: "tenant-123",
			},
			Email: "admin@example.com",
			Name:  "Admin User",
		}

		err := user.ValidateWithContext(context.Background())
		c.Assert(err, qt.IsNil)
	})

	// Unhappy path tests
	t.Run("invalid user cases", func(t *testing.T) {
		testCases := []struct {
			name        string
			user        *models.User
			expectedErr string
		}{
			{
				name: "empty email",
				user: &models.User{
					TenantAwareEntityID: models.TenantAwareEntityID{
						TenantID: "tenant-123",
					},
					Email: "",
					Name:  "Test User",
				},
				expectedErr: "cannot be blank",
			},
			{
				name: "invalid email format",
				user: &models.User{
					TenantAwareEntityID: models.TenantAwareEntityID{
						TenantID: "tenant-123",
					},
					Email: "invalid-email",
					Name:  "Test User",
				},
				expectedErr: "must be in a valid format",
			},
			{
				name: "empty name",
				user: &models.User{
					TenantAwareEntityID: models.TenantAwareEntityID{
						TenantID: "tenant-123",
					},
					Email: "test@example.com",
					Name:  "",
				},
				expectedErr: "cannot be blank",
			},
			{
				name: "empty tenant ID",
				user: &models.User{
					Email: "test@example.com",
					Name:  "Test User",
				},
				expectedErr: "cannot be blank",
			},
			{
				name: "name too long",
				user: &models.User{
					TenantAwareEntityID: models.TenantAwareEntityID{
						TenantID: "tenant-123",
					},
					Email: "test@example.com",
					Name:  "This is a very long user name that exceeds the maximum allowed length of 100 characters for testing purposes",
				},
				expectedErr: "the length must be between 1 and 100",
			},
			{
				name: "a NUL in the name",
				user: &models.User{
					TenantAwareEntityID: models.TenantAwareEntityID{
						TenantID: "tenant-123",
					},
					Email: "test@example.com",
					Name:  "Test\x00User",
				},
				expectedErr: "name: must not contain control characters",
			},
			{
				name: "a line break in the name",
				user: &models.User{
					TenantAwareEntityID: models.TenantAwareEntityID{
						TenantID: "tenant-123",
					},
					Email: "test@example.com",
					Name:  "Test\nUser",
				},
				expectedErr: "name: must not contain control characters",
			},
			{
				name: "email too long",
				user: &models.User{
					TenantAwareEntityID: models.TenantAwareEntityID{
						TenantID: "tenant-123",
					},
					Email: "this-is-a-very-long-email-address-that-exceeds-the-maximum-allowed-length-of-255-characters-for-testing-purposes-and-should-fail-validation-because-it-is-way-too-long-for-an-email-address-in-any-practical-scenario-that-we-might-encounter-in-real-world-usage-and-this-should-definitely-be-over-255-characters@example.com",
					Name:  "Test User",
				},
				expectedErr: "the length must be between 1 and 255",
			},
		}

		for _, tc := range testCases {
			t.Run(tc.name, func(t *testing.T) {
				c := qt.New(t)
				err := tc.user.ValidateWithContext(context.Background())
				c.Assert(err, qt.IsNotNil)
				c.Assert(err.Error(), qt.Contains, tc.expectedErr)
			})
		}
	})
}

func TestUser_SetPassword(t *testing.T) {
	// Happy path tests
	t.Run("set valid password", func(t *testing.T) {
		c := qt.New(t)
		user := &models.User{}
		err := user.SetPassword("ValidPassword123")
		c.Assert(err, qt.IsNil)
		c.Assert(user.PasswordHash, qt.Not(qt.Equals), "")
		c.Assert(user.PasswordHash, qt.Not(qt.Equals), "ValidPassword123")
	})

	// Unhappy path tests — SetPassword must enforce the same complexity rules
	// as ValidatePassword so weak passwords cannot reach bcrypt via admin
	// tooling, seed data, or any other code path that bypassed the validator.
	t.Run("rejects weak passwords", func(t *testing.T) {
		testCases := []struct {
			name        string
			password    string
			expectedErr string
		}{
			{
				name:        "too short",
				password:    "Short1",
				expectedErr: "password must be at least 8 characters long",
			},
			{
				name:        "no uppercase letter",
				password:    "validpassword123",
				expectedErr: "password must contain at least one uppercase letter",
			},
			{
				name:        "no lowercase letter",
				password:    "VALIDPASSWORD123",
				expectedErr: "password must contain at least one lowercase letter",
			},
			{
				name:        "no digit",
				password:    "ValidPassword",
				expectedErr: "password must contain at least one digit",
			},
		}
		for _, tc := range testCases {
			t.Run(tc.name, func(t *testing.T) {
				c := qt.New(t)
				user := &models.User{}
				err := user.SetPassword(tc.password)
				c.Assert(err, qt.IsNotNil)
				c.Assert(err.Error(), qt.Contains, tc.expectedErr)
				c.Assert(user.PasswordHash, qt.Equals, "", qt.Commentf("PasswordHash must remain unset on rejection"))
			})
		}
	})
}

func TestUser_CheckPassword(t *testing.T) {
	// Happy path tests
	t.Run("correct password", func(t *testing.T) {
		c := qt.New(t)
		user := &models.User{}
		password := "ValidPassword123"
		err := user.SetPassword(password)
		c.Assert(err, qt.IsNil)

		isValid := user.CheckPassword(password)
		c.Assert(isValid, qt.IsTrue)
	})

	// Unhappy path tests
	t.Run("incorrect password", func(t *testing.T) {
		c := qt.New(t)
		user := &models.User{}
		err := user.SetPassword("ValidPassword123")
		c.Assert(err, qt.IsNil)

		isValid := user.CheckPassword("WrongPassword")
		c.Assert(isValid, qt.IsFalse)
	})
}

func TestValidatePassword(t *testing.T) {
	// Happy path tests
	t.Run("valid passwords", func(t *testing.T) {
		testCases := []struct {
			name     string
			password string
		}{
			{
				name:     "valid password with all requirements",
				password: "ValidPassword123",
			},
			{
				name:     "minimum length with all requirements",
				password: "Valid1Aa",
			},
			{
				name:     "72 bytes",
				password: "Valid1Aa" + strings.Repeat("x", 64),
			},
			{
				// 32 Cyrillic letters take 64 bytes.
				name:     "72 bytes with letters outside ASCII",
				password: "Valid1Aa" + strings.Repeat("ж", 32),
			},
			{
				name:     "Czech letters only",
				password: "Žluťoučký7",
			},
			{
				name:     "Russian letters only",
				password: "Пароль2024",
			},
			{
				name:     "digits of another script",
				password: "Пароль٢٠٢٤",
			},
		}

		for _, tc := range testCases {
			t.Run(tc.name, func(t *testing.T) {
				c := qt.New(t)
				err := models.ValidatePassword(tc.password)
				c.Assert(err, qt.IsNil)
			})
		}
	})

	// Unhappy path tests
	t.Run("invalid passwords", func(t *testing.T) {
		testCases := []struct {
			name        string
			password    string
			expectedErr string
		}{
			{
				name:        "too short",
				password:    "Short1",
				expectedErr: "password must be at least 8 characters long",
			},
			{
				name:        "no uppercase letter",
				password:    "validpassword123",
				expectedErr: "password must contain at least one uppercase letter",
			},
			{
				name:        "no lowercase letter",
				password:    "VALIDPASSWORD123",
				expectedErr: "password must contain at least one lowercase letter",
			},
			{
				name:        "no digit",
				password:    "ValidPassword",
				expectedErr: "password must contain at least one digit",
			},
			{
				name:        "Russian without an upper-case letter",
				password:    "пароль2024",
				expectedErr: "password must contain at least one uppercase letter",
			},
			{
				name:        "Czech without a lower-case letter",
				password:    "ŽLUŤOUČKÝ7",
				expectedErr: "password must contain at least one lowercase letter",
			},
			{
				// Neither the Cyrillic letters nor the hyphens are digits.
				name:        "Russian without a digit",
				password:    "Пароль-без-цифр",
				expectedErr: "password must contain at least one digit",
			},
			{
				// 6 characters, 9 bytes.
				name:        "fewer than 8 characters in more than 8 bytes",
				password:    "Aa1жжж",
				expectedErr: "password must be at least 8 characters long",
			},
			{
				name:        "73 bytes",
				password:    "Valid1Aa" + strings.Repeat("x", 65),
				expectedErr: "password must be at most 72 bytes long",
			},
			{
				// 41 characters, 74 bytes.
				name:        "fewer than 72 characters but more than 72 bytes",
				password:    "Valid1Aa" + strings.Repeat("ж", 33),
				expectedErr: "password must be at most 72 bytes long",
			},
		}

		for _, tc := range testCases {
			t.Run(tc.name, func(t *testing.T) {
				c := qt.New(t)
				err := models.ValidatePassword(tc.password)
				c.Assert(err, qt.IsNotNil)
				c.Assert(err.Error(), qt.Contains, tc.expectedErr)
			})
		}
	})
}

func TestUser_UpdateLastLogin(t *testing.T) {
	t.Run("update last login timestamp", func(t *testing.T) {
		c := qt.New(t)
		user := &models.User{}
		c.Assert(user.LastLoginAt, qt.IsNil)

		user.UpdateLastLogin()
		c.Assert(user.LastLoginAt, qt.IsNotNil)
	})
}
