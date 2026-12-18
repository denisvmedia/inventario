package apiserver

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"time"

	"github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"

	"go.5x5.cz/inventario/models"
)

// Back-office MFA login completion (issue #1785, Phase 4).
//
// This is the step-2 sibling of POST /backoffice/auth/login. Step-1
// (in backoffice_auth.go) verifies the password and, when the user has
// `mfa_enforced=true` AND an enabled enrollment row, mints a short-lived
// challenge JWT and returns it in the 200 response body. Step-2
// (this file) validates the challenge token, validates a TOTP or backup
// code, and completes the login by minting the standard access + refresh
// tokens.
//
// The challenge token is signed with the same shared JWT secret as the
// access tokens — rotating the secret invalidates everything, which is
// the desired blast radius. The `aud` claim is what isolates the planes
// from each other: any back-office JWT carries `aud == "backoffice"`,
// and the step-2 handler additionally enforces a
// `token_type == "backoffice_mfa_challenge"` claim so a back-office
// ACCESS token can never be replayed at /login/mfa.

// loginMFA completes a back-office login with MFA.
// @Summary Complete back-office login with MFA
// @Description Exchange a short-lived MFA challenge token + TOTP/backup code for a back-office access token. Issues a `backoffice` aud access token in the body and sets a `backoffice_refresh_token` cookie at `/api/v1/backoffice`.
// @Tags backoffice-auth
// @Accept json
// @Produce json
// @Param data body BackofficeLoginMFARequest true "MFA challenge response"
// @Success 200 {object} BackofficeLoginResponse "OK"
// @Failure 400 {string} string "Bad Request"
// @Failure 401 {string} string "Unauthorized — invalid token or code"
// @Failure 429 {string} string "Too Many Requests — account locked"
// @Failure 501 {string} string "MFA not configured"
// @Router /backoffice/auth/login/mfa [post]
func (api *BackofficeAuthAPI) loginMFA(w http.ResponseWriter, r *http.Request) {
	var req BackofficeLoginMFARequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, "Invalid request", http.StatusBadRequest)
		return
	}
	if req.MFAToken == "" || (req.TOTPCode == "" && req.BackupCode == "") {
		http.Error(w, "mfa_token and one of totp_code or backup_code are required", http.StatusBadRequest)
		return
	}
	if api.mfaService == nil || api.mfaRegistry == nil {
		http.Error(w, "MFA not configured", http.StatusNotImplemented)
		return
	}

	claims, err := api.parseBackofficeMFAToken(r.Context(), req.MFAToken)
	if err != nil {
		slog.WarnContext(r.Context(), "Backoffice login_mfa: invalid mfa_token", "error", err)
		http.Error(w, "Invalid or expired MFA token", http.StatusUnauthorized)
		return
	}

	user, err := api.backofficeUserRegistry.Get(r.Context(), claims.AdminID)
	if err != nil || !user.IsActive {
		slog.WarnContext(r.Context(), "Backoffice login_mfa: user lookup failed", "admin_id", claims.AdminID, "error", err)
		http.Error(w, "Invalid or expired MFA token", http.StatusUnauthorized)
		return
	}
	// A new password ends the sign-ins that used the old one, and one
	// waiting for its second factor is one of them. A challenge without the
	// fingerprint, which a server of the previous release issues during an
	// upgrade, is checked against the hash read here; the check after the
	// token store still sees a change from here on.
	if challengePasswordChanged(api.mfaPasswordKey, claims.PasswordFingerprint, user.PasswordHash) {
		api.auditRefusedSession(r, user.ID, backofficeActionLoginMFAFailed, errSignInPasswordChanged)
		http.Error(w, "Invalid or expired MFA token", http.StatusUnauthorized)
		return
	}

	// Account-lockout check on the user's email — same key the step-1
	// limiter uses, so step-1 + step-2 failures share a single budget.
	if api.rateLimiter != nil {
		locked, resetAt, lockErr := api.rateLimiter.IsAccountLocked(r.Context(), user.Email)
		if lockErr != nil {
			slog.ErrorContext(r.Context(), "Backoffice login_mfa: rate-limiter lookup failed", "error", lockErr)
		} else if locked {
			retryAfter := max(int(time.Until(resetAt).Seconds()), 0)
			w.Header().Set("Retry-After", fmt.Sprintf("%d", retryAfter))
			http.Error(w, "Too many failed login attempts. Please try again later.", http.StatusTooManyRequests)
			return
		}
	}

	row, err := api.mfaRegistry.Get(r.Context(), claims.AdminID)
	if err != nil || !row.IsEnabled() {
		// Enrollment vanished between step-1 and step-2 (admin tooling
		// wiped the row, etc.). Treat as a generic challenge failure.
		errMsg := "mfa enrollment missing at step-2"
		api.logAuth(r.Context(), backofficeActionLoginMFAFailed, user.ID, false, r, &errMsg)
		http.Error(w, "Invalid or expired MFA token", http.StatusUnauthorized)
		return
	}

	if !api.consumeBackofficeMFACode(r, user, row, req.TOTPCode, req.BackupCode) {
		api.maybeRecordFailedLogin(r.Context(), user.Email)
		errMsg := "invalid mfa code"
		api.logAuth(r.Context(), backofficeActionLoginMFAFailed, user.ID, false, r, &errMsg)
		http.Error(w, "Invalid code", http.StatusUnauthorized)
		return
	}

	// Put the challenge's jti on the blacklist, so the challenge completes
	// one sign-in, and clear the failed-login counter.
	if !api.claimBackofficeMFAChallenge(r.Context(), user.Email, &claims) {
		errMsg := "challenge already used"
		api.logAuth(r.Context(), backofficeActionLoginMFAFailed, user.ID, false, r, &errMsg)
		http.Error(w, "Invalid or expired MFA token", http.StatusUnauthorized)
		return
	}

	if !api.mintAndRespondAfterAuth(w, r, user, user.PasswordHash, backofficeMFASignIn) {
		return
	}
}

// consumeBackofficeMFACode tries the TOTP code first, then the backup
// code. On a successful TOTP match it commits the matched time-step via
// MarkTOTPStepUsedAtomic — the replay guard (#2124) — which also stamps
// LastUsedAt; a replayed code loses that CAS and is treated as invalid.
// The backup-code path stamps LastUsedAt internally via
// ConsumeBackupCodeAtomic. Returns true iff one of the codes verified.
func (api *BackofficeAuthAPI) consumeBackofficeMFACode(r *http.Request, user *models.BackofficeUser, row *models.BackofficeUserMFASecret, totpCode, backupCode string) bool {
	ctx := r.Context()
	if totpCode != "" {
		consumed, abort := api.consumeBackofficeTOTPCode(ctx, user, row, totpCode)
		if abort {
			return false
		}
		if consumed {
			return true
		}
		// A non-consumed TOTP — a wrong code, or a replayed code that lost
		// the CAS — falls through to the backup-code path and the caller's
		// invalid-code handling (audit + 401).
	}
	if backupCode != "" {
		matcher := api.mfaService.MatchBackupCode(backupCode)
		if matcher != nil {
			ok, err := api.mfaRegistry.ConsumeBackupCodeAtomic(ctx, user.ID, time.Now(), matcher)
			if err != nil {
				slog.ErrorContext(r.Context(), "Backoffice login_mfa: atomic backup-code consume failed", "admin_id", user.ID, "error", err)
				return false
			}
			if ok {
				return true
			}
		}
	}
	return false
}

// consumeBackofficeTOTPCode verifies totpCode against the back-office
// user's secret and, on a match, commits the matched time-step via the
// atomic replay-guard CAS (#2124). The back-office TOTP secret envelope is
// identical to the tenant-plane secret, so it reuses MFAService via a thin
// models.UserMFASecret shim carrying only the encrypted secret (the
// verifier reads SecretEncrypted only). consumed is true only when the code
// both verified and WON the CAS; a replayed code loses the CAS and returns
// consumed=false. abort is true on an already-logged infrastructure
// failure. The CAS also stamps last_used_at.
func (api *BackofficeAuthAPI) consumeBackofficeTOTPCode(ctx context.Context, user *models.BackofficeUser, row *models.BackofficeUserMFASecret, totpCode string) (consumed, abort bool) {
	shim := models.UserMFASecret{SecretEncrypted: row.SecretEncrypted}
	matchedStep, ok, err := api.mfaService.VerifyTOTPStep(shim, totpCode)
	if err != nil {
		slog.ErrorContext(ctx, "Backoffice login_mfa: TOTP verify failed", "admin_id", user.ID, "error", err)
		return false, true
	}
	if !ok {
		return false, false
	}
	won, casErr := api.mfaRegistry.MarkTOTPStepUsedAtomic(ctx, user.ID, matchedStep, time.Now())
	if casErr != nil {
		slog.ErrorContext(ctx, "Backoffice login_mfa: TOTP step CAS failed", "admin_id", user.ID, "error", casErr)
		return false, true
	}
	return won, false
}

// claimBackofficeMFAChallenge puts the challenge's jti on the token
// blacklist once the second step verified a code, and clears the step-2
// failed-attempt counter. It reports false when another second step of the
// same challenge put the jti there first. See AuthAPI.claimMFAChallenge.
func (api *BackofficeAuthAPI) claimBackofficeMFAChallenge(ctx context.Context, email string, claims *backofficeMFATokenClaims) bool {
	if !claimChallenge(ctx, api.blacklistService, claims.JTI, claims.ExpiresAt) {
		slog.WarnContext(ctx, "Backoffice login_mfa: the challenge completed another sign-in", "admin_id", claims.AdminID)
		return false
	}
	if api.rateLimiter != nil {
		if err := api.rateLimiter.ClearFailedLogins(ctx, email); err != nil {
			slog.ErrorContext(ctx, "Backoffice login_mfa: clear failed-login counter", "error", err)
		}
	}
	return true
}

// issueBackofficeMFAToken signs a short-lived JWT that authorizes the
// step-2 endpoint AND ONLY that endpoint. The token carries:
//
//   - aud = "backoffice" — so the tenant-plane MFA endpoint (which
//     enforces aud != backoffice via parseMFAToken's token_type check)
//     can never accidentally honour it.
//   - token_type = "backoffice_mfa_challenge" — distinct from the
//     tenant plane's `mfa_challenge`, so an attacker can't reuse a
//     stolen tenant token here even if they manipulate the aud claim.
//   - admin_id — points at backoffice_users.id (NOT user_id, which
//     would collide with the tenant identity namespace).
//
// The JWT secret is shared with the access-token path on purpose:
// rotating it invalidates everything in one move.
func (api *BackofficeAuthAPI) issueBackofficeMFAToken(user *models.BackofficeUser) (string, time.Time, error) {
	expiresAt := time.Now().Add(backofficeMFATokenExpiration)
	token := jwt.NewWithClaims(jwt.SigningMethodHS256, jwt.MapClaims{
		"jti":        uuid.New().String(),
		"admin_id":   user.ID,
		"aud":        backofficeTokenAudience,
		"token_type": backofficeMFATokenType,
		"exp":        expiresAt.Unix(),
		"iat":        time.Now().Unix(),
		// The password step 1 checked, so step 2 can tell whether it
		// changed in between (challengePasswordChanged).
		mfaPasswordFingerprintClaim: passwordFingerprint(api.mfaPasswordKey, user.PasswordHash),
	})
	signed, err := token.SignedString(api.jwtSecret)
	return signed, expiresAt, err
}

// backofficeMFATokenClaims is the unpacked form of a successfully-
// validated back-office mfa_token. Mirrors mfaTokenClaims in
// auth_mfa.go but keys on `admin_id` instead of `user_id`.
type backofficeMFATokenClaims struct {
	AdminID   string
	JTI       string
	ExpiresAt time.Time
	// PasswordFingerprint is passwordFingerprint of the password hash step
	// 1 checked. Empty on a challenge issued by the previous release.
	PasswordFingerprint string
}

// parseBackofficeMFAToken decodes a token previously issued by
// issueBackofficeMFAToken. Rejects tokens with the wrong aud, wrong
// token_type, missing/expired exp, missing admin_id, a non-HMAC
// signing alg, or a jti already used to sign in (challengeUsed).
// Mirrors auth_mfa.go::parseMFAToken's defence-in-depth checks so the
// back-office step-2 path holds the same invariants.
func (api *BackofficeAuthAPI) parseBackofficeMFAToken(ctx context.Context, tokenString string) (backofficeMFATokenClaims, error) {
	var out backofficeMFATokenClaims
	parsed, err := jwt.Parse(tokenString, func(t *jwt.Token) (any, error) {
		if _, ok := t.Method.(*jwt.SigningMethodHMAC); !ok {
			return nil, fmt.Errorf("unexpected signing method: %v", t.Header["alg"])
		}
		return api.jwtSecret, nil
	})
	if err != nil {
		return out, err
	}
	claims, ok := parsed.Claims.(jwt.MapClaims)
	if !ok || !parsed.Valid {
		return out, errors.New("invalid claims")
	}
	// Explicit exp validation — same defence as auth_mfa.go: the JWT
	// lib will accept a token with no exp claim, which is not the
	// "short-lived" contract this token type promises.
	exp, ok := claims["exp"]
	if !ok {
		return out, errors.New("token missing expiration claim")
	}
	expFloat, ok := exp.(float64)
	if !ok {
		return out, errors.New("invalid expiration claim format")
	}
	if int64(expFloat) <= time.Now().Unix() {
		return out, errors.New("token expired")
	}
	if aud, _ := claims["aud"].(string); aud != backofficeTokenAudience {
		return out, errors.New("wrong audience")
	}
	if ty, _ := claims["token_type"].(string); ty != backofficeMFATokenType {
		return out, errors.New("wrong token type")
	}
	out.AdminID, _ = claims["admin_id"].(string)
	if out.AdminID == "" {
		return out, errors.New("missing admin_id claim")
	}
	out.JTI, _ = claims["jti"].(string)
	if challengeUsed(ctx, api.blacklistService, out.JTI) {
		return out, errors.New("challenge already used")
	}
	out.ExpiresAt = time.Unix(int64(expFloat), 0)
	out.PasswordFingerprint, _ = claims[mfaPasswordFingerprintClaim].(string)
	return out, nil
}
