package input

import (
	"regexp"

	"go.5x5.cz/inventario/models"
)

// Package-level compiled regex patterns for validation
var (
	emailPattern = regexp.MustCompile(`^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$`)
	slugPattern  = regexp.MustCompile(`^[a-z0-9]+(?:-[a-z0-9]+)*$`)
)

// IsValidEmail checks if the given string is a valid email address
func IsValidEmail(email string) bool {
	return emailPattern.MatchString(email)
}

// IsValidSlug checks if the given string is a valid slug
func IsValidSlug(slug string) bool {
	return slugPattern.MatchString(slug)
}

// IsValidPassword reports whether password meets the rules the server
// stores a password by (models.ValidatePassword) for the account pc
// describes, so the prompt refuses exactly what the command would.
func IsValidPassword(password string, pc models.PasswordContext) bool {
	return models.ValidatePassword(password, pc) == nil
}
