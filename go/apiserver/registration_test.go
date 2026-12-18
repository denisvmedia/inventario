package apiserver_test

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-chi/chi/v5"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/internal/checkers"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
)

// duplicateEmailUserRegistry simulates the race where the duplicate-check in
// handleRegister passes (no row found) but the subsequent Create() loses a
// concurrent insert and surfaces ErrEmailAlreadyExists. The handler must
// translate that into the same anti-enumeration 200 response.
type duplicateEmailUserRegistry struct {
	*registrationUserRegistry
}

func (d *duplicateEmailUserRegistry) Create(_ context.Context, _ models.User) (*models.User, error) {
	return nil, registry.ErrEmailAlreadyExists
}

// postResendVerification posts a JSON body to /resend-verification. It mirrors
// postRegister in registration_invite_test.go so the tests below stay short.
func postResendVerification(c *qt.C, r chi.Router, payload map[string]string) *httptest.ResponseRecorder {
	body, err := json.Marshal(payload)
	c.Assert(err, qt.IsNil)
	req := httptest.NewRequest(http.MethodPost, "/resend-verification", bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()
	r.ServeHTTP(w, req)
	return w
}

// assertNoVerificationEmail fails the test if SendVerificationEmail is invoked
// at any point during the grace window. It polls the atomic counter and the
// channel throughout the window rather than checking once at the end, so a
// goroutine scheduled late on a slow CI worker cannot slip past a single
// end-of-window check while still being incorrectly spawned. The 500ms budget
// matches the cancellation-path tests' window so this helper does not flake on
// the same workers those tests already pass on.
func assertNoVerificationEmail(t *testing.T, emailSvc *blockingEmailService) {
	t.Helper()
	const (
		window   = 500 * time.Millisecond
		pollStep = 20 * time.Millisecond
	)
	deadline := time.Now().Add(window)
	for time.Now().Before(deadline) {
		select {
		case <-emailSvc.verificationCh:
			t.Fatal("expected no verification email, but one was dispatched")
		case <-time.After(pollStep):
		}
		if got := emailSvc.verificationCalls.Load(); got != 0 {
			t.Fatalf("expected no verification email, but SendVerificationEmail was invoked %d time(s)", got)
		}
	}
}

// newVerifyRequest builds a GET request for /verify-email with the given token
// in the query string. Pass an empty string to omit the token entirely (which
// is the "missing token" scenario).
func newVerifyRequest(token string) *http.Request {
	target := "/verify-email"
	if token != "" {
		target += "?token=" + token
	}
	return httptest.NewRequest(http.MethodGet, target, nil)
}

// registerStatus decodes the status of a successful POST /register.
func registerStatus(c *qt.C, w *httptest.ResponseRecorder) apiserver.RegistrationStatus {
	var body apiserver.RegisterResponse
	c.Assert(json.Unmarshal(w.Body.Bytes(), &body), qt.IsNil)
	c.Assert(body.Message, qt.Not(qt.Equals), "")
	return body.Status
}

// verifyStatus decodes the status of a successful GET /verify-email.
func verifyStatus(c *qt.C, w *httptest.ResponseRecorder) apiserver.EmailVerificationStatus {
	var body apiserver.VerifyEmailResponse
	c.Assert(json.Unmarshal(w.Body.Bytes(), &body), qt.IsNil)
	c.Assert(body.Message, qt.Not(qt.Equals), "")
	return body.Status
}

// ---- handleRegister --------------------------------------------------------

func TestHandleRegister_InvalidJSONBodyReturns400(t *testing.T) {
	c := qt.New(t)
	userReg := &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	req := httptest.NewRequest(http.MethodPost, "/register", strings.NewReader("not-json"))
	req.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()
	r.ServeHTTP(w, req)

	c.Assert(w.Code, qt.Equals, http.StatusBadRequest)
	c.Assert(userReg.users, qt.HasLen, 0)
}

func TestHandleRegister_MissingRequiredFieldsReturns400(t *testing.T) {
	cases := []struct {
		name    string
		payload map[string]string
	}{
		{name: "missing email", payload: map[string]string{"name": "Someone", "password": "Lantern-Pebble-42"}},
		{name: "missing password", payload: map[string]string{"email": "x@example.com", "name": "Someone"}},
		{name: "missing name", payload: map[string]string{"email": "x@example.com", "password": "Lantern-Pebble-42"}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			userReg := &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}
			r := newRegistrationRouter(apiserver.RegistrationParams{
				UserRegistry:         userReg,
				VerificationRegistry: memory.NewEmailVerificationRegistry(),
				RateLimiter:          services.NewInMemoryAuthRateLimiter(),
			}, models.RegistrationModeOpen)

			w := postRegister(c, r, tc.payload)
			c.Assert(w.Code, qt.Equals, http.StatusBadRequest)
			c.Assert(userReg.users, qt.HasLen, 0)
		})
	}
}

func TestHandleRegister_WeakPasswordReturns400(t *testing.T) {
	c := qt.New(t)
	userReg := &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	w := postRegister(c, r, map[string]string{
		"email":    "weak@example.com",
		"name":     "Weak",
		"password": "weak", // under 8 characters
	})
	c.Assert(w.Code, qt.Equals, http.StatusBadRequest)
	c.Assert(userReg.users, qt.HasLen, 0)
}

func TestHandleRegister_DuplicateEmailReturns200WithoutSideEffects(t *testing.T) {
	c := qt.New(t)
	existing := &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "existing-user"},
			TenantID: testTenantID,
		},
		Email:    "dupe@example.com",
		Name:     "Existing",
		IsActive: true,
	}
	c.Assert(existing.SetPassword("Lantern-Pebble-43"), qt.IsNil)
	before := *existing
	userReg := &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{existing.ID: existing}}}
	emailSvc := &blockingEmailService{verificationCh: make(chan asyncEmailObservation, 1)}
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		EmailService:         emailSvc,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	w := postRegister(c, r, map[string]string{
		"email":    existing.Email,
		"name":     "Someone Else",
		"password": "Lantern-Pebble-42",
	})

	c.Assert(w.Code, qt.Equals, http.StatusOK)
	// Anti-enumeration: even for a duplicate, the response is the open-mode
	// "check your email to verify" message — same wording an attacker would
	// see for a fresh registration.
	c.Assert(w.Body.String(), qt.Contains, "check your email")
	c.Assert(registerStatus(c, w), qt.Equals, apiserver.RegistrationStatusVerificationRequired)

	// Only the pre-existing user remains, unchanged: the password hashed for
	// the duplicate is discarded, not stored on the existing account.
	c.Assert(userReg.users, qt.HasLen, 1)
	c.Assert(userReg.users[existing.ID], qt.DeepEquals, &before)

	// And no verification email may fire for a duplicate. Polled across the
	// grace window so a late-scheduled goroutine cannot slip past a single
	// end-of-window check.
	assertNoVerificationEmail(t, emailSvc)
}

func TestHandleRegister_CreateRaceErrEmailAlreadyExistsReturns200(t *testing.T) {
	c := qt.New(t)
	base := &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}
	userReg := &duplicateEmailUserRegistry{registrationUserRegistry: base}
	emailSvc := &blockingEmailService{verificationCh: make(chan asyncEmailObservation, 1)}
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		EmailService:         emailSvc,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	w := postRegister(c, r, map[string]string{
		"email":    "race@example.com",
		"name":     "Race",
		"password": "Lantern-Pebble-42",
	})

	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(w.Body.String(), qt.Contains, "check your email")
	c.Assert(registerStatus(c, w), qt.Equals, apiserver.RegistrationStatusVerificationRequired)
	c.Assert(base.users, qt.HasLen, 0,
		qt.Commentf("Create returned ErrEmailAlreadyExists, so no user must be persisted"))

	// No verification email when the create-side race is detected.
	assertNoVerificationEmail(t, emailSvc)
}

// registrationVariants are the states an email can be in when someone
// registers it: no account yet, an active account, an account that is not
// active (its email is unverified or it awaits approval), and no account at
// the lookup but one by the time of the insert (the create race). A caller
// must not be able to tell them apart.
func registrationVariants(email string) []struct {
	name    string
	userReg func() registry.UserRegistry
} {
	existingAccount := func(active bool) registry.UserRegistry {
		existing := &models.User{
			TenantAwareEntityID: models.TenantAwareEntityID{
				EntityID: models.EntityID{ID: "existing-user"},
				TenantID: testTenantID,
			},
			Email:        email,
			PasswordHash: "existing-password-hash",
			Name:         "Existing",
			IsActive:     active,
		}
		return &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{existing.ID: existing}}}
	}
	return []struct {
		name    string
		userReg func() registry.UserRegistry
	}{
		{name: "fresh", userReg: func() registry.UserRegistry {
			return &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}
		}},
		{name: "active account", userReg: func() registry.UserRegistry { return existingAccount(true) }},
		{name: "inactive account", userReg: func() registry.UserRegistry { return existingAccount(false) }},
		{name: "create race", userReg: func() registry.UserRegistry {
			return &duplicateEmailUserRegistry{registrationUserRegistry: &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}}
		}},
	}
}

// TestHandleRegister_AnswerDoesNotRevealExistingAccount pins the promise of
// RegisterResponse: within one mode, every registration variant gets the
// same status, a byte-identical body and the same headers, and pays the same
// hashing work, so neither the answer nor a skipped password hash tells
// whether the email has an account. It also pins that a valid invite decides
// the status before the registration mode does.
func TestHandleRegister_AnswerDoesNotRevealExistingAccount(t *testing.T) {
	const email = "someone@example.com"
	modes := []struct {
		name   string
		mode   models.RegistrationMode
		invite bool
		want   apiserver.RegistrationStatus
	}{
		{name: "open", mode: models.RegistrationModeOpen, want: apiserver.RegistrationStatusVerificationRequired},
		{name: "approval", mode: models.RegistrationModeApproval, want: apiserver.RegistrationStatusApprovalRequired},
		{name: "closed with invite", mode: models.RegistrationModeClosed, invite: true, want: apiserver.RegistrationStatusActive},
		{name: "approval with invite", mode: models.RegistrationModeApproval, invite: true, want: apiserver.RegistrationStatusActive},
		{name: "open with invite", mode: models.RegistrationModeOpen, invite: true, want: apiserver.RegistrationStatusActive},
	}
	variants := registrationVariants(email)

	for _, m := range modes {
		t.Run(m.name, func(t *testing.T) {
			c := qt.New(t)
			bodies := make(map[string]string, len(variants))
			headers := make(map[string]http.Header, len(variants))
			for _, v := range variants {
				f := newInviteFixture(c)
				r := newRegistrationRouterWithInvites(apiserver.RegistrationParams{
					UserRegistry:         v.userReg(),
					VerificationRegistry: memory.NewEmailVerificationRegistry(),
					EmailService:         &blockingEmailService{},
					GroupService:         f.groupService,
					RateLimiter:          services.NewInMemoryAuthRateLimiter(),
				}, m.mode)
				payload := map[string]string{
					"email":    email,
					"name":     "Someone",
					"password": "Lantern-Pebble-42",
				}
				if m.invite {
					payload["invite_token"] = f.mintInvite(c)
				}

				before := models.BcryptRunsForTesting()
				w := postRegister(c, r, payload)

				c.Assert(models.BcryptRunsForTesting()-before, qt.Equals, int64(1),
					qt.Commentf("%s: every variant hashes the submitted password exactly once", v.name))
				c.Assert(w.Code, qt.Equals, http.StatusOK, qt.Commentf("%s: %s", v.name, w.Body.String()))
				c.Assert(registerStatus(c, w), qt.Equals, m.want, qt.Commentf(v.name))
				bodies[v.name] = w.Body.String()
				// X-Ratelimit-Reset is a Unix time in seconds, so two requests can
				// fall on either side of a second boundary; the other headers must
				// match exactly.
				h := w.Header().Clone()
				c.Assert(h.Get("X-Ratelimit-Reset"), qt.Not(qt.Equals), "", qt.Commentf(v.name))
				h.Del("X-Ratelimit-Reset")
				headers[v.name] = h
			}
			for _, v := range variants[1:] {
				c.Assert(bodies[v.name], qt.Equals, bodies[variants[0].name],
					qt.Commentf("the %s body differs from the %s body", v.name, variants[0].name))
				c.Assert(headers[v.name], qt.DeepEquals, headers[variants[0].name],
					qt.Commentf("the %s headers differ from the %s headers", v.name, variants[0].name))
			}
		})
	}
}

// accountSnapshot copies the account registered under email, or returns nil
// when there is none, so a later snapshot can show whether it changed.
func accountSnapshot(c *qt.C, userReg registry.UserRegistry, email string) *models.User {
	user, err := userReg.GetByEmail(context.Background(), testTenantID, email)
	if errors.Is(err, registry.ErrNotFound) {
		return nil
	}
	c.Assert(err, qt.IsNil)
	return new(*user)
}

// refusedRegistrationAnswers posts payload for email once per registration
// variant and returns each answer as "status body". A refused registration
// must not hash the password or change any account, whatever the variant.
func refusedRegistrationAnswers(c *qt.C, email string, payload map[string]string) map[string]string {
	c.Helper()
	variants := registrationVariants(email)
	answers := make(map[string]string, len(variants))
	for _, v := range variants {
		userReg := v.userReg()
		before := accountSnapshot(c, userReg, email)
		r := newRegistrationRouter(apiserver.RegistrationParams{
			UserRegistry:         userReg,
			VerificationRegistry: memory.NewEmailVerificationRegistry(),
			EmailService:         &blockingEmailService{},
			RateLimiter:          services.NewInMemoryAuthRateLimiter(),
		}, models.RegistrationModeOpen)

		runs := models.BcryptRunsForTesting()
		w := postRegister(c, r, payload)

		answers[v.name] = fmt.Sprintf("%d %s", w.Code, w.Body.String())
		c.Assert(models.BcryptRunsForTesting()-runs, qt.Equals, int64(0),
			qt.Commentf("%s: the refused registration hashed the password", v.name))
		c.Assert(accountSnapshot(c, userReg, email), qt.DeepEquals, before,
			qt.Commentf("%s: the refused registration changed the accounts", v.name))
	}
	return answers
}

// assertSameRefusal checks that every variant got the 400 the fresh email
// got, so the answer does not tell whether the email has an account.
func assertSameRefusal(c *qt.C, answers map[string]string, message string) {
	c.Helper()
	want := fmt.Sprintf("%d %s\n", http.StatusBadRequest, message)
	for name, answer := range answers {
		c.Assert(answer, qt.Equals, want, qt.Commentf("the %s answer", name))
	}
}

// assertSamePasswordRefusal checks that every variant got the same 400 the
// fresh email got, and that it is the JSON:API error naming the password rule
// by code, so the answer does not tell whether the email has an account.
func assertSamePasswordRefusal(c *qt.C, answers map[string]string, code string) {
	c.Helper()
	fresh := answers["fresh"]
	status, body, ok := strings.Cut(fresh, " ")
	c.Assert(ok, qt.IsTrue)
	c.Assert(status, qt.Equals, strconv.Itoa(http.StatusBadRequest))
	c.Assert([]byte(body), checkers.JSONPathEquals("$.errors[0].code"), code)
	c.Assert([]byte(body), checkers.JSONPathEquals("$.errors[0].error.errorCodes.password.code"), code)
	for name, answer := range answers {
		c.Assert(answer, qt.Equals, fresh, qt.Commentf("the %s answer", name))
	}
}

// ValidatePassword refuses a password before the hash and before the
// duplicate check: a new email and a known one get the same 400. The
// personal rule takes the email and the name from the request, not from an
// account, so it cannot tell them apart either.
func TestHandleRegister_RefusedPasswordDoesNotRevealExistingAccount(t *testing.T) {
	const email = "someone@example.com"
	for _, tc := range []struct {
		name     string
		password string
		code     string
	}{
		{name: "over 256 characters", password: strings.Repeat("x", 257), code: models.PasswordTooLongCode},
		{name: "common", password: "Password123", code: models.PasswordCommonCode},
		{name: "the email", password: "someone@example.com", code: models.PasswordPersonalCode},
		{name: "a row of keys", password: "ывапролджэ", code: models.PasswordPatternCode},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			answers := refusedRegistrationAnswers(c, email, map[string]string{
				"email":    email,
				"name":     "Someone",
				"password": tc.password,
			})
			assertSamePasswordRefusal(c, answers, tc.code)
		})
	}
}

// A name the account could not keep is refused with a field error before the
// duplicate check. A NUL is the case that matters most: PostgreSQL cannot
// store it, so a new email failed at the insert with 500 while a known one
// got 200.
func TestHandleRegister_InvalidNameDoesNotRevealExistingAccount(t *testing.T) {
	const email = "someone@example.com"
	for _, tc := range []struct {
		name     string
		userName string
		message  string
	}{
		{name: "a NUL", userName: "Some\x00one", message: "name: must not contain control characters."},
		{name: "a line break", userName: "Some\none", message: "name: must not contain control characters."},
		{name: "over 100 characters", userName: strings.Repeat("ž", 101), message: "name: the length must be between 1 and 100."},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			answers := refusedRegistrationAnswers(c, email, map[string]string{
				"email":    email,
				"name":     tc.userName,
				"password": "Lantern-Pebble-42",
			})
			assertSameRefusal(c, answers, tc.message)
		})
	}
}

func TestHandleRegister_ApprovalModeCreatesPendingUserNoEmail(t *testing.T) {
	c := qt.New(t)
	userReg := &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}
	emailSvc := &blockingEmailService{
		verificationCh: make(chan asyncEmailObservation, 1),
		welcome:        make(chan struct{}, 1),
	}
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		EmailService:         emailSvc,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeApproval)

	w := postRegister(c, r, map[string]string{
		"email":    "pending@example.com",
		"name":     "Pending",
		"password": "Lantern-Pebble-42",
	})

	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(w.Body.String(), qt.Contains, "pending administrator approval")
	c.Assert(registerStatus(c, w), qt.Equals, apiserver.RegistrationStatusApprovalRequired)
	c.Assert(userReg.users, qt.HasLen, 1)
	for _, u := range userReg.users {
		c.Assert(u.IsActive, qt.IsFalse,
			qt.Commentf("approval-mode users must wait for an admin to activate them"))
		c.Assert(u.Email, qt.Equals, "pending@example.com")
	}

	// Approval mode must never fire a verification email (only open mode does).
	assertNoVerificationEmail(t, emailSvc)
}

// ---- handleVerifyEmail -----------------------------------------------------

func TestHandleVerifyEmail_MissingTokenReturns400(t *testing.T) {
	c := qt.New(t)
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         &mockUserRegistryForAuth{users: map[string]*models.User{}},
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	w := httptest.NewRecorder()
	r.ServeHTTP(w, newVerifyRequest(""))
	c.Assert(w.Code, qt.Equals, http.StatusBadRequest)
}

func TestHandleVerifyEmail_UnknownTokenReturns400(t *testing.T) {
	c := qt.New(t)
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         &mockUserRegistryForAuth{users: map[string]*models.User{}},
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	w := httptest.NewRecorder()
	r.ServeHTTP(w, newVerifyRequest("no-such-token"))
	c.Assert(w.Code, qt.Equals, http.StatusBadRequest)
	c.Assert(w.Body.String(), qt.Contains, "Invalid verification token")
	// The word "expired" belongs to the expiry response alone. Sharing it made
	// the client classify every unknown token as expired (#2096).
	c.Assert(w.Body.String(), qt.Not(qt.Contains), "expired")
}

func TestHandleVerifyEmail_AlreadyVerifiedTokenReturns200(t *testing.T) {
	c := qt.New(t)

	user := &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "verified-user"},
			TenantID: testTenantID,
		},
		Email:    "verified@example.com",
		Name:     "Verified",
		IsActive: true,
	}
	verReg := memory.NewEmailVerificationRegistry()
	now := time.Now()
	ev, err := verReg.Create(context.Background(), models.EmailVerification{
		UserID:     user.ID,
		TenantID:   testTenantID,
		Email:      user.Email,
		Token:      "already-verified-token",
		ExpiresAt:  now.Add(time.Hour),
		VerifiedAt: &now,
	})
	c.Assert(err, qt.IsNil)

	userReg := &mockUserRegistryForAuth{users: map[string]*models.User{user.ID: user}}
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: verReg,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	w := httptest.NewRecorder()
	r.ServeHTTP(w, newVerifyRequest(ev.Token))
	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(w.Body.String(), qt.Contains, "already verified")
	c.Assert(verifyStatus(c, w), qt.Equals, apiserver.EmailVerificationStatusAlreadyVerified)
}

func TestHandleVerifyEmail_ExpiredTokenReturns400(t *testing.T) {
	c := qt.New(t)

	user := &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "expired-user"},
			TenantID: testTenantID,
		},
		Email: "expired@example.com",
		Name:  "Expired",
	}
	verReg := memory.NewEmailVerificationRegistry()
	ev, err := verReg.Create(context.Background(), models.EmailVerification{
		UserID:    user.ID,
		TenantID:  testTenantID,
		Email:     user.Email,
		Token:     "expired-token",
		ExpiresAt: time.Now().Add(-time.Minute),
	})
	c.Assert(err, qt.IsNil)

	userReg := &mockUserRegistryForAuth{users: map[string]*models.User{user.ID: user}}
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: verReg,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	w := httptest.NewRecorder()
	r.ServeHTTP(w, newVerifyRequest(ev.Token))
	c.Assert(w.Code, qt.Equals, http.StatusBadRequest)
	c.Assert(w.Body.String(), qt.Contains, "expired")

	// User stays inactive when the verification token has already expired.
	got, err := userReg.Get(context.Background(), user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.IsActive, qt.IsFalse)
}

func TestHandleVerifyEmail_HappyPathActivatesUserAndSendsWelcome(t *testing.T) {
	c := qt.New(t)

	user := &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "to-activate"},
			TenantID: testTenantID,
		},
		Email:                    "activate@example.com",
		Name:                     "To Activate",
		PendingEmailVerification: true,
	}
	verReg := memory.NewEmailVerificationRegistry()
	ev, err := verReg.Create(context.Background(), models.EmailVerification{
		UserID:    user.ID,
		TenantID:  testTenantID,
		Email:     user.Email,
		Token:     "good-token",
		ExpiresAt: time.Now().Add(time.Hour),
	})
	c.Assert(err, qt.IsNil)

	userReg := &mockUserRegistryForAuth{users: map[string]*models.User{user.ID: user}}
	emailSvc := &blockingEmailService{welcome: make(chan struct{}, 1)}
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: verReg,
		EmailService:         emailSvc,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	w := httptest.NewRecorder()
	r.ServeHTTP(w, newVerifyRequest(ev.Token))
	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(w.Body.String(), qt.Contains, "Email verified")
	c.Assert(verifyStatus(c, w), qt.Equals, apiserver.EmailVerificationStatusVerified)

	got, err := userReg.Get(context.Background(), user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.IsActive, qt.IsTrue, qt.Commentf("happy-path verification must flip IsActive to true"))
	c.Assert(got.PendingEmailVerification, qt.IsFalse)

	updated, err := verReg.GetByToken(context.Background(), ev.Token)
	c.Assert(err, qt.IsNil)
	c.Assert(updated.IsVerified(), qt.IsTrue,
		qt.Commentf("verification record must be marked verified after a successful verify"))

	select {
	case <-emailSvc.welcome:
	case <-time.After(500 * time.Millisecond):
		t.Fatal("welcome email should be dispatched after a successful verification")
	}
}

// failingUserGet fails every user lookup by id with a database error.
type failingUserGet struct {
	*mockUserRegistryForAuth
}

func (failingUserGet) Get(context.Context, string) (*models.User, error) {
	return nil, errors.New("database is unavailable")
}

// verifyWithUserRegistry opens a valid verification link for a user, looking
// the user up in userReg.
func verifyWithUserRegistry(c *qt.C, userReg registry.UserRegistry) (*httptest.ResponseRecorder, registry.EmailVerificationRegistry) {
	c.Helper()
	verReg := memory.NewEmailVerificationRegistry()
	ev, err := verReg.Create(context.Background(), models.EmailVerification{
		UserID:    "verify-lookup-user",
		TenantID:  testTenantID,
		Email:     "verify-lookup@example.com",
		Token:     "verify-lookup-token",
		ExpiresAt: time.Now().Add(time.Hour),
	})
	c.Assert(err, qt.IsNil)
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: verReg,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)
	w := httptest.NewRecorder()
	r.ServeHTTP(w, newVerifyRequest(ev.Token))
	return w, verReg
}

// A database that cannot answer is not the link's fault: the user retries the
// same link, so it must stay unused.
func TestHandleVerifyEmail_UserLookupFailureReturns500(t *testing.T) {
	c := qt.New(t)

	w, verReg := verifyWithUserRegistry(c, failingUserGet{mockUserRegistryForAuth: &mockUserRegistryForAuth{}})

	c.Assert(w.Code, qt.Equals, http.StatusInternalServerError)
	ev, err := verReg.GetByToken(context.Background(), "verify-lookup-token")
	c.Assert(err, qt.IsNil)
	c.Assert(ev.IsVerified(), qt.IsFalse)
}

func TestHandleVerifyEmail_MissingUserReturns404(t *testing.T) {
	c := qt.New(t)

	w, _ := verifyWithUserRegistry(c, &mockUserRegistryForAuth{users: map[string]*models.User{}})

	c.Assert(w.Code, qt.Equals, http.StatusNotFound)
}

// claimLosingVerificationRegistry simulates the #1005 race loser: GetByToken
// (and everything else) behaves like the embedded real registry, but the
// atomic MarkVerified claim always reports false — i.e. a concurrent request
// already won the token. The handler must then take the idempotent
// "already verified" path and skip the one-time side effects.
type claimLosingVerificationRegistry struct {
	registry.EmailVerificationRegistry
}

func (*claimLosingVerificationRegistry) MarkVerified(context.Context, string) (bool, error) {
	return false, nil
}

// TestHandleVerifyEmail_ConcurrentLoserIsIdempotentAndSkipsWelcome pins the
// #1005 fix at the handler level: a request that loses the atomic claim still
// returns a 200 "already verified" but must NOT dispatch a second welcome
// email or otherwise re-run first-verification side effects.
func TestHandleVerifyEmail_ConcurrentLoserIsIdempotentAndSkipsWelcome(t *testing.T) {
	c := qt.New(t)

	user := &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "race-loser"},
			TenantID: testTenantID,
		},
		Email:                    "loser@example.com",
		Name:                     "Race Loser",
		PendingEmailVerification: true,
	}
	mem := memory.NewEmailVerificationRegistry()
	ev, err := mem.Create(context.Background(), models.EmailVerification{
		UserID:    user.ID,
		TenantID:  testTenantID,
		Email:     user.Email,
		Token:     "loser-token",
		ExpiresAt: time.Now().Add(time.Hour),
	})
	c.Assert(err, qt.IsNil)

	verReg := &claimLosingVerificationRegistry{EmailVerificationRegistry: mem}
	userReg := &mockUserRegistryForAuth{users: map[string]*models.User{user.ID: user}}
	emailSvc := &blockingEmailService{welcome: make(chan struct{}, 1)}
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: verReg,
		EmailService:         emailSvc,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	w := httptest.NewRecorder()
	r.ServeHTTP(w, newVerifyRequest(ev.Token))
	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(w.Body.String(), qt.Contains, "already verified")
	c.Assert(verifyStatus(c, w), qt.Equals, apiserver.EmailVerificationStatusAlreadyVerified)

	select {
	case <-emailSvc.welcome:
		t.Fatal("a request that lost the verification claim must not send a welcome email")
	case <-time.After(500 * time.Millisecond):
	}
}

// TestHandleVerifyEmail_SecondVerifyIsIdempotent drives the real memory
// registry end-to-end: after a successful verify marks the token, a second
// request with the same token takes the IsVerified() fast path, returns 200,
// and dispatches no further welcome email.
func TestHandleVerifyEmail_SecondVerifyIsIdempotent(t *testing.T) {
	c := qt.New(t)

	user := &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "verify-twice"},
			TenantID: testTenantID,
		},
		Email:                    "twice@example.com",
		Name:                     "Verify Twice",
		PendingEmailVerification: true,
	}
	verReg := memory.NewEmailVerificationRegistry()
	ev, err := verReg.Create(context.Background(), models.EmailVerification{
		UserID:    user.ID,
		TenantID:  testTenantID,
		Email:     user.Email,
		Token:     "twice-token",
		ExpiresAt: time.Now().Add(time.Hour),
	})
	c.Assert(err, qt.IsNil)

	userReg := &mockUserRegistryForAuth{users: map[string]*models.User{user.ID: user}}
	// Buffer 2 so a (buggy) second welcome would land instead of deadlocking.
	emailSvc := &blockingEmailService{welcome: make(chan struct{}, 2)}
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: verReg,
		EmailService:         emailSvc,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	// First verify: succeeds and sends exactly one welcome.
	w1 := httptest.NewRecorder()
	r.ServeHTTP(w1, newVerifyRequest(ev.Token))
	c.Assert(w1.Code, qt.Equals, http.StatusOK)
	c.Assert(w1.Body.String(), qt.Contains, "Email verified")
	c.Assert(verifyStatus(c, w1), qt.Equals, apiserver.EmailVerificationStatusVerified)
	select {
	case <-emailSvc.welcome:
	case <-time.After(500 * time.Millisecond):
		t.Fatal("first verification should dispatch a welcome email")
	}

	// Second verify with the same token: idempotent, no new welcome.
	w2 := httptest.NewRecorder()
	r.ServeHTTP(w2, newVerifyRequest(ev.Token))
	c.Assert(w2.Code, qt.Equals, http.StatusOK)
	c.Assert(w2.Body.String(), qt.Contains, "already verified")
	c.Assert(verifyStatus(c, w2), qt.Equals, apiserver.EmailVerificationStatusAlreadyVerified)
	select {
	case <-emailSvc.welcome:
		t.Fatal("a repeat verification must not dispatch a second welcome email")
	case <-time.After(500 * time.Millisecond):
	}
}

// ---- handleResendVerification ---------------------------------------------

func TestHandleResendVerification_InvalidJSONReturns400(t *testing.T) {
	c := qt.New(t)
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         &mockUserRegistryForAuth{users: map[string]*models.User{}},
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	req := httptest.NewRequest(http.MethodPost, "/resend-verification", strings.NewReader("not-json"))
	req.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()
	r.ServeHTTP(w, req)
	c.Assert(w.Code, qt.Equals, http.StatusBadRequest)
}

func TestHandleResendVerification_UnknownEmailReturns200(t *testing.T) {
	c := qt.New(t)
	emailSvc := &blockingEmailService{verificationCh: make(chan asyncEmailObservation, 1)}
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         &mockUserRegistryForAuth{users: map[string]*models.User{}},
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		EmailService:         emailSvc,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	w := postResendVerification(c, r, map[string]string{"email": "ghost@example.com"})
	c.Assert(w.Code, qt.Equals, http.StatusOK)
	// Anti-enumeration: identical wording an attacker would see for a real
	// pending account, so the response cannot leak whether the email is known.
	c.Assert(w.Body.String(), qt.Contains, "If the email exists")

	assertNoVerificationEmail(t, emailSvc)
}

func TestHandleResendVerification_AlreadyActiveUserReturns200WithoutEmail(t *testing.T) {
	c := qt.New(t)
	user := &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "active-user"},
			TenantID: testTenantID,
		},
		Email:    "active@example.com",
		Name:     "Active",
		IsActive: true,
	}
	emailSvc := &blockingEmailService{verificationCh: make(chan asyncEmailObservation, 1)}
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         &mockUserRegistryForAuth{users: map[string]*models.User{user.ID: user}},
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		EmailService:         emailSvc,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	w := postResendVerification(c, r, map[string]string{"email": user.Email})
	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(w.Body.String(), qt.Contains, "If the email exists")

	assertNoVerificationEmail(t, emailSvc)
}

func TestHandleResendVerification_HappyPathDeletesOldTokensAndIssuesFreshOne(t *testing.T) {
	c := qt.New(t)

	user := &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "pending-user"},
			TenantID: testTenantID,
		},
		Email:                    "pending@example.com",
		Name:                     "Pending",
		PendingEmailVerification: true,
	}
	verReg := memory.NewEmailVerificationRegistry()
	oldA, err := verReg.Create(context.Background(), models.EmailVerification{
		UserID:    user.ID,
		TenantID:  testTenantID,
		Email:     user.Email,
		Token:     "old-token-a",
		ExpiresAt: time.Now().Add(time.Hour),
	})
	c.Assert(err, qt.IsNil)
	oldB, err := verReg.Create(context.Background(), models.EmailVerification{
		UserID:    user.ID,
		TenantID:  testTenantID,
		Email:     user.Email,
		Token:     "old-token-b",
		ExpiresAt: time.Now().Add(time.Hour),
	})
	c.Assert(err, qt.IsNil)

	emailSvc := &blockingEmailService{verificationCh: make(chan asyncEmailObservation, 1)}
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         &mockUserRegistryForAuth{users: map[string]*models.User{user.ID: user}},
		VerificationRegistry: verReg,
		EmailService:         emailSvc,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	w := postResendVerification(c, r, map[string]string{"email": user.Email})
	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(w.Body.String(), qt.Contains, "If the email exists")

	// Wait for the email. The resend deletes the old rows and stores the
	// fresh one after the answer and before it sends the email, so once the
	// email has gone out the registry state is settled.
	select {
	case <-emailSvc.verificationCh:
	case <-time.After(500 * time.Millisecond):
		t.Fatal("expected a verification email to be dispatched on resend happy path")
	}

	current, err := verReg.GetByUserID(context.Background(), user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(current, qt.HasLen, 1, qt.Commentf("only the freshly issued token should remain"))
	c.Assert(current[0].Token, qt.Not(qt.Equals), oldA.Token)
	c.Assert(current[0].Token, qt.Not(qt.Equals), oldB.Token)

	_, err = verReg.GetByToken(context.Background(), oldA.Token)
	c.Assert(err, qt.IsNotNil, qt.Commentf("old token A must be deleted"))
	_, err = verReg.GetByToken(context.Background(), oldB.Token)
	c.Assert(err, qt.IsNotNil, qt.Commentf("old token B must be deleted"))
}
