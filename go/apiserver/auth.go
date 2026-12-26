package apiserver

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/render"
	"github.com/go-extras/errx"
	"github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/csrf"
	"go.5x5.cz/inventario/internal/metrics"
	"go.5x5.cz/inventario/jsonapi"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/secrets"
	"go.5x5.cz/inventario/services"
	"go.5x5.cz/inventario/services/notifications"
	"go.5x5.cz/inventario/services/oauth"
)

const (
	// accessTokenExpiration defines how long access JWT tokens remain valid.
	accessTokenExpiration = 15 * time.Minute
	// SessionBlacklistTTL is how long a stamp that ends a user's sessions
	// (TokenBlacklister.BlacklistUserTokens) lasts. It outlasts every access
	// token issued before the stamp: a session's token lives
	// accessTokenExpiration and an impersonation token at most
	// maxImpersonationTTL.
	SessionBlacklistTTL = max(2*accessTokenExpiration, maxImpersonationTTL)
	// accessTokenType is the "token_type" claim stamped into every access
	// JWT (regular, restored-admin, and impersonation). validateJWTToken
	// only admits tokens carrying this type, so special-purpose JWTs signed
	// with the same secret — notably the step-1 mfa_token (mfaTokenType) —
	// cannot be replayed on the authenticated access path (#1778).
	accessTokenType = "access"
	// authActionLogoutExchangedToken is the audit action of a logout whose
	// refresh token was exchanged for a newer one before. It ends no session
	// (revokeRefreshToken), unlike a refresh with such a token, which is
	// audited as refresh_token_reuse_detected.
	authActionLogoutExchangedToken = "logout_exchanged_token" // #nosec G101 -- an audit action, not a credential
	// sessionEndedReason is the audit message of a refresh that was refused
	// because its session was ended.
	sessionEndedReason = "session ended"
	// tokenExpiredReason is the log reason of a refresh with an expired
	// token.
	tokenExpiredReason = "token expired"
	// refreshTokenExpiration defines how long refresh tokens remain valid.
	refreshTokenExpiration = 30 * 24 * time.Hour
	// refreshTokenCookieName is the name of the httpOnly cookie carrying the
	// refresh token. The canonical constant lives in appctx so other packages
	// (notably services.ExtractSessionBinding, #1781) can reference the same
	// string without creating an apiserver import cycle.
	refreshTokenCookieName = appctx.RefreshTokenCookieName
	// refreshTokenCookiePath scopes the refresh cookie to the API namespace.
	//
	// It is intentionally `/api/v1` — the common ancestor of BOTH the
	// /api/v1/auth/* endpoints (login, refresh, logout) and
	// POST /api/v1/admin/impersonation/end — rather than the narrower
	// /api/v1/auth. During impersonation the refresh cookie carries the
	// `imp:<jti>` marker (#1750); /admin/impersonation/end requires that
	// marker as browser-bound proof, so the cookie MUST reach a path that
	// includes /api/v1/admin/impersonation/end. A single cookie at one
	// path also means the impersonation-start overwrite genuinely replaces
	// the admin's real refresh cookie (no duplicate-cookie hazard that two
	// cookies at different paths would create).
	//
	// Migration note: a session created before this widening still holds a
	// refresh cookie pinned at the legacy /api/v1/auth path. Because the new
	// cookie is written at /api/v1, a plain write does NOT overwrite that
	// stale narrow-path cookie — the browser would carry two `refresh_token`
	// cookies and, per RFC 6265, send the longer-Path (/api/v1/auth) one
	// first, so the impersonation marker planted at /api/v1 would be shadowed
	// on /auth/refresh (a real security hole, #1750/#1771). To prevent this,
	// clearLegacyRefreshCookie actively deletes the /api/v1/auth cookie on
	// every login, refresh-cookie write, impersonation start/end, logout,
	// and on the /auth/refresh success path — so a stale session is cleaned
	// up the next time it talks to the auth API. No user is logged out by
	// the change.
	refreshTokenCookiePath = "/api/v1" // #nosec G101 -- this is a URL path, not a credential
	// legacyRefreshTokenCookiePath is the pre-#1750 path the refresh cookie
	// was scoped to. New code never writes a live cookie here; it is only
	// used to emit an explicit deletion (see clearLegacyRefreshCookie) so a
	// browser holding a pre-upgrade cookie at this path drops it.
	legacyRefreshTokenCookiePath = "/api/v1/auth" // #nosec G101 -- this is a URL path, not a credential
	// impersonationRefreshCookieMarker is the sentinel prefix written into
	// the refresh-token cookie for the duration of an impersonation session
	// (#1750). Impersonation sessions are deliberately non-refreshable, so
	// the impersonation-start handler overwrites the admin's own refresh
	// cookie with `impersonationRefreshCookieMarker + <jti>`; /auth/refresh
	// detects the prefix and rejects the call on the cookie-based path —
	// the realistic FE refresh request, which carries no Authorization
	// header. Real refresh tokens are base64.RawURLEncoding values
	// (alphabet [A-Za-z0-9_-]), so a value containing ':' can never be a
	// genuine token: the marker cannot collide with a real refresh token.
	impersonationRefreshCookieMarker = "imp:" // #nosec G101 -- a sentinel marker, not a credential
)

// AuthAPI handles authentication endpoints.
type AuthAPI struct {
	userRegistry            registry.UserRegistry
	refreshTokenRegistry    registry.RefreshTokenRegistry
	groupMembershipRegistry registry.GroupMembershipRegistry
	loginEventRegistry      registry.LoginEventRegistry
	mfaRegistry             registry.UserMFASecretRegistry
	// tenantRegistry backs the check that the user's tenant is active.
	tenantRegistry registry.TenantRegistry
	// systemAdminGrantRegistry resolves the is_system_admin advisory
	// claim baked into access tokens (#1784). The claim is FE-only —
	// authorization happens server-side in RequireBackofficeAuth /
	// RequirePlatformAdmin, which query backoffice_users directly on every
	// admin request.
	// May be nil in tests; issueAccessToken treats nil as "not an admin".
	systemAdminGrantRegistry registry.SystemAdminGrantRegistry
	blacklistService         services.TokenBlacklister
	rateLimiter              services.AuthRateLimiter
	csrfService              csrf.Service
	auditService             services.AuditLogger
	emailService             services.EmailService
	mfaService               *services.MFAService
	jwtSecret                []byte
	// mfaPasswordKey keys passwordFingerprint. It is derived from jwtSecret
	// with a label of its own, so it is never the key of a token signature.
	mfaPasswordKey []byte
	// magicLinkRegistry stores passwordless sign-in tokens. Magic-link
	// handlers live on AuthAPI so they can reuse the unexported session +
	// MFA helpers (maybeIssueMFAChallenge, persistRefreshToken, …) directly.
	magicLinkRegistry registry.MagicLinkTokenRegistry
	// links gives the base of the /magic-link sign-in link: the own domain of
	// the user's tenant, its slug host under the tenant base domain, or the
	// deployment's public URL (Params.PublicURL).
	links *services.TenantLinks
	// magicLinkLoginEnabled is the effective gate for the magic-link flow:
	// true only when the feature flag is on AND the email provider is not
	// the stub. When false, both magic-link routes return 404.
	magicLinkLoginEnabled bool
	// userPurger hard-deletes a user's auth/identity dependent rows during
	// self-service account deletion (#2147). May be nil in tests that don't
	// exercise DELETE /auth/me.
	userPurger registry.UserPurger
	// accountDeletionService orchestrates self-service account hard-deletion
	// (#2147): classify the user's groups, purge private ones, purge the
	// user's dependent rows, then drop the users row. May be nil in tests that
	// don't exercise DELETE /auth/me.
	accountDeletionService *services.AccountDeletionService
	// fileSigningService mints the signed avatar_url on /auth/me responses
	// (#1382). Nil leaves the field empty and the UI shows initials.
	fileSigningService *services.FileSigningService
	// apiTokens revokes personal API tokens alongside sessions. May be nil.
	apiTokens *services.APITokenService
	// emailPrefs reads the recipient's UI language for the account emails.
	// Nil sends them in English.
	emailPrefs *notifications.Service
}

func (api *AuthAPI) sendPasswordChangedNotification(r *http.Request, user *models.User) {
	if api.emailService == nil || user == nil {
		return
	}

	// Keep the request's values (the request ID among them) but not its
	// cancelation: the notice must go out after the response is written.
	emailCtx := context.WithoutCancel(r.Context())
	go func() {
		ctx, cancel := context.WithTimeout(emailCtx, detachedAuthEmailTimeout)
		defer cancel()
		ctx = withRecipientLanguage(ctx, api.emailPrefs, user)
		if err := api.emailService.SendPasswordChangedEmail(ctx, user.Email, user.Name, time.Now()); err != nil {
			slog.ErrorContext(ctx, "Failed to send password-changed notification email",
				"user_id", user.ID,
				"error", err,
			)
		}
	}()
}

// Length caps on the login body (#2479, #967 H8).
//
// Neither is a security boundary: the tenant-scan middleware already caps the
// whole request body, and a password is reduced to a fixed-length key before
// bcrypt, so a long one costs no more than the copy. What they buy is that an absurd
// value is refused at the edge with a clear answer instead of travelling through
// the rate limiter, a registry lookup and a hash comparison to arrive at the same
// place.
const (
	// loginEmailMaxLen is the longest address SMTP has to carry — RFC 5321
	// section 4.5.3.1.3, a 256-octet path minus the angle brackets. Measured in
	// bytes rather than runes because that is what the limit is about.
	loginEmailMaxLen = 254
	// loginPasswordMaxLen fits the longest password the server stores in
	// any canonically equivalent form, since the password is compared after
	// NFC normalization: models.PasswordMaxChars characters, each at most 12
	// bytes of UTF-8 once decomposed (U+1D160 in NFD, for one). The cap
	// exists to bound what a client can make the server copy, not to tell
	// users how long a passphrase may be.
	loginPasswordMaxLen = 3072
)

// LoginRequest is the body for POST /auth/login.
type LoginRequest struct {
	Email    string `json:"email"`
	Password string `json:"password"`
}

// ChangePasswordRequest is the body for POST /auth/change-password.
type ChangePasswordRequest struct {
	CurrentPassword string `json:"current_password"`
	NewPassword     string `json:"new_password"`
}

// DeleteAccountRequest is the body for DELETE /auth/me. The password is
// re-verified before the irreversible hard-delete (#2147). OAuth-only users
// (empty PasswordHash) omit it — the access token is the proof of identity.
type DeleteAccountRequest struct {
	Password string `json:"password"`
}

// LoginResponse is returned on successful login or token refresh.
type LoginResponse struct {
	AccessToken string       `json:"access_token"`
	TokenType   string       `json:"token_type"`
	ExpiresIn   int          `json:"expires_in"` // seconds until access token expiry
	CSRFToken   string       `json:"csrf_token"` // CSRF token for protecting state-changing requests
	User        *models.User `json:"user"`
}

// LogoutResponse is returned on successful logout.
type LogoutResponse struct {
	Message string `json:"message"`
}

// login handles user authentication and issues both an access token and a refresh token.
// @Summary Login
// @Description Authenticate a user with email and password. Issues an access token in the response body and sets a refresh token as an httpOnly cookie.
// @Tags auth
// @Accept json
// @Produce json
// @Param data body LoginRequest true "Login credentials"
// @Success 200 {object} LoginResponse "OK"
// @Failure 400 {string} string "Bad Request"
// @Failure 401 {string} string "Unauthorized - invalid credentials"
// @Failure 403 {string} string "Forbidden - account disabled"
// @Failure 429 {string} string "Too Many Requests - account locked"
// @Router /auth/login [post]
func (api *AuthAPI) login(w http.ResponseWriter, r *http.Request) {
	var req LoginRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, "Invalid request", http.StatusBadRequest)
		return
	}

	if req.Email == "" || req.Password == "" {
		http.Error(w, "Email and password are required", http.StatusBadRequest)
		return
	}
	if len(req.Email) > loginEmailMaxLen || len(req.Password) > loginPasswordMaxLen {
		// Refused before the lookup, so the answer cannot depend on whether the
		// account exists — a length this far out is a client bug or a probe
		// either way, and neither is worth a bcrypt comparison.
		http.Error(w, "Email or password is too long", http.StatusBadRequest)
		return
	}

	// Tenant context resolved upstream by PublicTenantMiddleware. Recorded
	// alongside the login_event regardless of outcome so failed attempts
	// are scoped to the correct tenant — even when we don't know the user.
	tenantID := TenantIDFromContext(r.Context())
	if tenantID == "" {
		slog.ErrorContext(r.Context(), "Login attempted without tenant context in request")
		http.Error(w, "Tenant context not established", http.StatusInternalServerError)
		return
	}

	// Account lockout is enforced per email to mitigate distributed brute force.
	if api.rateLimiter != nil {
		locked, resetAt, err := api.rateLimiter.IsAccountLocked(r.Context(), req.Email)
		if err != nil {
			// Fail-open: do not make auth unavailable due to limiter backend outages.
			slog.ErrorContext(r.Context(), "Failed to check account lockout", "error", err)
		} else if locked {
			retryAfter := max(int(time.Until(resetAt).Seconds()), 0)
			w.Header().Set("Retry-After", fmt.Sprintf("%d", retryAfter))
			metrics.RecordRateLimitRejection(metrics.RateLimitScopeAuth)
			api.recordLoginEvent(r.Context(), tenantID, req.Email, nil, models.LoginOutcomeAccountLocked, r)
			http.Error(w, "Too many failed login attempts. Please try again later.", http.StatusTooManyRequests)
			return
		}
	}

	user, err := api.userRegistry.GetByEmail(r.Context(), tenantID, req.Email)
	if err != nil {
		// Unknown email and wrong password answer identically, but only the
		// second one would have run bcrypt. Spend the same work here so the
		// pair stays indistinguishable in time as well as in body (#2246).
		models.EqualizePasswordTiming(req.Password)
		slog.WarnContext(r.Context(), "Failed login attempt: user not found", "email", req.Email, "error", err)
		api.maybeRecordFailedLogin(r.Context(), req.Email)
		errMsg := "user not found"
		api.logAuth(r.Context(), "login", nil, nil, false, r, &errMsg)
		api.recordLoginEvent(r.Context(), tenantID, req.Email, nil, models.LoginOutcomeBadPassword, r)
		http.Error(w, "Invalid credentials", http.StatusUnauthorized)
		return
	}

	if !user.CheckPassword(req.Password) {
		slog.WarnContext(r.Context(), "Failed login attempt: invalid password", "email", req.Email, "user_id", user.ID)
		api.maybeRecordFailedLogin(r.Context(), req.Email)
		errMsg := "invalid password"
		api.logAuth(r.Context(), "login", &user.ID, &user.TenantID, false, r, &errMsg)
		userID := user.ID
		api.recordLoginEvent(r.Context(), tenantID, req.Email, &userID, models.LoginOutcomeBadPassword, r)
		http.Error(w, "Invalid credentials", http.StatusUnauthorized)
		return
	}

	if !user.IsActive {
		slog.WarnContext(r.Context(), "Failed login attempt: user account disabled", "email", req.Email, "user_id", user.ID)
		errMsg := "account disabled"
		api.logAuth(r.Context(), "login", &user.ID, &user.TenantID, false, r, &errMsg)
		userID := user.ID
		api.recordLoginEvent(r.Context(), tenantID, req.Email, &userID, models.LoginOutcomeAccountDisabled, r)
		http.Error(w, "User account disabled", http.StatusForbidden)
		return
	}

	// Successful authentication: clear any prior failed-login counters.
	if api.rateLimiter != nil {
		if err := api.rateLimiter.ClearFailedLogins(r.Context(), req.Email); err != nil {
			slog.ErrorContext(r.Context(), "Failed to clear failed login counters", "error", err)
		}
	}

	// MFA gate (#1645): if the user has enrolled and enabled TOTP,
	// stop here and return a short-lived mfa_token. Logic extracted
	// into maybeIssueMFAChallenge to keep login()'s cyclomatic /
	// nesting complexity inside the linter budgets.
	if handled := api.maybeIssueMFAChallenge(w, r, user, tenantID, models.LoginMethodPassword); handled {
		return
	}

	// Persist the long-lived refresh token first so the access token can
	// carry its row id as the "rti" claim — needed by /users/me/sessions
	// to flag the caller's own session when the refresh cookie isn't sent
	// (the cookie is path-scoped to /api/v1/auth).
	//
	// The cookie is NOT set yet: if issueAccessToken fails below we roll
	// back the just-created refresh row instead of leaving the client
	// with a valid session cookie alongside a 500 response (#1745 ghost-
	// session avoidance).
	rti, rawRefreshToken, err := api.persistRefreshToken(r.Context(), r, user)
	if err != nil {
		slog.ErrorContext(r.Context(), "Failed to issue refresh token", "user_id", user.ID, "error", err)
		http.Error(w, "Failed to create session", http.StatusInternalServerError)
		return
	}

	// Issue a short-lived access token with a unique JTI for revocation support.
	// The new token's iat claim is based on the current time and is intended to
	// work with iat-based blacklist checks in the JWT middleware, without
	// requiring explicit removal of any existing blacklist entry in typical cases.
	accessTokenString, _, err := api.issueAccessToken(r.Context(), user, rti)
	if err != nil {
		slog.ErrorContext(r.Context(), "Failed to generate access token", "user_id", user.ID, "error", err)
		api.rollbackRefreshToken(r.Context(), user.ID, rti)
		http.Error(w, "Failed to generate token", http.StatusInternalServerError)
		return
	}

	if err := api.recordSignIn(r.Context(), user, user.PasswordHash, rti); err != nil {
		api.refuseUnrecordedSignIn(w, r, user, signInPath{action: "login", method: models.LoginMethodPassword, tenantID: tenantID}, err)
		return
	}

	// Both tokens minted and the sign-in recorded — now safe to write the cookie.
	api.setRefreshTokenCookie(w, r, rawRefreshToken)

	slog.InfoContext(r.Context(), "Successful user login", "email", user.Email, "user_id", user.ID)
	api.logAuth(r.Context(), "login", &user.ID, &user.TenantID, true, r, nil)
	userID := user.ID
	api.recordLoginEvent(r.Context(), tenantID, user.Email, &userID, models.LoginOutcomeOK, r)

	// Generate a CSRF token for this session.
	csrfToken := api.generateCSRFTokenForUser(r.Context(), user.ID)

	// Reuse the already-computed claim from the freshly issued access token
	// instead of performing a second best-effort admin-grant lookup here.
	populateUserSystemAdminFlagFromAccessToken(r.Context(), accessTokenString, user)

	writeLoginResponse(w, accessTokenString, csrfToken, user)
}

func populateUserSystemAdminFlagFromAccessToken(ctx context.Context, accessTokenString string, user *models.User) {
	if user == nil || accessTokenString == "" {
		return
	}

	token, _, err := new(jwt.Parser).ParseUnverified(accessTokenString, jwt.MapClaims{})
	if err != nil {
		slog.WarnContext(ctx, "Failed to parse access token for user is_system_admin flag", "user_id", user.ID, "error", err)
		return
	}

	claims, ok := token.Claims.(jwt.MapClaims)
	if !ok {
		slog.WarnContext(ctx, "Failed to read access token claims for user is_system_admin flag", "user_id", user.ID)
		return
	}

	isAdmin, ok := claims["is_system_admin"].(bool)
	if !ok {
		return
	}

	user.IsSystemAdmin = isAdmin
}

// refresh issues a new access token using a valid refresh token cookie.
// @Summary Refresh access token
// @Description Issue a new short-lived access token using the refresh token stored in the httpOnly cookie. Rotates the refresh token: the consumed cookie value is revoked and a new value is set.
// @Description Replaying an already-rotated cookie is treated as theft and revokes all of the user's sessions.
// @Tags auth
// @Produce json
// @Success 200 {object} LoginResponse "OK"
// @Failure 401 {string} string "Unauthorized - missing, invalid, or expired refresh token"
// @Failure 403 {string} string "Forbidden - the user's tenant is not active"
// @Failure 500 {string} string "Internal Server Error"
// @Failure 501 {string} string "Not Implemented - refresh tokens not supported"
// @Router /auth/refresh [post]
func (api *AuthAPI) refresh(w http.ResponseWriter, r *http.Request) {
	if api.refreshTokenRegistry == nil {
		http.Error(w, "Refresh tokens not supported", http.StatusNotImplemented)
		return
	}

	// Impersonation sessions (#1750) are deliberately non-refreshable:
	// they must expire hard at the impersonation TTL so an operator can
	// never extend a borrowed identity indefinitely. There are two ways an
	// impersonation session can reach this endpoint, and both must be
	// rejected:
	//
	//  1. Bearer-token path: the FE sends the impersonation access token
	//     (the only artifact carrying the `imp` claim) on the Authorization
	//     header. Caught by accessTokenIsImpersonation below.
	//
	//  2. Cookie path: the realistic FE refresh request posts to
	//     /auth/refresh with NO Authorization header — the refresh
	//     interceptor relies solely on the httpOnly cookie. To make this
	//     path rejectable, impersonation-start overwrites the refresh
	//     cookie with an impersonation marker value
	//     (impersonationRefreshCookieMarker); refreshCookieIsImpersonation
	//     detects it. Without this, the cookie would still carry the
	//     admin's own refresh token and the server would silently mint a
	//     fresh *admin* access token mid-impersonation — ending the session
	//     outside /admin/impersonation/end and orphaning the return slot.
	if api.accessTokenIsImpersonation(r.Header.Get("Authorization")) || refreshCookieIsImpersonation(r) {
		slog.WarnContext(r.Context(), "Refresh rejected: impersonation session cannot be refreshed")
		http.Error(w, ErrImpersonationTokenCannotRefresh.Error(), http.StatusUnauthorized)
		return
	}

	cookie, err := r.Cookie(refreshTokenCookieName)
	if err != nil {
		// Cookie missing: nothing to clear — do not set MaxAge=-1 for a non-existent cookie.
		http.Error(w, "Refresh token required", http.StatusUnauthorized)
		return
	}

	tokenHash := models.HashRefreshToken(cookie.Value)

	refreshToken, err := api.refreshTokenRegistry.GetByTokenHash(r.Context(), tokenHash)
	if err != nil {
		slog.WarnContext(r.Context(), "Refresh token not found", "error", err)
		clearRefreshCookie(w, r)
		http.Error(w, "Invalid refresh token", http.StatusUnauthorized)
		return
	}

	// Reuse detection (#967 H4). GetByTokenHash returns revoked rows
	// UNFILTERED, so a presented cookie that hashes to an exchanged row
	// means one of two things: a legitimate client racing its own
	// rotation (rare, and indistinguishable from theft), or — the case we
	// must defend — an attacker replaying a refresh token that the
	// legitimate session has since rotated away from (#967 H2). We treat
	// every exchanged row that comes back as theft and revoke ALL of the
	// user's active sessions, so a stolen cookie can at most trigger one more
	// rotation before the whole session family is invalidated. This runs
	// BEFORE the user-active / blacklist checks so theft is caught even for a
	// since-deactivated user. The 401 is byte-identical to the plain refusal
	// below so the response is opaque to the attacker.
	if refreshToken.IsExchanged() {
		api.endSessionsOnReuse(r.Context(), refreshToken.UserID)
		slog.WarnContext(r.Context(), "Refresh token reuse detected",
			"user_id", refreshToken.UserID,
			"token_id", refreshToken.ID,
			"ip", clientIPTruncated(r))
		uid := refreshToken.UserID
		tid := refreshToken.TenantID
		api.logAuth(r.Context(), "refresh_token_reuse_detected", &uid, &tid, false, r, nil)
		clearRefreshCookie(w, r)
		http.Error(w, "Refresh token expired or revoked", http.StatusUnauthorized)
		return
	} else if !refreshToken.IsValid() {
		// Expired, or revoked because its session was ended: a device that
		// was signed out from another one presents its token once more. That
		// is no theft, so there is no cascade, only a cleared cookie.
		api.recordDeadRefreshToken(r, refreshToken)
		clearRefreshCookie(w, r)
		http.Error(w, "Refresh token expired or revoked", http.StatusUnauthorized)
		return
	}

	user, err := api.userRegistry.Get(r.Context(), refreshToken.UserID)
	if err != nil || !user.IsActive {
		slog.WarnContext(r.Context(), "Refresh token for invalid/inactive user", "user_id", refreshToken.UserID)
		clearRefreshCookie(w, r)
		http.Error(w, "User not found or inactive", http.StatusUnauthorized)
		return
	}

	// A suspended tenant's sessions end (#1037). Suspending revokes the
	// refresh tokens too; this refuses one that the revocation missed.
	if active, tenantErr := userTenantIsActive(r.Context(), api.tenantRegistry, user); tenantErr != nil {
		slog.ErrorContext(r.Context(), "Failed to check the tenant status on refresh", "user_id", user.ID, "error", tenantErr)
		http.Error(w, "Internal server error", http.StatusInternalServerError)
		return
	} else if !active {
		slog.WarnContext(r.Context(), "Refresh refused: the user's tenant is not active", "user_id", user.ID, "tenant_id", user.TenantID)
		clearRefreshCookie(w, r)
		http.Error(w, tenantSuspendedMessage, http.StatusForbidden)
		return
	}

	// Reject refresh if the refresh token predates a user-level blacklist (e.g. password change).
	// Refresh tokens created after the blacklist timestamp belong to a fresh login and are accepted.
	if api.blacklistService != nil {
		since, blacklisted, blErr := api.blacklistService.UserBlacklistedSince(r.Context(), user.ID)
		if blErr != nil {
			// Fail-open: consistent with checkTokenBlacklist in jwt_middleware.go.
			// A Redis outage should not lock users out of the refresh flow.
			slog.ErrorContext(r.Context(), "Failed to check user blacklist on refresh", "user_id", user.ID, "error", blErr)
		} else if blacklisted && refreshToken.CreatedAt.Unix() <= since.Unix() {
			slog.WarnContext(r.Context(), "Blacklisted user attempted token refresh with pre-change refresh token", "user_id", user.ID)
			clearRefreshCookie(w, r)
			http.Error(w, "User not found or inactive", http.StatusUnauthorized)
			return
		}
	}

	// Rotate the refresh token (#967 H2). The tenant plane previously only
	// bumped last_used_at and never re-issued the cookie, so a stolen refresh
	// cookie stayed valid for its full 30-day TTL with no way to detect
	// replay. Mirroring the back-office plane (#1785), we now:
	//
	//   1. persist a FRESH 30-day row BEFORE revoking the consumed one, so a
	//      transient registry error leaves the existing session usable (vs.
	//      half-rotated and signed out);
	//   2. revoke the consumed row with ConsumeByID and go on only when this
	//      call revoked it (confirmRotation), so of two refreshes of one
	//      cookie one rotates. Combined with reuse detection above, a later
	//      replay of the consumed cookie trips the theft cascade;
	//   3. mint the access token carrying the NEW row id as "rti" — see the
	//      CRITICAL note below.
	newRTI, newRawRefreshToken, ok := api.persistRotatedRefreshToken(w, r, user, refreshToken.ID)
	if !ok {
		return
	}

	// CRITICAL: pass the NEW row id (newRTI), NOT refreshToken.ID, as the
	// "rti" claim. /users/me/sessions resolves the caller's current session
	// by this claim first; stamping the old (about-to-be-revoked) row id
	// would make is_current false for the live session and let
	// revokeAllOtherSessions nuke the caller's own session.
	// The mint only signs the claims, so it does not fail in practice. When
	// it does, the consumed row is revoked already and the client's next
	// refresh with the old cookie meets reuse detection.
	accessTokenString, _, err := api.issueAccessToken(r.Context(), user, newRTI)
	if err != nil {
		slog.ErrorContext(r.Context(), "Failed to generate access token on refresh", "user_id", user.ID, "error", err)
		// Roll back the freshly-persisted row so a failed mint doesn't leave
		// an orphaned valid refresh row with no cookie ever handed out.
		api.rollbackRefreshToken(r.Context(), user.ID, newRTI)
		http.Error(w, "Failed to generate token", http.StatusInternalServerError)
		return
	}
	// We do NOT bump last_used_at on the new row: the tenant registry has no
	// BumpLastUsedAt and login() leaves it nil on a fresh row too, so a
	// freshly-rotated session reads the same as a freshly-logged-in one.

	// Re-generate the CSRF token so it stays in sync with the new access token.
	csrfToken := api.generateCSRFTokenForUser(r.Context(), user.ID)

	// Write the NEW refresh cookie. setRefreshTokenCookie -> writeRefreshCookie
	// emits the canonical flags (Path=/api/v1, HttpOnly, SameSite=Strict,
	// Secure-on-HTTPS) and clears any stale legacy /api/v1/auth cookie
	// internally, subsuming the explicit clearLegacyRefreshCookie the old
	// no-rotation path needed.
	api.setRefreshTokenCookie(w, r, newRawRefreshToken)

	// Reuse the freshly-minted access-token claim instead of doing a
	// second SystemAdminGrantRegistry.Exists lookup on the hot refresh
	// path.
	populateUserSystemAdminFlagFromAccessToken(r.Context(), accessTokenString, user)

	// Login, logout, MFA and reuse detection each leave a row; a successful
	// rotation did not, so a session kept alive for weeks through rotation had
	// nothing durable between its login and its logout (#2479, #967 H5).
	api.logAuth(r.Context(), "refresh", &user.ID, &user.TenantID, true, r, nil)

	writeLoginResponse(w, accessTokenString, csrfToken, user)
}

// parseBearerToken extracts the token portion of an Authorization header that
// uses the Bearer scheme. Per RFC 7235 §2.1, auth-scheme names are
// case-insensitive, so `Bearer`, `bearer`, `BEARER`, `BeArEr` all match. The
// token is trimmed of surrounding whitespace; an empty token (e.g. `Bearer `
// with nothing after the space) is rejected. Returns (token, true) on a
// well-formed Bearer header; ("", false) when the header is empty, lacks a
// space-separated scheme, uses a non-Bearer scheme, or carries no token.
func parseBearerToken(authHeader string) (string, bool) {
	scheme, token, ok := strings.Cut(authHeader, " ")
	if !ok {
		return "", false
	}
	if !strings.EqualFold(scheme, "Bearer") {
		return "", false
	}
	token = strings.TrimSpace(token)
	if token == "" {
		return "", false
	}
	return token, true
}

// userIDFromAccessTokenHeader parses the Bearer token in authHeader and returns
// the user ID stored in the "user_id" claim.  Expired tokens are accepted so
// that logout can retrieve the user ID even when the access token has already
// lapsed.  Returns ("", false) when the header is absent, malformed, or has an
// invalid signature.
func (api *AuthAPI) userIDFromAccessTokenHeader(authHeader string) (string, bool) {
	tokenString, ok := parseBearerToken(authHeader)
	if !ok {
		return "", false
	}
	token, err := jwt.Parse(tokenString, func(t *jwt.Token) (any, error) {
		if _, ok := t.Method.(*jwt.SigningMethodHMAC); !ok {
			return nil, fmt.Errorf("unexpected signing method: %v", t.Header["alg"])
		}
		return api.jwtSecret, nil
	})
	if token == nil {
		return "", false
	}
	if err != nil && !errors.Is(err, jwt.ErrTokenExpired) {
		return "", false
	}
	claims, ok := token.Claims.(jwt.MapClaims)
	if !ok {
		return "", false
	}
	// Tokens are issued with "user_id" (see issueAccessToken); "sub" is not set.
	userID, ok := claims["user_id"].(string)
	return userID, ok && userID != ""
}

// accessTokenIsImpersonation reports whether the Bearer token in
// authHeader is an impersonation access token (carries `imp` == true).
// Used by the refresh endpoint to reject impersonation tokens (#1750).
// Expired tokens still count — an expired impersonation token presented
// at refresh must not be refreshable either. Returns false when the
// header is absent, malformed, or the signature is invalid: a token we
// cannot verify is treated as "not an impersonation token" so the
// regular cookie-based refresh path handles (and rejects) it.
func (api *AuthAPI) accessTokenIsImpersonation(authHeader string) bool {
	tokenString, ok := parseBearerToken(authHeader)
	if !ok {
		return false
	}
	token, err := jwt.Parse(tokenString, func(t *jwt.Token) (any, error) {
		if _, ok := t.Method.(*jwt.SigningMethodHMAC); !ok {
			return nil, fmt.Errorf("unexpected signing method: %v", t.Header["alg"])
		}
		return api.jwtSecret, nil
	})
	if token == nil {
		return false
	}
	if err != nil && !errors.Is(err, jwt.ErrTokenExpired) {
		return false
	}
	claims, ok := token.Claims.(jwt.MapClaims)
	if !ok {
		return false
	}
	imp, _ := claims["imp"].(bool)
	return imp
}

// impersonationClaimsFromAccessTokenHeader parses the Bearer token in
// authHeader and returns its claims when — and only when — the token is
// a verified impersonation token (`imp` true with a non-empty
// `impersonated_by`). Expired tokens still count, mirroring
// accessTokenIsImpersonation, so a logout with an only-just-expired
// impersonation token still records the operator-of-record.
//
// It exists so the logout handler (#1750) can seed the impersonation
// claims into the request context before logAuth runs — without that,
// the logout-during-impersonation audit row would record the target
// user but miss the ImpersonatedBy column. Returns (nil, false) when the
// header is absent/malformed, the signature is invalid, or the token is
// not an impersonation token.
func (api *AuthAPI) impersonationClaimsFromAccessTokenHeader(authHeader string) (jwt.MapClaims, bool) {
	tokenString, ok := parseBearerToken(authHeader)
	if !ok {
		return nil, false
	}
	token, err := jwt.Parse(tokenString, func(t *jwt.Token) (any, error) {
		if _, ok := t.Method.(*jwt.SigningMethodHMAC); !ok {
			return nil, fmt.Errorf("unexpected signing method: %v", t.Header["alg"])
		}
		return api.jwtSecret, nil
	})
	if token == nil {
		return nil, false
	}
	if err != nil && !errors.Is(err, jwt.ErrTokenExpired) {
		return nil, false
	}
	claims, ok := token.Claims.(jwt.MapClaims)
	if !ok {
		return nil, false
	}
	if !claimsAreImpersonation(claims) {
		return nil, false
	}
	return claims, true
}

// blacklistAccessToken extracts claims from a Bearer token header and blacklists its JTI.
func (api *AuthAPI) blacklistAccessToken(ctx context.Context, authHeader string) {
	if api.blacklistService == nil {
		return
	}
	tokenString, ok := parseBearerToken(authHeader)
	if !ok {
		return
	}
	// Parse with signature verification. We allow tokens that are already expired
	// (e.g. near-expiry tokens sent during logout) but reject any token with an
	// invalid signature to prevent a client from blacklisting arbitrary JTIs.
	token, err := jwt.Parse(tokenString, func(t *jwt.Token) (any, error) {
		if _, ok := t.Method.(*jwt.SigningMethodHMAC); !ok {
			return nil, fmt.Errorf("unexpected signing method: %v", t.Header["alg"])
		}
		return api.jwtSecret, nil
	})
	if token == nil {
		return
	}
	// Skip blacklisting if there is any error other than token expiry
	// (e.g. invalid signature, unsupported algorithm).
	if err != nil && !errors.Is(err, jwt.ErrTokenExpired) {
		return
	}
	claims, ok := token.Claims.(jwt.MapClaims)
	if !ok {
		return
	}
	jti, ok := claims["jti"].(string)
	if !ok {
		return
	}
	exp, ok := claims["exp"].(float64)
	if !ok {
		return
	}
	// Cap the expiry to 2× accessTokenExpiration as a defence-in-depth measure
	// against artificially large exp values.
	expiresAt := time.Unix(int64(exp), 0)
	maxExpiry := time.Now().Add(2 * accessTokenExpiration)
	if expiresAt.After(maxExpiry) {
		expiresAt = maxExpiry
	}
	if err := api.blacklistService.BlacklistToken(ctx, jti, expiresAt); err != nil {
		slog.ErrorContext(ctx, "Failed to blacklist access token", "error", err)
	}
}

// revokeRefreshToken looks up a refresh token by raw value and marks it
// revoked for the logout r.
//
// A token that was exchanged for a newer one has no session left to end: that
// one belongs to the newer token. The logout records it under an audit action
// of its own and leaves every session alone, since a client whose refresh
// lost its answer still holds the old token when its user signs out.
func (api *AuthAPI) revokeRefreshToken(r *http.Request, rawToken string) {
	if api.refreshTokenRegistry == nil {
		return
	}
	ctx := r.Context()
	tokenHash := models.HashRefreshToken(rawToken)
	rt, err := api.refreshTokenRegistry.GetByTokenHash(ctx, tokenHash)
	if err != nil {
		return
	}
	if rt.IsExchanged() {
		slog.WarnContext(ctx, "Logout with an exchanged refresh token",
			"user_id", rt.UserID, "token_id", rt.ID, "ip", clientIPTruncated(r))
		api.logAuth(ctx, authActionLogoutExchangedToken, &rt.UserID, &rt.TenantID, false, r, nil)
		return
	}
	// RevokeByID and not Update: a refresh can exchange the token after the
	// lookup above, and the row then has to stay an exchanged one. It also
	// keeps the time of the first revocation when a dead cookie comes back.
	if err := api.refreshTokenRegistry.RevokeByID(ctx, rt.UserID, rt.ID); err != nil {
		slog.ErrorContext(ctx, "Failed to revoke refresh token", "token_id", rt.ID, "error", err)
	}
}

// revokeImpersonationRefreshTokenIfMarker historically resolved the
// admin's genuine tenant refresh token from the legacy `imp:<jti>`
// marker cookie at logout-during-impersonation. Phase 5 of issue
// #1785 dropped the marker cookie entirely — cross-plane
// impersonation captures + restores the operator's back-office cookie
// instead, so the tenant logout cookie path no longer needs the
// marker-aware branch. The function is kept as a no-op stub so
// existing test fixtures that planted an `imp:` cookie (a malformed
// shape under the new model) don't double-revoke a non-existent
// refresh-token row. Returns true when the cookie is the legacy
// marker shape so the caller skips its plain revoke path.
func (api *AuthAPI) revokeImpersonationRefreshTokenIfMarker(ctx context.Context, cookieValue string) bool {
	if !strings.HasPrefix(cookieValue, impersonationRefreshCookieMarker) {
		return false
	}
	slog.WarnContext(ctx, "Logout: ignoring legacy imp: marker cookie — cross-plane impersonation no longer plants it")
	return true
}

// logout revokes the current access token and refresh token.
// @Summary Logout
// @Description Revoke the current session's access token and clear the refresh token cookie.
// @Tags auth
// @Produce json
// @Success 200 {object} LogoutResponse "OK"
// @Router /auth/logout [post]
func (api *AuthAPI) logout(w http.ResponseWriter, r *http.Request) {
	// Extract user ID from the access token (if present) for CSRF revocation and
	// audit logging.  We parse the token here rather than relying on RequireAuth
	// middleware so that logout works even with an already-expired access token.
	var userID string
	authHeader := r.Header.Get("Authorization")
	if authHeader != "" {
		api.blacklistAccessToken(r.Context(), authHeader)
		userID, _ = api.userIDFromAccessTokenHeader(authHeader)

		// Logout during an impersonation session (#1750): the bearer token
		// is an impersonation token. logout runs WITHOUT RequireAuth, so
		// the validated JWT claims are not in context — seed them here so
		// the audit row's ImpersonatedBy column is auto-filled by LogAuth
		// (impersonatorFromContext), exactly as it is on RequireAuth-backed
		// routes and on POST /admin/impersonation/end. Without this the
		// logout-during-impersonation audit row would record only the
		// target user and lose the operator-of-record.
		if claims, ok := api.impersonationClaimsFromAccessTokenHeader(authHeader); ok {
			r = r.WithContext(appctx.WithJWTClaims(r.Context(), claims))
		}
	}

	// Revoke the refresh token from the database. A legacy `imp:`
	// marker cookie (pre-#1785 Phase 5) is silently dropped instead of
	// being hashed against the refresh-token registry — the marker is
	// not a real token and would never resolve to a row.
	if cookie, err := r.Cookie(refreshTokenCookieName); err == nil {
		if !api.revokeImpersonationRefreshTokenIfMarker(r.Context(), cookie.Value) {
			api.revokeRefreshToken(r, cookie.Value)
		}
	}

	// Revoke only the CSRF token of the current session so that other concurrent
	// sessions (browser tabs, parallel devices) continue to work unaffected.
	// User ID is derived from the access token above, not from auth middleware context
	// (logout is intentionally unauthenticated to support expired-token logout flows).
	if userID != "" && api.csrfService != nil {
		if csrfToken := r.Header.Get(csrfHeaderName); csrfToken != "" {
			if err := api.csrfService.RevokeToken(r.Context(), userID, csrfToken); err != nil {
				slog.ErrorContext(r.Context(), "Failed to revoke CSRF token on logout", "user_id", userID, "error", err)
			}
		}
	}

	// Audit the logout event.
	if userID != "" {
		api.logAuth(r.Context(), "logout", &userID, nil, true, r, nil)
	}

	// Clear the refresh token cookie.
	secureCookie := requestIsTLS(r)
	// #nosec G124 -- HttpOnly + SameSiteStrict are set; Secure is true on HTTPS and intentionally false on plain-HTTP local dev.
	http.SetCookie(w, &http.Cookie{
		Name:     refreshTokenCookieName,
		Value:    "",
		Path:     refreshTokenCookiePath,
		MaxAge:   -1,
		HttpOnly: true,
		Secure:   secureCookie,
		SameSite: http.SameSiteStrictMode,
	})

	w.Header().Set("Content-Type", "application/json")
	if err := json.NewEncoder(w).Encode(LogoutResponse{Message: "Logged out successfully"}); err != nil {
		http.Error(w, "Failed to encode response", http.StatusInternalServerError)
	}
}

// handleGetCurrentUser returns the current authenticated user.
// It also refreshes and exposes the CSRF token in the X-CSRF-Token response
// header so the frontend can recover its CSRF token after a page reload.
// @Summary Get current user
// @Description Return the currently authenticated user's profile. Also refreshes the CSRF token in the X-CSRF-Token response header.
// @Tags auth
// @Produce json
// @Success 200 {object} models.User "OK"
// @Failure 401 {string} string "Unauthorized"
// @Router /auth/me [get]
func (api *AuthAPI) handleGetCurrentUser(w http.ResponseWriter, r *http.Request) {
	user := appctx.UserFromContext(r.Context())
	if user == nil {
		http.Error(w, "Authentication required", http.StatusUnauthorized)
		return
	}

	// Ensure the CSRF token is in the response header (generate if missing, e.g.
	// after a page reload where the in-memory token was lost).
	api.writeCSRFHeader(w, r.Context(), user.ID)

	// Stamp the wire-only is_system_admin advisory flag (#1784). Nothing on
	// the frontend reads it since #2475; it stays on the wire because the
	// grant it reflects still decides whether a user may be impersonated.
	populateUserSystemAdminFlag(r.Context(), api.systemAdminGrantRegistry, user)
	// Stamp the wire-only has_password flag (#1394) so the FE knows
	// whether to render the "Set a password" form for OAuth-only users
	// or the regular "Change password" flow.
	user.HasPassword = user.HasPasswordSet()
	// The signed URL the browser loads the profile photo from (#1382).
	stampOwnAvatarURL(r, api.fileSigningService, user)

	w.Header().Set("Content-Type", "application/json")
	if err := json.NewEncoder(w).Encode(user); err != nil {
		http.Error(w, "Failed to encode response", http.StatusInternalServerError)
		return
	}
}

// generateCSRFTokenForUser issues a new CSRF token for the given user.
// Returns "" when csrfService is nil or on error (errors are logged).
func (api *AuthAPI) generateCSRFTokenForUser(ctx context.Context, userID string) string {
	return generateCSRFToken(ctx, api.csrfService, userID)
}

// generateCSRFToken issues a new CSRF token for the given user against
// the supplied csrf service. Returns "" when the service is nil or on
// error (errors are logged). Extracted as a free function so the
// impersonation handlers (#1750) — which rotate the CSRF token across an
// identity swap — can mint a token without depending on AuthAPI.
func generateCSRFToken(ctx context.Context, csrfService csrf.Service, userID string) string {
	if csrfService == nil {
		return ""
	}
	token, err := csrfService.GenerateToken(ctx, userID)
	if err != nil {
		slog.ErrorContext(ctx, "Failed to generate CSRF token", "user_id", userID, "error", err)
		// Non-fatal: the middleware fails-open on storage errors.
	}
	return token
}

// writeCSRFHeader retrieves (or regenerates) the CSRF token for the user and
// sets the X-CSRF-Token response header. No-op when csrfService is nil.
func (api *AuthAPI) writeCSRFHeader(w http.ResponseWriter, ctx context.Context, userID string) {
	if api.csrfService == nil {
		return
	}
	token, err := api.csrfService.GetToken(ctx, userID)
	if err != nil {
		slog.ErrorContext(ctx, "Failed to get CSRF token for /auth/me", "user_id", userID, "error", err)
		return
	}
	if token == "" {
		// Token has expired or was lost — regenerate it.
		token, err = api.csrfService.GenerateToken(ctx, userID)
		if err != nil {
			slog.ErrorContext(ctx, "Failed to regenerate CSRF token for /auth/me", "user_id", userID, "error", err)
			return
		}
	}
	if token != "" {
		w.Header().Set(csrfHeaderName, token)
	}
}

// -----------------------------------------------------------------------
// Auth route registration
// -----------------------------------------------------------------------

// AuthParams holds all dependencies needed by the auth API.
type AuthParams struct {
	// AvatarService backs the profile photo routes (#1382). Nil leaves them
	// unmounted, which is what a test that does not care about avatars gets.
	AvatarService *services.AvatarService
	// FileSigningService signs the avatar_url /auth/me returns. Nil leaves it
	// out.
	FileSigningService *services.FileSigningService

	UserRegistry            registry.UserRegistry
	RefreshTokenRegistry    registry.RefreshTokenRegistry
	GroupMembershipRegistry registry.GroupMembershipRegistry
	LoginEventRegistry      registry.LoginEventRegistry
	MFARegistry             registry.UserMFASecretRegistry
	// TenantRegistry lets the MFA and magic-link sign-ins, refresh and the
	// authenticated /auth routes refuse a user whose tenant is not active
	// (#1037). Nil skips the check where the request did not resolve to
	// the user's tenant.
	TenantRegistry registry.TenantRegistry
	// SystemAdminGrantRegistry resolves the is_system_admin advisory
	// FE claim baked into access tokens (#1784). May be nil — tokens
	// then carry is_system_admin=false (FE renders the non-admin
	// chrome; the gate still enforces the truth server-side).
	SystemAdminGrantRegistry registry.SystemAdminGrantRegistry
	BlacklistService         services.TokenBlacklister
	RateLimiter              services.AuthRateLimiter
	CSRFService              csrf.Service
	AuditService             services.AuditLogger
	EmailService             services.EmailService
	MFAService               *services.MFAService
	JWTSecret                []byte
	// OAuth wires the third-party sign-in sub-router (#1394). All three
	// fields must be set together; leaving them all nil leaves the
	// /auth/oauth/* routes unmounted. OAuthIdentityRegistry is the
	// service-mode registry used by the callback because that path runs
	// before any user session is established.
	OAuthRegistry         *oauth.Registry
	OAuthStateSigner      *oauth.StateSigner
	OAuthIdentityRegistry registry.OAuthIdentityRegistry

	// MagicLinkRegistry stores passwordless sign-in tokens (the magic-link
	// flow). PublicBaseURL builds the /magic-link link, on the own domain of
	// the user's tenant when TenantRegistry says it has one, or on its slug
	// host under TenantBaseDomain (services.TenantLinks); MagicLinkLoginEnabled
	// is the effective gate
	// (feature flag AND non-stub email provider). When the gate is off the
	// two magic-link routes return 404.
	MagicLinkRegistry     registry.MagicLinkTokenRegistry
	PublicBaseURL         string
	MagicLinkLoginEnabled bool
	// TenantBaseDomain is the base domain the tenant resolver maps
	// <slug>.<base> under, "" when it maps none. A tenant without its own
	// domain gets the magic link on its slug host under it.
	TenantBaseDomain string

	// UserPurger + AccountDeletionService back self-service account deletion
	// (DELETE /auth/me, #2147). Both must be set together; leaving them nil
	// leaves the handler unable to delete (it returns 500). UserPurger is the
	// service-mode purger; AccountDeletionService is constructed with the same
	// FactorySet + FileService the rest of the API uses.
	UserPurger             registry.UserPurger
	AccountDeletionService *services.AccountDeletionService

	// APITokenService revokes the user's personal API tokens on a password
	// change and when MFA is disabled (#2808). Nil skips that step.
	APITokenService *services.APITokenService

	// SettingsRegistryFactory reads the recipient's UI language, so the
	// password-changed and magic-link emails go out in it. Nil sends them in
	// English.
	SettingsRegistryFactory registry.SettingsRegistryFactory
}

// mfaPasswordKey derives the key of passwordFingerprint from the JWT secret.
// An empty secret, which signs no token either, gives an empty key.
func mfaPasswordKey(jwtSecret []byte) []byte {
	key, err := secrets.DeriveSubkey(jwtSecret, challengeFingerprintLabel)
	if err != nil {
		return nil
	}
	return key
}

// Auth sets up the authentication API routes.
func Auth(params AuthParams) func(r chi.Router) {
	api := &AuthAPI{
		userRegistry:             params.UserRegistry,
		refreshTokenRegistry:     params.RefreshTokenRegistry,
		groupMembershipRegistry:  params.GroupMembershipRegistry,
		loginEventRegistry:       params.LoginEventRegistry,
		mfaRegistry:              params.MFARegistry,
		tenantRegistry:           params.TenantRegistry,
		systemAdminGrantRegistry: params.SystemAdminGrantRegistry,
		blacklistService:         params.BlacklistService,
		rateLimiter:              params.RateLimiter,
		csrfService:              params.CSRFService,
		auditService:             params.AuditService,
		emailService:             params.EmailService,
		mfaService:               params.MFAService,
		jwtSecret:                params.JWTSecret,
		mfaPasswordKey:           mfaPasswordKey(params.JWTSecret),
		magicLinkRegistry:        params.MagicLinkRegistry,
		links:                    services.NewTenantLinks(params.PublicBaseURL, params.TenantBaseDomain, params.TenantRegistry),
		magicLinkLoginEnabled:    params.MagicLinkLoginEnabled,
		userPurger:               params.UserPurger,
		accountDeletionService:   params.AccountDeletionService,
		fileSigningService:       params.FileSigningService,
		apiTokens:                params.APITokenService,
		emailPrefs:               newAccountEmailPrefs(params.SettingsRegistryFactory),
	}

	jwtAuth := RequireAuth(params.JWTSecret, params.UserRegistry, params.BlacklistService)
	activeTenant := requireActiveUserTenant(params.TenantRegistry)
	requireAuth := func(next http.Handler) http.Handler {
		return jwtAuth(activeTenant(next))
	}
	return func(r chi.Router) {
		r.With(AuthLoginRateLimitMiddleware(params.RateLimiter)).Post("/login", api.login)
		r.With(AuthLoginRateLimitMiddleware(params.RateLimiter)).Post("/login/mfa", api.loginMFA)
		r.With(AuthRefreshRateLimitMiddleware(params.RateLimiter)).Post("/refresh", api.refresh)
		r.Post("/logout", api.logout)
		// Magic-link passwordless sign-in. Both routes are public/no-auth.
		// The request route is per-email throttled (magic-link limiter) on
		// top of the per-IP login limiter; verify gets per-IP only — the
		// 256-bit token + account-lockout-at-verify cover per-account abuse.
		r.With(AuthLoginRateLimitMiddleware(params.RateLimiter), MagicLinkRequestRateLimitMiddleware(params.RateLimiter)).
			Post("/magic-link/request", api.requestMagicLink)
		r.With(AuthLoginRateLimitMiddleware(params.RateLimiter)).
			Post("/magic-link/verify", api.verifyMagicLink)
		// Routes requiring authentication
		r.With(requireAuth).Get("/me", api.handleGetCurrentUser)
		r.With(requireAuth).Put("/me", api.handleUpdateCurrentUser)
		r.With(requireAuth).Post("/change-password", api.handleChangePassword)
		r.With(requireAuth).Delete("/me", api.handleDeleteCurrentUser)
		// Profile photo (#1382). The read is here as well as under the group
		// subtree: a user can always fetch their own, and fellow members reach
		// it through the group route, which is where the membership check is.
		if params.AvatarService != nil {
			avatars := &avatarsAPI{avatarService: params.AvatarService, signer: params.FileSigningService}
			r.With(requireAuth).Post("/me/avatar", avatars.handleUploadAvatar)
			r.With(requireAuth).Delete("/me/avatar", avatars.handleDeleteAvatar)
			r.With(requireAuth).Get("/me/avatar", avatars.handleGetOwnAvatar)
		}
		// MFA routes (#1645): all gated by the same auth middleware as /me
		// so an existing access token is required to enroll, manage, and
		// disable MFA. The login-completion endpoint (POST /login/mfa) is
		// the only MFA route that runs without an access token — it
		// validates the short-lived mfa_token issued by /login.
		r.With(requireAuth).Get("/mfa/status", api.handleMFAStatus)
		r.With(requireAuth).Post("/mfa/setup", api.handleMFASetup)
		r.With(requireAuth).Post("/mfa/verify", api.handleMFAVerify)
		r.With(requireAuth).Post("/mfa/disable", api.handleMFADisable)
		r.With(requireAuth).Post("/mfa/regenerate-backup-codes", api.handleMFARegenerateBackupCodes)

		// OAuth sub-router (#1394). Mounted unconditionally so the
		// /auth/oauth/providers endpoint is always probe-able by the FE
		// and so the swagger route-coverage test sees every documented
		// path. When the deployment lacks an OAuthStateSigner or
		// OAuthIdentityRegistry the sub-router falls back to a
		// transient in-process signer and a nil identity store; the
		// providers list will be empty and any start/callback hit will
		// 404 cleanly via the registry lookup.
		r.Route("/oauth", OAuth(OAuthParams{
			Auth:          api,
			Registry:      params.OAuthRegistry,
			State:         params.OAuthStateSigner,
			IdentityStore: params.OAuthIdentityRegistry,
			UserRegistry:  params.UserRegistry,
		}, requireAuth))
	}
}

// handleUpdateCurrentUser allows an authenticated user to update their own profile.
// Only safe fields (name, default_group_id) may be changed; email, role, tenant_id,
// and is_active are always sourced from the authenticated session and cannot be
// changed by this endpoint. A field left out of the body keeps its stored value.
// @Summary Update current user profile
// @Description Update the authenticated user's profile. Both fields are optional and
// @Description a field left out keeps its stored value. name, when sent, must not be
// @Description blank, at most 100 characters, without control characters such as a
// @Description tab or a line break.
// @Description default_group_id (#1263, #1592): send a group UUID the
// @Description user is a member of to set, or null to clear (only allowed when the
// @Description user has zero memberships; otherwise rejected with 400). Email, role,
// @Description tenant_id, and is_active are ignored even if submitted.
// @Tags auth
// @Accept json
// @Produce json
// @Param data body jsonapi.UpdateProfileRequest true "Profile update request"
// @Success 200 {object} models.User "OK"
// @Failure 400 {string} string "Bad Request"
// @Failure 401 {string} string "Unauthorized"
// @Router /auth/me [put]
func (api *AuthAPI) handleUpdateCurrentUser(w http.ResponseWriter, r *http.Request) {
	user := appctx.UserFromContext(r.Context())
	if user == nil {
		http.Error(w, "Authentication required", http.StatusUnauthorized)
		return
	}

	var req jsonapi.UpdateProfileRequest
	if err := render.Bind(r, &req); err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}

	// Only the allowed fields are written, and only when the body names them.
	// The write leaves every other column as the row holds it, so a change an
	// administrator made after the authentication middleware read the user
	// stands.
	fields := make([]registry.UserField, 0, 2)
	if req.NameSet {
		user.Name = req.Name
		fields = append(fields, registry.UserFieldName)
	}

	if req.DefaultGroupIDSet {
		if !api.applyDefaultGroupUpdate(w, r, user, &req) {
			return
		}
		fields = append(fields, registry.UserFieldDefaultGroupID)
	}

	updated, err := api.saveProfileFields(r.Context(), *user, fields)
	if err != nil {
		slog.ErrorContext(r.Context(), "Failed to update user profile", "user_id", user.ID, "error", err)
		http.Error(w, "Failed to update profile", http.StatusInternalServerError)
		return
	}

	// Stamp the wire-only is_system_admin advisory flag (#1784) so the
	// FE keeps the correct sidebar/route gating after a profile update —
	// otherwise the cached user object would briefly read the zero-value
	// false until the next /auth/me poll.
	populateUserSystemAdminFlag(r.Context(), api.systemAdminGrantRegistry, updated)
	// Same reason: the FE puts this response in its user cache, and without
	// the URL the photo would drop back to initials until the next poll.
	stampOwnAvatarURL(r, api.fileSigningService, updated)

	w.Header().Set("Content-Type", "application/json")
	if err := json.NewEncoder(w).Encode(updated); err != nil {
		http.Error(w, "Failed to encode response", http.StatusInternalServerError)
	}
}

// saveProfileFields writes the named profile fields of user and returns the
// stored row; with no field named it only reads the row.
func (api *AuthAPI) saveProfileFields(ctx context.Context, user models.User, fields []registry.UserField) (*models.User, error) {
	if len(fields) == 0 {
		return api.userRegistry.Get(ctx, user.ID)
	}
	return api.userRegistry.UpdateFields(ctx, user, fields...)
}

// applyDefaultGroupUpdate writes req.DefaultGroupID into user, enforcing the
// "must be a group you belong to" invariant. Returns false after an HTTP error
// has already been written — callers must stop handling the request in that case.
// Extracted from handleUpdateCurrentUser to stay under the nestif complexity budget.
func (api *AuthAPI) applyDefaultGroupUpdate(w http.ResponseWriter, r *http.Request, user *models.User, req *jsonapi.UpdateProfileRequest) bool {
	if api.groupMembershipRegistry == nil {
		slog.ErrorContext(r.Context(), "Default group preference requested but group membership registry is not configured",
			"user_id", user.ID)
		http.Error(w, "Group preferences are not available", http.StatusServiceUnavailable)
		return false
	}

	if req.DefaultGroupID == nil {
		// #1592 invariant: a user with ≥1 membership cannot have a NULL
		// default. Reject the explicit clear instead of letting the client
		// fall back into the old "first group" tiebreaker.
		memberships, err := api.groupMembershipRegistry.ListByUser(r.Context(), user.TenantID, user.ID)
		if err != nil {
			slog.ErrorContext(r.Context(), "Failed to list memberships while clearing default_group_id",
				"user_id", user.ID, "error", err)
			http.Error(w, "Failed to verify group membership", http.StatusInternalServerError)
			return false
		}
		if len(memberships) > 0 {
			slog.WarnContext(r.Context(), "User tried to clear default_group_id while having memberships",
				"user_id", user.ID, "membership_count", len(memberships))
			http.Error(w, "default_group_id cannot be cleared while you belong to at least one group", http.StatusBadRequest)
			return false
		}
		user.DefaultGroupID = nil
		return true
	}
	// Membership check: the user can only pick a group they actually belong to.
	// GetByGroupAndUser runs in RLS-bypass (service) mode and filters only by
	// group_id, so the returned row can in principle belong to another tenant.
	// We therefore compare tenants explicitly below (mirroring the OAuth-callback
	// guards elsewhere in this file) instead of trusting the lookup to be
	// tenant-scoped — never let a client move users.default_group_id onto another
	// tenant's group via the client-controlled DefaultGroupID (#2112).
	membership, err := api.groupMembershipRegistry.GetByGroupAndUser(r.Context(), *req.DefaultGroupID, user.ID)
	switch {
	case errors.Is(err, registry.ErrNotFound):
		// Not a member of this group — the only genuinely "your request was
		// wrong" path. Anything else below is an infrastructure failure.
		slog.WarnContext(r.Context(), "User tried to set default_group_id for a group they do not belong to",
			"user_id", user.ID, "group_id", *req.DefaultGroupID)
		http.Error(w, "default_group_id must reference a group you belong to", http.StatusBadRequest)
		return false
	case err != nil:
		// DB outage, RLS misconfiguration, etc. Returning 400 here would mask
		// the outage and let the client report "you can't pick this group"
		// when the real problem is server-side.
		slog.ErrorContext(r.Context(), "Failed to verify group membership for default_group_id update",
			"user_id", user.ID, "group_id", *req.DefaultGroupID, "error", err)
		http.Error(w, "Failed to verify group membership", http.StatusInternalServerError)
		return false
	case membership == nil:
		// Belt-and-braces: registries are expected to return ErrNotFound or a
		// non-nil membership. A nil-nil pair would indicate a bug, not user
		// error — bubble it up as 500 so it gets noticed.
		slog.ErrorContext(r.Context(), "Group membership lookup returned nil membership without an error",
			"user_id", user.ID, "group_id", *req.DefaultGroupID)
		http.Error(w, "Failed to verify group membership", http.StatusInternalServerError)
		return false
	case membership.TenantID != user.TenantID:
		// The membership row exists but belongs to a different tenant. Treat it
		// exactly like "not a member": the user has no legitimate way to know a
		// foreign tenant's group id, and a leaked/duplicated membership row must
		// not become a cross-tenant write of default_group_id (#2112).
		slog.WarnContext(r.Context(), "User tried to set default_group_id for a group in another tenant",
			"user_id", user.ID, "group_id", *req.DefaultGroupID,
			"user_tenant_id", user.TenantID, "membership_tenant_id", membership.TenantID)
		http.Error(w, "default_group_id must reference a group you belong to", http.StatusBadRequest)
		return false
	}
	groupID := *req.DefaultGroupID
	user.DefaultGroupID = &groupID
	return true
}

// handleChangePassword allows an authenticated user to change their own password.
// On success it revokes all existing refresh tokens and blacklists existing access
// tokens so that all active sessions are invalidated and the user must re-login.
// @Summary Change password
// @Description Change the authenticated user's password. All existing sessions are invalidated on success.
// @Tags auth
// @Accept json
// @Produce json
// @Param data body ChangePasswordRequest true "Change password request"
// @Success 200 {object} map[string]string "OK"
// @Failure 400 {object} jsonapi.Errors "Bad Request - a new password the password rule refuses, with the code that names the rule (as on POST /register); a missing field is a plain-text 400"
// @Failure 401 {string} string "Unauthorized"
// @Router /auth/change-password [post]
func (api *AuthAPI) handleChangePassword(w http.ResponseWriter, r *http.Request) {
	user := appctx.UserFromContext(r.Context())
	if user == nil {
		http.Error(w, "Authentication required", http.StatusUnauthorized)
		return
	}

	var req ChangePasswordRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, "Invalid request", http.StatusBadRequest)
		return
	}

	if req.NewPassword == "" {
		http.Error(w, "New password is required", http.StatusBadRequest)
		return
	}

	// OAuth-only users have an empty PasswordHash (issue #1394) and need
	// a way to set their first password without having to satisfy a
	// "current password" check they can't pass. Skip the current-
	// password verification when the user has no password on file yet;
	// the access token they're authenticated with is itself the proof
	// of identity for the first-time set.
	//
	// SEC-L1 (#1394): when the branch fires the audit verb shifts from
	// "password_change" to "password_set_initial" so an audit reader can
	// distinguish "user rotated their password" from "OAuth-only user
	// established a password for the first time" without reconstructing
	// the user's pre-change state.
	initialSet := user.PasswordHash == ""
	auditAction := "password_change"
	if initialSet {
		auditAction = "password_set_initial"
	}
	if !initialSet {
		if req.CurrentPassword == "" {
			http.Error(w, "Current and new passwords are required", http.StatusBadRequest)
			return
		}
		// Verify the current password before allowing the change.
		// A wrong current password is a validation error, not an authentication failure —
		// the user IS authenticated; they simply provided incorrect input.
		if !user.CheckPassword(req.CurrentPassword) {
			slog.WarnContext(r.Context(), "Password change failed: incorrect current password", "user_id", user.ID, "email", user.Email)
			errMsg := "incorrect current password"
			api.logAuth(r.Context(), auditAction, &user.ID, &user.TenantID, false, r, &errMsg)
			http.Error(w, "Current password is incorrect", http.StatusUnprocessableEntity)
			return
		}
	}

	// The new password must meet the password rule.
	if err := models.ValidatePassword(req.NewPassword, models.PasswordContext{Email: user.Email, Name: user.Name}); err != nil {
		errMsg := "new password does not meet the password rule"
		api.logAuth(r.Context(), auditAction, &user.ID, &user.TenantID, false, r, &errMsg)
		passwordRuleError(w, r, "new_password", err)
		return
	}

	// Personal API tokens end with the password, like every session does: a
	// password change is how a user locks out whoever knew the old one, and a
	// token that person minted would otherwise keep working. They go first,
	// so a failure leaves the old password in place instead of a changed
	// password with live tokens.
	if err := revokeAllAPITokens(r, api.apiTokens, api.auditService, user.ID, user.TenantID, "password_change"); err != nil {
		errMsg := "failed to revoke API tokens"
		api.logAuth(r.Context(), auditAction, &user.ID, &user.TenantID, false, r, &errMsg)
		http.Error(w, "Failed to update password", http.StatusInternalServerError)
		return
	}

	// Apply the new password hash.
	if err := user.SetPassword(req.NewPassword); err != nil {
		slog.ErrorContext(r.Context(), "Failed to hash new password", "user_id", user.ID, "error", err)
		errMsg := "failed to hash new password"
		api.logAuth(r.Context(), auditAction, &user.ID, &user.TenantID, false, r, &errMsg)
		http.Error(w, "Failed to process new password", http.StatusInternalServerError)
		return
	}
	if _, err := api.userRegistry.UpdateFields(r.Context(), *user, registry.UserFieldPasswordHash); err != nil {
		slog.ErrorContext(r.Context(), "Failed to update user password", "user_id", user.ID, "error", err)
		errMsg := "failed to update user password"
		api.logAuth(r.Context(), auditAction, &user.ID, &user.TenantID, false, r, &errMsg)
		http.Error(w, "Failed to update password", http.StatusInternalServerError)
		return
	}
	sweepAPITokens(r, api.apiTokens, api.auditService, user.ID, user.TenantID, "password_change")

	// Revoke all refresh tokens for the user so existing sessions are invalidated.
	if api.refreshTokenRegistry != nil {
		if err := api.refreshTokenRegistry.RevokeByUserID(r.Context(), user.ID); err != nil {
			slog.ErrorContext(r.Context(), "Failed to revoke refresh tokens after password change", "user_id", user.ID, "error", err)
		}
	}

	// Blacklist the current access token and all user tokens so they cannot be reused.
	if authHeader := r.Header.Get("Authorization"); authHeader != "" {
		api.blacklistAccessToken(r.Context(), authHeader)
	}
	if api.blacklistService != nil {
		if err := api.blacklistService.BlacklistUserTokens(r.Context(), user.ID, SessionBlacklistTTL); err != nil {
			slog.ErrorContext(r.Context(), "Failed to blacklist user tokens after password change", "user_id", user.ID, "error", err)
		}
	}
	slog.InfoContext(r.Context(), "Password changed successfully", "user_id", user.ID, "email", user.Email, "initial", initialSet)
	api.logAuth(r.Context(), auditAction, &user.ID, &user.TenantID, true, r, nil)
	api.sendPasswordChangedNotification(r, user)

	w.Header().Set("Content-Type", "application/json")
	if err := json.NewEncoder(w).Encode(map[string]string{
		"message": "Password changed successfully. Please login again.",
	}); err != nil {
		http.Error(w, "Failed to encode response", http.StatusInternalServerError)
	}
}

// handleDeleteCurrentUser hard-deletes the authenticated user's account
// (GDPR right-to-erasure, #2147). The password is re-verified first; on
// success the user's private groups and their content are purged, the user's
// auth/identity rows are removed, the users row is dropped, and all active
// sessions are torn down (refresh tokens revoked, access tokens blacklisted).
// @Summary Delete account
// @Description Permanently delete the authenticated user's account. Private groups and their content are purged.
// @Description Password re-authentication is required for password-based accounts; OAuth-only accounts can omit it. All sessions are invalidated. Irreversible.
// @Tags auth
// @Accept json
// @Param data body DeleteAccountRequest true "Account deletion request"
// @Success 204 "No Content"
// @Failure 400 {string} string "Bad Request"
// @Failure 401 {string} string "Unauthorized"
// @Failure 409 {object} jsonapi.Errors "The user's groups changed during the deletion (auth.delete.groups_changed); try again"
// @Failure 422 {object} jsonapi.Errors "Unprocessable Entity"
// @Failure 500 {string} string "Internal Server Error"
// @Router /auth/me [delete]
func (api *AuthAPI) handleDeleteCurrentUser(w http.ResponseWriter, r *http.Request) {
	user := appctx.UserFromContext(r.Context())
	if user == nil {
		http.Error(w, "Authentication required", http.StatusUnauthorized)
		return
	}

	var req DeleteAccountRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, "Invalid request", http.StatusBadRequest)
		return
	}

	// OAuth-only users have an empty PasswordHash (#1394) and authenticate via
	// the access token alone — skip the password re-check for them, exactly
	// like handleChangePassword's initial-set branch. A password user MUST
	// supply and pass the re-auth before the irreversible delete.
	hasPassword := user.PasswordHash != ""
	if hasPassword {
		if req.Password == "" {
			http.Error(w, "Password is required", http.StatusBadRequest)
			return
		}
		if !user.CheckPassword(req.Password) {
			slog.WarnContext(r.Context(), "Account deletion failed: incorrect password", "user_id", user.ID, "tenant_id", user.TenantID)
			errMsg := "incorrect password"
			api.logAuth(r.Context(), "account_deletion", &user.ID, &user.TenantID, false, r, &errMsg)
			_ = codedUnprocessableEntityError(w, r, ErrInvalidAccountDeletionPassword, "auth.delete.invalid_password")
			return
		}
	}

	if api.accountDeletionService == nil {
		slog.ErrorContext(r.Context(), "Account deletion service not configured", "user_id", user.ID)
		http.Error(w, "Account deletion is not available", http.StatusInternalServerError)
		return
	}

	if err := api.accountDeletionService.DeleteAccount(r.Context(), user.TenantID, user.ID); err != nil {
		switch {
		case errors.Is(err, services.ErrAccountSoleOwnerOfSharedGroup),
			errors.Is(err, services.ErrAccountStillOwnsContent),
			errors.Is(err, services.ErrAccountGroupsChanged):
			// Business-rule rejections (transfer ownership / still owns shared
			// content / groups changed meanwhile). toJSONAPIError maps them to
			// 422, or 409 for the last one, and a dotted JSON:API code.
			errMsg := err.Error()
			api.logAuth(r.Context(), "account_deletion", &user.ID, &user.TenantID, false, r, &errMsg)
			_ = renderEntityError(w, r, err)
		default:
			slog.ErrorContext(r.Context(), "Account deletion failed", "user_id", user.ID, "error", err)
			errMsg := "account deletion failed"
			api.logAuth(r.Context(), "account_deletion", &user.ID, &user.TenantID, false, r, &errMsg)
			http.Error(w, "Failed to delete account", http.StatusInternalServerError)
		}
		return
	}

	// Tear down every active session for the (now-deleted) user so a stolen
	// access token cannot outlive the account — mirrors handleChangePassword.
	if api.refreshTokenRegistry != nil {
		if err := api.refreshTokenRegistry.RevokeByUserID(r.Context(), user.ID); err != nil {
			slog.ErrorContext(r.Context(), "Failed to revoke refresh tokens after account deletion", "user_id", user.ID, "error", err)
		}
	}
	if authHeader := r.Header.Get("Authorization"); authHeader != "" {
		api.blacklistAccessToken(r.Context(), authHeader)
	}
	if api.blacklistService != nil {
		if err := api.blacklistService.BlacklistUserTokens(r.Context(), user.ID, SessionBlacklistTTL); err != nil {
			slog.ErrorContext(r.Context(), "Failed to blacklist user tokens after account deletion", "user_id", user.ID, "error", err)
		}
	}

	slog.InfoContext(r.Context(), "Account deleted", "user_id", user.ID, "tenant_id", user.TenantID)
	api.logAuth(r.Context(), "account_deletion", &user.ID, &user.TenantID, true, r, nil)

	w.WriteHeader(http.StatusNoContent)
}

// userMFAEnabled reports whether user has a fully-enrolled TOTP row in
// user_mfa_secrets. Returns (false, nil) when the MFA registry is not
// configured for this deployment or no row exists. Lookup errors are
// surfaced — fail-closed: the OAuth callback (#1394) and any future
// caller MUST treat a lookup error as "do not mint a session" so a
// transient registry blip cannot silently bypass MFA for an enrolled
// user.
func (api *AuthAPI) userMFAEnabled(ctx context.Context, user *models.User) (bool, error) {
	if api.mfaRegistry == nil {
		return false, nil
	}
	mfaRow, err := api.mfaRegistry.GetByUser(ctx, user.TenantID, user.ID)
	if errors.Is(err, registry.ErrNotFound) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	return mfaRow.IsEnabled(), nil
}

// maybeIssueMFAChallenge is the MFA gate that runs after a successful
// password check. Returns true when a challenge was issued (and the
// step-1 response written) so the caller stops the normal token-issue
// flow; returns false when the user has no MFA enrolled and login()
// should proceed to mint tokens.
//
// Lookup errors are treated as 500 — failing open here would silently
// bypass MFA for an enrolled user during a transient registry blip.
func (api *AuthAPI) maybeIssueMFAChallenge(w http.ResponseWriter, r *http.Request, user *models.User, tenantID string, method models.LoginMethod) bool {
	if api.mfaRegistry == nil {
		return false
	}
	mfaRow, err := api.mfaRegistry.GetByUser(r.Context(), user.TenantID, user.ID)
	if errors.Is(err, registry.ErrNotFound) {
		return false
	}
	if err != nil {
		slog.ErrorContext(r.Context(), "MFA gate: failed to load user_mfa_secrets", "user_id", user.ID, "error", err)
		http.Error(w, "Failed to verify MFA state", http.StatusInternalServerError)
		return true
	}
	if !mfaRow.IsEnabled() {
		return false
	}

	mfaToken, _, terr := api.issueMFAToken(user, method)
	if terr != nil {
		slog.ErrorContext(r.Context(), "Failed to issue MFA challenge token", "user_id", user.ID, "error", terr)
		http.Error(w, "Failed to start MFA challenge", http.StatusInternalServerError)
		return true
	}
	api.logAuth(r.Context(), "login_mfa_required", &user.ID, &user.TenantID, true, r, nil)
	api.recordLoginEventWithMethod(r.Context(), tenantID, user.Email, &user.ID, models.LoginOutcomeMFARequired, method, r)
	w.Header().Set("Content-Type", "application/json")
	if encErr := json.NewEncoder(w).Encode(LoginMFARequiredResponse{
		MFARequired: true,
		MFAToken:    mfaToken,
		ExpiresIn:   int(mfaTokenExpiration.Seconds()),
		Email:       user.Email,
	}); encErr != nil {
		http.Error(w, "Failed to encode response", http.StatusInternalServerError)
	}
	return true
}

// maybeRecordFailedLogin records a failed login attempt in the rate limiter.
// It is a no-op when the rate limiter is not configured.
func (api *AuthAPI) maybeRecordFailedLogin(ctx context.Context, email string) {
	if api.rateLimiter == nil {
		return
	}
	if _, _, err := api.rateLimiter.RecordFailedLogin(ctx, email); err != nil {
		slog.ErrorContext(ctx, "Failed to record failed login", "error", err)
	}
}

// logAuth is a nil-safe wrapper around auditService.LogAuth.
// It is a no-op when auditService has not been configured.
func (api *AuthAPI) logAuth(ctx context.Context, action string, userID, tenantID *string, success bool, r *http.Request, errMsg *string) {
	if api.auditService == nil {
		return
	}
	api.auditService.LogAuth(ctx, services.AuthEvent{
		Action:   action,
		UserID:   userID,
		TenantID: tenantID,
		Success:  success,
		Request:  r,
		ErrMsg:   errMsg,
	})
}

// recordLoginEvent persists a single login_events row (issue #1379) using
// LoginMethodPassword. Thin wrapper around recordLoginEventWithMethod for
// the original password-flow callers; the OAuth callback (#1394) uses the
// method-aware variant directly so its rows land with the right
// oauth_<provider> label.
func (api *AuthAPI) recordLoginEvent(ctx context.Context, tenantID, email string, userID *string, outcome models.LoginOutcome, r *http.Request) {
	api.recordLoginEventWithMethod(ctx, tenantID, email, userID, outcome, models.LoginMethodPassword, r)
}

// recordLoginEventWithMethod is the method-aware version of recordLoginEvent.
// Behaviour is identical except the caller picks the LoginMethod stamped on
// the row. It is no-op when the registry is not configured (tests +
// memory-mode bootstrap can still skip it without panics) and best-effort
// otherwise: a failure to write the audit row is logged but does not change
// the auth outcome.
//
// userID is a pointer because unknown-email failures resolve to NULL —
// we record the attempt against the email the client typed but cannot
// link it to a row in users.
func (api *AuthAPI) recordLoginEventWithMethod(ctx context.Context, tenantID, email string, userID *string, outcome models.LoginOutcome, method models.LoginMethod, r *http.Request) {
	// Login-attempt metric (#843). Recorded here because this is the single
	// chokepoint every login path funnels through (password flow via
	// recordLoginEvent, OAuth callback directly), carrying both the resolved
	// outcome and the credential method. Counted before the registry-nil /
	// empty-tenant guards below so the attempt is still observed in
	// test/memory-mode bootstrap where the audit row is intentionally skipped.
	metrics.RecordLoginAttempt(string(outcome), string(method))

	if api.loginEventRegistry == nil {
		return
	}
	if tenantID == "" {
		// The tenant resolver always runs upstream — an empty tenant here
		// is a bug, not a normal branch. Log and skip rather than write
		// a row that violates the FK.
		slog.WarnContext(ctx, "Skipping login_event with empty tenant_id", "email", email, "outcome", outcome)
		return
	}
	event := models.LoginEvent{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: tenantID},
		UserID:              userID,
		Email:               email,
		Outcome:             outcome,
		Method:              method,
		IPAddress:           clientIPTruncated(r),
		UserAgent:           r.UserAgent(),
	}
	if _, err := api.loginEventRegistry.Create(ctx, event); err != nil {
		// Use Warn rather than Error — a missing audit row is bad for
		// forensics but not for the user experience, and we don't want a
		// noisy login flow on a momentary DB blip.
		slog.WarnContext(ctx, "Failed to record login event", "email", email, "outcome", outcome, "error", err)
	}
}

// -----------------------------------------------------------------------
// Internal helpers
// -----------------------------------------------------------------------

// issueAccessToken creates and signs a short-lived JWT with a unique JTI.
// Returns the signed token string, its expiry time, and any error.
//
// rti, when non-empty, pins the access token to the refresh-token row
// it was minted from. Routes that need to identify "the caller's own
// session" without the refresh cookie (which is path-scoped to
// /api/v1/auth and not sent on /api/v1/users/me/sessions) can read the
// claim from the validated JWT. Pass "" when no refresh-token row exists
// yet — the claim is then omitted.
//
// The is_system_admin claim is advisory only (#1784): the authoritative
// source of the privilege is the `system_admin_grants` table, which
// impersonationTargetGuard queries before letting an operator borrow an
// identity. The backend must never trust the claim for authorization. A fresh
// registry
// lookup is performed at token-issue time so a revocation invalidates
// the claim within accessTokenExpiration (15 min). A nil registry or a
// transient lookup error reads as `false` — fail closed for the FE
// hint, since the gate still enforces the truth server-side.
func (api *AuthAPI) issueAccessToken(ctx context.Context, user *models.User, rti string) (string, time.Time, error) {
	isAdmin := false
	if api.systemAdminGrantRegistry != nil {
		ok, err := api.systemAdminGrantRegistry.Exists(ctx, user.ID)
		if err != nil {
			slog.WarnContext(ctx, "issueAccessToken: grant lookup failed; minting non-admin claim",
				"user_id", user.ID, "error", err)
		} else {
			isAdmin = ok
		}
	}
	expiresAt := time.Now().Add(accessTokenExpiration)
	claims := jwt.MapClaims{
		"jti":             uuid.New().String(),
		"user_id":         user.ID,
		"is_system_admin": isAdmin,
		"token_type":      accessTokenType,
		"exp":             expiresAt.Unix(),
		"iat":             time.Now().Unix(),
	}
	if rti != "" {
		claims["rti"] = rti
	}
	token := jwt.NewWithClaims(jwt.SigningMethodHS256, claims)
	tokenString, err := token.SignedString(api.jwtSecret)
	if err != nil {
		return "", time.Time{}, err
	}
	// Token-issuance metric (#843): only fired on a successfully signed
	// token. Covers both fresh login and refresh-rotation callers (desired).
	metrics.RecordTokenIssued(metrics.TokenTypeAccess)
	return tokenString, expiresAt, nil
}

// persistRefreshToken stores a fresh refresh-token row in the database
// WITHOUT writing the Set-Cookie header yet. Splitting the persist step
// from the cookie write lets login() mint the access token in between:
// if access mint fails the caller revokes the row (see revokeRefreshTokenByID)
// instead of leaving the client with a "ghost session" — a valid refresh
// cookie + DB row alongside a 500 response.
//
// Returns the persisted row id (for use as the access token's "rti" claim,
// see issueAccessToken) and the raw token string (to be written as a cookie
// by setRefreshTokenCookie). Both are empty when no registry is configured.
//
// It first waits out the second of the user's revocation stamp
// (waitPastUserStamp), so neither token of the new session counts as issued
// before the stamp.
func (api *AuthAPI) persistRefreshToken(ctx context.Context, r *http.Request, user *models.User) (id, rawToken string, err error) {
	if err := waitPastUserStamp(ctx, api.blacklistService, user.ID); err != nil {
		return "", "", err
	}
	if api.refreshTokenRegistry == nil {
		return "", "", nil
	}

	raw, tokenHash, err := models.GenerateRefreshToken()
	if err != nil {
		return "", "", err
	}

	rt := models.RefreshToken{
		TenantUserAwareEntityID: models.TenantUserAwareEntityID{
			TenantID: user.TenantID,
			UserID:   user.ID,
		},
		TokenHash: tokenHash,
		ExpiresAt: time.Now().Add(refreshTokenExpiration),
		IPAddress: clientIPTruncated(r),
		UserAgent: r.UserAgent(),
	}

	created, err := api.refreshTokenRegistry.Create(ctx, rt)
	if err != nil {
		return "", "", err
	}
	// Token-issuance metric (#843): only fired once the refresh row is
	// actually persisted. Covers refresh-rotation callers too (desired).
	metrics.RecordTokenIssued(metrics.TokenTypeRefresh)
	return created.ID, raw, nil
}

// setRefreshTokenCookie writes the refresh-token cookie to the response.
// Pair with persistRefreshToken: call setRefreshTokenCookie only after
// the access token has been minted successfully so a failure on the
// access path doesn't leak a valid cookie to the client.
func (api *AuthAPI) setRefreshTokenCookie(w http.ResponseWriter, r *http.Request, rawToken string) {
	if rawToken == "" {
		return
	}
	writeRefreshCookie(w, r, rawToken, int(refreshTokenExpiration.Seconds()))
}

// writeRefreshCookie writes the refresh-token cookie with the given value
// and max-age. It is the single place the refresh cookie's flags
// (HttpOnly, Secure, SameSite, Path) are defined so login, refresh, and
// the impersonation start/end flows all emit an identically-shaped
// cookie. A negative maxAge deletes the cookie (see clearRefreshCookie);
// the impersonation flow uses it both to plant the impersonation marker
// (#1750) and to restore the admin's original token on `end`.
func writeRefreshCookie(w http.ResponseWriter, r *http.Request, value string, maxAge int) {
	// Evict any pre-#1750 cookie pinned at the legacy /api/v1/auth path so the
	// browser does not end up carrying two `refresh_token` cookies (see the
	// refreshTokenCookiePath migration note).
	clearLegacyRefreshCookie(w, r)

	// Set Secure flag only when the connection is already over HTTPS to allow
	// local development over plain HTTP.
	secureCookie := requestIsTLS(r)

	// #nosec G124 -- HttpOnly + SameSiteStrict are set; Secure is true on HTTPS and intentionally false on plain-HTTP local dev.
	http.SetCookie(w, &http.Cookie{
		Name:     refreshTokenCookieName,
		Value:    value,
		Path:     refreshTokenCookiePath,
		MaxAge:   maxAge,
		HttpOnly: true,
		Secure:   secureCookie,
		SameSite: http.SameSiteStrictMode,
	})
}

// clearLegacyRefreshCookie emits a Set-Cookie that deletes the pre-#1750
// refresh-token cookie scoped to the legacy /api/v1/auth path (MaxAge=-1,
// empty value). New code writes the live refresh cookie at /api/v1; because
// that is a different path, a plain write would not overwrite a stale
// narrow-path cookie left over from a session created before the path was
// widened. Without this deletion the browser would carry two `refresh_token`
// cookies and send the longer-Path (/api/v1/auth) one first on /auth/refresh,
// shadowing the impersonation marker planted at /api/v1 (#1750/#1771). It is
// cheap and idempotent, so it runs on every refresh-cookie write/clear and on
// the /auth/refresh success path. The cookie attributes match writeRefreshCookie
// and clearRefreshCookie exactly, including the secureCookie computation.
func clearLegacyRefreshCookie(w http.ResponseWriter, r *http.Request) {
	secureCookie := requestIsTLS(r)
	// #nosec G124 -- HttpOnly + SameSiteStrict are set; Secure is true on HTTPS and intentionally false on plain-HTTP local dev.
	http.SetCookie(w, &http.Cookie{
		Name:     refreshTokenCookieName,
		Value:    "",
		Path:     legacyRefreshTokenCookiePath,
		MaxAge:   -1,
		HttpOnly: true,
		Secure:   secureCookie,
		SameSite: http.SameSiteStrictMode,
	})
}

// refreshCookieIsImpersonation reports whether the request carries a
// refresh-token cookie holding the impersonation marker value
// (impersonationRefreshCookieMarker). The impersonation-start handler
// plants this marker for the duration of an impersonation session so
// /auth/refresh can reject a cookie-based refresh attempt — the path the
// FE refresh interceptor actually takes, since it sends no Authorization
// header. See the refresh() handler for the full rationale (#1750).
func refreshCookieIsImpersonation(r *http.Request) bool {
	cookie, err := r.Cookie(refreshTokenCookieName)
	if err != nil {
		return false
	}
	return strings.HasPrefix(cookie.Value, impersonationRefreshCookieMarker)
}

// userFromBearerHeader validates an Authorization: Bearer access token and
// returns the live user it identifies. Returns (nil, false) when the header
// is absent, malformed, expired, blacklisted, or names an unknown/inactive
// user — mirroring the JWTMiddleware acceptance criteria so the Bearer fast
// path in userFromBrowserSession behaves identically to RequireAuth.
func (api *AuthAPI) userFromBearerHeader(r *http.Request) (*models.User, bool) {
	tokenString, ok := parseBearerToken(r.Header.Get("Authorization"))
	if !ok {
		return nil, false
	}
	claims, err := validateJWTToken(r.Context(), tokenString, api.jwtSecret, api.blacklistService)
	if err != nil {
		return nil, false
	}
	userID, err := extractUserIDFromClaims(claims)
	if err != nil {
		return nil, false
	}
	user, err := validateUser(r, userID, api.userRegistry)
	if err != nil {
		return nil, false
	}
	return user, true
}

// userFromBrowserSession resolves the authenticated user for a GET endpoint
// reached by a *top-level browser navigation* — one that cannot carry an
// Authorization header. Its only caller today is the OAuth link-start handler,
// invoked via window.location.assign from Settings → Connected Accounts.
//
// Resolution order:
//
//  1. Authorization: Bearer — kept as a fast path for API clients and handler
//     tests, which still send one. Any failure falls through to the cookie so a
//     stale access token does not shadow a still-valid refresh cookie.
//  2. The refresh-token cookie — the credential a browser navigation actually
//     carries. It is HttpOnly + SameSite=Strict + Path=/api/v1, so a cross-site
//     page cannot cause it to ride along on a forged navigation; that
//     SameSite=Strict scoping is what keeps the link-start GET CSRF-safe now
//     that the (inherently CSRF-immune) Authorization header is no longer the
//     only accepted credential.
//
// Impersonation sessions are refused outright: an operator borrowing an
// identity must not be able to bind or unbind that identity's sign-in methods
// (#1750). Returns (nil, error) when no live, non-impersonation session is
// present — the caller decides how to surface that (link-start 302s to /login).
func (api *AuthAPI) userFromBrowserSession(r *http.Request) (*models.User, error) {
	// Impersonation can present as the imp access token on the Authorization
	// header or as the imp marker planted on the refresh cookie. Reject both
	// before doing any lookups.
	if api.accessTokenIsImpersonation(r.Header.Get("Authorization")) || refreshCookieIsImpersonation(r) {
		return nil, errors.New("impersonation session may not start an OAuth link")
	}

	// 1) Authorization: Bearer fast path.
	if user, ok := api.userFromBearerHeader(r); ok {
		return api.userWithActiveTenant(r, user)
	}

	// 2) Refresh-cookie path — the real browser navigation.
	return api.userFromRefreshCookie(r)
}

// userFromRefreshCookie resolves the user from the refresh-token cookie alone.
// It does not consume or rotate the token.
func (api *AuthAPI) userFromRefreshCookie(r *http.Request) (*models.User, error) {
	if api.refreshTokenRegistry == nil {
		return nil, errors.New("refresh tokens not supported")
	}
	cookie, err := r.Cookie(refreshTokenCookieName)
	if err != nil {
		return nil, errors.New("no session credential present")
	}
	refreshToken, err := api.refreshTokenRegistry.GetByTokenHash(r.Context(), models.HashRefreshToken(cookie.Value))
	if err != nil {
		return nil, errors.New("invalid refresh token")
	}
	if !refreshToken.IsValid() {
		return nil, errors.New("refresh token expired or revoked")
	}
	user, err := api.userRegistry.Get(r.Context(), refreshToken.UserID)
	if err != nil || user == nil || !user.IsActive {
		return nil, errors.New("user not found or inactive")
	}
	// Honour a user-level token blacklist (e.g. after a password change) exactly
	// as refresh() does: a refresh token minted at or before the blacklist
	// cutoff is no longer a valid credential. Fail-open on a backend error,
	// matching refresh() and checkTokenBlacklist, so an outage can't wedge the
	// link flow.
	if api.blacklistService != nil {
		since, blacklisted, blErr := api.blacklistService.UserBlacklistedSince(r.Context(), user.ID)
		switch {
		case blErr != nil:
			slog.ErrorContext(r.Context(), "OAuth link: user blacklist check failed", "user_id", user.ID, "error", blErr)
		case blacklisted && refreshToken.CreatedAt.Unix() <= since.Unix():
			return nil, errors.New("refresh token predates user blacklist cutoff")
		}
	}
	return api.userWithActiveTenant(r, user)
}

// userWithActiveTenant returns the user when their tenant is active and an
// error otherwise.
func (api *AuthAPI) userWithActiveTenant(r *http.Request, user *models.User) (*models.User, error) {
	active, err := userTenantIsActive(r.Context(), api.tenantRegistry, user)
	if err != nil {
		return nil, err
	}
	if !active {
		return nil, errors.New("the user's tenant is not active")
	}
	return user, nil
}

// rollbackRefreshToken revokes a refresh-token row that was persisted
// in preparation for a login response that will not be sent — e.g. the
// access token mint failed between persistRefreshToken and the response
// write, or recordSignIn refused the sign-in. Best-effort: a failure here
// is logged but the outer error reaches the caller unchanged.
func (api *AuthAPI) rollbackRefreshToken(ctx context.Context, userID, rowID string) {
	if api.refreshTokenRegistry == nil || rowID == "" {
		return
	}
	if err := api.refreshTokenRegistry.RevokeByID(ctx, userID, rowID); err != nil {
		slog.ErrorContext(ctx, "Failed to roll back refresh token of an unfinished sign-in",
			"user_id", userID, "token_id", rowID, "error", err)
	}
}

// The errors recordSignIn and confirmRotation return for a session that an
// account change ended between the checks a sign-in or a refresh makes and
// the store of its refresh token.
var (
	// errSignInAccountInactive: the account was deactivated.
	errSignInAccountInactive = errx.NewSentinel("the account was deactivated during the sign-in")
	// errSignInPasswordChanged: the password is no longer the one the
	// sign-in checked, or the one the refresh read.
	errSignInPasswordChanged = errx.NewSentinel("the password changed during the sign-in")
	// errSignInTenantInactive: the user's tenant is no longer active.
	errSignInTenantInactive = errx.NewSentinel("the tenant was suspended during the sign-in")
	// errSessionEnded: the refresh token a refresh rotates from was revoked
	// or deleted, by an end of the sessions or by another refresh of it.
	errSessionEnded = errx.NewSentinel("the session was ended during the refresh")
)

// recordSignIn stamps the user's last_login_at once the sign-in has stored
// its refresh token, and refuses the sign-in when the row that write returns
// shows the account changed after the sign-in checked it: the account is
// inactive, its password is not the one the sign-in checked, or its tenant is
// no longer active.
//
// Each of those changes is stored first and ends the account's sessions
// after: a block or a deactivation writes is_active, a password change or
// reset writes password_hash, a suspension writes the tenant's status. One
// that lands between the sign-in's checks and its token store finds no token
// to revoke. The write and the tenant read here come after the store, so the
// change either commits before them and is seen here, or commits after them,
// and the revocation that follows it finds the token.
//
// passwordHash is the hash the sign-in checked the password against, and
// empty for a sign-in that checked no password: a magic link, an OAuth
// sign-in and the second factor that follows one of them. A password change
// does not refuse those, because it takes neither the mailbox nor the
// provider account away: whoever signed in with one can sign in again right
// after the change.
//
// On any error the refresh token is revoked again and the caller hands out
// nothing: the sign-in cannot tell whether the account still allows it.
func (api *AuthAPI) recordSignIn(ctx context.Context, user *models.User, passwordHash, refreshTokenID string) error {
	user.LastLoginAt = new(models.DBTime(time.Now()))
	stored, err := api.userRegistry.UpdateFields(ctx, *user, registry.UserFieldLastLoginAt)
	if err == nil {
		err = api.checkSessionAccount(ctx, stored, passwordHash)
	}
	if err != nil {
		api.rollbackRefreshToken(ctx, user.ID, refreshTokenID)
		return err
	}
	return nil
}

// checkSessionAccount refuses a session whose account, as stored now, is
// inactive, has a password hash other than passwordHash, or belongs to a
// tenant that is not active. An empty passwordHash skips the password
// comparison. The tenant is read from the registry, not taken from the
// request: the tenant the request resolved can predate a suspension.
func (api *AuthAPI) checkSessionAccount(ctx context.Context, stored *models.User, passwordHash string) error {
	switch {
	case !stored.IsActive:
		return errSignInAccountInactive
	case passwordHash != "" && stored.PasswordHash != passwordHash:
		return errSignInPasswordChanged
	}
	active, err := tenantIsActiveNow(ctx, api.tenantRegistry, stored.TenantID)
	if err != nil {
		return err
	}
	if !active {
		return errSignInTenantInactive
	}
	return nil
}

// endSessionsOnReuse ends every session of the user whose exchanged refresh
// token was presented: it revokes their refresh tokens and stamps them, so
// the JWT middleware refuses the access tokens of those sessions too; the
// middleware does not read the session of an access token.
func (api *AuthAPI) endSessionsOnReuse(ctx context.Context, userID string) {
	if err := api.refreshTokenRegistry.RevokeByUserID(ctx, userID); err != nil {
		slog.ErrorContext(ctx, "Failed to revoke all sessions on refresh-token reuse", "user_id", userID, "error", err)
	}
	if api.blacklistService == nil {
		return
	}
	if err := api.blacklistService.BlacklistUserTokens(ctx, userID, SessionBlacklistTTL); err != nil {
		slog.ErrorContext(ctx, "Failed to blacklist access tokens on refresh-token reuse", "user_id", userID, "error", err)
	}
}

// recordDeadRefreshToken logs a refresh with a token that is not valid any
// more and was not exchanged, and says whether it expired or its session was
// ended. Only the ended session gets an auth audit entry, as a refresh does
// that meets the end of its session on the way (auditRefusedSignIn). An
// expired token says nothing but that its device was away for long.
func (api *AuthAPI) recordDeadRefreshToken(r *http.Request, token *models.RefreshToken) {
	reason := tokenExpiredReason
	if token.SessionEnded {
		reason = sessionEndedReason
		api.logAuth(r.Context(), "refresh", &token.UserID, &token.TenantID, false, r, &reason)
	}
	slog.WarnContext(r.Context(), "Refresh refused",
		"user_id", token.UserID, "token_id", token.ID, "ip", clientIPTruncated(r), "reason", reason)
}

// persistRotatedRefreshToken stores the refresh token a refresh rotates to
// and confirms with confirmRotation that the session still stands, which
// revokes the consumed token consumedID. On a failure it revokes the stored
// token again, writes the response and returns ok=false.
func (api *AuthAPI) persistRotatedRefreshToken(w http.ResponseWriter, r *http.Request, user *models.User, consumedID string) (rti, rawToken string, ok bool) {
	rti, rawToken, err := api.persistRefreshToken(r.Context(), r, user)
	if err != nil {
		slog.ErrorContext(r.Context(), "Failed to issue rotated refresh token", "user_id", user.ID, "error", err)
		http.Error(w, "Failed to rotate session", http.StatusInternalServerError)
		return "", "", false
	}
	if err := api.confirmRotation(r.Context(), user, consumedID); err != nil {
		api.rollbackRefreshToken(r.Context(), user.ID, rti)
		api.auditRefusedSignIn(r, user, signInPath{action: "refresh"}, err)
		refuseRotation(w, r, err, clearRefreshCookie)
		return "", "", false
	}
	return rti, rawToken, true
}

// confirmRotation reads the account again and revokes the refresh token
// being rotated from, consumedID, once the refresh has stored the token it
// rotates to. The refresh checks both when it starts; a change that ends the
// account's sessions in between revokes the tokens it finds, and the rotated
// one may not exist yet.
//
// The consumed token shows every such change, since each one revokes it with
// the others: a password change or reset, turning off two-factor
// authentication, a block, an administrator or the user ending sessions, a
// suspension of the tenant. The revocation and the store do not overlap (see
// RefreshTokenRegistry.RevokeByUserID): either the revocation finds the
// rotated token, or it committed before the store ended and the consumed
// token is revoked already when ConsumeByID runs here. The account checks of
// checkSessionAccount, with the password hash the refresh read when it
// started, see the changes that write the account or its tenant even before
// their revocation runs.
//
// ConsumeByID revokes the consumed token only when it is not revoked yet, so
// of two refreshes of one cookie that run at the same moment one rotates.
// The other gets errSessionEnded, a plain refusal: the two are most often
// one browser, and reuse detection would end every session of the account.
// A cookie that is presented again after its rotation still meets reuse
// detection, since the token is marked as exchanged by then.
func (api *AuthAPI) confirmRotation(ctx context.Context, user *models.User, consumedID string) error {
	current, err := api.userRegistry.Get(ctx, user.ID)
	if err != nil {
		return err
	}
	if err := api.checkSessionAccount(ctx, current, user.PasswordHash); err != nil {
		return err
	}
	// checkSessionAccount skips an empty hash, which a sign-in through a
	// provider needs. A refresh compares it too: setting the first password
	// of an account that had none ends its sessions as a change does.
	if user.PasswordHash == "" && current.PasswordHash != "" {
		return errSignInPasswordChanged
	}
	consumed, err := api.refreshTokenRegistry.ConsumeByID(ctx, user.ID, consumedID)
	if err != nil {
		return err
	}
	if !consumed {
		return errSessionEnded
	}
	return nil
}

// refuseRotation answers a refresh that confirmRotation, or the back office's
// confirmOperatorRotation, refused; clearCookie clears the refresh cookie of
// the plane. A missing or inactive account and a tenant that is not active
// get the answers the checks before the store give. A changed password gets
// the answer of a revoked token, since the change revokes it. A failed read
// answers 500 and keeps the cookie: the token the refresh rotates from is
// still valid, and the client can try again.
func refuseRotation(w http.ResponseWriter, r *http.Request, err error, clearCookie func(http.ResponseWriter, *http.Request)) {
	switch {
	case errors.Is(err, errSignInAccountInactive), errors.Is(err, registry.ErrNotFound):
		clearCookie(w, r)
		http.Error(w, "User not found or inactive", http.StatusUnauthorized)
	case errors.Is(err, errSignInTenantInactive):
		clearCookie(w, r)
		http.Error(w, tenantSuspendedMessage, http.StatusForbidden)
	case errors.Is(err, errSignInPasswordChanged):
		clearCookie(w, r)
		http.Error(w, "Refresh token expired or revoked", http.StatusUnauthorized)
	case errors.Is(err, errSessionEnded):
		// The cookie is left alone: a rotation of the same cookie that runs
		// alongside this one revoked the token, and its response sets the
		// cookie that replaces it. A cookie whose session was ended is
		// cleared on its next refresh.
		http.Error(w, "Refresh token expired or revoked", http.StatusUnauthorized)
	default:
		http.Error(w, "Failed to rotate session", http.StatusInternalServerError)
	}
}

// signInPath names a sign-in path, or the refresh, in the audit entries of a
// session that recordSignIn or confirmRotation refused.
type signInPath struct {
	action string // the auth audit action, e.g. "login"
	// method is the login event's method. A refresh has none: it is not a
	// sign-in and records no login event when it succeeds either.
	method   models.LoginMethod
	tenantID string // the tenant the login event is recorded in
}

// auditRefusedSignIn logs a session that recordSignIn or confirmRotation
// refused and writes its auth audit entry. On a path with a login method it
// also records the login event of the refusal: account_disabled for an
// account deactivated meanwhile, bad_password for a password changed
// meanwhile. The caller answers the request.
func (api *AuthAPI) auditRefusedSignIn(r *http.Request, user *models.User, path signInPath, err error) {
	reason, outcome := sessionRefusal(err)
	if reason == "" {
		slog.ErrorContext(r.Context(), "Failed to confirm the account for the session", "user_id", user.ID, "action", path.action, "error", err)
		errMsg := "failed to confirm the account"
		api.logAuth(r.Context(), path.action, &user.ID, &user.TenantID, false, r, &errMsg)
		return
	}
	slog.WarnContext(r.Context(), "Session refused after its refresh token was stored",
		"user_id", user.ID, "action", path.action, "reason", reason)
	api.logAuth(r.Context(), path.action, &user.ID, &user.TenantID, false, r, &reason)
	if path.method != "" && outcome != "" {
		userID := user.ID
		api.recordLoginEventWithMethod(r.Context(), path.tenantID, user.Email, &userID, outcome, path.method, r)
	}
}

// sessionRefusal returns the audit message and the login outcome of an error
// recordSignIn or confirmRotation returned for a change of the account, and
// empty values for any other error.
func sessionRefusal(err error) (reason string, outcome models.LoginOutcome) {
	switch {
	case errors.Is(err, errSignInAccountInactive):
		return "account disabled", models.LoginOutcomeAccountDisabled
	case errors.Is(err, errSignInPasswordChanged):
		return "password changed", models.LoginOutcomeBadPassword
	case errors.Is(err, errSignInTenantInactive):
		return "tenant not active", ""
	case errors.Is(err, errSessionEnded):
		return sessionEndedReason, ""
	}
	return "", ""
}

// refuseUnrecordedSignIn audits and answers a password or magic-link sign-in
// that recordSignIn refused, the way the checks before the token store answer
// the same finding: 403 for an account deactivated meanwhile, 401 for a
// password changed meanwhile, 403 for a tenant suspended meanwhile, and 500
// for a failed write or read.
func (api *AuthAPI) refuseUnrecordedSignIn(w http.ResponseWriter, r *http.Request, user *models.User, path signInPath, err error) {
	api.auditRefusedSignIn(r, user, path, err)
	switch {
	case errors.Is(err, errSignInAccountInactive):
		http.Error(w, "User account disabled", http.StatusForbidden)
	case errors.Is(err, errSignInPasswordChanged):
		http.Error(w, "Invalid credentials", http.StatusUnauthorized)
	case errors.Is(err, errSignInTenantInactive):
		http.Error(w, tenantSuspendedMessage, http.StatusForbidden)
	default:
		http.Error(w, "Failed to create session", http.StatusInternalServerError)
	}
}

// writeLoginResponse encodes and writes a LoginResponse to w.
func writeLoginResponse(w http.ResponseWriter, accessToken, csrfToken string, user *models.User) {
	w.Header().Set("Content-Type", "application/json")
	resp := LoginResponse{
		AccessToken: accessToken,
		TokenType:   "Bearer",
		ExpiresIn:   int(accessTokenExpiration.Seconds()),
		CSRFToken:   csrfToken,
		User:        user,
	}
	if err := json.NewEncoder(w).Encode(resp); err != nil {
		http.Error(w, "Failed to encode response", http.StatusInternalServerError)
	}
}

// populateUserSystemAdminFlag stamps user.IsSystemAdmin from the grant
// registry just before a /auth/me-style payload is encoded (#1784). The
// flag is a wire-only FE hint — gateway authorization is owned by
// RequireSystemAdmin, which consults the grant store directly on every
// /admin/* request — so this helper is best-effort: a nil registry or a
// transient lookup error leaves the flag false and logs at warn level.
// The FE then renders the non-admin chrome (graceful degradation) and
// any actual admin operation surfaces the real privilege on the next
// admin request via the middleware re-check.
//
// Call this immediately before json-encoding a *models.User to the
// authenticated owner of that identity (handlers like /auth/me,
// /auth/login, /auth/refresh, /auth/mfa/verify, impersonation
// start/end). Do NOT call it from registry / service layers — the rule
// is that no authorization code path reads this struct field.
func populateUserSystemAdminFlag(ctx context.Context, grants registry.SystemAdminGrantRegistry, user *models.User) {
	if user == nil {
		return
	}
	if grants == nil {
		user.IsSystemAdmin = false
		return
	}
	ok, err := grants.Exists(ctx, user.ID)
	if err != nil {
		slog.WarnContext(ctx, "populateUserSystemAdminFlag: grant lookup failed; emitting is_system_admin=false",
			"user_id", user.ID, "error", err)
		user.IsSystemAdmin = false
		return
	}
	user.IsSystemAdmin = ok
}

// clearRefreshCookie instructs the browser to delete the refresh token cookie
// by setting MaxAge=-1. This should be called on all failure paths in refresh()
// where the cookie is present but invalid/expired/revoked, so that the browser
// does not keep sending a stale token and causing repeated 401 loops.
func clearRefreshCookie(w http.ResponseWriter, r *http.Request) {
	// Also evict any stale pre-#1750 cookie at the legacy /api/v1/auth path.
	clearLegacyRefreshCookie(w, r)

	secureCookie := requestIsTLS(r)
	// #nosec G124 -- HttpOnly + SameSiteStrict are set; Secure is true on HTTPS and intentionally false on plain-HTTP local dev.
	http.SetCookie(w, &http.Cookie{
		Name:     refreshTokenCookieName,
		Value:    "",
		Path:     refreshTokenCookiePath,
		MaxAge:   -1,
		HttpOnly: true,
		Secure:   secureCookie,
		SameSite: http.SameSiteStrictMode,
	})
}

// truncateIP returns a privacy-preserving form of ip per issue #1378's
// "default = truncated /24 for IPv4, /56 for IPv6" policy. Returns the
// input unchanged when it can't be parsed (e.g. local proxy header
// passing a non-IP token) so we never silently drop the value the
// client actually sent.
func truncateIP(ip string) string {
	if ip == "" {
		return ""
	}
	parsed := net.ParseIP(ip)
	if parsed == nil {
		return ip
	}
	if v4 := parsed.To4(); v4 != nil {
		return (&net.IPNet{IP: v4.Mask(net.CIDRMask(24, 32)), Mask: net.CIDRMask(24, 32)}).String()
	}
	// IPv6.
	return (&net.IPNet{IP: parsed.Mask(net.CIDRMask(56, 128)), Mask: net.CIDRMask(56, 128)}).String()
}

// clientIPTruncated combines clientIP and truncateIP — the only form
// we want to persist to refresh_tokens or login_events.
func clientIPTruncated(r *http.Request) string {
	return truncateIP(clientIP(r))
}
