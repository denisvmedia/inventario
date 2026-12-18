package apiserver

import (
	"context"
	"fmt"
	"log/slog"
	"math"
	"net/http"
	"time"

	"github.com/golang-jwt/jwt/v5"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// extractTokenFromRequest extracts the JWT token from the Authorization
// Bearer header. The token is taken ONLY from the header — a previously
// supported `?token=` query-parameter fallback was removed (#1780) because
// full-scope access tokens in URLs leak via Referer headers, proxy/access
// logs and browser history. Genuine browser file/thumbnail downloads use
// HMAC-signed URLs (SignedURLMiddleware), not JWTs.
//
// The Bearer auth-scheme name is matched case-insensitively per RFC 7235 §2.1
// (delegated to parseBearerToken — shared with the back-office middleware so
// both planes accept the same wire shape).
func extractTokenFromRequest(r *http.Request) (string, error) {
	authHeader := r.Header.Get("Authorization")
	if authHeader == "" {
		return "", fmt.Errorf("authorization header required")
	}

	tokenString, ok := parseBearerToken(authHeader)
	if !ok {
		return "", fmt.Errorf("bearer token required")
	}
	return tokenString, nil
}

// validateJWTToken validates the JWT token and returns the claims.
// It enforces the token's expiration, its token_type (so only access tokens
// reach authenticated endpoints — see the token_type block below for #1778),
// and, if blacklist is non-nil, whether the token's JTI or the user have been
// revoked.
func validateJWTToken(ctx context.Context, tokenString string, jwtSecret []byte, blacklist services.TokenBlacklister) (jwt.MapClaims, error) {
	token, err := jwt.Parse(tokenString, func(token *jwt.Token) (any, error) {
		if _, ok := token.Method.(*jwt.SigningMethodHMAC); !ok {
			return nil, fmt.Errorf("unexpected signing method: %v", token.Header["alg"])
		}
		return jwtSecret, nil
	})

	if err != nil || !token.Valid {
		return nil, fmt.Errorf("invalid token")
	}

	claims, ok := token.Claims.(jwt.MapClaims)
	if !ok {
		return nil, fmt.Errorf("invalid token claims")
	}

	// Explicitly validate expiration claim exists and is valid
	if exp, ok := claims["exp"]; !ok {
		return nil, fmt.Errorf("token missing expiration claim")
	} else if expFloat, ok := exp.(float64); !ok {
		return nil, fmt.Errorf("invalid expiration claim format")
	} else if int64(expFloat) <= time.Now().Unix() {
		return nil, fmt.Errorf("token expired")
	}

	// Enforce the token type so only genuine access tokens reach
	// authenticated endpoints (#1778, tightened in #1791). Every JWT the
	// apiserver mints is signed with the same jwtSecret, so a valid
	// signature + unexpired exp is NOT enough to prove a token was meant
	// for the access path. Without this check the step-1 mfa_token —
	// handed out before the TOTP code is verified — could be replayed
	// verbatim as a Bearer token, fully bypassing the second factor for
	// its ~5-minute TTL.
	//
	// Admission rule: token_type == accessTokenType ("access"). Every
	// access-token mint (issueAccessToken, signAdminAccessToken,
	// signImpersonationToken) stamps it, so impersonation tokens are
	// included. Anything else — missing token_type, mfa_challenge, or
	// any future special-purpose JWT — is rejected, which makes
	// JWTMiddleware respond 401.
	tokenType, _ := claims["token_type"].(string)
	if tokenType != accessTokenType {
		return nil, fmt.Errorf("invalid token type")
	}

	// Cross-plane defensive guard (#1785, Phase 2): a back-office
	// access token MUST NEVER satisfy the tenant JWT middleware, even
	// though it is signed with the same secret. Two independent rejects
	// — `aud == "backoffice"` and `admin_id` presence — so a token
	// where one signal is somehow misset is still rejected by the
	// other. Tenant tokens never carry admin_id; back-office tokens
	// always carry aud="backoffice".
	if aud, _ := claims["aud"].(string); aud == backofficeTokenAudience {
		return nil, fmt.Errorf("invalid token audience")
	}
	if adminID, _ := claims["admin_id"].(string); adminID != "" {
		return nil, fmt.Errorf("token carries backoffice admin_id claim")
	}

	// Check blacklist when a blacklister is configured.
	if blacklist != nil {
		if err := checkTokenBlacklist(ctx, claims, blacklist); err != nil {
			return nil, err
		}
	}

	return claims, nil
}

// checkTokenBlacklist checks whether the token JTI or the user has been blacklisted.
//
// Design: errors from the blacklist backend (e.g. Redis unavailability) are
// logged but do NOT block the request (fail-open). This is an intentional
// trade-off: a Redis outage causes recently-revoked tokens to be accepted
// temporarily rather than taking the entire API offline. Operators should
// monitor blacklist errors and ensure Redis availability. For environments
// where fail-closed is required, replace the error-branch with a 401 return.
func checkTokenBlacklist(ctx context.Context, claims jwt.MapClaims, blacklist services.TokenBlacklister) error {
	if jti, ok := claims["jti"].(string); ok && jti != "" {
		blacklisted, err := blacklist.IsBlacklisted(ctx, jti)
		if err != nil {
			// Fail-open: log the error but allow the request through.
			slog.ErrorContext(ctx, "Failed to check token blacklist", "error", err)
		} else if blacklisted {
			return fmt.Errorf("token has been revoked")
		}
	}

	if userID, ok := claims["user_id"].(string); ok && userID != "" {
		since, blacklisted, err := blacklist.UserBlacklistedSince(ctx, userID)
		if err != nil {
			// Fail-open: log the error but allow the request through.
			slog.ErrorContext(ctx, "Failed to check user blacklist", "error", err)
		} else if blacklisted {
			return checkUserBlacklistIat(claims, since)
		}
	}

	return nil
}

// checkUserBlacklistIat verifies that the token was issued after the user's
// blacklist timestamp (set e.g. on a password change): a token issued at or
// before it (issuedByUserStamp) is rejected.
func checkUserBlacklistIat(claims jwt.MapClaims, since time.Time) error {
	if issuedByUserStamp(claims, since) {
		return fmt.Errorf("user session has been revoked")
	}
	return nil
}

// issuedByUserStamp reports whether the token whose claims are given was
// issued at or before since, the stamp of a user-level revocation. Both are
// counted in whole seconds: the blacklist stores the second of the stamp and
// a token carries the second it was issued in. A token issued in the second
// of the stamp may predate it, so it counts as issued before; a session
// started after the stamp in that second waits for the next one first
// (waitPastUserStamp). A token with no iat claim counts as issued before.
// The refresh handlers compare the creation time of a refresh token the same
// way.
func issuedByUserStamp(claims jwt.MapClaims, since time.Time) bool {
	iat, hasIat := claims["iat"].(float64)
	if !hasIat {
		return true
	}
	return int64(math.Floor(iat)) <= since.Unix()
}

// maxUserStampWait bounds waitPastUserStamp. The stamp's second ends within
// a second of any moment in it; a stamp further ahead comes from a clock
// that runs ahead of this one, and the wait does not follow it.
const maxUserStampWait = time.Second

// waitPastUserStamp waits until the second of the user-level revocation
// stamp under key has passed, when it has not, so that a session started
// now is not counted as issued before the stamp (issuedByUserStamp). Every
// sign-in and refresh calls it, through persistRefreshToken, before it
// stores the refresh token and mints the access token. It returns at once
// when blacklist is nil, there is no stamp, or the lookup fails, and returns
// ctx's error when ctx ends during the wait.
//
// A session that waits is accepted, so a sign-in under way while the
// sessions are ended is refused only by the checks it makes after storing
// its refresh token. That holds because every writer of the stamp writes its
// change and revokes the refresh tokens before it stamps
// (services.TokenBlacklister.BlacklistUserTokens).
func waitPastUserStamp(ctx context.Context, blacklist services.TokenBlacklister, key string) error {
	if blacklist == nil {
		return nil
	}
	since, stamped, err := blacklist.UserBlacklistedSince(ctx, key)
	if err != nil {
		slog.WarnContext(ctx, "Failed to read the revocation stamp before starting a session", "error", err)
		return nil
	}
	if !stamped {
		return nil
	}
	wait := min(time.Until(time.Unix(since.Unix()+1, 0)), maxUserStampWait)
	if wait <= 0 {
		return nil
	}
	timer := time.NewTimer(wait)
	defer timer.Stop()
	select {
	case <-timer.C:
		return nil
	case <-ctx.Done():
		return ctx.Err()
	}
}

// extractUserIDFromClaims extracts user ID from JWT claims
func extractUserIDFromClaims(claims jwt.MapClaims) (string, error) {
	userID, ok := claims["user_id"].(string)
	if !ok {
		return "", fmt.Errorf("invalid user ID in token")
	}
	return userID, nil
}

// validateUser retrieves and validates the user from the registry
func validateUser(r *http.Request, userID string, userRegistry registry.UserRegistry) (*models.User, error) {
	user, err := userRegistry.Get(r.Context(), userID)
	if err != nil {
		return nil, fmt.Errorf("user not found")
	}

	if !user.IsActive {
		return nil, fmt.Errorf("user account disabled")
	}

	return user, nil
}

// JWTMiddleware creates middleware that validates JWT tokens and extracts user context.
// Pass a non-nil blacklist to enable token/user revocation checks.
//
// It refuses personal API tokens with 403 api_token.endpoint_not_allowed. Every
// route that authenticates with it alone — the account, session, MFA and token
// management endpoints among them — is therefore closed to tokens; routes that
// accept tokens use SessionOrAPITokenMiddleware instead.
func JWTMiddleware(jwtSecret []byte, userRegistry registry.UserRegistry, blacklist services.TokenBlacklister) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if requestCarriesAPIToken(r) {
				_ = codedForbiddenError(w, r, errAPITokenEndpointNotAllowed, apiTokenEndpointNotAllowedCode)
				return
			}

			// Extract token from request
			tokenString, err := extractTokenFromRequest(r)
			if err != nil {
				http.Error(w, err.Error(), http.StatusUnauthorized)
				return
			}

			// Validate JWT token (and check blacklist if configured)
			claims, err := validateJWTToken(r.Context(), tokenString, jwtSecret, blacklist)
			if err != nil {
				http.Error(w, err.Error(), http.StatusUnauthorized)
				return
			}

			// Extract user ID from claims
			userID, err := extractUserIDFromClaims(claims)
			if err != nil {
				http.Error(w, err.Error(), http.StatusUnauthorized)
				return
			}

			// Validate user
			user, err := validateUser(r, userID, userRegistry)
			if err != nil {
				if err.Error() == "user account disabled" {
					http.Error(w, err.Error(), http.StatusForbidden)
				} else {
					http.Error(w, err.Error(), http.StatusUnauthorized)
				}
				return
			}

			// Add user to context
			ctx := appctx.WithUser(r.Context(), user)
			// Plumb the validated JWT claims so downstream helpers
			// (audit logging, impersonation #1750) can read `imp` /
			// `impersonated_by` without re-parsing the bearer token.
			ctx = appctx.WithJWTClaims(ctx, claims)
			next.ServeHTTP(w, r.WithContext(ctx))
		})
	}
}

// RequireAuth is an alias for JWTMiddleware.
func RequireAuth(jwtSecret []byte, userRegistry registry.UserRegistry, blacklist services.TokenBlacklister) func(http.Handler) http.Handler {
	return JWTMiddleware(jwtSecret, userRegistry, blacklist)
}
