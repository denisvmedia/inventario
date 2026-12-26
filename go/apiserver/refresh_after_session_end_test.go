package apiserver_test

import (
	"context"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-chi/chi/v5"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
	"go.5x5.cz/inventario/services/admin"
)

// The tests in this file present the refresh token of a session that was
// ended from outside, as a signed-out device does when it wakes up. It gets a
// plain 401 and no other session ends. Only a token that was exchanged for a
// newer one ends every session when it comes back.

const (
	tenantReuseAction          = "refresh_token_reuse_detected"
	backofficeReuseAction      = "backoffice.refresh_token_reuse_detected"
	tenantDeadLogoutAction     = "logout_exchanged_token"
	backofficeDeadLogoutAction = "backoffice.logout_exchanged_token"
)

// newAuditedSelfServiceEnv is newSelfServiceEnv with a token blacklist and an
// audit log.
func newAuditedSelfServiceEnv(c *qt.C, configure ...func(*apiserver.AuthParams)) (selfServiceEnv, *memory.AuditLogRegistry) {
	c.Helper()
	audit := memory.NewAuditLogRegistry()
	withAudit := func(p *apiserver.AuthParams) { p.AuditService = services.NewAuditService(audit) }
	return newSelfServiceEnv(c, append([]func(*apiserver.AuthParams){withBlacklist, withAudit}, configure...)...), audit
}

// auditRows returns the rows of action, oldest first.
func auditRows(c *qt.C, audit *memory.AuditLogRegistry, action string) []*models.AuditLog {
	c.Helper()
	logs, err := audit.List(context.Background())
	c.Assert(err, qt.IsNil)
	return slices.DeleteFunc(logs, func(l *models.AuditLog) bool { return l.Action != action })
}

// checkRefusedRefresh checks that the last refresh in the audit log was
// refused for userID because its session was ended.
func checkRefusedRefresh(c *qt.C, audit *memory.AuditLogRegistry, action, userID string) {
	c.Helper()
	rows := auditRows(c, audit, action)
	c.Assert(rows, qt.Not(qt.HasLen), 0)
	last := rows[len(rows)-1]
	c.Assert(last.Success, qt.IsFalse)
	c.Assert(last.UserID, qt.IsNotNil)
	c.Assert(*last.UserID, qt.Equals, userID)
	c.Assert(last.ErrorMessage, qt.IsNotNil)
	c.Assert(*last.ErrorMessage, qt.Equals, "session ended")
}

func (e selfServiceEnv) row(c *qt.C, cookie *http.Cookie) *models.RefreshToken {
	c.Helper()
	row, err := e.refreshTokens.GetByTokenHash(context.Background(), models.HashRefreshToken(cookie.Value))
	c.Assert(err, qt.IsNil)
	return row
}

func (e selfServiceEnv) logout(c *qt.C, cookie *http.Cookie) {
	c.Helper()
	req := e.request(c, http.MethodPost, "/logout", nil)
	req.AddCookie(cookie)
	rr := e.serve(req)
	c.Assert(rr.Code, qt.Equals, http.StatusOK)
	c.Assert(refreshCookieCleared(rr), qt.IsTrue)
}

// deleteSessions calls DELETE /users/me/sessions, with rest appended, as the
// account.
func (e selfServiceEnv) deleteSessions(c *qt.C, rest string) {
	c.Helper()
	router := chi.NewRouter()
	router.Use(func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			next.ServeHTTP(w, r.WithContext(appctx.WithUser(r.Context(), e.user)))
		})
	})
	apiserver.UsersMe(apiserver.UsersMeParams{
		RefreshTokenRegistry: e.refreshTokens,
		LoginEventRegistry:   memory.NewLoginEventRegistry(),
	})(router)
	rr := httptest.NewRecorder()
	router.ServeHTTP(rr, httptest.NewRequest(http.MethodDelete, "/sessions"+rest, nil))
	c.Assert(rr.Code, qt.Equals, http.StatusNoContent, qt.Commentf(rr.Body.String()))
}

func TestRefresh_AfterItsSessionEndedEndsNoOtherSession(t *testing.T) {
	testCases := []struct {
		name string
		// end ends the session of the device and returns the cookie of the
		// session that has to survive.
		end func(c *qt.C, env selfServiceEnv, device, current *http.Cookie) *http.Cookie
	}{
		{
			name: "one device signed out",
			end: func(c *qt.C, env selfServiceEnv, device, current *http.Cookie) *http.Cookie {
				env.deleteSessions(c, "/"+env.row(c, device).ID)
				return current
			},
		},
		{
			name: "other devices signed out",
			end: func(c *qt.C, env selfServiceEnv, _, current *http.Cookie) *http.Cookie {
				env.deleteSessions(c, "?keep_id="+env.row(c, current).ID)
				return current
			},
		},
		{
			name: "signed out on the device",
			end: func(c *qt.C, env selfServiceEnv, device, current *http.Cookie) *http.Cookie {
				env.logout(c, device)
				return current
			},
		},
		{
			name: "sessions ended by an administrator",
			end: func(c *qt.C, env selfServiceEnv, _, _ *http.Cookie) *http.Cookie {
				svc := admin.NewServiceWithFactorySet(&registry.FactorySet{
					TenantRegistry:       env.tenants,
					UserRegistry:         env.users,
					RefreshTokenRegistry: env.refreshTokens,
				})
				_, err := svc.EndUserSessions(context.Background(), env.user.ID)
				c.Assert(err, qt.IsNil)
				return env.signIn(c)
			},
		},
		{
			name: "new password",
			end: func(c *qt.C, env selfServiceEnv, _, _ *http.Cookie) *http.Cookie {
				env.changePassword(c)(context.Background())
				return env.signInWith(c, changedPassword)
			},
		},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			env, audit := newAuditedSelfServiceEnv(c)
			device, current := env.signIn(c), env.signIn(c)
			current = tc.end(c, env, device, current)

			refused := env.refresh(c, device)
			c.Assert(refused.Code, qt.Equals, http.StatusUnauthorized)
			c.Assert(strings.TrimSpace(refused.Body.String()), qt.Equals, "Refresh token expired or revoked")
			c.Assert(refreshCookieCleared(refused), qt.IsTrue)
			checkRefusedRefresh(c, audit, "refresh", env.user.ID)

			renewed := env.refresh(c, current)
			c.Assert(renewed.Code, qt.Equals, http.StatusOK, qt.Commentf(renewed.Body.String()))
			c.Assert(getMe(env.router, accessTokenOf(c, renewed)).Code, qt.Equals, http.StatusOK)
			c.Assert(auditRows(c, audit, tenantReuseAction), qt.HasLen, 0)
		})
	}
}

// The device whose session reuse detection ended holds a token of an ended
// session: its return ends neither the session the user has started since,
// nor counts as another reuse.
func TestRefresh_AfterReuseEndedItsSessionEndsNoOtherSession(t *testing.T) {
	c := qt.New(t)
	env, audit := newAuditedSelfServiceEnv(c)
	exchanged, other := env.signIn(c), env.signIn(c)
	c.Assert(env.refresh(c, exchanged).Code, qt.Equals, http.StatusOK)

	c.Assert(env.refresh(c, exchanged).Code, qt.Equals, http.StatusUnauthorized)
	env.checkNoLiveSession(c)
	c.Assert(auditRows(c, audit, tenantReuseAction), qt.HasLen, 1)

	started := env.signIn(c)
	c.Assert(env.refresh(c, other).Code, qt.Equals, http.StatusUnauthorized)
	c.Assert(env.refresh(c, started).Code, qt.Equals, http.StatusOK)
	c.Assert(auditRows(c, audit, tenantReuseAction), qt.HasLen, 1)
}

// A revoked row that does not say why, as a server that does not know
// SessionEnded writes it, counts as exchanged.
func TestRefresh_RevokedWithoutAReasonEndsEverySession(t *testing.T) {
	c := qt.New(t)
	env, audit := newAuditedSelfServiceEnv(c)
	device, _ := env.signIn(c), env.signIn(c)
	row := env.row(c, device)
	row.RevokedAt = new(time.Now())
	_, err := env.refreshTokens.Update(context.Background(), *row)
	c.Assert(err, qt.IsNil)

	c.Assert(env.refresh(c, device).Code, qt.Equals, http.StatusUnauthorized)

	env.checkNoLiveSession(c)
	c.Assert(auditRows(c, audit, tenantReuseAction), qt.HasLen, 1)
}

// An expired token whose session nobody ended is refused without an audit
// row.
func TestRefresh_ExpiredTokenWritesNoAuditRow(t *testing.T) {
	c := qt.New(t)
	env, audit := newAuditedSelfServiceEnv(c)
	device := env.signIn(c)
	row := env.row(c, device)
	row.ExpiresAt = time.Now().Add(-time.Minute)
	_, err := env.refreshTokens.Update(context.Background(), *row)
	c.Assert(err, qt.IsNil)

	c.Assert(env.refresh(c, device).Code, qt.Equals, http.StatusUnauthorized)

	c.Assert(auditRows(c, audit, "refresh"), qt.HasLen, 0)
	c.Assert(auditRows(c, audit, tenantReuseAction), qt.HasLen, 0)
}

// Once every session of the user was ended, a token exchanged before that
// ends nothing that was started later.
func TestRefresh_ExchangedBeforeANewPasswordEndsNoLaterSession(t *testing.T) {
	c := qt.New(t)
	env, audit := newAuditedSelfServiceEnv(c)
	exchanged := env.signIn(c)
	c.Assert(env.refresh(c, exchanged).Code, qt.Equals, http.StatusOK)
	env.changePassword(c)(context.Background())
	current := env.signInWith(c, changedPassword)

	c.Assert(env.refresh(c, exchanged).Code, qt.Equals, http.StatusUnauthorized)

	checkRefusedRefresh(c, audit, "refresh", env.user.ID)
	c.Assert(auditRows(c, audit, tenantReuseAction), qt.HasLen, 0)
	c.Assert(env.refresh(c, current).Code, qt.Equals, http.StatusOK)
}

// "Sign out everywhere else" keeps a session, which can be the newer one of an
// exchanged token, so that token still ends every session.
func TestRefresh_ExchangedBeforeOtherDevicesSignedOutEndsEverySession(t *testing.T) {
	c := qt.New(t)
	env, audit := newAuditedSelfServiceEnv(c)
	exchanged := env.signIn(c)
	renewed := env.refresh(c, exchanged)
	c.Assert(renewed.Code, qt.Equals, http.StatusOK)
	successor, err := env.refreshTokens.GetByTokenHash(context.Background(), models.HashRefreshToken(refreshCookieValue(renewed)))
	c.Assert(err, qt.IsNil)
	env.deleteSessions(c, "?keep_id="+successor.ID)

	c.Assert(env.refresh(c, exchanged).Code, qt.Equals, http.StatusUnauthorized)

	env.checkNoLiveSession(c)
	c.Assert(auditRows(c, audit, tenantReuseAction), qt.HasLen, 1)
}

// exchangeAfterLookup exchanges a token right after it was looked up, as a
// refresh that runs alongside does, and keeps the row as the exchange left
// it. The time of the exchange is a minute ago, so that a later write of
// revoked_at shows on every clock.
type exchangeAfterLookup struct {
	registry.RefreshTokenRegistry
	exchanged *models.RefreshToken
}

func (r *exchangeAfterLookup) GetByTokenHash(ctx context.Context, tokenHash string) (*models.RefreshToken, error) {
	token, err := r.RefreshTokenRegistry.GetByTokenHash(ctx, tokenHash)
	if err != nil {
		return nil, err
	}
	if _, err := r.ConsumeByID(ctx, token.UserID, token.ID); err != nil {
		return nil, err
	}
	exchanged, err := r.RefreshTokenRegistry.GetByTokenHash(ctx, tokenHash)
	if err != nil {
		return nil, err
	}
	exchanged.RevokedAt = new(exchanged.RevokedAt.Add(-time.Minute))
	r.exchanged, err = r.Update(ctx, *exchanged)
	return token, err
}

func TestLogout_LeavesATokenExchangedMeanwhile(t *testing.T) {
	c := qt.New(t)
	tokens := &exchangeAfterLookup{}
	env, audit := newAuditedSelfServiceEnv(c, func(p *apiserver.AuthParams) {
		tokens.RefreshTokenRegistry = p.RefreshTokenRegistry
		p.RefreshTokenRegistry = tokens
	})
	cookie := env.signIn(c)

	env.logout(c, cookie)

	c.Assert(tokens.exchanged, qt.IsNotNil)
	c.Assert(tokens.exchanged.IsExchanged(), qt.IsTrue)
	c.Assert(env.row(c, cookie), qt.DeepEquals, tokens.exchanged)
	c.Assert(auditRows(c, audit, tenantDeadLogoutAction), qt.HasLen, 0)
}

// A logout with a token that was exchanged before is recorded and ends no
// session.
func TestLogout_WithAnExchangedTokenEndsNoSession(t *testing.T) {
	c := qt.New(t)
	env, audit := newAuditedSelfServiceEnv(c)
	exchanged, other := env.signIn(c), env.signIn(c)
	renewed := env.refresh(c, exchanged)
	c.Assert(renewed.Code, qt.Equals, http.StatusOK)
	before := env.row(c, exchanged)

	env.logout(c, exchanged)

	rows := auditRows(c, audit, tenantDeadLogoutAction)
	c.Assert(rows, qt.HasLen, 1)
	c.Assert(rows[0].Success, qt.IsFalse)
	c.Assert(rows[0].UserID, qt.DeepEquals, &env.user.ID)
	c.Assert(rows[0].TenantID, qt.DeepEquals, &env.user.TenantID)
	c.Assert(auditRows(c, audit, tenantReuseAction), qt.HasLen, 0)
	c.Assert(env.row(c, exchanged), qt.DeepEquals, before)
	c.Assert(getMe(env.router, accessTokenOf(c, renewed)).Code, qt.Equals, http.StatusOK)
	c.Assert(env.refresh(c, other).Code, qt.Equals, http.StatusOK)
}

func (e backofficeSessionEnv) logout(c *qt.C, cookie *http.Cookie) {
	c.Helper()
	req := httptest.NewRequest(http.MethodPost, "/logout", nil)
	req.AddCookie(cookie)
	rec := httptest.NewRecorder()
	e.router.ServeHTTP(rec, req)
	c.Assert(rec.Code, qt.Equals, http.StatusOK)
}

func (e backofficeSessionEnv) row(c *qt.C, cookie *http.Cookie) *models.BackofficeRefreshToken {
	c.Helper()
	row, err := e.tokens.GetByHash(context.Background(), hashCookie(cookie.Value))
	c.Assert(err, qt.IsNil)
	return row
}

func (e backofficeSessionEnv) operatorID(c *qt.C, cookie *http.Cookie) string {
	c.Helper()
	return e.row(c, cookie).BackofficeUserID
}

func newAuditedBackofficeEnv(c *qt.C) (backofficeSessionEnv, *memory.AuditLogRegistry) {
	c.Helper()
	audit := memory.NewAuditLogRegistry()
	env := newBackofficeSessionEnv(c, false, func(p *apiserver.BackofficeAuthParams) {
		p.AuditService = services.NewAuditService(audit)
	})
	return env, audit
}

func TestBackofficeRefresh_AfterItsSessionEndedEndsNoOtherSession(t *testing.T) {
	testCases := []struct {
		name string
		// end ends the session of the device and returns the cookie of the
		// session that has to survive.
		end func(c *qt.C, env backofficeSessionEnv, device, current *http.Cookie) *http.Cookie
	}{
		{
			name: "signed out on the device",
			end: func(c *qt.C, env backofficeSessionEnv, device, current *http.Cookie) *http.Cookie {
				env.logout(c, device)
				return current
			},
		},
		{
			name: "all sessions ended",
			end: func(c *qt.C, env backofficeSessionEnv, _, _ *http.Cookie) *http.Cookie {
				env.endSessions(c)(context.Background())
				return env.signIn(c)
			},
		},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			env, audit := newAuditedBackofficeEnv(c)
			device, current := env.signIn(c), env.signIn(c)
			current = tc.end(c, env, device, current)

			refused := env.refresh(device)
			c.Assert(refused.Code, qt.Equals, http.StatusUnauthorized)
			c.Assert(strings.TrimSpace(refused.Body.String()), qt.Equals, "Refresh token expired or revoked")
			cleared := backofficeRefreshCookie(refused)
			c.Assert(cleared, qt.IsNotNil)
			c.Assert(cleared.MaxAge < 0, qt.IsTrue)
			checkRefusedRefresh(c, audit, "backoffice.refresh", env.operatorID(c, device))

			renewed := env.refresh(current)
			c.Assert(renewed.Code, qt.Equals, http.StatusOK, qt.Commentf(renewed.Body.String()))
			c.Assert(getMe(env.router, accessTokenOf(c, renewed)).Code, qt.Equals, http.StatusOK)
			c.Assert(auditRows(c, audit, backofficeReuseAction), qt.HasLen, 0)
		})
	}
}

func TestBackofficeRefresh_AfterReuseEndedItsSessionEndsNoOtherSession(t *testing.T) {
	c := qt.New(t)
	env, audit := newAuditedBackofficeEnv(c)
	exchanged, other := env.signIn(c), env.signIn(c)
	c.Assert(env.refresh(exchanged).Code, qt.Equals, http.StatusOK)

	c.Assert(env.refresh(exchanged).Code, qt.Equals, http.StatusUnauthorized)
	c.Assert(env.liveSessions(c), qt.HasLen, 0)
	c.Assert(auditRows(c, audit, backofficeReuseAction), qt.HasLen, 1)

	started := env.signIn(c)
	c.Assert(env.refresh(other).Code, qt.Equals, http.StatusUnauthorized)
	c.Assert(env.refresh(started).Code, qt.Equals, http.StatusOK)
	c.Assert(auditRows(c, audit, backofficeReuseAction), qt.HasLen, 1)
}

func TestBackofficeRefresh_RevokedWithoutAReasonEndsEverySession(t *testing.T) {
	c := qt.New(t)
	env, audit := newAuditedBackofficeEnv(c)
	device, _ := env.signIn(c), env.signIn(c)
	row := env.row(c, device)
	row.RevokedAt = new(time.Now())
	_, err := env.tokens.Update(context.Background(), *row)
	c.Assert(err, qt.IsNil)

	c.Assert(env.refresh(device).Code, qt.Equals, http.StatusUnauthorized)

	c.Assert(env.liveSessions(c), qt.HasLen, 0)
	c.Assert(auditRows(c, audit, backofficeReuseAction), qt.HasLen, 1)
}

func TestBackofficeRefresh_ExpiredTokenWritesNoAuditRow(t *testing.T) {
	c := qt.New(t)
	env, audit := newAuditedBackofficeEnv(c)
	device := env.signIn(c)
	row := env.row(c, device)
	row.ExpiresAt = time.Now().Add(-time.Minute)
	_, err := env.tokens.Update(context.Background(), *row)
	c.Assert(err, qt.IsNil)

	c.Assert(env.refresh(device).Code, qt.Equals, http.StatusUnauthorized)

	c.Assert(auditRows(c, audit, "backoffice.refresh"), qt.HasLen, 0)
	c.Assert(auditRows(c, audit, backofficeReuseAction), qt.HasLen, 0)
}

func TestBackofficeRefresh_ExchangedBeforeAllSessionsEndedEndsNoLaterSession(t *testing.T) {
	c := qt.New(t)
	env, audit := newAuditedBackofficeEnv(c)
	exchanged := env.signIn(c)
	c.Assert(env.refresh(exchanged).Code, qt.Equals, http.StatusOK)
	env.endSessions(c)(context.Background())
	current := env.signIn(c)

	c.Assert(env.refresh(exchanged).Code, qt.Equals, http.StatusUnauthorized)

	checkRefusedRefresh(c, audit, "backoffice.refresh", env.operatorID(c, exchanged))
	c.Assert(auditRows(c, audit, backofficeReuseAction), qt.HasLen, 0)
	c.Assert(env.refresh(current).Code, qt.Equals, http.StatusOK)
}

func TestBackofficeLogout_WithAnExchangedTokenEndsNoSession(t *testing.T) {
	c := qt.New(t)
	env, audit := newAuditedBackofficeEnv(c)
	exchanged, other := env.signIn(c), env.signIn(c)
	renewed := env.refresh(exchanged)
	c.Assert(renewed.Code, qt.Equals, http.StatusOK)
	before := env.row(c, exchanged)

	env.logout(c, exchanged)

	rows := auditRows(c, audit, backofficeDeadLogoutAction)
	c.Assert(rows, qt.HasLen, 1)
	c.Assert(rows[0].Success, qt.IsFalse)
	c.Assert(rows[0].UserID, qt.DeepEquals, &before.BackofficeUserID)
	c.Assert(auditRows(c, audit, backofficeReuseAction), qt.HasLen, 0)
	c.Assert(env.row(c, exchanged), qt.DeepEquals, before)
	c.Assert(getMe(env.router, accessTokenOf(c, renewed)).Code, qt.Equals, http.StatusOK)
	c.Assert(env.refresh(other).Code, qt.Equals, http.StatusOK)
}
