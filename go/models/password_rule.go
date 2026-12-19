package models

import (
	"unicode/utf8"

	"github.com/jellydator/validation"

	"go.5x5.cz/inventario/internal/passwordblocklist"
)

// PasswordMinChars and PasswordMaxChars bound a new password, counted in
// characters (Unicode code points). No character class is asked for: letters
// of any script, digits, symbols and spaces are all fine, in any mix. The
// upper bound only limits what a client can make the server hash; a sign-in
// request takes up to 3072 bytes of password (loginPasswordMaxLen in
// apiserver), which fits 256 characters in any canonically equivalent form.
const (
	PasswordMinChars = 8
	PasswordMaxChars = 256
)

// The codes of the errors ValidatePassword returns. The frontend shows a
// message for each one under the password field.
const (
	PasswordTooShortCode = "validation_password_too_short"
	PasswordTooLongCode  = "validation_password_too_long"
	PasswordCommonCode   = "validation_password_common"
	PasswordPersonalCode = "validation_password_personal"
	PasswordPatternCode  = "validation_password_pattern"
)

// PasswordContext holds what is known about the account a password is for:
// its email address and its name. A password must not be either, nor a part
// of them. A caller that does not know them yet leaves them empty.
type PasswordContext struct {
	Email string
	Name  string
}

// ValidatePassword validates a new password without setting it. It checks
// the length first, then refuses a password that is common, personal or a
// simple pattern (package passwordblocklist): one on the list of common
// passwords, or one of them of at least four characters with digits or
// symbols added at its start or end; the service name, the email address or
// the name, or a part of them; one character or group of characters
// repeated, a sequence such as abcdefgh, or a row of keys such as qwertyui.
// Only a password that is being set goes through it: a password
// already stored keeps working whatever the rule says about it now.
func ValidatePassword(password string, pc PasswordContext) error {
	if err := ValidatePasswordLength(password); err != nil {
		return err
	}
	switch passwordblocklist.Check(password, pc.Email, pc.Name) {
	case passwordblocklist.Common:
		return validation.NewError(PasswordCommonCode,
			"password is one of the most common passwords, or one of them with digits or symbols added")
	case passwordblocklist.Personal:
		return validation.NewError(PasswordPersonalCode,
			"password must not be the service name, your email or your name, or a part of them")
	case passwordblocklist.Pattern:
		return validation.NewError(PasswordPatternCode,
			"password must not be one character or group of characters repeated, a sequence such as abcdefgh, or a row of keys such as qwertyui")
	}
	return nil
}

// ValidatePasswordLength checks only the length rule of ValidatePassword. It
// is for a configured password that may not be set at all, such as the admin
// password `inventario db migrate data` takes on every deploy but sets only
// when it creates the admin.
func ValidatePasswordLength(password string) error {
	switch n := utf8.RuneCountInString(password); {
	case n < PasswordMinChars:
		return validation.NewError(PasswordTooShortCode, "password must be at least 8 characters long")
	case n > PasswordMaxChars:
		return validation.NewError(PasswordTooLongCode, "password must be at most 256 characters long")
	}
	return nil
}
