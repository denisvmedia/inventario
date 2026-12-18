package apiserver_test

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"sync"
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
