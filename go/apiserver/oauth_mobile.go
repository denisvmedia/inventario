package apiserver

import (
	_ "embed"
	"encoding/json"
	"errors"
	"html/template"
	"log/slog"
	"mime"
	"net/http"
	"net/url"

	"github.com/go-chi/chi/v5"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	oauthsvc "go.5x5.cz/inventario/services/oauth"
)

const (
	mobileStateCookieName = "oauth_mobile_state"
	mobileMaxGrantLength  = 7000
	mobileSignInPurpose   = ""
	mobileLinkPurpose     = "link"
)

//go:embed oauth_mobile_return.html
var mobileReturnPage string

var mobileReturnTemplate = template.Must(template.New("mobile-return").Parse(mobileReturnPage))

type oauthSignInTarget struct {
	redirectAfter string
	mobile        bool
}

type mobileOAuthError struct {
	Error string `json:"error"`
}

func (dst oauthSignInTarget) reject(w http.ResponseWriter, r *http.Request, reason string) {
	if dst.mobile {
		writeJSON(w, http.StatusForbidden, mobileOAuthError{Error: reason})
		return
	}
	http.Redirect(w, r, oauthErrorURL(reason, dst.redirectAfter), http.StatusFound)
}

func (dst oauthSignInTarget) linkRequired(w http.ResponseWriter, r *http.Request, email string, provider models.OAuthProvider) {
	if dst.mobile {
		dst.reject(w, r, "link_required")
		return
	}
	http.Redirect(w, r, oauthLinkRequiredURL(dst.redirectAfter, email, provider), http.StatusFound)
}

// mobileProviderListResponse tells the app which providers it can offer.
// CanLink says that this server links a provider to a signed-in account
// through /auth/oauth/mobile/link.
type mobileProviderListResponse struct {
	Providers []providerListEntry `json:"providers"`
	CanLink   bool                `json:"can_link"`
}

// @Summary List SSO providers available to native apps
// @Tags oauth
// @Produce json
// @Success 200 {object} mobileProviderListResponse
// @Router /auth/oauth/mobile/providers [get]
func (api *OAuthAPI) handleMobileProviders(w http.ResponseWriter, _ *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, http.StatusOK, mobileProviderListResponse{Providers: api.enabledProviders(), CanLink: true})
}

// @Summary Open the SSO provider in an external browser
// @Description If the provider cannot be prepared, the app receives error=provider_unavailable
// @Description through the Open Inventario button or a direct redirect when return=redirect.
// @Tags oauth
// @Param provider path string true "Configured OAuth provider"
// @Param code_challenge query string true "Base64url-encoded S256 challenge"
// @Param state query string true "Random base64url-encoded app state (32 bytes)"
// @Param client query string false "Set to debug to return to the debug app"
// @Param purpose query string false "Set to link to connect the provider to a signed-in account through /auth/oauth/mobile/link" Enums(link)
// @Param return query string false "Set to redirect to return directly to the app. Omit to show the Open Inventario button." Enums(redirect)
// @Success 200 {string} string "Native browser handoff page when the provider is unavailable"
// @Success 302 "Redirect to the provider or, if unavailable and return=redirect, to the fixed app URL"
// @Failure 400 {string} string "Invalid challenge, state, purpose, or return mode"
// @Failure 404 {string} string "Unknown provider"
// @Router /auth/oauth/mobile/{provider}/start [get]
func (api *OAuthAPI) handleMobileStart(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Referrer-Policy", "no-referrer")
	providerName := models.OAuthProvider(chi.URLParam(r, "provider"))
	provider, ok := api.lookupProvider(providerName)
	if !ok {
		http.Error(w, "Unknown OAuth provider", http.StatusNotFound)
		return
	}
	query, err := url.ParseQuery(r.URL.RawQuery)
	mode, specified := query["return"]
	if err != nil || (specified && (len(mode) != 1 || mode[0] != "redirect")) {
		http.Error(w, "Invalid native sign-in request", http.StatusBadRequest)
		return
	}
	st := oauthsvc.MobileState{
		Provider:  string(providerName),
		Tenant:    TenantIDFromContext(r.Context()),
		Challenge: query.Get("code_challenge"),
		AppState:  query.Get("state"),
		Debug:     query.Get("client") == "debug",
		Purpose:   query.Get("purpose"),
		Redirect:  specified,
	}
	if (st.Purpose != mobileSignInPurpose && st.Purpose != mobileLinkPurpose) || st.Tenant == "" || !oauthsvc.ValidMobileProof(st.Challenge) || !oauthsvc.ValidMobileProof(st.AppState) {
		http.Error(w, "Invalid native sign-in request", http.StatusBadRequest)
		return
	}
	if preparer, ok := provider.(oauthsvc.Preparer); ok {
		if err := preparer.Prepare(r.Context()); err != nil {
			slog.WarnContext(r.Context(), "Mobile OAuth provider unavailable", "provider", providerName, "error", err)
			writeMobileReturn(w, r, st, "", "provider_unavailable")
			return
		}
	}
	sealed, err := api.state.SealMobileState(st)
	if err != nil {
		http.Error(w, "Failed to start sign-in", http.StatusInternalServerError)
		return
	}
	writeOAuthStateCookie(w, r, mobileStateCookieName, sealed)
	// #nosec G710 -- the endpoint comes from the operator-configured provider.
	http.Redirect(w, r, provider.AuthCodeURL(sealed, st.Challenge), http.StatusFound)
}

func (api *OAuthAPI) handleMobileCallback(w http.ResponseWriter, r *http.Request, provider models.OAuthProvider, rawState string) {
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Referrer-Policy", "no-referrer")
	cookie, err := r.Cookie(mobileStateCookieName)
	if err != nil || cookie.Value != rawState {
		http.Error(w, "Sign-in request expired. Return to Inventario and try again.", http.StatusBadRequest)
		return
	}
	clearOAuthStateCookie(w, r, mobileStateCookieName)
	st, err := api.state.OpenMobileState(rawState)
	if err != nil || st.Provider != string(provider) || st.Tenant != TenantIDFromContext(r.Context()) {
		http.Error(w, "Sign-in request expired. Return to Inventario and try again.", http.StatusBadRequest)
		return
	}

	query := r.URL.Query()
	if code := query.Get("error"); code != "" {
		reason := "provider_unavailable"
		if code == "access_denied" {
			reason = "canceled"
		}
		writeMobileReturn(w, r, st, "", reason)
		return
	}
	code := query.Get("code")
	if code == "" || len(code) > 4096 {
		writeMobileReturn(w, r, st, "", "provider_unavailable")
		return
	}
	grant, err := api.state.SealMobileGrant(st, code, api.registry)
	if err != nil {
		slog.ErrorContext(r.Context(), "Could not make the grant of a native sign-in", "provider", provider, "error", err)
		http.Error(w, "Failed to complete sign-in", http.StatusInternalServerError)
		return
	}
	if len(grant) > mobileMaxGrantLength {
		writeMobileReturn(w, r, st, "", "provider_unavailable")
		return
	}
	writeMobileReturn(w, r, st, grant, "")
}

type mobileReturnPageData struct {
	Language, Title, Body, Action string
	Link                          template.URL
}

func mobileReturnURL(state oauthsvc.MobileState, grant, reason string) string {
	scheme := "uk.vojt.denis.inventario"
	if state.Debug {
		scheme += ".debug"
	}
	link := scheme + ":/oauth2redirect?state=" + url.QueryEscape(state.AppState)
	if grant != "" {
		return link + "&grant=" + url.QueryEscape(grant)
	}
	return link + "&error=" + url.QueryEscape(reason)
}

func writeMobileReturn(w http.ResponseWriter, r *http.Request, state oauthsvc.MobileState, grant, reason string) {
	link := mobileReturnURL(state, grant, reason)
	if state.Redirect {
		w.Header().Set("Location", link)
		w.WriteHeader(http.StatusFound)
		return
	}
	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	// The pre-rendered page is self-contained and cannot load external resources.
	w.Header().Set("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
	// #nosec G203 -- mobileReturnURL fixes the custom scheme and path and escapes each query value.
	page := mobileReturnPageData{Link: template.URL(link)}
	switch uiLanguageFromAcceptLanguage(r.Header.Get("Accept-Language")) {
	case "cs":
		page.Language, page.Title = "cs", "Návrat do Inventaria"
		page.Body, page.Action = "Dokončete přihlášení v aplikaci Inventario.", "Otevřít Inventario"
		if state.Purpose == mobileLinkPurpose {
			page.Body = "Dokončete propojení účtu v aplikaci Inventario."
		}
	case "ru":
		page.Language, page.Title = "ru", "Вернуться в Inventario"
		page.Body, page.Action = "Продолжите в приложении Inventario, чтобы завершить вход.", "Открыть Inventario"
		if state.Purpose == mobileLinkPurpose {
			page.Body = "Продолжите в приложении Inventario, чтобы связать аккаунт."
		}
	default:
		page.Language, page.Title = "en", "Return to Inventario"
		page.Body, page.Action = "Continue in the Inventario app to finish signing in.", "Open Inventario"
		if state.Purpose == mobileLinkPurpose {
			page.Body = "Continue in the Inventario app to connect the account."
		}
	}
	if err := mobileReturnTemplate.Execute(w, page); err != nil {
		slog.ErrorContext(r.Context(), "Could not write mobile sign-in return page", "error", err)
	}
}

type mobileOAuthExchange struct {
	Grant    string `json:"grant"`
	Verifier string `json:"code_verifier"`
}

// @Summary Finish native SSO sign-in
// @Description Redeems the browser handoff with the original S256 verifier. Returns a session or an Inventario MFA challenge.
// @Tags oauth
// @Accept json
// @Produce json
// @Param request body mobileOAuthExchange true "Browser handoff and original verifier"
// @Success 200 {object} LoginResponse
// @Failure 400 {object} mobileOAuthError "Invalid request"
// @Failure 401 {object} mobileOAuthError "Invalid, used, or expired grant"
// @Failure 403 {object} mobileOAuthError "Sign-in not permitted"
// @Failure 415 {object} mobileOAuthError "Expected application/json"
// @Router /auth/oauth/mobile/exchange [post]
func (api *OAuthAPI) handleMobileExchange(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	req, ok := api.decodeMobileExchange(w, r)
	if !ok {
		return
	}
	providerName, profile, ok := api.redeemMobileGrant(r, req, mobileSignInPurpose)
	if !ok {
		writeJSON(w, http.StatusUnauthorized, mobileOAuthError{Error: "invalid_grant"})
		return
	}
	api.completeSignInFlow(w, r, providerName, profile, oauthSignInTarget{mobile: true},
		TenantIDFromContext(r.Context()), loginMethodFor(providerName))
}

// decodeMobileExchange reads a grant and its verifier from a JSON request of a
// native client. It returns false after writing the refusal.
func (api *OAuthAPI) decodeMobileExchange(w http.ResponseWriter, r *http.Request) (mobileOAuthExchange, bool) {
	var req mobileOAuthExchange
	if r.Header.Get("Sec-Fetch-Site") == "cross-site" {
		writeJSON(w, http.StatusForbidden, mobileOAuthError{Error: "invalid_request"})
		return req, false
	}
	mediaType, _, err := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if err != nil || mediaType != "application/json" {
		writeJSON(w, http.StatusUnsupportedMediaType, mobileOAuthError{Error: "invalid_request"})
		return req, false
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8192)).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, mobileOAuthError{Error: "invalid_request"})
		return req, false
	}
	return req, true
}

// redeemMobileGrant opens a grant and trades its provider code for the profile.
// It refuses a grant that was started for another purpose.
func (api *OAuthAPI) redeemMobileGrant(
	r *http.Request, req mobileOAuthExchange, purpose string,
) (provider models.OAuthProvider, profile oauthsvc.Profile, ok bool) {
	if api.state == nil {
		return "", oauthsvc.Profile{}, false
	}
	st, code, err := api.state.OpenMobileGrant(req.Grant, req.Verifier, api.registry)
	if err != nil || st.Purpose != purpose || st.Tenant == "" || st.Tenant != TenantIDFromContext(r.Context()) {
		return "", oauthsvc.Profile{}, false
	}
	provider = models.OAuthProvider(st.Provider)
	configured, found := api.lookupProvider(provider)
	if !found {
		return "", oauthsvc.Profile{}, false
	}
	profile, err = configured.Exchange(r.Context(), code, req.Verifier)
	if err != nil {
		// Provider responses can contain credential material. Keep them out of logs.
		slog.InfoContext(r.Context(), "Mobile OAuth code exchange rejected", "provider", provider, "purpose", purpose)
		return "", oauthsvc.Profile{}, false
	}
	return provider, profile, true
}

// handleMobileLink connects a provider to the account that is signed in in the
// app. A linked provider opens the account long after the access token has
// expired, so the request has to prove the whole session: the access token and
// the refresh cookie of the same user. An operator who acts as the user is
// refused.
// @Summary Connect an SSO provider to the signed-in account from a native app
// @Description Redeems a browser handoff that was started with purpose=link. The request carries the access token and the refresh cookie of the same session. The provider's email address does not have to match the account's.
// @Tags oauth
// @Accept json
// @Produce json
// @Param request body mobileOAuthExchange true "Browser handoff and original verifier"
// @Success 200 {object} linkedIdentityEntry
// @Failure 400 {object} mobileOAuthError "Invalid request, or an invalid, used, or expired grant"
// @Failure 401 {object} mobileOAuthError "No access token, or session_required: the refresh cookie is missing, expired, or revoked"
// @Failure 403 {object} mobileOAuthError "The session cannot connect a provider"
// @Failure 409 {object} mobileOAuthError "already_linked: the provider account is connected to another user. second_account: the user has another account of this provider"
// @Failure 415 {object} mobileOAuthError "Expected application/json"
// @Router /auth/oauth/mobile/link [post]
func (api *OAuthAPI) handleMobileLink(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	user := appctx.UserFromContext(r.Context())
	if user == nil {
		http.Error(w, "Authentication required", http.StatusUnauthorized)
		return
	}
	if isImpersonatedRequest(r.Context()) || refreshCookieIsImpersonation(r) {
		writeJSON(w, http.StatusForbidden, mobileOAuthError{Error: "impersonation"})
		return
	}
	owner, err := api.auth.userFromRefreshCookie(r)
	if err != nil {
		// 401 makes the app renew its session and repeat the call, or ask for a
		// new sign-in when the session has ended. The grant is still unused.
		slog.InfoContext(r.Context(), "Mobile OAuth link refused without a valid refresh cookie", "user_id", user.ID, "error", err)
		writeJSON(w, http.StatusUnauthorized, mobileOAuthError{Error: "session_required"})
		return
	}
	if owner.ID != user.ID {
		slog.WarnContext(r.Context(), "Mobile OAuth link refused with another user's refresh cookie", "user_id", user.ID, "cookie_user_id", owner.ID)
		writeJSON(w, http.StatusForbidden, mobileOAuthError{Error: "session_required"})
		return
	}
	req, ok := api.decodeMobileExchange(w, r)
	if !ok {
		return
	}
	providerName, profile, ok := api.redeemMobileGrant(r, req, mobileLinkPurpose)
	if !ok {
		writeJSON(w, http.StatusBadRequest, mobileOAuthError{Error: "invalid_grant"})
		return
	}
	identity, err := api.attachIdentity(r, providerName, profile, user.ID, TenantIDFromContext(r.Context()), loginMethodFor(providerName))
	switch {
	case errors.Is(err, errLinkUserUnavailable), errors.Is(err, errLinkTenantMismatch):
		writeJSON(w, http.StatusForbidden, mobileOAuthError{Error: "account_unavailable"})
	case errors.Is(err, errLinkTaken):
		writeJSON(w, http.StatusConflict, mobileOAuthError{Error: "already_linked"})
	case errors.Is(err, errLinkSecondAccount):
		writeJSON(w, http.StatusConflict, mobileOAuthError{Error: "second_account"})
	case err != nil:
		writeJSON(w, http.StatusInternalServerError, mobileOAuthError{Error: "server_error"})
	default:
		writeJSON(w, http.StatusOK, linkedIdentityEntry{
			Provider: string(identity.Provider), Email: identity.Email, LinkedAt: identity.LinkedAt,
		})
	}
}
