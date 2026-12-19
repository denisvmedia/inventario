package apiserver

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
	"go.5x5.cz/inventario/services/notifications"
)

const (
	// passwordResetExpiration is how long a password-reset token remains valid.
	passwordResetExpiration = 1 * time.Hour
)

// PasswordResetAPI handles the forgot-password / reset-password flow.
type PasswordResetAPI struct {
	userRegistry          registry.UserRegistry
	passwordResetRegistry registry.PasswordResetRegistry
	refreshTokenRegistry  registry.RefreshTokenRegistry
	blacklistService      services.TokenBlacklister
	emailService          services.EmailService
	auditService          services.AuditLogger
	rateLimiter           services.AuthRateLimiter
	// links gives the base of the reset link: the public URL, or the own
	// domain of the user's tenant.
	links     *services.TenantLinks
	apiTokens *services.APITokenService
	// emailPrefs reads the recipient's UI language for the reset and
	// password-changed emails. Nil sends them in English.
	emailPrefs *notifications.Service
}

// PasswordResetParams holds all dependencies needed by the password-reset API.
type PasswordResetParams struct {
	UserRegistry          registry.UserRegistry
	PasswordResetRegistry registry.PasswordResetRegistry
	RefreshTokenRegistry  registry.RefreshTokenRegistry
	BlacklistService      services.TokenBlacklister
	EmailService          services.EmailService
	AuditService          services.AuditLogger
	RateLimiter           services.AuthRateLimiter
	PublicBaseURL         string
	// TenantRegistry reads the user's tenant: a tenant with its own domain
	// gets the reset link on that domain, and with TenantBaseDomain a tenant
	// without one gets it on its slug host (services.TenantLinks). Nil puts
	// every link on PublicBaseURL.
	TenantRegistry registry.TenantRegistry
	// TenantBaseDomain is the base domain the tenant resolver maps
	// <slug>.<base> under, "" when it maps none. A tenant without its own
	// domain gets the reset link on its slug host under it.
	TenantBaseDomain string
	// APITokenService revokes the user's personal API tokens on a reset
	// (#2808). Nil skips that step.
	APITokenService *services.APITokenService
	// SettingsRegistryFactory reads the recipient's UI language, so the reset
	// and password-changed emails go out in it. Nil sends them in English.
	SettingsRegistryFactory registry.SettingsRegistryFactory
}

// ForgotPasswordRequest is the body for POST /forgot-password.
type ForgotPasswordRequest struct {
	Email string `json:"email"`
}

// ResetPasswordRequest is the body for POST /reset-password.
type ResetPasswordRequest struct {
	Token       string `json:"token"`
	NewPassword string `json:"new_password"`
}

// PasswordReset sets up the password-reset API routes.
func PasswordReset(params PasswordResetParams) func(r chi.Router) {
	api := &PasswordResetAPI{
		userRegistry:          params.UserRegistry,
		passwordResetRegistry: params.PasswordResetRegistry,
		refreshTokenRegistry:  params.RefreshTokenRegistry,
		blacklistService:      params.BlacklistService,
		emailService:          params.EmailService,
		auditService:          params.AuditService,
		rateLimiter:           params.RateLimiter,
		links:                 services.NewTenantLinks(params.PublicBaseURL, params.TenantBaseDomain, params.TenantRegistry),
		apiTokens:             params.APITokenService,
		emailPrefs:            newAccountEmailPrefs(params.SettingsRegistryFactory),
	}
	return func(r chi.Router) {
		r.With(PasswordResetRateLimitMiddleware(params.RateLimiter)).Post("/forgot-password", api.handleForgotPassword)
		r.Post("/reset-password", api.handleResetPassword)
	}
}

// handleForgotPassword accepts an email and sends a reset link.
// Always responds with success to prevent user-enumeration.
//
// @Summary Request a password reset
// @Description Send a password-reset link to the given email address. Always returns 200 to prevent email enumeration.
// @Tags auth
// @Accept json
// @Produce json
// @Param data body ForgotPasswordRequest true "Email address"
// @Success 200 {object} map[string]string "OK"
// @Failure 400 {string} string "Bad Request"
// @Failure 429 {string} string "Too Many Requests"
// @Router /forgot-password [post]
func (api *PasswordResetAPI) handleForgotPassword(w http.ResponseWriter, r *http.Request) {
	var req ForgotPasswordRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, "Invalid request body", http.StatusBadRequest)
		return
	}
	req.Email = strings.ToLower(strings.TrimSpace(req.Email))
	if req.Email == "" {
		http.Error(w, "Email is required", http.StatusBadRequest)
		return
	}

	successMsg := "If that email address is registered you will receive a password reset link shortly."

	user, err := api.userRegistry.GetByEmail(r.Context(), TenantIDFromContext(r.Context()), req.Email)
	if err != nil {
		if !errors.Is(err, registry.ErrNotFound) {
			// Real DB error — log it, but still return a generic response to prevent enumeration.
			slog.ErrorContext(r.Context(), "failed to look up user by email for password reset",
				"email", req.Email, "error", err)
			api.logAuth(r, "forgot_password_error", nil, false, "user lookup error")
		} else {
			api.logAuth(r, "forgot_password_unknown", nil, false, "email not found")
		}
		writeJSON(w, http.StatusOK, map[string]string{"message": successMsg})
		return
	}
	if user == nil {
		// Defensive: GetByEmail should return ErrNotFound, not nil.
		api.logAuth(r, "forgot_password_unknown", nil, false, "email not found")
		writeJSON(w, http.StatusOK, map[string]string{"message": successMsg})
		return
	}

	api.logAuth(r, "forgot_password", &user.ID, true, "")
	// The link is stored and sent after the answer, so this answer comes
	// after the same work as the ones above: the lookup and the audit entry.
	linkCtx := context.WithoutCancel(r.Context())
	go func() {
		ctx, cancel := context.WithTimeout(linkCtx, detachedAuthEmailTimeout)
		defer cancel()
		api.sendPasswordReset(ctx, user)
	}()
	writeJSON(w, http.StatusOK, map[string]string{"message": successMsg})
}

// handleResetPassword validates a reset token and updates the user's password.
//
// @Summary Reset password using a token
// @Description Validate a password-reset token and update the user's password. Invalidates all existing sessions.
// @Tags auth
// @Accept json
// @Produce json
// @Param data body ResetPasswordRequest true "Reset token and new password"
// @Success 200 {object} map[string]string "OK"
// @Failure 400 {object} jsonapi.Errors "Bad Request - a new password the password rule refuses, with the code that names the rule (as on POST /register); a missing, invalid or expired token is a plain-text 400"
// @Failure 500 {string} string "Internal Server Error"
// @Router /reset-password [post]
func (api *PasswordResetAPI) handleResetPassword(w http.ResponseWriter, r *http.Request) {
	var req ResetPasswordRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, "Invalid request body", http.StatusBadRequest)
		return
	}
	if req.Token == "" {
		http.Error(w, "Reset token is required", http.StatusBadRequest)
		return
	}
	if req.NewPassword == "" {
		http.Error(w, "New password is required", http.StatusBadRequest)
		return
	}
	// The email and the name of the account are not known before the token
	// is looked up; they are checked once the user is.
	if err := models.ValidatePassword(req.NewPassword, models.PasswordContext{}); err != nil {
		passwordRuleError(w, r, "new_password", err)
		return
	}

	pr, err := api.passwordResetRegistry.GetByToken(r.Context(), req.Token)
	if err != nil {
		if errors.Is(err, registry.ErrNotFound) || errors.Is(err, registry.ErrFieldRequired) {
			http.Error(w, "Invalid or expired reset token", http.StatusBadRequest)
			return
		}
		slog.ErrorContext(r.Context(), "Failed to look up password-reset token", "error", err)
		http.Error(w, "Internal server error", http.StatusInternalServerError)
		return
	}
	// Tenant guard: a token is redeemable only through the tenant it was
	// issued in (mirrors the magic-link verify check). It runs before the
	// expiry check and answers like an unknown token, so a request through
	// another tenant's host learns nothing about the token. Nothing is
	// consumed here.
	if tenantID := TenantIDFromContext(r.Context()); tenantID == "" || pr.TenantID != tenantID {
		slog.WarnContext(r.Context(), "Password reset: tenant mismatch", "user_id", pr.UserID)
		http.Error(w, "Invalid or expired reset token", http.StatusBadRequest)
		return
	}
	if pr.IsExpired() {
		http.Error(w, "Reset token has expired. Please request a new one.", http.StatusBadRequest)
		return
	}

	user, err := api.userRegistry.Get(r.Context(), pr.UserID)
	if err != nil {
		if errors.Is(err, registry.ErrNotFound) {
			http.Error(w, "User not found", http.StatusBadRequest)
			return
		}
		slog.ErrorContext(r.Context(), "Failed to look up user for password reset", "user_id", pr.UserID, "error", err)
		http.Error(w, "Internal server error", http.StatusInternalServerError)
		return
	}
	if err := models.ValidatePassword(req.NewPassword, models.PasswordContext{Email: user.Email, Name: user.Name}); err != nil {
		passwordRuleError(w, r, "new_password", err)
		return
	}
	// A reset is how a user recovers a compromised account, so the personal
	// API tokens go too: one minted by whoever had the old password must not
	// outlive it. They go first and the reset token stays unused if that
	// fails, so the user can retry.
	if err := revokeAllAPITokens(r, api.apiTokens, api.auditService, user.ID, user.TenantID, "password_reset"); err != nil {
		api.logAuth(r, "password_reset", &user.ID, false, "failed to revoke API tokens")
		http.Error(w, "Failed to update password", http.StatusInternalServerError)
		return
	}
	if err := user.SetPassword(req.NewPassword); err != nil {
		slog.ErrorContext(r.Context(), "Failed to hash new password", "user_id", user.ID, "error", err)
		http.Error(w, "Failed to update password", http.StatusInternalServerError)
		return
	}
	if _, err := api.userRegistry.UpdateFields(r.Context(), *user, registry.UserFieldPasswordHash); err != nil {
		slog.ErrorContext(r.Context(), "Failed to update user password", "user_id", user.ID, "error", err)
		http.Error(w, "Failed to update password", http.StatusInternalServerError)
		return
	}
	sweepAPITokens(r, api.apiTokens, api.auditService, user.ID, user.TenantID, "password_reset")

	// Consume the token by deleting all reset tokens for this user.
	// The token is considered used-on-delete: once gone, GetByToken returns ErrNotFound.
	// The audit log below records the successful use.
	if err := api.passwordResetRegistry.DeleteByUserID(r.Context(), pr.UserID); err != nil {
		slog.WarnContext(r.Context(), "Failed to clean up password-reset tokens", "user_id", pr.UserID, "error", err)
	}

	// Invalidate all active refresh tokens so existing sessions are terminated.
	api.invalidateUserSessions(r.Context(), user.ID)
	api.sendPasswordChangedNotification(r, user)

	api.logAuth(r, "password_reset", &user.ID, true, "")
	slog.InfoContext(r.Context(), "Password reset successful", "user_id", user.ID, "email", user.Email)
	writeJSON(w, http.StatusOK, map[string]string{"message": "Password reset successful. You can now log in with your new password."})
}

// sendPasswordReset generates a token, stores it, and sends the reset email.
// Only one reset link stays valid (keepNewestLink); the email goes out when
// the new link is that one. ctx carries the request's tenant.
func (api *PasswordResetAPI) sendPasswordReset(ctx context.Context, user *models.User) {
	if api.emailService == nil {
		return
	}

	token, err := models.GeneratePasswordResetToken()
	if err != nil {
		slog.ErrorContext(ctx, "Failed to generate password-reset token", "user_id", user.ID, "error", err)
		return
	}
	pr := models.PasswordReset{
		UserID:    user.ID,
		TenantID:  TenantIDFromContext(ctx),
		Email:     user.Email,
		Token:     token,
		ExpiresAt: time.Now().Add(passwordResetExpiration),
	}
	created, err := api.passwordResetRegistry.Create(ctx, pr)
	if err != nil {
		slog.ErrorContext(ctx, "Failed to store password-reset record", "user_id", user.ID, "error", err)
		return
	}
	if !keepNewestLink(ctx, passwordResetLinks(api.passwordResetRegistry), user.ID, created.ID) {
		return
	}

	resetQuery := url.Values{"token": {token}}
	resetURL := "/reset-password?" + resetQuery.Encode()
	if base := api.links.Base(ctx, user.TenantID); base == "" {
		slog.WarnContext(ctx, "Public base URL is not configured; using relative password reset URL", "user_id", user.ID)
	} else {
		resetURL, err = buildPublicURL(base, "/reset-password", resetQuery)
		if err != nil {
			slog.ErrorContext(ctx, "Failed to build password reset URL", "user_id", user.ID, "error", err)
			return
		}
	}

	ctx = withRecipientLanguage(ctx, api.emailPrefs, user)
	if err := api.emailService.SendPasswordResetEmail(ctx, user.Email, user.Name, resetURL); err != nil {
		slog.ErrorContext(ctx, "Failed to send password-reset email", "user_id", user.ID, "error", err)
	}
}

func (api *PasswordResetAPI) sendPasswordChangedNotification(r *http.Request, user *models.User) {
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
			slog.ErrorContext(ctx, "Failed to send password-changed notification email", "user_id", user.ID, "error", err)
		}
	}()
}

// invalidateUserSessions revokes all refresh tokens for the user and blacklists active access tokens.
func (api *PasswordResetAPI) invalidateUserSessions(ctx context.Context, userID string) {
	if api.refreshTokenRegistry != nil {
		if err := api.refreshTokenRegistry.RevokeByUserID(ctx, userID); err != nil {
			slog.WarnContext(ctx, "Failed to revoke refresh tokens for session invalidation", "user_id", userID, "error", err)
		}
	}

	// Blacklist all active access tokens for the user to ensure immediate session invalidation.
	if api.blacklistService != nil {
		if err := api.blacklistService.BlacklistUserTokens(ctx, userID, SessionBlacklistTTL); err != nil {
			slog.WarnContext(ctx, "Failed to blacklist user tokens for session invalidation", "user_id", userID, "error", err)
		}
	}
}

// logAuth is a nil-safe wrapper around the audit service.
func (api *PasswordResetAPI) logAuth(r *http.Request, action string, userID *string, success bool, errMsg string) {
	if api.auditService == nil {
		return
	}
	var ep *string
	if errMsg != "" {
		ep = &errMsg
	}
	tenantID := TenantIDFromContext(r.Context())
	api.auditService.LogAuth(r.Context(), services.AuthEvent{
		Action:   action,
		UserID:   userID,
		TenantID: &tenantID,
		Success:  success,
		Request:  r,
		ErrMsg:   ep,
	})
}
