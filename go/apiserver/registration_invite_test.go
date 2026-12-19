package apiserver_test

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-chi/chi/v5"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
)

const inviteTestTenantID = testTenantID

// inviteFixture wires up a memory-backed GroupService with a single group
// owned by a creator user, and exposes helpers to mint invites of various
// shapes (valid, expired, pre-used). All data lives in inviteTestTenantID.
type inviteFixture struct {
	groupService *services.GroupService
	group        *models.LocationGroup
	groupReg     *memory.LocationGroupRegistry
	membership   *memory.GroupMembershipRegistry
	invites      *memory.GroupInviteRegistry
	creatorID    string
}

func newInviteFixture(c *qt.C) *inviteFixture {
	groupReg := memory.NewLocationGroupRegistry()
	members := memory.NewGroupMembershipRegistry()
	invites := memory.NewGroupInviteRegistry()
	svc := services.NewGroupService(groupReg, members, invites)

	creatorID := "creator-user"
	group, err := svc.CreateGroup(context.Background(), inviteTestTenantID, creatorID, "Test Group", "", "", models.Currency("USD"))
	c.Assert(err, qt.IsNil)

	return &inviteFixture{
		groupService: svc,
		group:        group,
		groupReg:     groupReg,
		membership:   members,
		invites:      invites,
		creatorID:    creatorID,
	}
}

// mintInvite returns a fresh single-use token with default 24h expiry.
func (f *inviteFixture) mintInvite(c *qt.C) string {
	invite, err := f.groupService.CreateInvite(context.Background(), inviteTestTenantID, f.group.ID, f.creatorID, 0)
	c.Assert(err, qt.IsNil)
	return invite.Token
}

// mintInviteForEmail returns a fresh single-use invite token whose
// invitee_email is bound to the given address (the #1533 email-flow
// shape). #1221 requires the registering/accepting user's email to
// match this value (case-insensitive).
func (f *inviteFixture) mintInviteForEmail(c *qt.C, email string) string {
	invite, err := f.groupService.CreateInviteWithEmail(
		context.Background(), inviteTestTenantID, f.group.ID, f.creatorID,
		models.GroupRoleUser, &email, 0,
	)
	c.Assert(err, qt.IsNil)
	return invite.Token
}

// mintExpiredInvite produces a token whose ExpiresAt is already in the past.
// It creates the invite via the service (which forbids past expiry) and then
// back-dates it directly via the registry.
func (f *inviteFixture) mintExpiredInvite(c *qt.C) string {
	invite, err := f.groupService.CreateInvite(context.Background(), inviteTestTenantID, f.group.ID, f.creatorID, 0)
	c.Assert(err, qt.IsNil)
	invite.ExpiresAt = time.Now().Add(-1 * time.Hour)
	_, err = f.invites.Update(context.Background(), *invite)
	c.Assert(err, qt.IsNil)
	return invite.Token
}

// mintUsedInvite produces a token that has already been consumed.
func (f *inviteFixture) mintUsedInvite(c *qt.C) string {
	invite, err := f.groupService.CreateInvite(context.Background(), inviteTestTenantID, f.group.ID, f.creatorID, 0)
	c.Assert(err, qt.IsNil)
	won, err := f.invites.MarkUsed(context.Background(), invite.ID, "some-other-user", time.Now())
	c.Assert(err, qt.IsNil)
	c.Assert(won, qt.IsTrue)
	return invite.Token
}

// newRegistrationRouterWithInvites mirrors newRegistrationRouter but injects
// a GroupService so the handler can validate invite_token. The tenant is
// installed into the request context with the supplied registration mode so
// the handler can resolve it via TenantFromContext.
func newRegistrationRouterWithInvites(params apiserver.RegistrationParams, mode models.RegistrationMode) chi.Router {
	tenant := &models.Tenant{
		Status:           models.TenantStatusActive,
		RegistrationMode: mode,
	}
	tenant.ID = inviteTestTenantID
	r := chi.NewRouter()
	r.Use(func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
			next.ServeHTTP(w, req.WithContext(apiserver.WithTenant(req.Context(), tenant)))
		})
	})
	r.Group(apiserver.Registration(params))
	return r
}

func postRegister(c *qt.C, r chi.Router, payload map[string]string) *httptest.ResponseRecorder {
	body, err := json.Marshal(payload)
	c.Assert(err, qt.IsNil)
	req := httptest.NewRequest(http.MethodPost, "/register", bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()
	r.ServeHTTP(w, req)
	return w
}

// closedModeNoInvite — the baseline gate: closed mode + no invite ⇒ 403.
func TestHandleRegister_ClosedModeNoInviteReturns403(t *testing.T) {
	c := qt.New(t)

	f := newInviteFixture(c)
	userReg := &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}
	r := newRegistrationRouterWithInvites(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		GroupService:         f.groupService,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeClosed)

	w := postRegister(c, r, map[string]string{
		"email":    "no-invite@example.com",
		"name":     "No Invite",
		"password": "Lantern-Pebble-42",
	})
	c.Assert(w.Code, qt.Equals, http.StatusForbidden)
	c.Assert(userReg.users, qt.HasLen, 0, qt.Commentf("no user should be created when registration is closed"))
}

// closedModeValidInvite — the invite bypass path: user is created ACTIVE
// and no verification email is sent (tested by asserting IsActive=true and
// that no welcome/verification hook was invoked — we just check IsActive
// and the 200 status; the dedicated blocking-email test covers the
// async-send path when verification *should* fire).
func TestHandleRegister_ClosedModeValidInviteCreatesActiveUser(t *testing.T) {
	c := qt.New(t)

	f := newInviteFixture(c)
	userReg := &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}
	emailSvc := &blockingEmailService{
		verificationCh: make(chan asyncEmailObservation, 1),
	}
	r := newRegistrationRouterWithInvites(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		EmailService:         emailSvc,
		GroupService:         f.groupService,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeClosed)

	token := f.mintInvite(c)
	w := postRegister(c, r, map[string]string{
		"email":        "invitee@example.com",
		"name":         "Invitee",
		"password":     "Lantern-Pebble-42",
		"invite_token": token,
	})

	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(registerStatus(c, w), qt.Equals, apiserver.RegistrationStatusActive)
	c.Assert(userReg.users, qt.HasLen, 1)

	var created *models.User
	for _, u := range userReg.users {
		created = u
	}
	c.Assert(created, qt.IsNotNil)
	c.Assert(created.Email, qt.Equals, "invitee@example.com")
	c.Assert(created.IsActive, qt.IsTrue, qt.Commentf("invite-based registration must mark user active immediately"))

	// No verification email should fire on the invite path. We check two
	// signals for that: (1) the atomic call counter on the email stub stays
	// at zero; (2) nothing appears on verificationCh within a generous
	// grace window. Relying on the channel alone is racey when the
	// assertion timeout is tight — the counter makes the assertion
	// deterministic regardless of goroutine scheduling. The 500ms window
	// matches the cancellation-path test's budget so a slow CI worker
	// doesn't flake this one into a false pass.
	select {
	case <-emailSvc.verificationCh:
		t.Fatal("no verification email should be sent on invite-based registration")
	case <-time.After(500 * time.Millisecond):
		// expected
	}
	c.Assert(emailSvc.verificationCalls.Load(), qt.Equals, int32(0),
		qt.Commentf("invite-based registration must never invoke SendVerificationEmail"))

	// The invite itself is NOT consumed by registration; the caller must
	// POST /invites/{token}/accept after logging in. Verify by looking up
	// the invite directly.
	invite, err := f.invites.GetByToken(context.Background(), token)
	c.Assert(err, qt.IsNil)
	c.Assert(invite.IsUsed(), qt.IsFalse, qt.Commentf("registration must not consume the invite"))
}

// closedModeExpiredInvite — 400 with a distinguishable message.
func TestHandleRegister_ClosedModeExpiredInviteReturns400(t *testing.T) {
	c := qt.New(t)

	f := newInviteFixture(c)
	userReg := &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}
	r := newRegistrationRouterWithInvites(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		GroupService:         f.groupService,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeClosed)

	token := f.mintExpiredInvite(c)
	w := postRegister(c, r, map[string]string{
		"email":        "expired@example.com",
		"name":         "Expired",
		"password":     "Lantern-Pebble-42",
		"invite_token": token,
	})

	c.Assert(w.Code, qt.Equals, http.StatusBadRequest)
	c.Assert(w.Body.String(), qt.Contains, "expired")
	c.Assert(userReg.users, qt.HasLen, 0)
}

// closedModeUsedInvite — 400 with a distinguishable message.
func TestHandleRegister_ClosedModeUsedInviteReturns400(t *testing.T) {
	c := qt.New(t)

	f := newInviteFixture(c)
	userReg := &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}
	r := newRegistrationRouterWithInvites(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		GroupService:         f.groupService,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeClosed)

	token := f.mintUsedInvite(c)
	w := postRegister(c, r, map[string]string{
		"email":        "used@example.com",
		"name":         "Used",
		"password":     "Lantern-Pebble-42",
		"invite_token": token,
	})

	c.Assert(w.Code, qt.Equals, http.StatusBadRequest)
	c.Assert(w.Body.String(), qt.Contains, "used")
	c.Assert(userReg.users, qt.HasLen, 0)
}

// closedModeUnknownInvite — 400, "invalid" (never leak whether the token
// belonged to another tenant).
func TestHandleRegister_ClosedModeUnknownInviteReturns400(t *testing.T) {
	c := qt.New(t)

	f := newInviteFixture(c)
	userReg := &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}
	r := newRegistrationRouterWithInvites(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		GroupService:         f.groupService,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeClosed)

	w := postRegister(c, r, map[string]string{
		"email":        "unknown@example.com",
		"name":         "Unknown",
		"password":     "Lantern-Pebble-42",
		"invite_token": "this-token-does-not-exist",
	})

	c.Assert(w.Code, qt.Equals, http.StatusBadRequest)
	c.Assert(w.Body.String(), qt.Contains, "invalid")
	c.Assert(userReg.users, qt.HasLen, 0)
}

// crossTenantIsolation — two tenants with different registration modes share
// the same RegistrationParams instance. The handler must read the mode from
// the request's tenant context, not from any cached/global state, so tenant A
// (closed) rejects a no-invite registration while tenant B (open) accepts it.
func TestHandleRegister_CrossTenantModeIsolation(t *testing.T) {
	c := qt.New(t)

	userReg := &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}
	params := apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}

	buildRouter := func(tenantID string, mode models.RegistrationMode) chi.Router {
		tenant := &models.Tenant{
			Status:           models.TenantStatusActive,
			RegistrationMode: mode,
		}
		tenant.ID = tenantID
		r := chi.NewRouter()
		r.Use(func(next http.Handler) http.Handler {
			return http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
				next.ServeHTTP(w, req.WithContext(apiserver.WithTenant(req.Context(), tenant)))
			})
		})
		r.Group(apiserver.Registration(params))
		return r
	}

	closedRouter := buildRouter("tenant-closed", models.RegistrationModeClosed)
	openRouter := buildRouter("tenant-open", models.RegistrationModeOpen)

	closedResp := postRegister(c, closedRouter, map[string]string{
		"email":    "user-a@example.com",
		"name":     "User A",
		"password": "Lantern-Pebble-42",
	})
	c.Assert(closedResp.Code, qt.Equals, http.StatusForbidden,
		qt.Commentf("tenant in closed mode must reject no-invite registration"))

	openResp := postRegister(c, openRouter, map[string]string{
		"email":    "user-b@example.com",
		"name":     "User B",
		"password": "Lantern-Pebble-42",
	})
	c.Assert(openResp.Code, qt.Equals, http.StatusOK,
		qt.Commentf("tenant in open mode must accept no-invite registration"))

	c.Assert(userReg.users, qt.HasLen, 1,
		qt.Commentf("exactly one user should be created: the closed-tenant request must not have persisted"))
	for _, u := range userReg.users {
		c.Assert(u.Email, qt.Equals, "user-b@example.com")
	}
}

// openMode still ignores the invite token when unset — no regression of the
// happy registration path.
func TestHandleRegister_OpenModeWithoutInviteStillWorks(t *testing.T) {
	c := qt.New(t)

	f := newInviteFixture(c)
	userReg := &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}
	r := newRegistrationRouterWithInvites(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		GroupService:         f.groupService,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	w := postRegister(c, r, map[string]string{
		"email":    "open@example.com",
		"name":     "Open",
		"password": "Lantern-Pebble-42",
	})
	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(registerStatus(c, w), qt.Equals, apiserver.RegistrationStatusVerificationRequired)
	c.Assert(userReg.users, qt.HasLen, 1)

	var created *models.User
	for _, u := range userReg.users {
		created = u
	}
	c.Assert(created.IsActive, qt.IsFalse, qt.Commentf("open-mode registration without invite must stay pending email verification"))
}

// closedModeInviteWithMatchingEmail — #1221: invite was minted via the
// email-flow (invitee_email != nil) and the registration email matches.
// The user is created ACTIVE just like the unconstrained invite path.
// Case-insensitivity is exercised explicitly by registering with a
// mixed-case variant of the invitee email.
func TestHandleRegister_ClosedModeInviteWithMatchingEmailCreatesActiveUser(t *testing.T) {
	c := qt.New(t)

	f := newInviteFixture(c)
	userReg := &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}
	r := newRegistrationRouterWithInvites(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		GroupService:         f.groupService,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeClosed)

	token := f.mintInviteForEmail(c, "match@example.com")
	// Mixed-case input proves the comparison is case-insensitive — the
	// handler lower-cases req.Email before resolveInvite runs.
	w := postRegister(c, r, map[string]string{
		"email":        "Match@Example.com",
		"name":         "Matching Invitee",
		"password":     "Lantern-Pebble-42",
		"invite_token": token,
	})

	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(userReg.users, qt.HasLen, 1)
	var created *models.User
	for _, u := range userReg.users {
		created = u
	}
	c.Assert(created, qt.IsNotNil)
	c.Assert(created.Email, qt.Equals, "match@example.com")
	c.Assert(created.IsActive, qt.IsTrue,
		qt.Commentf("invite-based registration with matching email must mark user active"))
}

// closedModeInviteWithMismatchEmail — #1221: invite was minted via the
// email-flow (invitee_email != nil) but the registration email is for
// someone else. Rejected with 400 and a useful message; no user is
// created. The invite stays unconsumed so the legitimate invitee can
// still redeem it.
func TestHandleRegister_ClosedModeInviteWithMismatchEmailRejected(t *testing.T) {
	c := qt.New(t)

	f := newInviteFixture(c)
	userReg := &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}
	r := newRegistrationRouterWithInvites(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		GroupService:         f.groupService,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeClosed)

	token := f.mintInviteForEmail(c, "intended@example.com")
	w := postRegister(c, r, map[string]string{
		"email":        "other@example.com",
		"name":         "Wrong Invitee",
		"password":     "Lantern-Pebble-42",
		"invite_token": token,
	})

	c.Assert(w.Code, qt.Equals, http.StatusBadRequest)
	c.Assert(w.Body.String(), qt.Contains, "different email")
	c.Assert(userReg.users, qt.HasLen, 0,
		qt.Commentf("mismatched-email invite registration must not create a user"))

	// Invite must remain unconsumed so the legitimate invitee can still use it.
	invite, err := f.invites.GetByToken(context.Background(), token)
	c.Assert(err, qt.IsNil)
	c.Assert(invite.IsUsed(), qt.IsFalse)
}

// closedModeLegacyInviteIgnoresEmail — #1221 regression guard: a legacy
// token-only invite (invitee_email == nil, the copy-paste flow) keeps
// working as it did before the email-match check landed. The admin
// generated a URL they handed to the intended person — there's no
// invitee_email to compare against, so any email registers fine.
func TestHandleRegister_ClosedModeLegacyInviteIgnoresEmail(t *testing.T) {
	c := qt.New(t)

	f := newInviteFixture(c)
	userReg := &registrationUserRegistry{mockUserRegistryForAuth: &mockUserRegistryForAuth{users: map[string]*models.User{}}}
	r := newRegistrationRouterWithInvites(apiserver.RegistrationParams{
		UserRegistry:         userReg,
		VerificationRegistry: memory.NewEmailVerificationRegistry(),
		GroupService:         f.groupService,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeClosed)

	// mintInvite() builds a token-only invite (invitee_email == nil).
	token := f.mintInvite(c)
	w := postRegister(c, r, map[string]string{
		"email":        "whoever@example.com",
		"name":         "Whoever",
		"password":     "Lantern-Pebble-42",
		"invite_token": token,
	})

	c.Assert(w.Code, qt.Equals, http.StatusOK)
	c.Assert(userReg.users, qt.HasLen, 1)
	var created *models.User
	for _, u := range userReg.users {
		created = u
	}
	c.Assert(created.Email, qt.Equals, "whoever@example.com")
	c.Assert(created.IsActive, qt.IsTrue,
		qt.Commentf("legacy invite path must still mark user active"))
}
