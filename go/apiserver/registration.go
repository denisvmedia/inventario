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
	"github.com/google/uuid"
	"github.com/jellydator/validation"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/models/rules"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
	"go.5x5.cz/inventario/services/notifications"
)

// RegistrationAPI handles self-service user registration and email verification.
type RegistrationAPI struct {
	userRegistry         registry.UserRegistry
	verificationRegistry registry.EmailVerificationRegistry
	emailService         services.EmailService
	auditService         services.AuditLogger
	rateLimiter          services.AuthRateLimiter
	groupService         *services.GroupService
	// links gives the base of the verification link: the own domain of the
	// user's tenant, its slug host under the tenant base domain, or the
	// public URL.
	links *services.TenantLinks
	// emailPrefs reads the recipient's UI language for the verification and
	// welcome emails. Nil sends them in English.
	emailPrefs *notifications.Service
	// settings stores the language a new account registers in. Nil stores
	// nothing.
	settings registry.SettingsRegistryFactory
}

// RegistrationParams holds all dependencies needed by the registration API.
type RegistrationParams struct {
	UserRegistry         registry.UserRegistry
	VerificationRegistry registry.EmailVerificationRegistry
	EmailService         services.EmailService
	AuditService         services.AuditLogger
	RateLimiter          services.AuthRateLimiter
	// GroupService, when set, lets registration accept invite tokens so a
	// caller with a valid invite can register even when the tenant's
	// registration mode is closed (see issue #1219 §7). Leave nil in
	// deployments that have no groups yet — the invite-token branch simply
	// becomes unavailable.
	GroupService *services.GroupService
	// PublicBaseURL, when set, is used to build absolute verification links.
	// Example: https://inventario.example.com
	PublicBaseURL string
	// TenantRegistry reads the new user's tenant: a tenant with its own domain
	// gets the verification link on that domain, and with TenantBaseDomain a
	// tenant without one gets it on its slug host (services.TenantLinks). Nil
	// puts every link on PublicBaseURL.
	TenantRegistry registry.TenantRegistry
	// TenantBaseDomain is the base domain the tenant resolver maps
	// <slug>.<base> under, "" when it maps none. A tenant without its own
	// domain gets the verification link on its slug host under it.
	TenantBaseDomain string
	// SettingsRegistryFactory stores the UI language a new account registers
	// in as its language setting and reads it back, so the verification and
	// welcome emails go out in it. Nil sends them in English.
	SettingsRegistryFactory registry.SettingsRegistryFactory
}

// RegisterRequest is the body for POST /register.
type RegisterRequest struct {
	Email    string `json:"email"`
	Password string `json:"password"`
	Name     string `json:"name"`
	// InviteToken, when present and valid, allows registration even if
	// RegistrationMode is closed and suppresses the email-verification step
	// (the invite itself vouches for the user). The token is NOT consumed
	// here — the caller must POST /api/v1/invites/{token}/accept after
	// logging in. See issue #1219 §7 and #1285.
	//
	// When the invite carries `invitee_email` (the #1533 email-flow path),
	// the registration `email` must match it after trim + case-insensitive
	// normalization, otherwise the request is rejected with 400. A
	// whitespace-only invitee_email (only reachable via direct registry
	// write — the JSON-API binder strips whitespace) is treated as
	// invalid and rejected. Legacy token-only invites (invitee_email ==
	// nil) keep working unchanged. See #1221.
	InviteToken string `json:"invite_token,omitempty"`
}

// ResendVerificationRequest is the body for POST /resend-verification.
type ResendVerificationRequest struct {
	Email string `json:"email"`
}

// RegistrationStatus names the outcome of a successful POST /register. The
// client shows its own copy for each, in the user's language; Message stays
// English for API clients. The status follows from the request and the
// tenant's registration mode alone: a duplicate email gets the status a new
// one would, and its existing account is left as it is.
type RegistrationStatus string

const (
	// RegistrationStatusVerificationRequired: no valid invite, open mode.
	// A new account is created inactive and gets a verification email.
	RegistrationStatusVerificationRequired RegistrationStatus = "verification_required"
	// RegistrationStatusApprovalRequired: no valid invite, approval mode.
	// A new account is created inactive for an administrator to activate.
	RegistrationStatusApprovalRequired RegistrationStatus = "approval_required"
	// RegistrationStatusActive: the request carried a valid invite, in any
	// mode. A new account is created active, and the user signs in to
	// accept the invitation.
	RegistrationStatusActive RegistrationStatus = "active"
)

// RegisterResponse is the body of a successful POST /register. A duplicate
// email gets the same body as a new one, so neither field reveals whether
// the address already has an account.
type RegisterResponse struct {
	Message string             `json:"message"`
	Status  RegistrationStatus `json:"status" enums:"verification_required,approval_required,active"`
}

// EmailVerificationStatus names the outcome of a successful
// GET /verify-email.
type EmailVerificationStatus string

const (
	// EmailVerificationStatusVerified: this request claimed the token, and
	// the account is active.
	EmailVerificationStatusVerified EmailVerificationStatus = "verified"
	// EmailVerificationStatusVerifiedInactive: this request claimed the
	// token, and the account stays inactive until an administrator
	// activates it: it was deactivated, or it waits for approval.
	EmailVerificationStatusVerifiedInactive EmailVerificationStatus = "verified_inactive"
	// EmailVerificationStatusAlreadyVerified: an earlier request claimed the
	// token, and this one changed nothing. It says nothing about whether
	// the account is active now.
	EmailVerificationStatusAlreadyVerified EmailVerificationStatus = "already_verified"
)

// VerifyEmailResponse is the body of a successful GET /verify-email. The
// client shows its own copy for Status; Message stays English for API
// clients.
type VerifyEmailResponse struct {
	Message string                  `json:"message"`
	Status  EmailVerificationStatus `json:"status" enums:"verified,verified_inactive,already_verified"`
}

// Registration sets up the registration API routes.
func Registration(params RegistrationParams) func(r chi.Router) {
	api := &RegistrationAPI{
		userRegistry:         params.UserRegistry,
		verificationRegistry: params.VerificationRegistry,
		emailService:         params.EmailService,
		auditService:         params.AuditService,
		rateLimiter:          params.RateLimiter,
		groupService:         params.GroupService,
		links:                services.NewTenantLinks(params.PublicBaseURL, params.TenantBaseDomain, params.TenantRegistry),
		emailPrefs:           newAccountEmailPrefs(params.SettingsRegistryFactory),
		settings:             params.SettingsRegistryFactory,
	}
	return func(r chi.Router) {
		r.With(RegistrationRateLimitMiddleware(params.RateLimiter)).Post("/register", api.handleRegister)
		r.Get("/verify-email", api.handleVerifyEmail)
		r.With(RegistrationRateLimitMiddleware(params.RateLimiter)).Post("/resend-verification", api.handleResendVerification)
	}
}

// resolveRegistrationMode returns the effective registration mode for the
// tenant attached to the request context. A missing tenant or an empty mode
// on the tenant both fall back to RegistrationModeClosed so we fail closed.
func resolveRegistrationMode(ctx context.Context) models.RegistrationMode {
	tenant := TenantFromContext(ctx)
	if tenant == nil || tenant.RegistrationMode == "" {
		return models.RegistrationModeClosed
	}
	return tenant.RegistrationMode
}

// handleRegister creates a new user account.
// Behaviour depends on the configured RegistrationMode and whether a valid
// invite token is presented:
//   - invite_token present & valid → account created ACTIVE; no verification
//     email; caller must separately POST /invites/{token}/accept to join the
//     group (see #1219 §7). Allowed even when RegistrationMode is closed.
//     If the invite carries `invitee_email`, the registration `email` must
//     match it (trim + case-insensitive); mismatch → 400 (#1221).
//   - closed    → 403 Forbidden; registration is disabled.
//   - approval  → account created (inactive); admin must activate; no verification email sent.
//   - open      → account created (inactive); verification email sent; activates on token click.
//
// @Summary Register a new user
// @Description Create a user. Valid invite_token: account active, no email verification (caller still POSTs /invites/{token}/accept after login). Without an invite: mode decides (open, approval, or 403 closed).
// @Description The name has 1 to 100 characters and no control characters such as a tab or a line break. The password has 8 characters to 72 bytes,
// @Description with an upper-case letter, a lower-case letter and a digit.
// @Tags registration
// @Accept json
// @Produce json
// @Param data body RegisterRequest true "Registration data (optionally including invite_token)"
// @Param Accept-Language header string false "The UI language the account registers in. The first of en, cs or ru it names becomes the new account's language setting, which the verification and welcome emails use."
// @Success 200 {object} RegisterResponse "OK - registration accepted; status names what the account waits for"
// @Failure 400 {string} string "Bad Request - invalid body, expired/used invite, a name or password that breaks the rules in the description, or registration email (trim + case-insensitive) does not match invitee email"
// @Failure 403 {string} string "Forbidden - registrations are closed and no valid invite was supplied"
// @Failure 500 {string} string "Internal Server Error"
// @Failure 503 {string} string "Service Unavailable - registration mode is misconfigured or invite-based registration is not wired"
// @Router /register [post]
func (api *RegistrationAPI) handleRegister(w http.ResponseWriter, r *http.Request) {
	var req RegisterRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, "Invalid request body", http.StatusBadRequest)
		return
	}
	req.Email = strings.ToLower(strings.TrimSpace(req.Email))
	req.Name = strings.TrimSpace(req.Name)
	req.InviteToken = strings.TrimSpace(req.InviteToken)

	// Resolve invite before enforcing registration mode so a valid invite can
	// bypass the closed-mode gate (#1219 §7). Invalid/expired/used tokens are
	// rejected with distinguishable 400 errors so the FE can surface a useful
	// message to the user. The registration email is passed in so the
	// #1221 email-match check can run on email-flow invites.
	inviteBypass, regErr := api.resolveInvite(r, req.InviteToken, req.Email)
	if regErr != nil {
		http.Error(w, regErr.userMessage, regErr.status)
		return
	}

	mode := resolveRegistrationMode(r.Context())

	if !inviteBypass {
		switch mode {
		case models.RegistrationModeClosed:
			http.Error(w, "Registrations are currently closed", http.StatusForbidden)
			return
		case models.RegistrationModeOpen, models.RegistrationModeApproval:
			// proceed
		default:
			// Fail closed on unknown modes — a misconfigured tenant setting
			// should not accidentally open self-registration.
			slog.ErrorContext(r.Context(), "Unknown registration mode, rejecting registration", "mode", mode)
			http.Error(w, "Registrations are currently unavailable", http.StatusServiceUnavailable)
			return
		}
	}

	if req.Email == "" || req.Password == "" || req.Name == "" {
		http.Error(w, "Email, password, and name are required", http.StatusBadRequest)
		return
	}
	// Every check of the submitted values runs before the duplicate check, so
	// a value the server refuses gets the same answer for a new email and for
	// one that has an account.
	if err := validateRegistrationInput(req); err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}

	// Always respond with success to prevent user enumeration.
	var success RegisterResponse
	switch {
	case inviteBypass:
		success = RegisterResponse{
			Message: "Registration successful. You can now log in to accept the invitation.",
			Status:  RegistrationStatusActive,
		}
	case mode == models.RegistrationModeApproval:
		success = RegisterResponse{
			Message: "Registration successful. Your account is pending administrator approval.",
			Status:  RegistrationStatusApprovalRequired,
		}
	default:
		success = RegisterResponse{
			Message: "Registration successful. Please check your email to verify your account.",
			Status:  RegistrationStatusVerificationRequired,
		}
	}

	user := models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: uuid.New().String()},
			TenantID: TenantIDFromContext(r.Context()),
		},
		Email: req.Email,
		Name:  req.Name,
		// Invite-based registrations skip email verification — the invite
		// itself vouches for the user, so the account is active immediately.
		IsActive: inviteBypass,
		// In open mode the email confirmation is the only step left, so
		// confirming the address activates the account. In approval mode an
		// administrator activates it.
		PendingEmailVerification: !inviteBypass && mode == models.RegistrationModeOpen,
	}
	// Hash before the duplicate check, so a new email and a known one pay the
	// same bcrypt work. An answer that skipped the hash would come back
	// measurably sooner for an email that already has an account. The hash of
	// a duplicate is discarded; nothing is written for it.
	if err := user.SetPassword(req.Password); err != nil {
		slog.ErrorContext(r.Context(), "Failed to hash the password during registration", "error", err)
		http.Error(w, "Failed to process registration", http.StatusInternalServerError)
		return
	}

	// Silently ignore duplicate registrations.
	if existing, err := api.userRegistry.GetByEmail(r.Context(), TenantIDFromContext(r.Context()), req.Email); err == nil && existing != nil {
		api.logAuth(r, "register_duplicate", nil, false, "email already registered")
		writeJSON(w, http.StatusOK, success)
		return
	}

	created, err := api.userRegistry.Create(r.Context(), user)
	if err != nil {
		// Handle race condition: two concurrent requests with the same email may both pass
		// the duplicate check above. Return the same success response to prevent enumeration.
		if errors.Is(err, registry.ErrEmailAlreadyExists) {
			api.logAuth(r, "register_duplicate", nil, false, "email already registered")
			writeJSON(w, http.StatusOK, success)
			return
		}
		slog.ErrorContext(r.Context(), "Failed to create user during registration", "email", req.Email, "error", err)
		http.Error(w, "Failed to create account", http.StatusInternalServerError)
		return
	}
	// Before the verification email, which reads the language back.
	api.recordRegistrationLanguage(r, created)

	switch {
	case inviteBypass:
		slog.InfoContext(r.Context(), "User registered via invite, account active", "user_id", created.ID, "email", created.Email)
	case mode == models.RegistrationModeOpen:
		// Send email verification only in open mode.
		api.sendVerification(r.Context(), created)
	default:
		// Approval mode: log that the account is pending admin approval.
		slog.InfoContext(r.Context(), "User registered, pending admin approval", "user_id", created.ID, "email", created.Email)
	}

	api.logAuth(r, "register", &created.ID, true, "")
	slog.InfoContext(r.Context(), "User registered", "user_id", created.ID, "email", created.Email, "mode", mode, "invite", inviteBypass)
	writeJSON(w, http.StatusOK, success)
}

// validateRegistrationInput checks the name by the rules of a stored user,
// refuses a control character in the email and checks the password rules, so
// a value the database cannot store, a name the account could not keep or a
// password bcrypt cannot hash is a 400 that names the rule instead of a
// failed insert.
func validateRegistrationInput(req RegisterRequest) error {
	err := validation.Errors{
		"email": validation.Validate(req.Email, rules.NoControlCharacters),
		"name":  validation.Validate(req.Name, models.UserNameRules()...),
	}.Filter()
	if err != nil {
		return err
	}
	return models.ValidatePassword(req.Password)
}

// recordRegistrationLanguage stores the UI language the registration request
// names in Accept-Language as the new account's language setting. A request
// that names no supported language stores nothing, and the account's emails
// stay in English until the user picks a language in Settings. A failed write
// does not fail the registration.
func (api *RegistrationAPI) recordRegistrationLanguage(r *http.Request, user *models.User) {
	lang := uiLanguageFromAcceptLanguage(r.Header.Get("Accept-Language"))
	if lang == "" || api.settings == nil {
		return
	}
	ctx := appctx.WithUser(r.Context(), user)
	settings, err := api.settings.CreateUserRegistry(ctx)
	if err == nil {
		err = settings.Save(ctx, models.SettingsObject{AppearanceLanguage: &lang})
	}
	if err != nil {
		slog.WarnContext(r.Context(), "Failed to store the language of a new account; its emails stay in English",
			"user_id", user.ID, "error", err)
	}
}

// registrationError pairs a status code with a user-facing message so the
// caller can forward both without having to classify the error itself.
type registrationError struct {
	status      int
	userMessage string
}

// resolveInvite validates an invite token if one was supplied. It returns
// (true, nil) when the token is valid (bypass the closed-mode gate),
// (false, nil) when no token was supplied, and (false, err) when a token was
// supplied but is invalid. The invite is NOT consumed — the caller must POST
// /api/v1/invites/{token}/accept after logging in.
//
// callerEmail is the registration email from the request body; when the
// invite was created with an invitee_email (the #1533 email-flow path),
// callerEmail must match it case-insensitively or the invite is rejected
// (#1221). Legacy token-only invites (invitee_email == nil) ignore
// callerEmail — the admin handed the URL to whoever they meant to invite.
func (api *RegistrationAPI) resolveInvite(r *http.Request, token, callerEmail string) (bool, *registrationError) {
	if token == "" {
		return false, nil
	}
	if api.groupService == nil {
		// The deployment wasn't wired with a group service (e.g. very old
		// config or tests). Treat as misconfiguration, not caller error.
		slog.ErrorContext(r.Context(), "Invite-based registration requested but GroupService is not configured")
		return false, &registrationError{status: http.StatusServiceUnavailable, userMessage: "Invite-based registration is not available on this server"}
	}

	invite, _, err := api.groupService.GetInviteInfo(r.Context(), token)
	if err != nil {
		if errors.Is(err, registry.ErrNotFound) {
			return false, &registrationError{status: http.StatusBadRequest, userMessage: "This invite link is invalid"}
		}
		slog.ErrorContext(r.Context(), "Failed to look up invite during registration", "error", err)
		return false, &registrationError{status: http.StatusInternalServerError, userMessage: "Failed to validate invite"}
	}

	// Cross-tenant safety: invites are scoped to the tenant that generated
	// them. Registration runs inside the tenant resolved from the request
	// host, so mismatching tenants would otherwise let a token leak across
	// tenants. Don't distinguish cross-tenant from not-found to the caller.
	if invite.TenantID != TenantIDFromContext(r.Context()) {
		return false, &registrationError{status: http.StatusBadRequest, userMessage: "This invite link is invalid"}
	}
	if invite.IsExpired() {
		return false, &registrationError{status: http.StatusBadRequest, userMessage: "This invite link has expired"}
	}
	if invite.IsUsed() {
		return false, &registrationError{status: http.StatusBadRequest, userMessage: "This invite link has already been used"}
	}
	// #1221: an invite minted via the email-flow (#1533) is bound to a
	// specific address — the user must register with that address. We
	// trim+lowercase both sides defensively even though handleRegister
	// already normalizes req.Email, because the function is logically
	// reusable from other entry points. Legacy copy-paste invites
	// (invitee_email == nil) skip this check. The duplicate-of-AcceptInvite
	// check is intentional: this endpoint speaks plain `http.Error` with
	// 4xx statuses (no JSON-API envelope), so it can't reuse
	// validateInviteForAccept's sentinel-classified errors directly. Both
	// paths normalize identically so they agree on what "match" means.
	// An invitee_email that normalizes to empty (impossible via the
	// JSON-API binder, only via a direct registry write) is treated as
	// fail-closed — the comparison just falls through to "not equal" and
	// rejects every caller, rather than silently bypassing the gate.
	if invite.InviteeEmail != nil {
		inviteEmail := strings.ToLower(strings.TrimSpace(*invite.InviteeEmail))
		caller := strings.ToLower(strings.TrimSpace(callerEmail))
		// Fail closed on a whitespace-only invitee_email: an empty ==
		// empty match would silently redeem a malformed invite for any
		// caller (including a buggy/malicious one that submits an
		// empty email). The JSON-API binder in createInvite already
		// strips whitespace, so reaching this branch implies a direct
		// registry write — refuse to bypass closed-mode for it.
		if inviteEmail == "" || inviteEmail != caller {
			return false, &registrationError{
				status:      http.StatusBadRequest,
				userMessage: "This invite is for a different email address. Please register with the email address the invite was sent to.",
			}
		}
	}
	return true, nil
}

// alreadyVerifiedResponse answers a verification token that an earlier
// request claimed.
func alreadyVerifiedResponse() VerifyEmailResponse {
	return VerifyEmailResponse{
		Message: "Email already verified. You can log in now.",
		Status:  EmailVerificationStatusAlreadyVerified,
	}
}

// handleVerifyEmail confirms the email address of the account a valid token
// names, and activates the account when the confirmation was the only step
// left (an open-mode self-registration).
// @Summary Verify email address
// @Description Confirm an email address using the verification token sent by email.
// @Description The account becomes active when the confirmation was the only step left; an account an administrator deactivated, or one waiting for approval, stays inactive (status verified_inactive).
// @Tags registration
// @Produce json
// @Param token query string true "Email verification token"
// @Success 200 {object} VerifyEmailResponse "OK - status says whether this request or an earlier one verified the email"
// @Failure 400 {string} string "Bad Request - missing, invalid, or expired token"
// @Failure 404 {string} string "Not Found"
// @Failure 500 {string} string "Internal Server Error"
// @Router /verify-email [get]
func (api *RegistrationAPI) handleVerifyEmail(w http.ResponseWriter, r *http.Request) {
	token := r.URL.Query().Get("token")
	if token == "" {
		http.Error(w, "Verification token required", http.StatusBadRequest)
		return
	}

	ev, err := api.verificationRegistry.GetByToken(r.Context(), token)
	if err != nil {
		if errors.Is(err, registry.ErrNotFound) || errors.Is(err, registry.ErrFieldRequired) {
			// Not "invalid or expired": a token that expired is handled below
			// with its own message, and saying both here made the client
			// classify every unknown token as expired (#2096).
			http.Error(w, "Invalid verification token", http.StatusBadRequest)
			return
		}
		slog.ErrorContext(r.Context(), "Failed to look up verification token", "error", err)
		http.Error(w, "Internal server error", http.StatusInternalServerError)
		return
	}
	if ev.IsVerified() {
		writeJSON(w, http.StatusOK, alreadyVerifiedResponse())
		return
	}
	if ev.IsExpired() {
		http.Error(w, "Verification token expired. Please request a new one.", http.StatusBadRequest)
		return
	}

	user, err := api.userRegistry.Get(r.Context(), ev.UserID)
	if err != nil {
		if errors.Is(err, registry.ErrNotFound) {
			slog.WarnContext(r.Context(), "Verification token names a missing user", "verification_id", ev.ID, "user_id", ev.UserID)
			http.Error(w, "User not found", http.StatusNotFound)
			return
		}
		// Not the link's fault: answer 500 so the user retries the same link.
		slog.ErrorContext(r.Context(), "Failed to load the user of a verification token", "verification_id", ev.ID, "user_id", ev.UserID, "error", err)
		http.Error(w, "Internal server error", http.StatusInternalServerError)
		return
	}

	// Confirming the address activates only an account that waits for
	// nothing else, and only while the token's address is still the
	// account's. An account an administrator deactivated, or one waiting for
	// approval, keeps its state; the token is still claimed below.
	//
	// Activate the account before claiming the token. Activation is a
	// conditional write that a concurrent verify cannot apply twice, and
	// ordering it first means a crash between the two writes leaves the
	// benign "active user, still-unverified token" (self-heals on retry)
	// instead of the harmful inverse — a verified token guarding a user that
	// can never be activated.
	if user.AwaitsEmailConfirmation() {
		user, err = api.activateOnConfirmation(r, user, ev.Email)
		if err != nil {
			slog.ErrorContext(r.Context(), "Failed to activate user", "user_id", ev.UserID, "error", err)
			http.Error(w, "Failed to verify email", http.StatusInternalServerError)
			return
		}
	}

	// Atomically claim the token. The IsVerified() check above is a non-locking
	// fast path; this is the authoritative gate. Exactly one of N concurrent
	// requests with the same token wins the claim (claimed == true) and runs
	// the one-time first-verification side effects; the losers fall through to
	// the idempotent "already verified" response without duplicating them
	// (#1005). On a registry error we surface 500 so the client can retry — the
	// activation above does not run twice, so the retry re-claims cleanly.
	claimed, err := api.verificationRegistry.MarkVerified(r.Context(), token)
	if err != nil {
		slog.ErrorContext(r.Context(), "Failed to mark verification as used", "verification_id", ev.ID, "error", err)
		http.Error(w, "Failed to verify email", http.StatusInternalServerError)
		return
	}
	if !claimed {
		writeJSON(w, http.StatusOK, alreadyVerifiedResponse())
		return
	}

	api.logAuth(r, "email_verified", &user.ID, true, "")
	slog.InfoContext(r.Context(), "Email verified", "user_id", user.ID, "email", user.Email, "active", user.IsActive)
	if !user.IsActive {
		writeJSON(w, http.StatusOK, VerifyEmailResponse{
			Message: "Email verified successfully. The account is not active; an administrator has to activate it.",
			Status:  EmailVerificationStatusVerifiedInactive,
		})
		return
	}
	api.sendWelcome(r, user)
	writeJSON(w, http.StatusOK, VerifyEmailResponse{
		Message: "Email verified successfully. You can now log in.",
		Status:  EmailVerificationStatusVerified,
	})
}

// activateOnConfirmation activates the account when the stored row still
// awaits only the confirmation of email, and returns the account as it is
// afterwards: an administrator's change that committed first stands.
func (api *RegistrationAPI) activateOnConfirmation(r *http.Request, user *models.User, email string) (*models.User, error) {
	activated, err := api.userRegistry.ActivatePendingEmailVerification(r.Context(), user.ID, email)
	if err != nil {
		return nil, err
	}
	if !activated {
		return api.userRegistry.Get(r.Context(), user.ID)
	}
	updated := *user
	updated.IsActive = true
	updated.PendingEmailVerification = false
	return &updated, nil
}

// handleResendVerification issues a fresh verification token for an account
// that waits only for its email confirmation.
// @Summary Resend verification email
// @Description Issue a new email verification link for an account that waits only for its email confirmation. Always responds with success to prevent email enumeration.
// @Tags registration
// @Accept json
// @Produce json
// @Param data body ResendVerificationRequest true "Email to resend verification to"
// @Success 200 {object} map[string]string "OK"
// @Failure 400 {string} string "Bad Request"
// @Router /resend-verification [post]
func (api *RegistrationAPI) handleResendVerification(w http.ResponseWriter, r *http.Request) {
	var req ResendVerificationRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		http.Error(w, "Invalid request body", http.StatusBadRequest)
		return
	}
	req.Email = strings.ToLower(strings.TrimSpace(req.Email))

	successMsg := "If the email exists and is unverified, a new verification link has been sent."
	user, err := api.userRegistry.GetByEmail(r.Context(), TenantIDFromContext(r.Context()), req.Email)
	if err != nil || user == nil {
		writeJSON(w, http.StatusOK, map[string]string{"message": successMsg})
		return
	}
	if !user.AwaitsEmailConfirmation() {
		// Only an account that waits for nothing but the confirmation gets a
		// link: an active one has nothing to confirm, and confirming the
		// address would not activate a deactivated or approval-pending one.
		// Return the same generic message to prevent email enumeration.
		writeJSON(w, http.StatusOK, map[string]string{"message": successMsg})
		return
	}

	// The link is stored and sent after the answer, so this answer comes after
	// the same lookup as the ones above.
	linkCtx := context.WithoutCancel(r.Context())
	go func() {
		ctx, cancel := context.WithTimeout(linkCtx, detachedAuthEmailTimeout)
		defer cancel()
		api.sendVerification(ctx, user)
	}()
	writeJSON(w, http.StatusOK, map[string]string{"message": successMsg})
}

// sendVerification generates a token, stores it, and delegates sending to the email service.
// Only one verification link stays valid (keepNewestLink); the email goes out when the new link
// is that one. ctx carries the request's tenant.
func (api *RegistrationAPI) sendVerification(ctx context.Context, user *models.User) {
	if api.emailService == nil {
		return
	}

	token, err := models.GenerateVerificationToken()
	if err != nil {
		slog.ErrorContext(ctx, "Failed to generate verification token", "user_id", user.ID, "error", err)
		return
	}
	ev := models.EmailVerification{
		UserID:    user.ID,
		TenantID:  TenantIDFromContext(ctx),
		Email:     user.Email,
		Token:     token,
		ExpiresAt: time.Now().Add(24 * time.Hour),
	}
	created, err := api.verificationRegistry.Create(ctx, ev)
	if err != nil {
		slog.ErrorContext(ctx, "Failed to store verification record", "user_id", user.ID, "error", err)
		return
	}
	if !api.keepNewestLink(ctx, user.ID, created.ID) {
		return
	}

	verificationQuery := url.Values{"token": {token}}
	verificationURL := "/verify-email?" + verificationQuery.Encode()
	if base := api.links.Base(ctx, user.TenantID); base == "" {
		slog.WarnContext(ctx, "Public base URL is not configured; using relative verification URL", "user_id", user.ID)
	} else {
		verificationURL, err = buildPublicURL(base, "/verify-email", verificationQuery)
		if err != nil {
			slog.ErrorContext(ctx, "Failed to build verification URL", "user_id", user.ID, "error", err)
			return
		}
	}

	// The email goes out after the caller returns, when ctx may be canceled
	// already, so it keeps ctx's values (the tenant among them) but not its
	// cancelation.
	emailCtx := context.WithoutCancel(ctx)
	go func() {
		// TODO(Phase 3): revisit timeout value once the real SMTP transport is implemented.
		ctx, cancel := context.WithTimeout(emailCtx, detachedAuthEmailTimeout)
		defer cancel()
		ctx = withRecipientLanguage(ctx, api.emailPrefs, user)
		if err := api.emailService.SendVerificationEmail(ctx, user.Email, user.Name, verificationURL); err != nil {
			slog.ErrorContext(ctx, "Failed to send verification email", "user_id", user.ID, "error", err)
		}
	}()
}

// keepNewestLink deletes the verification links of the user except the one
// that expires last, ties broken by ID, and reports whether that one is
// createdID. It runs after the new link is stored, so when two requests for
// a link overlap, the one that runs last sees both links, and one link stays
// valid whatever the order. A link that lost is not sent. When the links
// cannot be read, the new one is kept and sent, and older ones stay valid.
func (api *RegistrationAPI) keepNewestLink(ctx context.Context, userID, createdID string) bool {
	links, err := api.verificationRegistry.GetByUserID(ctx, userID)
	if err != nil {
		slog.WarnContext(ctx, "Failed to read the verification tokens to replace", "user_id", userID, "error", err)
		return true
	}
	var newest *models.EmailVerification
	for _, link := range links {
		if newest == nil || link.ExpiresAt.After(newest.ExpiresAt) ||
			(link.ExpiresAt.Equal(newest.ExpiresAt) && link.ID > newest.ID) {
			newest = link
		}
	}
	if newest == nil {
		// Another request deleted the new link already.
		return false
	}
	for _, link := range links {
		if link.ID == newest.ID {
			continue
		}
		if err := api.verificationRegistry.Delete(ctx, link.ID); err != nil && !errors.Is(err, registry.ErrNotFound) {
			slog.WarnContext(ctx, "Failed to delete old verification token", "verification_id", link.ID, "user_id", userID, "error", err)
		}
	}
	return newest.ID == createdID
}

func (api *RegistrationAPI) sendWelcome(r *http.Request, user *models.User) {
	if api.emailService == nil || user == nil {
		return
	}

	// Keep the request's values (the request ID among them) but not its
	// cancelation: the welcome must go out after the response is written.
	emailCtx := context.WithoutCancel(r.Context())
	go func() {
		ctx, cancel := context.WithTimeout(emailCtx, detachedAuthEmailTimeout)
		defer cancel()
		ctx = withRecipientLanguage(ctx, api.emailPrefs, user)
		if err := api.emailService.SendWelcomeEmail(ctx, user.Email, user.Name); err != nil {
			slog.ErrorContext(ctx, "Failed to send welcome email", "user_id", user.ID, "error", err)
		}
	}()
}

// logAuth is a nil-safe wrapper around the audit service.
func (api *RegistrationAPI) logAuth(r *http.Request, action string, userID *string, success bool, errMsg string) {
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

// writeJSON writes a JSON response with the given status code.
func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}
