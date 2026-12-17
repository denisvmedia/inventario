package apiserver_test

import (
	"encoding/json"
	"net/http"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/internal/checkers"
	"go.5x5.cz/inventario/models"
)

// The back office tells an account that waits for its email confirmation
// from one an administrator has to activate: both are inactive, and only the
// first becomes active when its owner opens the link.

// adminUserState is what the back office reads about one account.
type adminUserState struct {
	IsActive                bool `json:"is_active"`
	AwaitsEmailConfirmation bool `json:"awaits_email_confirmation"`
}

// adminDetailState reads the account through GET /admin/users/{id}.
func (e activationEnv) adminDetailState(c *qt.C, user *models.User) adminUserState {
	c.Helper()
	rr := doAdminJSONRequest(c.TB.(*testing.T), e.handler, http.MethodGet, "/api/v1/admin/users/"+user.ID, e.adminToken, nil)
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
	var body struct {
		Data adminUserState `json:"data"`
	}
	c.Assert(json.Unmarshal(rr.Body.Bytes(), &body), qt.IsNil)
	return body.Data
}

// adminListStates reads every account of the tenant through GET
// /admin/tenants/{id}/users, keyed by email.
func (e activationEnv) adminListStates(c *qt.C) map[string]adminUserState {
	c.Helper()
	rr := doAdminJSONRequest(c.TB.(*testing.T), e.handler, http.MethodGet,
		"/api/v1/admin/tenants/"+e.tenantID+"/users?per_page=100", e.adminToken, nil)
	c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
	var body struct {
		Data []struct {
			Email string `json:"email"`
			adminUserState
		} `json:"data"`
	}
	c.Assert(json.Unmarshal(rr.Body.Bytes(), &body), qt.IsNil)
	states := make(map[string]adminUserState, len(body.Data))
	for _, row := range body.Data {
		states[row.Email] = row.adminUserState
	}
	return states
}

func TestAdminUsers_ReportAnAccountThatAwaitsItsEmailConfirmation(t *testing.T) {
	c := qt.New(t)
	env := newActivationEnv(c, models.RegistrationModeOpen)
	unconfirmed := env.register(c, "unconfirmed@example.com")
	blocked := createTestUserDirect(c, env.params, env.tenantID, "blocked@example.com", false, false)
	active := createTestUserDirect(c, env.params, env.tenantID, "active@example.com", true, false)

	waiting := adminUserState{IsActive: false, AwaitsEmailConfirmation: true}
	inactive := adminUserState{IsActive: false, AwaitsEmailConfirmation: false}
	signsIn := adminUserState{IsActive: true, AwaitsEmailConfirmation: false}

	c.Assert(env.adminDetailState(c, unconfirmed), qt.Equals, waiting)
	c.Assert(env.adminDetailState(c, blocked), qt.Equals, inactive)
	c.Assert(env.adminDetailState(c, active), qt.Equals, signsIn)

	states := env.adminListStates(c)
	c.Assert(states[unconfirmed.Email], qt.Equals, waiting)
	c.Assert(states[blocked.Email], qt.Equals, inactive)
	c.Assert(states[active.Email], qt.Equals, signsIn)
}

// A sign-up that waits for an administrator's approval is inactive, and no
// email confirmation would activate it.
func TestAdminUsers_AnApprovalPendingAccountDoesNotAwaitItsEmailConfirmation(t *testing.T) {
	c := qt.New(t)
	env := newActivationEnv(c, models.RegistrationModeApproval)
	user := env.register(c, "waits-for-approval@example.com")

	want := adminUserState{IsActive: false, AwaitsEmailConfirmation: false}
	c.Assert(env.adminDetailState(c, user), qt.Equals, want)
	c.Assert(env.adminListStates(c)[user.Email], qt.Equals, want)
}

// Both actions the back office offers for such an account end the wait, and
// their receipts say so.
func TestAdminUsers_BlockAndActivateEndTheWaitForEmailConfirmation(t *testing.T) {
	tests := []struct {
		name   string
		action string
		body   map[string]any
		want   adminUserState
	}{
		{
			name:   "block",
			action: "block",
			body:   blockBody("not a real person", false),
			want:   adminUserState{IsActive: false, AwaitsEmailConfirmation: false},
		},
		{
			name:   "activate without the confirmation",
			action: "unblock",
			body:   unblockBody("known person"),
			want:   adminUserState{IsActive: true, AwaitsEmailConfirmation: false},
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			env := newActivationEnv(c, models.RegistrationModeOpen)
			user := env.register(c, "unconfirmed@example.com")

			rr := doAdminJSONRequest(t, env.handler, http.MethodPost,
				"/api/v1/admin/users/"+user.ID+"/"+tt.action, env.adminToken, tt.body)
			c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
			c.Assert(rr.Body.Bytes(), checkers.JSONPathEquals("$.data.attributes.is_active"), tt.want.IsActive)
			c.Assert(rr.Body.Bytes(), checkers.JSONPathEquals("$.data.attributes.awaits_email_confirmation"), tt.want.AwaitsEmailConfirmation)

			c.Assert(env.adminDetailState(c, user), qt.Equals, tt.want)
		})
	}
}
