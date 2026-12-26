package apiserver_test

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-chi/chi/v5"
	"github.com/golang-jwt/jwt/v5"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
)

// TestUsersMeAPI exercises the four /users/me handlers shipped with
// issue #1644: list sessions (with is_current flag), revoke a single
// session, revoke all-but-current, and the login-history endpoint.
// Memory registries back the test so the assertions only need to
// match application-level behaviour — RLS, FK constraints and the
// service-mode role are postgres-only and out of scope here.
func TestUsersMeAPI(t *testing.T) {
	c := qt.New(t)

	user := &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "u-1"},
			TenantID: "tenant-1",
		},
		Email:    "alex@example.com",
		Name:     "Alex",
		IsActive: true,
	}

	rtReg := memory.NewRefreshTokenRegistry()
	leReg := memory.NewLoginEventRegistry()

	// Seed two refresh tokens belonging to the user: one is the
	// "current" session (matching the request cookie hash), the
	// other is an old browser we expect to be able to revoke
	// independently. The token strings are arbitrary in-memory
	// values; only their hash matters to the registry.
	currentRaw, currentHash, err := models.GenerateRefreshToken()
	c.Assert(err, qt.IsNil)
	current, err := rtReg.Create(c.Context(), models.RefreshToken{
		TenantUserAwareEntityID: models.TenantUserAwareEntityID{
			TenantID: user.TenantID, UserID: user.ID,
		},
		TokenHash: currentHash,
		ExpiresAt: time.Now().Add(time.Hour),
		IPAddress: "203.0.113.0/24",
		UserAgent: "Mozilla/5.0 Chrome/120.0",
	})
	c.Assert(err, qt.IsNil)
	other, err := rtReg.Create(c.Context(), models.RefreshToken{
		TenantUserAwareEntityID: models.TenantUserAwareEntityID{
			TenantID: user.TenantID, UserID: user.ID,
		},
		TokenHash: "other-hash",
		ExpiresAt: time.Now().Add(time.Hour),
		IPAddress: "198.51.100.0/24",
		UserAgent: "Mozilla/5.0 Safari/605",
	})
	c.Assert(err, qt.IsNil)

	// Seed a successful + failed login_event for this user. The
	// listLoginHistory subtest asserts newest-first ordering + the
	// failed_last_7d hint, so we only need two rows. CreatedAt is set
	// explicitly so ordering doesn't depend on clock resolution
	// (a sub-millisecond sleep between Creates is flaky on contended
	// CI runners — LoginEventRegistry.Create preserves a non-zero
	// CreatedAt, so we just pick two distinct timestamps here).
	uidPtr := user.ID
	// Anchor to wall-clock time so the rows stay inside the last-7-days
	// window the listLoginHistory subtest queries against; the absolute
	// instants don't matter, only their relative order.
	tLater := time.Now().Add(-time.Hour)
	tEarlier := tLater.Add(-5 * time.Minute)
	_, err = leReg.Create(c.Context(), models.LoginEvent{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: user.TenantID},
		UserID:              &uidPtr,
		Email:               user.Email,
		Outcome:             models.LoginOutcomeOK,
		Method:              models.LoginMethodPassword,
		IPAddress:           "203.0.113.0/24",
		UserAgent:           "Mozilla/5.0 Chrome/120.0",
		CreatedAt:           tEarlier,
	})
	c.Assert(err, qt.IsNil)
	_, err = leReg.Create(c.Context(), models.LoginEvent{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: user.TenantID},
		UserID:              &uidPtr,
		Email:               user.Email,
		Outcome:             models.LoginOutcomeBadPassword,
		Method:              models.LoginMethodPassword,
		CreatedAt:           tLater,
	})
	c.Assert(err, qt.IsNil)

	// Build a chi router that mounts the UsersMe sub-routes under
	// the same prefix the apiserver does. The auth middleware is
	// stubbed with a tiny helper that injects the seeded user into
	// the request context — production wires this via JWTMiddleware.
	r := chi.NewRouter()
	r.Route("/users/me", func(sub chi.Router) {
		sub.Use(func(next http.Handler) http.Handler {
			return http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
				ctx := appctx.WithUser(req.Context(), user)
				next.ServeHTTP(w, req.WithContext(ctx))
			})
		})
		apiserver.UsersMe(apiserver.UsersMeParams{
			RefreshTokenRegistry: rtReg,
			LoginEventRegistry:   leReg,
		})(sub)
	})

	// GET /sessions — both seeded tokens visible, the right one
	// flagged as current via the refresh cookie hash.
	t.Run("list_sessions_marks_current", func(t *testing.T) {
		c := qt.New(t)
		req := httptest.NewRequest(http.MethodGet, "/users/me/sessions", nil)
		// #nosec G124 -- in-process request stub; the production cookie carries
		// HttpOnly + SameSiteStrict + conditional Secure (see issueRefreshTokenCookie).
		req.AddCookie(&http.Cookie{Name: "refresh_token", Value: currentRaw})
		w := httptest.NewRecorder()
		r.ServeHTTP(w, req)
		c.Assert(w.Code, qt.Equals, http.StatusOK)
		var resp apiserver.SessionsListResponse
		c.Assert(json.Unmarshal(w.Body.Bytes(), &resp), qt.IsNil)
		c.Assert(resp.Sessions, qt.HasLen, 2)
		var sawCurrent bool
		for _, s := range resp.Sessions {
			if s.ID == current.ID {
				c.Assert(s.IsCurrent, qt.IsTrue)
				sawCurrent = true
			} else {
				c.Assert(s.IsCurrent, qt.IsFalse)
			}
		}
		c.Assert(sawCurrent, qt.IsTrue)
	})

	// DELETE /sessions/{id} — revoking a token belonging to the user
	// works; trying a foreign id yields 404 (and we MUST not leak
	// the difference between "doesn't exist" and "belongs to someone
	// else", so a sibling user can't enumerate the token table).
	t.Run("revoke_single_session", func(t *testing.T) {
		c := qt.New(t)
		req := httptest.NewRequest(http.MethodDelete, "/users/me/sessions/"+other.ID, nil)
		w := httptest.NewRecorder()
		r.ServeHTTP(w, req)
		c.Assert(w.Code, qt.Equals, http.StatusNoContent)
		// Now expired/revoked — the active list shrinks to one.
		active, err := rtReg.ListActiveByUserID(c.Context(), user.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(active, qt.HasLen, 1)
		c.Assert(active[0].ID, qt.Equals, current.ID)
	})

	// DELETE /sessions — revoke-all-but-current keeps the cookie's
	// session alive. Re-seed a "third device" first since the
	// previous subtest already revoked `other`.
	t.Run("revoke_all_other_sessions", func(t *testing.T) {
		c := qt.New(t)
		third, err := rtReg.Create(c.Context(), models.RefreshToken{
			TenantUserAwareEntityID: models.TenantUserAwareEntityID{
				TenantID: user.TenantID, UserID: user.ID,
			},
			TokenHash: "third-hash",
			ExpiresAt: time.Now().Add(time.Hour),
		})
		c.Assert(err, qt.IsNil)

		req := httptest.NewRequest(http.MethodDelete, "/users/me/sessions", nil)
		// #nosec G124 -- in-process request stub; the production cookie carries
		// HttpOnly + SameSiteStrict + conditional Secure (see issueRefreshTokenCookie).
		req.AddCookie(&http.Cookie{Name: "refresh_token", Value: currentRaw})
		w := httptest.NewRecorder()
		r.ServeHTTP(w, req)
		c.Assert(w.Code, qt.Equals, http.StatusNoContent)

		active, err := rtReg.ListActiveByUserID(c.Context(), user.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(active, qt.HasLen, 1)
		c.Assert(active[0].ID, qt.Equals, current.ID)

		// `third` should have been revoked.
		stored, err := rtReg.Get(c.Context(), third.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(stored.RevokedAt, qt.IsNotNil)
	})

	// DELETE /sessions?keep_id=... — explicit keep-id path. Required
	// because the refresh cookie is scoped to /api/v1/auth and isn't
	// sent on /users/me/sessions, so callers can't rely on the cookie
	// fallback alone. Regression guard for the cleanup branch of the
	// sessions-and-login-history e2e (#1644 follow-up exposed in #1616).
	t.Run("revoke_all_other_sessions_with_explicit_keep_id", func(t *testing.T) {
		c := qt.New(t)
		// Re-seed two sessions: one we want to keep, one we expect to
		// be wiped. We deliberately do NOT attach the refresh cookie
		// so this case exercises the keep_id query-param path.
		keep, err := rtReg.Create(c.Context(), models.RefreshToken{
			TenantUserAwareEntityID: models.TenantUserAwareEntityID{
				TenantID: user.TenantID, UserID: user.ID,
			},
			TokenHash: "keep-hash",
			ExpiresAt: time.Now().Add(time.Hour),
		})
		c.Assert(err, qt.IsNil)
		wipe, err := rtReg.Create(c.Context(), models.RefreshToken{
			TenantUserAwareEntityID: models.TenantUserAwareEntityID{
				TenantID: user.TenantID, UserID: user.ID,
			},
			TokenHash: "wipe-hash",
			ExpiresAt: time.Now().Add(time.Hour),
		})
		c.Assert(err, qt.IsNil)

		req := httptest.NewRequest(http.MethodDelete,
			"/users/me/sessions?keep_id="+keep.ID, nil)
		w := httptest.NewRecorder()
		r.ServeHTTP(w, req)
		c.Assert(w.Code, qt.Equals, http.StatusNoContent)

		stored, err := rtReg.Get(c.Context(), keep.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(stored.RevokedAt, qt.IsNil)

		wiped, err := rtReg.Get(c.Context(), wipe.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(wiped.RevokedAt, qt.IsNotNil)
	})

	// GET /sessions — when the refresh cookie isn't sent (the cookie is
	// path-scoped to /api/v1/auth and not delivered on /users/me/sessions),
	// the access token's "rti" claim is the only signal left to flag
	// is_current. Regression guard for the pre-existing webkit flake on
	// sessions-and-login-history.spec.ts:15 — without rti the FE finds no
	// is_current row, sends DELETE without keep_id, and the BE wipes the
	// caller's own session along with everything else.
	t.Run("list_sessions_marks_current_via_rti_when_no_cookie", func(t *testing.T) {
		c := qt.New(t)
		// Self-contained seeds — earlier subtests have mutated the shared
		// rtReg (revoked `current` via the explicit-keep-id path) and we
		// don't want to depend on their ordering.
		via, err := rtReg.Create(c.Context(), models.RefreshToken{
			TenantUserAwareEntityID: models.TenantUserAwareEntityID{
				TenantID: user.TenantID, UserID: user.ID,
			},
			TokenHash: "via-rti-current-hash",
			ExpiresAt: time.Now().Add(time.Hour),
		})
		c.Assert(err, qt.IsNil)
		sibling, err := rtReg.Create(c.Context(), models.RefreshToken{
			TenantUserAwareEntityID: models.TenantUserAwareEntityID{
				TenantID: user.TenantID, UserID: user.ID,
			},
			TokenHash: "via-rti-sibling-hash",
			ExpiresAt: time.Now().Add(time.Hour),
		})
		c.Assert(err, qt.IsNil)

		rr := chi.NewRouter()
		rr.Route("/users/me", func(sub chi.Router) {
			sub.Use(func(next http.Handler) http.Handler {
				return http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
					ctx := appctx.WithUser(req.Context(), user)
					ctx = appctx.WithJWTClaims(ctx, jwt.MapClaims{"rti": via.ID})
					next.ServeHTTP(w, req.WithContext(ctx))
				})
			})
			apiserver.UsersMe(apiserver.UsersMeParams{
				RefreshTokenRegistry: rtReg,
				LoginEventRegistry:   leReg,
			})(sub)
		})

		req := httptest.NewRequest(http.MethodGet, "/users/me/sessions", nil)
		// NO refresh cookie — this is the production flow on /users/me/*.
		w := httptest.NewRecorder()
		rr.ServeHTTP(w, req)
		c.Assert(w.Code, qt.Equals, http.StatusOK)
		var resp apiserver.SessionsListResponse
		c.Assert(json.Unmarshal(w.Body.Bytes(), &resp), qt.IsNil)
		var sawCurrent bool
		for _, s := range resp.Sessions {
			switch s.ID {
			case via.ID:
				c.Assert(s.IsCurrent, qt.IsTrue)
				sawCurrent = true
			case sibling.ID:
				c.Assert(s.IsCurrent, qt.IsFalse)
			}
		}
		c.Assert(sawCurrent, qt.IsTrue)
	})

	// DELETE /sessions — rti claim is honored as the keep_id fallback
	// when neither query param nor cookie are present. Defense-in-depth
	// for direct API callers that aren't the FE.
	t.Run("revoke_all_other_sessions_falls_back_to_rti", func(t *testing.T) {
		c := qt.New(t)
		keep, err := rtReg.Create(c.Context(), models.RefreshToken{
			TenantUserAwareEntityID: models.TenantUserAwareEntityID{
				TenantID: user.TenantID, UserID: user.ID,
			},
			TokenHash: "keep-via-rti-hash",
			ExpiresAt: time.Now().Add(time.Hour),
		})
		c.Assert(err, qt.IsNil)
		wipe, err := rtReg.Create(c.Context(), models.RefreshToken{
			TenantUserAwareEntityID: models.TenantUserAwareEntityID{
				TenantID: user.TenantID, UserID: user.ID,
			},
			TokenHash: "wipe-via-rti-hash",
			ExpiresAt: time.Now().Add(time.Hour),
		})
		c.Assert(err, qt.IsNil)

		rr := chi.NewRouter()
		rr.Route("/users/me", func(sub chi.Router) {
			sub.Use(func(next http.Handler) http.Handler {
				return http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
					ctx := appctx.WithUser(req.Context(), user)
					ctx = appctx.WithJWTClaims(ctx, jwt.MapClaims{"rti": keep.ID})
					next.ServeHTTP(w, req.WithContext(ctx))
				})
			})
			apiserver.UsersMe(apiserver.UsersMeParams{
				RefreshTokenRegistry: rtReg,
				LoginEventRegistry:   leReg,
			})(sub)
		})

		// NO ?keep_id=, NO refresh cookie — only the rti claim.
		req := httptest.NewRequest(http.MethodDelete, "/users/me/sessions", nil)
		w := httptest.NewRecorder()
		rr.ServeHTTP(w, req)
		c.Assert(w.Code, qt.Equals, http.StatusNoContent)

		stored, err := rtReg.Get(c.Context(), keep.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(stored.RevokedAt, qt.IsNil)

		wiped, err := rtReg.Get(c.Context(), wipe.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(wiped.RevokedAt, qt.IsNotNil)
	})

	// DELETE /sessions — #2126: when the current session can't be
	// identified (no ?keep_id=, no rti claim, no refresh cookie — exactly
	// the impersonation shape), the handler MUST refuse the wipe with 400
	// and leave every session intact rather than revoking all of them.
	t.Run("revoke_all_other_sessions_refuses_when_no_keep_id", func(t *testing.T) {
		c := qt.New(t)
		a, err := rtReg.Create(c.Context(), models.RefreshToken{
			TenantUserAwareEntityID: models.TenantUserAwareEntityID{
				TenantID: user.TenantID, UserID: user.ID,
			},
			TokenHash: "no-keep-a-hash",
			ExpiresAt: time.Now().Add(time.Hour),
		})
		c.Assert(err, qt.IsNil)
		b, err := rtReg.Create(c.Context(), models.RefreshToken{
			TenantUserAwareEntityID: models.TenantUserAwareEntityID{
				TenantID: user.TenantID, UserID: user.ID,
			},
			TokenHash: "no-keep-b-hash",
			ExpiresAt: time.Now().Add(time.Hour),
		})
		c.Assert(err, qt.IsNil)

		// NO ?keep_id=, NO refresh cookie, NO rti claim — the shared `r`
		// router injects the user but never sets a JWT claim, mirroring an
		// impersonation session.
		req := httptest.NewRequest(http.MethodDelete, "/users/me/sessions", nil)
		w := httptest.NewRecorder()
		r.ServeHTTP(w, req)
		c.Assert(w.Code, qt.Equals, http.StatusBadRequest)

		// Both sessions survive — nothing was revoked.
		storedA, err := rtReg.Get(c.Context(), a.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(storedA.RevokedAt, qt.IsNil)
		storedB, err := rtReg.Get(c.Context(), b.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(storedB.RevokedAt, qt.IsNil)
	})

	// GET /login-history — newest first, optional failed-count
	// hint populated.
	t.Run("login_history_newest_first", func(t *testing.T) {
		c := qt.New(t)
		req := httptest.NewRequest(http.MethodGet, "/users/me/login-history?limit=10", nil)
		w := httptest.NewRecorder()
		r.ServeHTTP(w, req)
		c.Assert(w.Code, qt.Equals, http.StatusOK)
		var resp apiserver.LoginHistoryResponse
		c.Assert(json.Unmarshal(w.Body.Bytes(), &resp), qt.IsNil)
		c.Assert(resp.Events, qt.HasLen, 2)
		// The bad_password row was created second so it sorts first.
		c.Assert(resp.Events[0].Outcome, qt.Equals, models.LoginOutcomeBadPassword)
		c.Assert(resp.Events[1].Outcome, qt.Equals, models.LoginOutcomeOK)
		c.Assert(resp.FailedLast7d, qt.Equals, 1)
	})
}

// A user who ends sessions leaves an audit row that names the session: the
// one that was ended, or the one that was kept when all others were ended.
func TestUsersMe_EndingSessionsWritesAnAuditRow(t *testing.T) {
	testCases := []struct {
		name string
		// path is what follows /sessions for the session with the given id.
		path       func(id string) string
		wantAction string
	}{
		{
			name:       "one session",
			path:       func(id string) string { return "/" + id },
			wantAction: "session_revoke",
		},
		{
			name:       "all other sessions",
			path:       func(id string) string { return "?keep_id=" + id },
			wantAction: "session_revoke_others",
		},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			env := newSessionAuditEnv(c)

			c.Assert(env.delete(tc.path(env.sessionID)).Code, qt.Equals, http.StatusNoContent)

			rows, err := env.audit.List(context.Background())
			c.Assert(err, qt.IsNil)
			c.Assert(rows, qt.HasLen, 1)
			c.Assert(rows[0].Action, qt.Equals, tc.wantAction)
			c.Assert(rows[0].Success, qt.IsTrue)
			c.Assert(rows[0].UserID, qt.DeepEquals, &env.user.ID)
			c.Assert(rows[0].TenantID, qt.DeepEquals, &env.user.TenantID)
			c.Assert(rows[0].EntityType, qt.DeepEquals, new("session"))
			c.Assert(rows[0].EntityID, qt.DeepEquals, &env.sessionID)
		})
	}
}

func TestUsersMe_UnknownSessionWritesNoAuditRow(t *testing.T) {
	c := qt.New(t)
	env := newSessionAuditEnv(c)

	c.Assert(env.delete("/someone-elses").Code, qt.Equals, http.StatusNotFound)

	rows, err := env.audit.List(context.Background())
	c.Assert(err, qt.IsNil)
	c.Assert(rows, qt.HasLen, 0)
}

// sessionAuditEnv is /users/me with an audit log, for a user with one session.
type sessionAuditEnv struct {
	audit     *memory.AuditLogRegistry
	user      *models.User
	sessionID string
	router    http.Handler
}

func newSessionAuditEnv(c *qt.C) sessionAuditEnv {
	c.Helper()
	env := sessionAuditEnv{
		audit: memory.NewAuditLogRegistry(),
		user: &models.User{TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "user-1"}, TenantID: "tenant-1",
		}},
	}
	tokens := memory.NewRefreshTokenRegistry()
	token, err := tokens.Create(context.Background(), models.RefreshToken{
		TenantUserAwareEntityID: models.TenantUserAwareEntityID{TenantID: env.user.TenantID, UserID: env.user.ID},
		TokenHash:               "hash-1",
		ExpiresAt:               time.Now().Add(time.Hour),
	})
	c.Assert(err, qt.IsNil)
	env.sessionID = token.ID
	r := chi.NewRouter()
	r.Use(func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
			next.ServeHTTP(w, req.WithContext(appctx.WithUser(req.Context(), env.user)))
		})
	})
	apiserver.UsersMe(apiserver.UsersMeParams{
		RefreshTokenRegistry: tokens,
		LoginEventRegistry:   memory.NewLoginEventRegistry(),
		AuditService:         services.NewAuditService(env.audit),
	})(r)
	env.router = r
	return env
}

func (e sessionAuditEnv) delete(path string) *httptest.ResponseRecorder {
	rr := httptest.NewRecorder()
	e.router.ServeHTTP(rr, httptest.NewRequest(http.MethodDelete, "/sessions"+path, nil))
	return rr
}
