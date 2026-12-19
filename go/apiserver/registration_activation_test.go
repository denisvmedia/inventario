package apiserver_test

import (
	"context"
	"net/http"
	"net/http/httptest"
	"net/url"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/internal/checkers"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services"
)

// The tests in this file drive the whole server: registration, the email
// confirmation, the back-office approval and sign-in, so the account states
// they check are the ones a real request sequence produces.

const activationTestPassword = "Lantern-Pebble-42"

// welcomeRecorder records the welcome and verification emails the server
// sends.
type welcomeRecorder struct {
	// Embedded so the emails these tests do not watch need no method here.
	services.StubEmailService
	welcome      chan string
	verification chan string
}

func (m *welcomeRecorder) SendWelcomeEmail(_ context.Context, to, _ string) error {
	m.welcome <- to
	return nil
}

func (m *welcomeRecorder) SendVerificationEmail(_ context.Context, to, _, _ string) error {
	m.verification <- to
	return nil
}

// activationEnv is a full API server whose tenant registers in the given mode.
type activationEnv struct {
	adminTestEnv
	emails *welcomeRecorder
}

func newActivationEnv(c *qt.C, mode models.RegistrationMode) activationEnv {
	c.Helper()
	ctx := context.Background()
	params, tenantUser, _ := newParams()
	// Registration and resend share a per-IP limit of a few requests an
	// hour; every request here comes from the same test address.
	params.AuthRateLimiter = services.NoOpAuthRateLimiter{}
	emails := &welcomeRecorder{welcome: make(chan string, 4), verification: make(chan string, 4)}
	params.EmailService = emails
	tenant := must.Must(params.FactorySet.TenantRegistry.Get(ctx, tenantUser.TenantID))
	tenant.RegistrationMode = mode
	must.Must(params.FactorySet.TenantRegistry.Update(ctx, *tenant))
	admin, token := WithBackofficeAdmin(c.TB.(*testing.T), params)
	return activationEnv{
		adminTestEnv: adminTestEnv{
			params:     params,
			handler:    apiserver.APIServer(params, &mockRestoreWorker{}),
			admin:      admin,
			adminToken: token,
			tenantID:   tenantUser.TenantID,
		},
		emails: emails,
	}
}

func (e activationEnv) post(c *qt.C, path string, body any) *httptest.ResponseRecorder {
	c.Helper()
	return doAdminJSONRequest(c.TB.(*testing.T), e.handler, http.MethodPost, path, "", body)
}

// register signs up through POST /register and returns the stored account,
// once the verification email an account waiting for its confirmation gets
// has gone out.
func (e activationEnv) register(c *qt.C, email string) *models.User {
	c.Helper()
	rr := e.post(c, "/api/v1/register", map[string]string{
		"email": email, "name": "New User", "password": activationTestPassword,
	})
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
	user := e.user(c, email)
	if user.PendingEmailVerification {
		select {
		case <-e.emails.verification:
		case <-time.After(5 * time.Second):
			c.Fatal("no verification email after the registration")
		}
	}
	return user
}

func (e activationEnv) user(c *qt.C, email string) *models.User {
	c.Helper()
	return must.Must(e.params.FactorySet.UserRegistry.GetByEmail(context.Background(), e.tenantID, email))
}

// resend asks for a new verification link, checks that the answer is the
// one an unknown address gets, and returns the account's tokens afterwards.
// The link is stored after the answer and before its email, so the tokens
// are read once the email went out. An account that does not wait for its
// confirmation gets no link; for it the tokens are read after a short wait,
// in which a link sent by mistake would show.
func (e activationEnv) resend(c *qt.C, email string) []*models.EmailVerification {
	c.Helper()
	expectLink := e.user(c, email).AwaitsEmailConfirmation()
	unknown := e.post(c, "/api/v1/resend-verification", map[string]string{"email": "nobody@example.com"})
	rr := e.post(c, "/api/v1/resend-verification", map[string]string{"email": email})
	c.Assert(rr.Code, qt.Equals, unknown.Code)
	c.Assert(rr.Body.String(), qt.Equals, unknown.Body.String())
	wait := 300 * time.Millisecond
	if expectLink {
		wait = 5 * time.Second
	}
	select {
	case <-e.emails.verification:
	case <-time.After(wait):
		if expectLink {
			c.Fatal("no verification email after the resend")
		}
	}
	return must.Must(e.params.FactorySet.EmailVerificationRegistry.GetByUserID(context.Background(), e.user(c, email).ID))
}

// issueLink stores a valid verification token for the account, the way a
// link sent before the account's state changed would still be in its inbox.
func (e activationEnv) issueLink(c *qt.C, user *models.User) string {
	c.Helper()
	ev := must.Must(e.params.FactorySet.EmailVerificationRegistry.Create(context.Background(), models.EmailVerification{
		UserID:    user.ID,
		TenantID:  user.TenantID,
		Email:     user.Email,
		Token:     "link-for-" + user.ID,
		ExpiresAt: time.Now().Add(time.Hour),
	}))
	return ev.Token
}

func (e activationEnv) verify(c *qt.C, token string) *httptest.ResponseRecorder {
	c.Helper()
	req := httptest.NewRequest(http.MethodGet, "/api/v1/verify-email?"+url.Values{"token": {token}}.Encode(), nil)
	rr := httptest.NewRecorder()
	e.handler.ServeHTTP(rr, req)
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
	return rr
}

func (e activationEnv) login(c *qt.C, email string) int {
	c.Helper()
	return postLogin(c.TB.(*testing.T), e.handler, map[string]any{"email": email, "password": activationTestPassword}).Code
}

func (e activationEnv) adminAction(c *qt.C, user *models.User, action string, body map[string]any) {
	c.Helper()
	rr := doAdminJSONRequest(c.TB.(*testing.T), e.handler, http.MethodPost,
		"/api/v1/admin/users/"+user.ID+"/"+action, e.adminToken, body)
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
}

// assertNoWelcome fails when a welcome email goes out within a short window.
func (e activationEnv) assertNoWelcome(c *qt.C) {
	c.Helper()
	select {
	case to := <-e.emails.welcome:
		c.Fatalf("a welcome email went to %s", to)
	case <-time.After(300 * time.Millisecond):
	}
}

func TestEmailVerification_OpenModeRegistrationActivatesTheAccount(t *testing.T) {
	c := qt.New(t)
	env := newActivationEnv(c, models.RegistrationModeOpen)

	user := env.register(c, "open@example.com")
	c.Assert(user.IsActive, qt.IsFalse)
	c.Assert(user.PendingEmailVerification, qt.IsTrue)

	tokens := env.resend(c, user.Email)
	c.Assert(tokens, qt.HasLen, 1)

	rr := env.verify(c, tokens[0].Token)
	c.Assert(rr.Body.Bytes(), checkers.JSONPathEquals("$.status"), string(apiserver.EmailVerificationStatusVerified))

	got := env.user(c, user.Email)
	c.Assert(got.IsActive, qt.IsTrue)
	c.Assert(got.PendingEmailVerification, qt.IsFalse)
	c.Assert(env.login(c, user.Email), qt.Equals, http.StatusOK)
}

// Approval mode: confirming the address does not activate the account; the
// administrator's approval does.
func TestEmailVerification_ApprovalPendingAccountStaysInactiveUntilApproved(t *testing.T) {
	c := qt.New(t)
	env := newActivationEnv(c, models.RegistrationModeApproval)

	user := env.register(c, "approval@example.com")
	c.Assert(user.IsActive, qt.IsFalse)
	c.Assert(user.PendingEmailVerification, qt.IsFalse)

	c.Assert(env.resend(c, user.Email), qt.HasLen, 0)

	rr := env.verify(c, env.issueLink(c, user))
	c.Assert(rr.Body.Bytes(), checkers.JSONPathEquals("$.status"), string(apiserver.EmailVerificationStatusVerifiedInactive))
	c.Assert(env.user(c, user.Email).IsActive, qt.IsFalse)
	c.Assert(env.login(c, user.Email), qt.Equals, http.StatusForbidden)
	env.assertNoWelcome(c)

	env.adminAction(c, user, "unblock", unblockBody("approved"))
	c.Assert(env.user(c, user.Email).IsActive, qt.IsTrue)
	c.Assert(env.login(c, user.Email), qt.Equals, http.StatusOK)
}

func TestEmailVerification_DeactivatedAccountStaysInactive(t *testing.T) {
	c := qt.New(t)
	env := newActivationEnv(c, models.RegistrationModeOpen)
	user := createTestUserDirect(c, env.params, env.tenantID, "deactivated@example.com", true, false)
	env.adminAction(c, user, "block", blockBody("policy violation", false))
	token := env.issueLink(c, user)

	tokens := env.resend(c, user.Email)
	c.Assert(tokens, qt.HasLen, 1)
	c.Assert(tokens[0].Token, qt.Equals, token, qt.Commentf("the resend must not issue a new link"))

	rr := env.verify(c, token)
	c.Assert(rr.Body.Bytes(), checkers.JSONPathEquals("$.status"), string(apiserver.EmailVerificationStatusVerifiedInactive))
	c.Assert(env.user(c, user.Email).IsActive, qt.IsFalse)
	c.Assert(env.login(c, user.Email), qt.Equals, http.StatusForbidden)
	env.assertNoWelcome(c)
}

// An account blocked while it still waits for its email confirmation stays
// blocked when the link from the registration email is opened afterwards.
func TestEmailVerification_AccountBlockedBeforeConfirmationStaysInactive(t *testing.T) {
	c := qt.New(t)
	env := newActivationEnv(c, models.RegistrationModeOpen)
	user := env.register(c, "blocked-early@example.com")
	registrationLinks := must.Must(env.params.FactorySet.EmailVerificationRegistry.GetByUserID(context.Background(), user.ID))
	c.Assert(registrationLinks, qt.HasLen, 1)

	env.adminAction(c, user, "block", blockBody("spam sign-up", false))
	c.Assert(env.user(c, user.Email).PendingEmailVerification, qt.IsFalse)

	tokens := env.resend(c, user.Email)
	c.Assert(tokens, qt.HasLen, 1)
	c.Assert(tokens[0].Token, qt.Equals, registrationLinks[0].Token, qt.Commentf("the resend must not issue a new link"))

	rr := env.verify(c, registrationLinks[0].Token)
	c.Assert(rr.Body.Bytes(), checkers.JSONPathEquals("$.status"), string(apiserver.EmailVerificationStatusVerifiedInactive))
	c.Assert(env.user(c, user.Email).IsActive, qt.IsFalse)
	c.Assert(env.login(c, user.Email), qt.Equals, http.StatusForbidden)
	env.assertNoWelcome(c)
}

// An administrator who activates an account that waits for its email
// confirmation ends the wait: a later block is not undone by the link.
func TestEmailVerification_UnblockEndsTheWaitForConfirmation(t *testing.T) {
	c := qt.New(t)
	env := newActivationEnv(c, models.RegistrationModeOpen)
	user := env.register(c, "approved-early@example.com")

	env.adminAction(c, user, "unblock", unblockBody("known person"))

	got := env.user(c, user.Email)
	c.Assert(got.IsActive, qt.IsTrue)
	c.Assert(got.PendingEmailVerification, qt.IsFalse)
}

// A link sent to an address the account no longer has confirms nothing about
// the current one, so it does not activate the account.
func TestEmailVerification_LinkForAPreviousAddressDoesNotActivate(t *testing.T) {
	c := qt.New(t)
	env := newActivationEnv(c, models.RegistrationModeOpen)
	user := env.register(c, "first-address@example.com")
	registrationLinks := must.Must(env.params.FactorySet.EmailVerificationRegistry.GetByUserID(context.Background(), user.ID))
	c.Assert(registrationLinks, qt.HasLen, 1)
	user.Email = "second-address@example.com"
	must.Must(env.params.FactorySet.UserRegistry.Update(context.Background(), *user))

	rr := env.verify(c, registrationLinks[0].Token)
	c.Assert(rr.Body.Bytes(), checkers.JSONPathEquals("$.status"), string(apiserver.EmailVerificationStatusVerifiedInactive))
	got := env.user(c, user.Email)
	c.Assert(got.IsActive, qt.IsFalse)
	c.Assert(got.PendingEmailVerification, qt.IsTrue)
}
