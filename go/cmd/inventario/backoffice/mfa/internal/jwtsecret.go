// Package internal is the shared helper for the back-office MFA CLI
// subcommands. Resolves the JWT secret from the --jwt-secret flag, or from
// the environment (see ResolveJWTSecret), and rejects values too short to
// satisfy the secrets package's SubkeyLen >= 32 requirement, and holds what
// the subcommands print when they end a user's sessions.
//
// Kept in a sub-package so each subcommand's main package can import
// it without pulling in a circular dependency on the parent `mfa`
// package.
package internal

import (
	"encoding/hex"
	"errors"
	"os"
)

// The environment variables ResolveJWTSecret reads when --jwt-secret is
// not given, in order: the one for these commands, then the server's own,
// so the commands work without the flag inside the server's container.
const (
	EnvJWTSecret       = "INVENTARIO_BACKOFFICE_MFA_JWT_SECRET" // #nosec G101 -- the name of a variable, not a secret
	EnvServerJWTSecret = "INVENTARIO_RUN_JWT_SECRET"            // #nosec G101 -- the name of a variable, not a secret
)

// ResolveJWTSecret converts the flag-supplied JWT secret string into a
// byte slice suitable for services.NewMFAService. Accepts both
// hex-encoded (64+ hex chars) and plain-string (32+ bytes) inputs —
// mirrors the server's getJWTSecret behaviour in cmd/inventario/run/
// bootstrap/crypto.go so a config-file value works in both places
// without re-encoding.
//
// configSecret is the --jwt-secret value; when it is empty, the secret
// comes from EnvJWTSecret, then from EnvServerJWTSecret.
func ResolveJWTSecret(configSecret string) ([]byte, error) {
	if configSecret == "" {
		configSecret = os.Getenv(EnvJWTSecret)
	}
	if configSecret == "" {
		configSecret = os.Getenv(EnvServerJWTSecret)
	}
	if configSecret == "" {
		return nil, errors.New("the JWT secret is required: pass --jwt-secret, or set " + EnvJWTSecret + " or " + EnvServerJWTSecret + " (the server's)")
	}
	if decoded, err := hex.DecodeString(configSecret); err == nil && len(decoded) >= 32 {
		return decoded, nil
	}
	if len(configSecret) >= 32 {
		return []byte(configSecret), nil
	}
	return nil, errors.New("JWT secret is too short: need at least 32 bytes plaintext or 64 hex chars")
}
