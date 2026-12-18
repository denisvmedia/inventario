package apiserver_test

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/services"
)

// A session started in the second in which all of the user's sessions were
// ended is not taken for one of the ended sessions: its first request and
// its first refresh succeed.

// stampAtStartOfSecond waits for the start of the next second and then ends
// all sessions under key, so that a sign-in right after it starts in the
// stamp's second.
func stampAtStartOfSecond(c *qt.C, blacklist services.TokenBlacklister, key string) {
	c.Helper()
	now := time.Now()
	time.Sleep(time.Unix(now.Unix()+1, int64(20*time.Millisecond)).Sub(now))
	c.Assert(blacklist.BlacklistUserTokens(context.Background(), key, time.Hour), qt.IsNil)
}

func accessTokenOf(c *qt.C, rr *httptest.ResponseRecorder) string {
	c.Helper()
	var body struct {
		AccessToken string `json:"access_token"`
	}
	c.Assert(json.Unmarshal(rr.Body.Bytes(), &body), qt.IsNil)
	c.Assert(body.AccessToken, qt.Not(qt.Equals), "")
	return body.AccessToken
}

func TestLogin_SessionStartedInTheSecondOfTheUserStampIsAccepted(t *testing.T) {
	c := qt.New(t)
	blacklist := services.NewInMemoryTokenBlacklister()
	env := newSelfServiceEnv(c, func(p *apiserver.AuthParams) { p.BlacklistService = blacklist })
	stampAtStartOfSecond(c, blacklist, env.user.ID)

	rr := env.post(c, "/login", map[string]string{"email": env.user.Email, "password": selfServicePassword})
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))

	me := env.request(c, http.MethodGet, "/me", nil)
	me.Header.Set("Authorization", "Bearer "+accessTokenOf(c, rr))
	meRR := env.serve(me)
	c.Assert(meRR.Code, qt.Equals, http.StatusOK, qt.Commentf(meRR.Body.String()))
	var cookie *http.Cookie
	for _, candidate := range rr.Result().Cookies() {
		if candidate.Name == "refresh_token" && candidate.Value != "" {
			cookie = candidate
		}
	}
	c.Assert(cookie, qt.IsNotNil)
	refreshed := env.refresh(c, cookie)
	c.Assert(refreshed.Code, qt.Equals, http.StatusOK, qt.Commentf(refreshed.Body.String()))
}

func TestBackofficeLogin_SessionStartedInTheSecondOfTheUserStampIsAccepted(t *testing.T) {
	c := qt.New(t)
	env := newBackofficeSessionEnv(c, false)
	stampAtStartOfSecond(c, env.blacklist, "backoffice:"+env.user.ID)

	rr := env.login(c)
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))

	me := httptest.NewRequest(http.MethodGet, "/me", nil)
	me.Header.Set("Authorization", "Bearer "+accessTokenOf(c, rr))
	meRR := httptest.NewRecorder()
	env.router.ServeHTTP(meRR, me)
	c.Assert(meRR.Code, qt.Equals, http.StatusOK, qt.Commentf(meRR.Body.String()))
	cookie := backofficeRefreshCookie(rr)
	c.Assert(cookie, qt.IsNotNil)
	refreshed := env.refresh(cookie)
	c.Assert(refreshed.Code, qt.Equals, http.StatusOK, qt.Commentf(refreshed.Body.String()))
}

func TestImpersonate_StartedInTheSecondOfTheTargetStampIsAccepted(t *testing.T) {
	c := qt.New(t)
	params, baseUser, _ := newParams()
	blacklist := services.NewInMemoryTokenBlacklister()
	params.TokenBlacklister = blacklist
	_, operatorToken := WithBackofficeAdmin(t, params)
	target := createTestUserDirect(c, params, baseUser.TenantID, "target@example.com", true, false)
	handler := apiserver.APIServer(params, &mockRestoreWorker{})
	stampAtStartOfSecond(c, blacklist, target.ID)

	rr := doImpersonateStart(c, handler, operatorToken, target.ID, nil)
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))

	me := httptest.NewRequest(http.MethodGet, "/api/v1/auth/me", nil)
	me.Header.Set("Authorization", "Bearer "+accessTokenOf(c, rr))
	meRR := httptest.NewRecorder()
	handler.ServeHTTP(meRR, me)
	c.Assert(meRR.Code, qt.Equals, http.StatusOK, qt.Commentf(meRR.Body.String()))
}
