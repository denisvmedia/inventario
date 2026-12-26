package services_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/shopspring/decimal"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services"
)

// fakeGroupMover records the move it was asked for and runs its validation
// on a fixed item.
type fakeGroupMover struct {
	got  registry.CommodityGroupMove
	item models.Commodity
}

func (f *fakeGroupMover) MoveCommodityToGroup(ctx context.Context, req registry.CommodityGroupMove) (*registry.CommodityGroupMoveResult, error) {
	f.got = req
	item := f.item
	if req.Validate != nil {
		if err := req.Validate(ctx, &item); err != nil {
			return nil, err
		}
	}
	return &registry.CommodityGroupMoveResult{Commodity: &item}, nil
}

type groupMoveEnv struct {
	fs     *registry.FactorySet
	mover  *fakeGroupMover
	svc    *services.CommodityGroupMoveService
	user   *models.User
	source *models.LocationGroup
}

func newGroupMoveEnv(c *qt.C) *groupMoveEnv {
	c.Helper()
	ctx := context.Background()
	fs := memory.NewFactorySet()
	tenant, err := fs.TenantRegistry.Create(ctx, models.Tenant{Name: "T", Slug: "t", Status: models.TenantStatusActive})
	c.Assert(err, qt.IsNil)
	user, err := fs.UserRegistry.Create(ctx, models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: tenant.ID},
		Email:               "owner@example.com", Name: "Owner", IsActive: true,
	})
	c.Assert(err, qt.IsNil)
	env := &groupMoveEnv{fs: fs, user: user, mover: &fakeGroupMover{}}
	env.source = env.group(c, "Home", "USD", models.LocationGroupStatusActive, models.GroupRoleUser)
	fs.CommodityGroupMover = env.mover
	env.svc = services.NewCommodityGroupMoveService(fs)
	return env
}

// group creates a group of the user's tenant; an empty role leaves the user
// out of it.
func (e *groupMoveEnv) group(c *qt.C, name string, currency models.Currency, status models.LocationGroupStatus, role models.GroupRole) *models.LocationGroup {
	c.Helper()
	ctx := context.Background()
	slug, err := models.GenerateGroupSlug()
	c.Assert(err, qt.IsNil)
	g, err := e.fs.LocationGroupRegistry.Create(ctx, models.LocationGroup{
		TenantAwareEntityID: models.TenantAwareEntityID{TenantID: e.user.TenantID},
		Name:                name, Slug: slug, Status: models.LocationGroupStatusActive, CreatedBy: e.user.ID, GroupCurrency: currency,
	})
	c.Assert(err, qt.IsNil)
	if role != "" {
		_, err = e.fs.GroupMembershipRegistry.Create(ctx, models.GroupMembership{
			TenantAwareEntityID: models.TenantAwareEntityID{TenantID: e.user.TenantID},
			GroupID:             g.ID, MemberUserID: e.user.ID, Role: role,
		})
		c.Assert(err, qt.IsNil)
	}
	g.Status = status
	g, err = e.fs.LocationGroupRegistry.Update(ctx, *g)
	c.Assert(err, qt.IsNil)
	return g
}

func TestCommodityGroupMoveService_ResolveTarget(t *testing.T) {
	c := qt.New(t)
	env := newGroupMoveEnv(c)
	editor := env.group(c, "Cottage", "USD", models.LocationGroupStatusActive, models.GroupRoleUser)
	viewer := env.group(c, "Parents", "USD", models.LocationGroupStatusActive, models.GroupRoleViewer)
	stranger := env.group(c, "Neighbours", "USD", models.LocationGroupStatusActive, "")
	deleting := env.group(c, "Old flat", "USD", models.LocationGroupStatusPendingDeletion, models.GroupRoleOwner)

	testCases := []struct {
		name    string
		slug    string
		wantErr error
	}{
		{name: "group the user edits", slug: editor.Slug},
		{name: "group the user only views", slug: viewer.Slug, wantErr: services.ErrGroupMoveTargetForbidden},
		{name: "group the user is not in", slug: stranger.Slug, wantErr: services.ErrGroupMoveTargetNotFound},
		{name: "group being deleted", slug: deleting.Slug, wantErr: services.ErrGroupMoveTargetNotFound},
		{name: "unknown slug", slug: "nope", wantErr: services.ErrGroupMoveTargetNotFound},
		{name: "the item's own group", slug: env.source.Slug, wantErr: registry.ErrSameGroup},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			got, err := env.svc.ResolveTarget(context.Background(), env.user, env.source, tc.slug)
			if tc.wantErr != nil {
				c.Assert(err, qt.ErrorIs, tc.wantErr)
				return
			}
			c.Assert(err, qt.IsNil)
			c.Assert(got.ID, qt.Equals, editor.ID)
		})
	}
}

// Without a mover (the memory backend) the move is not available.
func TestCommodityGroupMoveService_Unavailable(t *testing.T) {
	c := qt.New(t)
	env := newGroupMoveEnv(c)
	env.fs.CommodityGroupMover = nil
	c.Assert(env.svc.Available(), qt.IsFalse)
	_, err := env.svc.ResolveTarget(context.Background(), env.user, env.source, "any")
	c.Assert(err, qt.ErrorIs, services.ErrGroupMoveUnavailable)
}

// The item is validated with the target group's currency: an item whose only
// price is in the source currency fails in a group of another currency, and
// passes once the move gives its value in the target currency.
func TestCommodityGroupMoveService_Move_ValidatesInTargetCurrency(t *testing.T) {
	c := qt.New(t)
	env := newGroupMoveEnv(c)
	target := env.group(c, "Prague", "CZK", models.LocationGroupStatusActive, models.GroupRoleUser)
	env.mover.item = models.Commodity{
		Name: "Bike", ShortName: "Bike", Type: models.CommodityTypeEquipment, Count: 1, Status: models.CommodityStatusInUse,
		OriginalPrice: new(decimal.NewFromInt(500)), OriginalPriceCurrency: "USD", PurchaseDate: models.ToPDate("2024-01-01"),
	}

	_, err := env.svc.Move(context.Background(), services.GroupMoveRequest{
		User: env.user, Source: env.source, Target: target, CommodityID: "c1", AreaID: "a1",
	})
	c.Assert(err, qt.IsNotNil)

	env.mover.item.ConvertedOriginalPrice = new(decimal.NewFromInt(11000))
	prices := &registry.CommodityGroupMovePrices{ConvertedOriginalPrice: new(decimal.NewFromInt(11000))}
	_, err = env.svc.Move(context.Background(), services.GroupMoveRequest{
		User: env.user, Source: env.source, Target: target, CommodityID: "c1", AreaID: "a1", Prices: prices,
	})
	c.Assert(err, qt.IsNil)
	c.Check(env.mover.got.TenantID, qt.Equals, env.user.TenantID)
	c.Check(env.mover.got.SourceGroupID, qt.Equals, env.source.ID)
	c.Check(env.mover.got.TargetGroupID, qt.Equals, target.ID)
	c.Check(env.mover.got.UserID, qt.Equals, env.user.ID)
	c.Check(env.mover.got.TargetAreaID, qt.Equals, "a1")
	c.Check(env.mover.got.Prices, qt.Equals, prices)
}
