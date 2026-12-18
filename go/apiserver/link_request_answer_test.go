package apiserver_test

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
)

// The tests in this file request a password-reset link and a sign-in link
// for a known address. The answer comes after the same work as for an
// unknown address; the link is stored and sent afterwards, and two requests
// whose work overlaps leave one valid link.

// heldLinkStore holds the store of the first link until releaseFirst is
// called, and reports every link deleted by its ID.
type heldLinkStore struct {
	// reached is closed when the first store starts to wait.
	reached      chan struct{}
	release      chan struct{}
	releaseFirst func()
	deleted      chan string
	held         atomic.Bool
}

func newHeldLinkStore(t *testing.T) *heldLinkStore {
	h := &heldLinkStore{reached: make(chan struct{}), release: make(chan struct{}), deleted: make(chan string, 8)}
	h.releaseFirst = sync.OnceFunc(func() { close(h.release) })
	t.Cleanup(h.releaseFirst)
	return h
}

func (h *heldLinkStore) holdFirst() {
	if h.held.CompareAndSwap(false, true) {
		close(h.reached)
		<-h.release
	}
}

type heldPasswordResets struct {
	registry.PasswordResetRegistry
	*heldLinkStore
}

func (h *heldPasswordResets) Create(ctx context.Context, pr models.PasswordReset) (*models.PasswordReset, error) {
	h.holdFirst()
	return h.PasswordResetRegistry.Create(ctx, pr)
}

func (h *heldPasswordResets) Delete(ctx context.Context, id string) error {
	err := h.PasswordResetRegistry.Delete(ctx, id)
	h.deleted <- id
	return err
}

type heldMagicLinks struct {
	registry.MagicLinkTokenRegistry
	*heldLinkStore
}

func (h *heldMagicLinks) Create(ctx context.Context, mlt models.MagicLinkToken) (*models.MagicLinkToken, error) {
	h.holdFirst()
	return h.MagicLinkTokenRegistry.Create(ctx, mlt)
}

func (h *heldMagicLinks) Delete(ctx context.Context, id string) error {
	err := h.MagicLinkTokenRegistry.Delete(ctx, id)
	h.deleted <- id
	return err
}

// postAsync sends body to path on handler and delivers the answer on the
// returned channel.
func postAsync(c *qt.C, handler http.Handler, path string, body any) <-chan *httptest.ResponseRecorder {
	c.Helper()
	raw, err := json.Marshal(body)
	c.Assert(err, qt.IsNil)
	req := httptest.NewRequest(http.MethodPost, path, bytes.NewReader(raw))
	req.Header.Set("Content-Type", "application/json")
	answered := make(chan *httptest.ResponseRecorder, 1)
	go func() {
		rr := httptest.NewRecorder()
		handler.ServeHTTP(rr, req)
		answered <- rr
	}()
	return answered
}

func checkAnsweredWhileTheStoreWaits(c *qt.C, answered <-chan *httptest.ResponseRecorder) {
	c.Helper()
	select {
	case rr := <-answered:
		c.Assert(rr.Code, qt.Equals, http.StatusOK)
	case <-time.After(2 * time.Second):
		c.Fatal("the answer waited for the new link to be stored")
	}
}

func waitFor[T any](c *qt.C, ch <-chan T, what string) {
	c.Helper()
	select {
	case <-ch:
	case <-time.After(5 * time.Second):
		c.Fatal(what)
	}
}

func newForgotPasswordEnv(links registry.PasswordResetRegistry, emailSvc *blockingEmailService) (http.Handler, *models.User) {
	user := makePasswordResetUser()
	return newPasswordResetRouter(apiserver.PasswordResetParams{
		UserRegistry:          &mockUserRegistryForAuth{users: map[string]*models.User{user.ID: user}},
		PasswordResetRegistry: links,
		EmailService:          emailSvc,
	}), user
}

func newMagicLinkRequestEnv(links registry.MagicLinkTokenRegistry, emailSvc *blockingEmailService) (http.Handler, *models.User) {
	user := makeMagicLinkUser(true)
	return newMagicLinkRouter(apiserver.AuthParams{
		UserRegistry:          &mockUserRegistryForAuth{users: map[string]*models.User{user.ID: user}},
		RefreshTokenRegistry:  memory.NewRefreshTokenRegistry(),
		MagicLinkRegistry:     links,
		EmailService:          emailSvc,
		PublicBaseURL:         "https://app.example.com",
		MagicLinkLoginEnabled: true,
		JWTSecret:             []byte("test-secret-32-bytes-minimum-length"),
	}, magicLinkTestTenantID), user
}

func TestHandleForgotPassword_AnswersBeforeTheLinkIsStored(t *testing.T) {
	c := qt.New(t)
	links := &heldPasswordResets{PasswordResetRegistry: memory.NewPasswordResetRegistry(), heldLinkStore: newHeldLinkStore(t)}
	emailSvc := &blockingEmailService{passwordResetCh: make(chan asyncEmailObservation, 1)}
	router, user := newForgotPasswordEnv(links, emailSvc)

	answered := postAsync(c, router, "/forgot-password", map[string]string{"email": user.Email})

	checkAnsweredWhileTheStoreWaits(c, answered)
	waitFor(c, links.reached, "the link was not stored after the answer")
}

func TestHandleForgotPassword_OverlappingRequestsLeaveOneLink(t *testing.T) {
	c := qt.New(t)
	held := newHeldLinkStore(t)
	links := &heldPasswordResets{PasswordResetRegistry: memory.NewPasswordResetRegistry(), heldLinkStore: held}
	emailSvc := &blockingEmailService{passwordResetCh: make(chan asyncEmailObservation, 2)}
	router, user := newForgotPasswordEnv(links, emailSvc)

	postAsync(c, router, "/forgot-password", map[string]string{"email": user.Email})
	waitFor(c, held.reached, "the first request did not store its link")
	postAsync(c, router, "/forgot-password", map[string]string{"email": user.Email})
	waitFor(c, emailSvc.passwordResetCh, "the second request sent no link")

	held.releaseFirst()
	// The first request ends by deleting a link, or by sending one.
	select {
	case <-held.deleted:
	case <-emailSvc.passwordResetCh:
	case <-time.After(5 * time.Second):
		c.Fatal("the first request did not finish")
	}
	current, err := links.GetByUserID(context.Background(), user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(current, qt.HasLen, 1)
}

func TestMagicLinkRequest_AnswersBeforeTheLinkIsStored(t *testing.T) {
	c := qt.New(t)
	links := &heldMagicLinks{MagicLinkTokenRegistry: memory.NewMagicLinkTokenRegistry(), heldLinkStore: newHeldLinkStore(t)}
	emailSvc := &blockingEmailService{magicLinkCh: make(chan asyncEmailObservation, 1)}
	router, user := newMagicLinkRequestEnv(links, emailSvc)

	answered := postAsync(c, router, "/auth/magic-link/request", map[string]string{"email": user.Email})

	checkAnsweredWhileTheStoreWaits(c, answered)
	waitFor(c, links.reached, "the link was not stored after the answer")
}

func TestMagicLinkRequest_OverlappingRequestsLeaveOneLink(t *testing.T) {
	c := qt.New(t)
	held := newHeldLinkStore(t)
	links := &heldMagicLinks{MagicLinkTokenRegistry: memory.NewMagicLinkTokenRegistry(), heldLinkStore: held}
	emailSvc := &blockingEmailService{magicLinkCh: make(chan asyncEmailObservation, 2)}
	router, user := newMagicLinkRequestEnv(links, emailSvc)

	postAsync(c, router, "/auth/magic-link/request", map[string]string{"email": user.Email})
	waitFor(c, held.reached, "the first request did not store its link")
	postAsync(c, router, "/auth/magic-link/request", map[string]string{"email": user.Email})
	waitFor(c, emailSvc.magicLinkCh, "the second request sent no link")

	held.releaseFirst()
	// The first request ends by deleting a link, or by sending one.
	select {
	case <-held.deleted:
	case <-emailSvc.magicLinkCh:
	case <-time.After(5 * time.Second):
		c.Fatal("the first request did not finish")
	}
	current, err := links.GetByUserID(context.Background(), user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(current, qt.HasLen, 1)
}
