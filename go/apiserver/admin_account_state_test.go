package apiserver_test

import (
	"context"
	"net/http"
	"sync"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

const ownersNewPassword = "OwnersNewPassword456"

// ownerChangesAfterRead sets a new password and name for one account right
// after the first read of it returns, the way the owner's own change that
// commits between an administrator's read and write does.
type ownerChangesAfterRead struct {
	registry.UserRegistry
	userID string
	once   sync.Once
}

func (r *ownerChangesAfterRead) Get(ctx context.Context, id string) (*models.User, error) {
	user, err := r.UserRegistry.Get(ctx, id)
	if err == nil && id == r.userID {
		r.once.Do(func() {
			owner := *user
			must.Assert(owner.SetPassword(ownersNewPassword))
			owner.Name = "Renamed by the owner"
			must.Must(r.UserRegistry.UpdateFields(ctx, owner, registry.UserFieldPasswordHash, registry.UserFieldName))
		})
	}
	return user, err
}

func TestAdminBlockAndUnblock_KeepWhatTheOwnerChangedAfterTheRead(t *testing.T) {
	testCases := []struct {
		name       string
		active     bool
		path       string
		body       map[string]any
		wantActive bool
	}{
		{name: "block", active: true, path: "/block", body: blockBody("policy violation", false), wantActive: false},
		{name: "unblock", active: false, path: "/unblock", body: unblockBody("appeal accepted"), wantActive: true},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			params, tenantUser, _ := newParams()
			_, token := WithBackofficeAdmin(t, params)
			target := createTestUserDirect(c, params, tenantUser.TenantID, "owner@example.com", tc.active, false)
			users := params.FactorySet.UserRegistry
			params.FactorySet.UserRegistry = &ownerChangesAfterRead{UserRegistry: users, userID: target.ID}
			handler := apiserver.APIServer(params, &mockRestoreWorker{})

			rr := doAdminJSONRequest(t, handler, http.MethodPost,
				"/api/v1/admin/users/"+target.ID+tc.path, token, tc.body)

			c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf(rr.Body.String()))
			stored := must.Must(users.Get(context.Background(), target.ID))
			c.Assert(stored.IsActive, qt.Equals, tc.wantActive)
			c.Assert(stored.CheckPassword(ownersNewPassword), qt.IsTrue)
			c.Assert(stored.Name, qt.Equals, "Renamed by the owner")
		})
	}
}
