package apiserver_test

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/golang-jwt/jwt/v5"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services"
)

// A revocation of all of a user's tokens stamps the second it ran in, and an
// access token carries the second it was issued in. A token issued in the
// second of the stamp may have been issued before the revocation, so it is
// refused.

func TestJWTMiddleware_RefusesTokenIssuedInTheSecondOfTheUserStamp(t *testing.T) {
	c := qt.New(t)
	secret := []byte("test-secret-32-bytes-minimum-length")
	users := &mockUserRegistryForAuth{users: map[string]*models.User{
		"user-stamp": {
			TenantAwareEntityID: models.TenantAwareEntityID{EntityID: models.EntityID{ID: "user-stamp"}, TenantID: "tenant-1"},
			Email:               "stamp@example.com",
			IsActive:            true,
		},
	}}
	blacklist := services.NewInMemoryTokenBlacklister()
	defer blacklist.Stop()
	c.Assert(blacklist.BlacklistUserTokens(context.Background(), "user-stamp", 30*time.Minute), qt.IsNil)
	since, stamped, err := blacklist.UserBlacklistedSince(context.Background(), "user-stamp")
	c.Assert(err, qt.IsNil)
	c.Assert(stamped, qt.IsTrue)
	token, err := jwt.NewWithClaims(jwt.SigningMethodHS256, jwt.MapClaims{
		"user_id":    "user-stamp",
		"token_type": "access",
		"exp":        time.Now().Add(time.Hour).Unix(),
		"iat":        since.Unix(),
		"jti":        "jti-stamp-second",
	}).SignedString(secret)
	c.Assert(err, qt.IsNil)
	req := httptest.NewRequest(http.MethodGet, "/test", nil)
	req.Header.Set("Authorization", "Bearer "+token)
	rec := httptest.NewRecorder()

	apiserver.JWTMiddleware(secret, users, blacklist)(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
	})).ServeHTTP(rec, req)

	c.Assert(rec.Code, qt.Equals, http.StatusUnauthorized)
}

func TestRequireBackofficeAuth_RefusesTokenIssuedInTheSecondOfTheUserStamp(t *testing.T) {
	c := qt.New(t)
	_, operators, adminID := newRequireBackofficeAuthSetup(t)
	blacklist := services.NewInMemoryTokenBlacklister()
	defer blacklist.Stop()
	c.Assert(blacklist.BlacklistUserTokens(context.Background(), "backoffice:"+adminID, 30*time.Minute), qt.IsNil)
	since, stamped, err := blacklist.UserBlacklistedSince(context.Background(), "backoffice:"+adminID)
	c.Assert(err, qt.IsNil)
	c.Assert(stamped, qt.IsTrue)
	req := httptest.NewRequest(http.MethodGet, "/protected", nil)
	req.Header.Set("Authorization", "Bearer "+mintBackofficeTokenFor(t, adminID, jwt.MapClaims{"iat": since.Unix()}))
	rec := httptest.NewRecorder()

	apiserver.RequireBackofficeAuth(backofficeTestSecret, operators, blacklist)(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusOK)
	})).ServeHTTP(rec, req)

	c.Assert(rec.Code, qt.Equals, http.StatusUnauthorized)
}
