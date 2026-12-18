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
	"go.5x5.cz/inventario/services"
)

// gatedVerificationRegistry holds every read of a user's verification links
// and every store of one until gate is closed.
type gatedVerificationRegistry struct {
	registry.EmailVerificationRegistry
	gate <-chan struct{}
}

func (g *gatedVerificationRegistry) GetByUserID(ctx context.Context, userID string) ([]*models.EmailVerification, error) {
	<-g.gate
	return g.EmailVerificationRegistry.GetByUserID(ctx, userID)
}

func (g *gatedVerificationRegistry) Create(ctx context.Context, ev models.EmailVerification) (*models.EmailVerification, error) {
	<-g.gate
	return g.EmailVerificationRegistry.Create(ctx, ev)
}

// An address that waits for its confirmation gets its answer after the same
// lookup as any other address. The new link is stored and sent afterwards.
func TestHandleResendVerification_AnswersBeforeTheLinkIsStored(t *testing.T) {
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
	gate := make(chan struct{})
	release := sync.OnceFunc(func() { close(gate) })
	t.Cleanup(release)
	emailSvc := &blockingEmailService{verificationCh: make(chan asyncEmailObservation, 1)}
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         &mockUserRegistryForAuth{users: map[string]*models.User{user.ID: user}},
		VerificationRegistry: &gatedVerificationRegistry{EmailVerificationRegistry: memory.NewEmailVerificationRegistry(), gate: gate},
		EmailService:         emailSvc,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	body, err := json.Marshal(map[string]string{"email": user.Email})
	c.Assert(err, qt.IsNil)
	req := httptest.NewRequest(http.MethodPost, "/resend-verification", bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	answered := make(chan *httptest.ResponseRecorder, 1)
	go func() {
		rr := httptest.NewRecorder()
		r.ServeHTTP(rr, req)
		answered <- rr
	}()

	select {
	case rr := <-answered:
		c.Assert(rr.Code, qt.Equals, http.StatusOK)
	case <-time.After(2 * time.Second):
		c.Fatal("the answer waited for the new link to be stored")
	}

	release()
	select {
	case <-emailSvc.verificationCh:
	case <-time.After(5 * time.Second):
		c.Fatal("no verification email after the answer")
	}
}

// heldFirstLinkRegistry holds the store of the first verification link until
// release is closed, and reports every link it deletes.
type heldFirstLinkRegistry struct {
	registry.EmailVerificationRegistry
	// reached is closed when the first store starts to wait.
	reached chan struct{}
	release <-chan struct{}
	deleted chan string
	held    atomic.Bool
}

func (h *heldFirstLinkRegistry) Create(ctx context.Context, ev models.EmailVerification) (*models.EmailVerification, error) {
	if h.held.CompareAndSwap(false, true) {
		close(h.reached)
		<-h.release
	}
	return h.EmailVerificationRegistry.Create(ctx, ev)
}

func (h *heldFirstLinkRegistry) Delete(ctx context.Context, id string) error {
	err := h.EmailVerificationRegistry.Delete(ctx, id)
	h.deleted <- id
	return err
}

// Two requests for a link whose work overlaps leave one valid link: here the
// first request stores its link only after the second one has sent its own.
func TestHandleResendVerification_OverlappingRequestsLeaveOneLink(t *testing.T) {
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
	release := make(chan struct{})
	releaseFirst := sync.OnceFunc(func() { close(release) })
	t.Cleanup(releaseFirst)
	links := &heldFirstLinkRegistry{
		EmailVerificationRegistry: memory.NewEmailVerificationRegistry(),
		reached:                   make(chan struct{}),
		release:                   release,
		deleted:                   make(chan string, 8),
	}
	emailSvc := &blockingEmailService{verificationCh: make(chan asyncEmailObservation, 2)}
	r := newRegistrationRouter(apiserver.RegistrationParams{
		UserRegistry:         &mockUserRegistryForAuth{users: map[string]*models.User{user.ID: user}},
		VerificationRegistry: links,
		EmailService:         emailSvc,
		RateLimiter:          services.NewInMemoryAuthRateLimiter(),
	}, models.RegistrationModeOpen)

	c.Assert(postResendVerification(c, r, map[string]string{"email": user.Email}).Code, qt.Equals, http.StatusOK)
	select {
	case <-links.reached:
	case <-time.After(5 * time.Second):
		c.Fatal("the first request did not store its link")
	}
	c.Assert(postResendVerification(c, r, map[string]string{"email": user.Email}).Code, qt.Equals, http.StatusOK)
	select {
	case <-emailSvc.verificationCh:
	case <-time.After(5 * time.Second):
		c.Fatal("the second request sent no link")
	}

	releaseFirst()
	// The first request ends by deleting a link, or by sending one.
	select {
	case <-links.deleted:
	case <-emailSvc.verificationCh:
	case <-time.After(5 * time.Second):
		c.Fatal("the first request did not finish")
	}
	current, err := links.GetByUserID(context.Background(), user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(current, qt.HasLen, 1)
}
