package apiserver_test

import (
	"context"
	"net/http"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/internal/checkers"
	"go.5x5.cz/inventario/registry"
)

// stubGroupMover accepts every move without doing it.
type stubGroupMover struct{ calls int }

func (s *stubGroupMover) MoveCommodityToGroup(_ context.Context, req registry.CommodityGroupMove) (*registry.CommodityGroupMoveResult, error) {
	s.calls++
	return nil, registry.ErrNotFound
}

// The move names a target group in the body, so the checks of the path's
// group are not enough: the target must be a group the user may add items to.
func TestCommodityGroupMove_Authz(t *testing.T) {
	c := qt.New(t)
	env := newFilesAuthzEnv(c)
	item := bulkAuthzItem(c, env)
	move := "/commodities/" + item.ID + "/move-to-group"

	c.Run("without a mover the server says it cannot move", func(c *qt.C) {
		rr := postBulk(c, env, env.ownerGroup.Slug, move, env.ownerToken, "commodities",
			map[string]any{"target_group": env.otherGroupSlug})
		c.Assert(rr.Code, qt.Equals, http.StatusBadRequest, qt.Commentf("body=%s", rr.Body.String()))
		c.Check(rr.Body.String(), checkers.JSONPathEquals("$.errors[0].code"), "group_move.unavailable")
	})

	mover := &stubGroupMover{}
	env.params.FactorySet.CommodityGroupMover = mover
	defer func() { env.params.FactorySet.CommodityGroupMover = nil }()

	c.Run("the owner cannot move into a group they are not in", func(c *qt.C) {
		rr := postBulk(c, env, env.ownerGroup.Slug, move, env.ownerToken, "commodities",
			map[string]any{"target_group": env.otherGroupSlug})
		c.Assert(rr.Code, qt.Equals, http.StatusUnprocessableEntity, qt.Commentf("body=%s", rr.Body.String()))
		c.Check(rr.Body.String(), checkers.JSONPathEquals("$.errors[0].code"), "group_move.target_not_found")
	})

	c.Run("nor into the item's own group", func(c *qt.C) {
		rr := postBulk(c, env, env.ownerGroup.Slug, move, env.ownerToken, "commodities",
			map[string]any{"target_group": env.ownerGroup.Slug})
		c.Assert(rr.Code, qt.Equals, http.StatusUnprocessableEntity, qt.Commentf("body=%s", rr.Body.String()))
		c.Check(rr.Body.String(), checkers.JSONPathEquals("$.errors[0].code"), "group_move.same_group")
	})

	c.Run("a neighbour cannot reach the owner's item", func(c *qt.C) {
		rr := postBulk(c, env, env.ownerGroup.Slug, move, env.otherGroupTok, "commodities",
			map[string]any{"target_group": env.otherGroupSlug})
		c.Assert(rr.Code, qt.Equals, http.StatusForbidden, qt.Commentf("body=%s", rr.Body.String()))
	})

	c.Run("a body without a target group is refused", func(c *qt.C) {
		rr := postBulk(c, env, env.ownerGroup.Slug, move, env.ownerToken, "commodities", map[string]any{})
		c.Assert(rr.Code, qt.Equals, http.StatusUnprocessableEntity, qt.Commentf("body=%s", rr.Body.String()))
	})

	c.Run("bulk: a group the owner is not in", func(c *qt.C) {
		rr := postBulk(c, env, env.ownerGroup.Slug, "/commodities/bulk-move-to-group", env.ownerToken, "commodities",
			map[string]any{"ids": []string{item.ID}, "target_group": env.otherGroupSlug})
		c.Assert(rr.Code, qt.Equals, http.StatusUnprocessableEntity, qt.Commentf("body=%s", rr.Body.String()))
		c.Check(rr.Body.String(), checkers.JSONPathEquals("$.errors[0].code"), "group_move.target_not_found")
	})

	c.Assert(mover.calls, qt.Equals, 0)
	c.Assert(ownerItem(c, env, item.ID).GroupID, qt.Equals, env.ownerGroup.ID)
}
