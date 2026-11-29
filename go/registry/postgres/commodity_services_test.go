package postgres_test

import (
	"slices"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/shopspring/decimal"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// distinctService returns a service record whose columns hold values no other
// column of the row holds.
func distinctService(commodityID, provider, sentAt string) models.CommodityService {
	return models.CommodityService{
		CommodityID:         commodityID,
		ProviderName:        provider,
		ProviderContact:     "contact of " + provider,
		Reason:              "reason given to " + provider,
		SentAt:              models.Date(sentAt),
		ExpectedReturnAt:    models.ToPDate("2026-06-30"),
		ReturnedAt:          models.ToPDate("2026-06-15"),
		CostAmount:          decimal.RequireFromString("149.95"),
		CostCurrency:        "CZK",
		ReminderSentOverdue: true,
		ReminderSentDueSoon: false,
	}
}

// createService stores seed and returns the row as Get reads it back, after
// checking that the stored row holds the seeded values.
func createService(c *qt.C, fx itemRowsFixture, set *registry.Set, seed models.CommodityService) *models.CommodityService {
	c.Helper()
	created, err := set.CommodityServiceRegistry.Create(fx.ctx, seed)
	c.Assert(err, qt.IsNil)
	got, err := set.CommodityServiceRegistry.Get(fx.ctx, created.ID)
	c.Assert(err, qt.IsNil)

	c.Assert(got.CommodityID, qt.Equals, seed.CommodityID)
	c.Assert(got.ProviderName, qt.Equals, seed.ProviderName)
	c.Assert(got.ProviderContact, qt.Equals, seed.ProviderContact)
	c.Assert(got.Reason, qt.Equals, seed.Reason)
	c.Assert(got.SentAt, qt.Equals, seed.SentAt)
	c.Assert(got.ExpectedReturnAt, qt.DeepEquals, seed.ExpectedReturnAt)
	c.Assert(got.ReturnedAt, qt.DeepEquals, seed.ReturnedAt)
	c.Assert(got.CostAmount.String(), qt.Equals, seed.CostAmount.String())
	c.Assert(got.CostCurrency, qt.Equals, seed.CostCurrency)
	c.Assert(got.ReminderSentOverdue, qt.Equals, seed.ReminderSentOverdue)
	c.Assert(got.ReminderSentDueSoon, qt.Equals, seed.ReminderSentDueSoon)
	return got
}

// TestCommodityServiceRegistry_List lists the group's service records. The
// record of an item in Trash and another group's record are left out, and
// every record that comes back must equal the stored row field by field.
func TestCommodityServiceRegistry_List(t *testing.T) {
	c := qt.New(t)
	fx := newItemRowsFixture(t)

	first := createService(c, fx, fx.setA, distinctService(fx.first.ID, "Repair Shop One", "2026-01-10"))
	second := createService(c, fx, fx.setA, distinctService(fx.second.ID, "Repair Shop Two", "2026-02-11"))
	createService(c, fx, fx.setA, distinctService(fx.third.ID, "Repair Shop Three", "2026-03-12"))
	fx.trash(c, fx.third)
	createService(c, fx, fx.setB, distinctService(fx.otherGroup.ID, "Group B Repairs", "2026-04-13"))

	want := []*models.CommodityService{first, second}
	slices.SortFunc(want, func(a, b *models.CommodityService) int { return strings.Compare(a.ID, b.ID) })

	got, err := fx.setA.CommodityServiceRegistry.List(fx.ctx)
	c.Assert(err, qt.IsNil)
	// List has no defined order.
	slices.SortFunc(got, func(a, b *models.CommodityService) int { return strings.Compare(a.ID, b.ID) })
	c.Assert(got, qt.DeepEquals, want)
}

// TestCommodityServiceRegistry_ListByCommodity lists one item's service
// records, most recently sent first. Another item's record is left out, and a
// trashed item keeps its records. Every record must equal the stored row field
// by field.
func TestCommodityServiceRegistry_ListByCommodity(t *testing.T) {
	c := qt.New(t)
	fx := newItemRowsFixture(t)

	older := createService(c, fx, fx.setA, distinctService(fx.first.ID, "Older Repairs", "2026-01-10"))
	newer := createService(c, fx, fx.setA, distinctService(fx.first.ID, "Newer Repairs", "2026-02-20"))
	createService(c, fx, fx.setA, distinctService(fx.second.ID, "Other Item Repairs", "2026-03-01"))
	trashed := createService(c, fx, fx.setA, distinctService(fx.third.ID, "Trashed Item Repairs", "2026-03-05"))
	fx.trash(c, fx.third)

	testCases := []struct {
		name        string
		commodityID string
		want        []*models.CommodityService
	}{
		{name: "most recently sent first", commodityID: fx.first.ID, want: []*models.CommodityService{newer, older}},
		{name: "item in Trash keeps its records", commodityID: fx.third.ID, want: []*models.CommodityService{trashed}},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			got, err := fx.setA.CommodityServiceRegistry.ListByCommodity(fx.ctx, tc.commodityID)
			c.Assert(err, qt.IsNil)
			c.Assert(got, qt.DeepEquals, tc.want)
		})
	}
}
