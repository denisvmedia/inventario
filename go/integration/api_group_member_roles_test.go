package integration_test

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services"
)

// TestAPIGroupMemberRoles_RequestsAtTheSameTime: two owners of a group change
// each other to admin at the same time. Both requests pass the role check of
// the route, and the change that comes second is refused, because its caller
// is an administrator by then and the other member is an owner.
func TestAPIGroupMemberRoles_RequestsAtTheSameTime(t *testing.T) {
	server, fs, owner, _, jwtSecret, cleanup := setupTestAPIServer(t)
	defer cleanup()
	c := qt.New(t)
	ctx := context.Background()
	groupService := services.NewGroupService(fs.LocationGroupRegistry, fs.GroupMembershipRegistry, fs.GroupInviteRegistry)

	type answer struct {
		status int
		body   string
		err    error
	}
	changeToAdmin := func(caller, target *models.User) answer {
		token, err := generateJWTToken(caller, jwtSecret)
		if err != nil {
			return answer{err: err}
		}
		resp, err := makeAuthenticatedRequest(http.MethodPatch,
			server.URL+"/api/v1/groups/"+owner.group.ID+"/members/"+target.ID,
			[]byte(`{"data":{"type":"memberships","attributes":{"role":"admin"}}}`), token)
		if err != nil {
			return answer{err: err}
		}
		defer resp.Body.Close()
		body, err := io.ReadAll(resp.Body)
		return answer{status: resp.StatusCode, body: string(body), err: err}
	}

	for round := range 5 {
		var pair [2]*models.User
		for i := range pair {
			pair[i] = mustCreateAPIUser(c, fs, owner.user.TenantID, fmt.Sprintf("owner-%d-%d-%d@api-test.com", round, i, time.Now().UnixNano()))
			must.Must(groupService.AddMember(ctx, owner.user.TenantID, owner.group.ID, pair[i].ID, models.GroupRoleOwner))
		}

		var answers [2]answer
		start := make(chan struct{})
		var wg sync.WaitGroup
		for i := range pair {
			wg.Go(func() {
				<-start
				answers[i] = changeToAdmin(pair[i], pair[1-i])
			})
		}
		close(start)
		wg.Wait()

		first, second := answers[0], answers[1]
		if first.status != http.StatusOK {
			first, second = second, first
		}
		c.Assert(first.err, qt.IsNil)
		c.Assert(second.err, qt.IsNil)
		c.Assert(first.status, qt.Equals, http.StatusOK, qt.Commentf("body=%s", first.body))
		c.Assert(second.status, qt.Equals, http.StatusForbidden, qt.Commentf("body=%s", second.body))
		var refusal struct {
			Errors []struct {
				Code string `json:"code"`
			} `json:"errors"`
		}
		c.Assert(json.Unmarshal([]byte(second.body), &refusal), qt.IsNil)
		c.Assert(refusal.Errors, qt.HasLen, 1)
		c.Assert(refusal.Errors[0].Code, qt.Equals, "group.owner_required")
	}
}
