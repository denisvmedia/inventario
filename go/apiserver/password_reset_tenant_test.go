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
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// A password-reset token is redeemable only through the tenant it was issued
// in. These drive the full router: the user belongs to the default tenant,
// which has its own domain, and a second tenant is served on another domain.

const (
	resetHomeDomain  = "inventory.acme.test"
	resetOtherDomain = "inventory.other.test"
	resetNewPassword = "BrandNewPassword789"
)

type resetTenantEnv struct {
	c       *qt.C
	handler http.Handler
	resets  registry.PasswordResetRegistry
	users   registry.UserRegistry
	user    *models.User
}

func newResetTenantEnv(c *qt.C) *resetTenantEnv {
	c.Helper()
	params, user, _ := newParams()
	ctx := context.Background()

	home := must.Must(params.FactorySet.TenantRegistry.Get(ctx, user.TenantID))
	home.Domain = new(resetHomeDomain)
	must.Must(params.FactorySet.TenantRegistry.Update(ctx, *home))
	must.Must(params.FactorySet.TenantRegistry.Create(ctx, models.Tenant{
		Name:   "Other",
		Slug:   "other",
		Domain: new(resetOtherDomain),
		Status: models.TenantStatusActive,
	}))

	return &resetTenantEnv{
		c:       c,
		handler: apiserver.APIServer(params, &mockRestoreWorker{}),
		resets:  params.FactorySet.PasswordResetRegistry,
		users:   params.FactorySet.UserRegistry,
		user:    user,
	}
}

// addReset stores a reset request for the user in the user's tenant, as the
// forgot-password email would, and returns its token.
func (e *resetTenantEnv) addReset(expiresAt time.Time) string {
	e.c.Helper()
	token := must.Must(models.GeneratePasswordResetToken())
	must.Must(e.resets.Create(context.Background(), models.PasswordReset{
		UserID:    e.user.ID,
		TenantID:  e.user.TenantID,
		Email:     e.user.Email,
		Token:     token,
		ExpiresAt: expiresAt,
	}))
	return token
}

// redeem posts token to /reset-password on host.
func (e *resetTenantEnv) redeem(host, token string) *httptest.ResponseRecorder {
	e.c.Helper()
	body := must.Must(json.Marshal(apiserver.ResetPasswordRequest{Token: token, NewPassword: resetNewPassword}))
	req := httptest.NewRequest(http.MethodPost, "/api/v1/reset-password", bytes.NewReader(body))
	req.Host = host
	req.RemoteAddr = untrustedOriginPeer
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	e.handler.ServeHTTP(rec, req)
	return rec
}

func (e *resetTenantEnv) passwordChanged() bool {
	e.c.Helper()
	return must.Must(e.users.Get(context.Background(), e.user.ID)).CheckPassword(resetNewPassword)
}

func TestResetPassword_RefusesATokenThroughAnotherTenant(t *testing.T) {
	tests := []struct {
		name      string
		expiresAt time.Time
	}{
		{name: "a live token", expiresAt: time.Now().Add(time.Hour)},
		// An expired token answers "has expired" on its own tenant; through
		// another tenant it must not say even that.
		{name: "an expired token", expiresAt: time.Now().Add(-time.Minute)},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			env := newResetTenantEnv(c)
			token := env.addReset(tt.expiresAt)
			unknown := env.redeem(resetOtherDomain, must.Must(models.GeneratePasswordResetToken()))

			rec := env.redeem(resetOtherDomain, token)

			// The answer is the one an unknown token gets.
			c.Assert(rec.Code, qt.Equals, http.StatusBadRequest)
			c.Assert(rec.Body.String(), qt.Equals, unknown.Body.String())
			c.Assert(env.passwordChanged(), qt.IsFalse)
			// The refused attempt leaves the token in place.
			_, err := env.resets.GetByToken(context.Background(), token)
			c.Assert(err, qt.IsNil)
		})
	}
}

func TestResetPassword_AcceptsATokenThroughItsOwnTenant(t *testing.T) {
	tests := []struct {
		name string
		host string
		// refusedFirst are hosts the token is tried on, and refused, before.
		refusedFirst []string
	}{
		{name: "on the tenant's domain", host: resetHomeDomain},
		{name: "on the public host, which serves the default tenant", host: "app.example.com"},
		{name: "after a refused attempt through another tenant", host: resetHomeDomain, refusedFirst: []string{resetOtherDomain}},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			env := newResetTenantEnv(c)
			token := env.addReset(time.Now().Add(time.Hour))
			for _, host := range tt.refusedFirst {
				c.Assert(env.redeem(host, token).Code, qt.Equals, http.StatusBadRequest)
			}

			rec := env.redeem(tt.host, token)

			c.Assert(rec.Code, qt.Equals, http.StatusOK, qt.Commentf(rec.Body.String()))
			c.Assert(env.passwordChanged(), qt.IsTrue)
		})
	}
}
