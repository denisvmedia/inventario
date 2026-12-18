package models

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/base64"
	"strings"

	"golang.org/x/crypto/bcrypt"
	"golang.org/x/text/unicode/norm"
)

// bcrypt reads at most 72 bytes of its input, which would cap a password at
// 72 bytes: 36 letters of Czech or Russian. So a password is first reduced to
// a fixed-length key with HMAC-SHA-256, and bcrypt hashes that key: every
// character counts, whatever the length or the script of the password.
//
// The stored hash of such a password is hmacSchemePrefix followed by the
// bcrypt string. A hash without the prefix is bcrypt of the password itself,
// the form every hash had before; it still verifies, so nobody has to change
// a password.
const hmacSchemePrefix = "hmac-sha256:"

// passwordPrehashKey is not a secret. Keying the HMAC makes the bcrypt input
// differ from a plain SHA-256 of the password, so unsalted SHA-256 hashes
// leaked from somewhere else cannot be tried against these hashes.
var passwordPrehashKey = []byte("inventario password v1")

// prehashPassword returns the bcrypt input for password: the base64 of its
// HMAC-SHA-256, 44 bytes with no NUL byte. The password is put in Unicode
// NFC first, so "č" typed as one code point or as "c" plus a combining caron
// is the same password.
func prehashPassword(password string) []byte {
	mac := hmac.New(sha256.New, passwordPrehashKey)
	mac.Write([]byte(norm.NFC.String(password)))
	sum := mac.Sum(nil)
	out := make([]byte, base64.StdEncoding.EncodedLen(len(sum)))
	base64.StdEncoding.Encode(out, sum)
	return out
}

// HashPassword returns the stored form of password, hashed with bcrypt at
// cost. It does not validate the password; ValidatePassword does.
func HashPassword(password string, cost int) (string, error) {
	hash, err := bcrypt.GenerateFromPassword(prehashPassword(password), cost)
	if err != nil {
		return "", err
	}
	return hmacSchemePrefix + string(hash), nil
}

// ComparePassword checks password against a stored hash, one HashPassword
// made or a bare bcrypt hash. It returns nil on a match and the bcrypt error
// otherwise: bcrypt.ErrMismatchedHashAndPassword for a wrong password.
func ComparePassword(hash, password string) error {
	if rest, ok := strings.CutPrefix(hash, hmacSchemePrefix); ok {
		return bcrypt.CompareHashAndPassword([]byte(rest), prehashPassword(password))
	}
	return bcrypt.CompareHashAndPassword([]byte(hash), []byte(password))
}
