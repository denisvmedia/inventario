package models

import (
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"time"
)

// Enable RLS for multi-tenant isolation
//ptah:schema:rls:enable table="refresh_tokens" comment="Enable RLS for multi-tenant refresh token isolation"
//ptah:schema:rls:policy name="refresh_token_isolation" table="refresh_tokens" for="ALL" to="inventario_app" using="tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != '' AND user_id = get_current_user_id() AND get_current_user_id() IS NOT NULL AND get_current_user_id() != ''" with_check="tenant_id = get_current_tenant_id() AND get_current_tenant_id() IS NOT NULL AND get_current_tenant_id() != '' AND user_id = get_current_user_id() AND get_current_user_id() IS NOT NULL AND get_current_user_id() != ''" comment="Ensures refresh tokens can only be accessed and modified by the owning user within their tenant"
//ptah:schema:rls:policy name="refresh_token_background_worker_access" table="refresh_tokens" for="ALL" to="inventario_background_worker" using="true" with_check="true" comment="Allows background workers to access all refresh tokens for cleanup"

//ptah:schema:table name="refresh_tokens"
type RefreshToken struct {
	//ptah:embedded mode="inline"
	TenantUserAwareEntityID
	//ptah:schema:field name="token_hash" type="VARCHAR(128)" not_null="true"
	TokenHash string `json:"-" db:"token_hash"`
	//ptah:schema:field name="expires_at" type="TIMESTAMP" not_null="true"
	ExpiresAt time.Time `json:"expires_at" db:"expires_at"`
	//ptah:schema:field name="created_at" type="TIMESTAMP" not_null="true" default_expr="CURRENT_TIMESTAMP"
	CreatedAt time.Time `json:"created_at" db:"created_at"`
	//ptah:schema:field name="last_used_at" type="TIMESTAMP"
	LastUsedAt *time.Time `json:"last_used_at,omitempty" db:"last_used_at"`
	//ptah:schema:field name="ip_address" type="VARCHAR(45)"
	IPAddress string `json:"ip_address,omitempty" db:"ip_address"`
	//ptah:schema:field name="user_agent" type="TEXT"
	UserAgent string `json:"user_agent,omitempty" db:"user_agent"`
	//ptah:schema:field name="revoked_at" type="TIMESTAMP"
	RevokedAt *time.Time `json:"revoked_at,omitempty" db:"revoked_at"`
	// SessionEnded says why the token is revoked: true when its session was
	// ended (a sign-out, a new password, an administrator, and so on), false
	// when it was exchanged for a newer token. Ending every session of the
	// user sets it on the exchanged tokens too. It never goes back to false. A
	// server that does not know the column leaves it false, so what that
	// server revokes counts as exchanged.
	//ptah:schema:field name="session_ended" type="BOOLEAN" not_null="true" default="false"
	SessionEnded bool `json:"-" db:"session_ended"`
}

// PostgreSQL-specific indexes for refresh_tokens
type RefreshTokenIndexes struct {
	// Unique index for the immutable UUID (deduplication key for import/restore)
	//ptah:schema:index name="idx_refresh_tokens_uuid" fields="uuid" unique="true" table="refresh_tokens"
	_ int

	// Index for user-based queries
	//ptah:schema:index name="idx_refresh_tokens_user_id" fields="user_id" table="refresh_tokens"
	_ int

	// Unique index for token hash lookups
	//ptah:schema:index name="idx_refresh_tokens_token_hash" fields="token_hash" unique="true" table="refresh_tokens"
	_ int

	// Index for expiry-based cleanup
	//ptah:schema:index name="idx_refresh_tokens_expires_at" fields="expires_at" table="refresh_tokens"
	_ int
}

// GenerateRefreshToken creates a cryptographically secure random token and its SHA-256 hash.
// Returns the raw token (to send to client), the hash (to store in DB), and any error.
func GenerateRefreshToken() (token string, hash string, err error) {
	b := make([]byte, 32)
	if _, err = rand.Read(b); err != nil {
		return "", "", err
	}
	token = base64.RawURLEncoding.EncodeToString(b)
	h := sha256.Sum256([]byte(token))
	hash = base64.RawURLEncoding.EncodeToString(h[:])
	return token, hash, nil
}

// HashRefreshToken computes the SHA-256 hash of a raw token string.
func HashRefreshToken(token string) string {
	h := sha256.Sum256([]byte(token))
	return base64.RawURLEncoding.EncodeToString(h[:])
}

// IsValid reports whether the refresh token is not expired and not revoked.
func (rt *RefreshToken) IsValid() bool {
	if rt.RevokedAt != nil {
		return false
	}
	return time.Now().Before(rt.ExpiresAt)
}

// IsExchanged reports whether the token was exchanged for a newer one and the
// sessions of the user have not all been ended since. A client drops a token
// it exchanged, so one that comes back is taken for a stolen copy and ends
// every session of the user. A token whose session was ended is only refused.
func (rt *RefreshToken) IsExchanged() bool {
	return rt.RevokedAt != nil && !rt.SessionEnded
}
