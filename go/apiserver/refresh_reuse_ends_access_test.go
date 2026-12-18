package apiserver_test

import (
	"net/http"
	"net/http/httptest"
	"testing"

	qt "github.com/frankban/quicktest"
)

// The tests in this file present a refresh cookie again after its rotation.
// Reuse detection ends every session of the account, and the access token
// the rotation handed out stops working with them.

func getMe(handler http.Handler, accessToken string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(http.MethodGet, "/me", nil)
	req.Header.Set("Authorization", "Bearer "+accessToken)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	return rec
}

func TestRefresh_ReuseEndsTheAccessTokensOfTheAccount(t *testing.T) {
	c := qt.New(t)
	env := newSelfServiceEnv(c, withBlacklist)
	cookie := env.signIn(c)
	rotated := env.refresh(c, cookie)
	c.Assert(rotated.Code, qt.Equals, http.StatusOK, qt.Commentf(rotated.Body.String()))
	accessToken := accessTokenOf(c, rotated)
	c.Assert(getMe(env.router, accessToken).Code, qt.Equals, http.StatusOK)

	reused := env.refresh(c, cookie)
	c.Assert(reused.Code, qt.Equals, http.StatusUnauthorized)

	c.Assert(getMe(env.router, accessToken).Code, qt.Equals, http.StatusUnauthorized)
}

func TestBackofficeRefresh_ReuseEndsTheAccessTokensOfTheOperator(t *testing.T) {
	c := qt.New(t)
	env := newBackofficeSessionEnv(c, false)
	cookie := env.signIn(c)
	rotated := env.refresh(cookie)
	c.Assert(rotated.Code, qt.Equals, http.StatusOK, qt.Commentf(rotated.Body.String()))
	accessToken := accessTokenOf(c, rotated)
	c.Assert(getMe(env.router, accessToken).Code, qt.Equals, http.StatusOK)

	reused := env.refresh(cookie)
	c.Assert(reused.Code, qt.Equals, http.StatusUnauthorized)

	c.Assert(getMe(env.router, accessToken).Code, qt.Equals, http.StatusUnauthorized)
}
