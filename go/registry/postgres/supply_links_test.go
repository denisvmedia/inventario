package postgres_test

import (
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
)

// TestSupplyLinkRegistry_ListByCommodity lists one item's supply links in
// their sort order. Another item's link is left out, and every link must
// equal the stored row field by field.
func TestSupplyLinkRegistry_ListByCommodity(t *testing.T) {
	c := qt.New(t)
	fx := newItemRowsFixture(t)

	create := func(seed models.SupplyLink) *models.SupplyLink {
		c.Helper()
		created, err := fx.setA.SupplyLinkRegistry.Create(fx.ctx, seed)
		c.Assert(err, qt.IsNil)
		got, err := fx.setA.SupplyLinkRegistry.Get(fx.ctx, created.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(got.CommodityID, qt.Equals, seed.CommodityID)
		c.Assert(got.Label, qt.Equals, seed.Label)
		c.Assert(got.URL, qt.Equals, seed.URL)
		c.Assert(got.Notes, qt.Equals, seed.Notes)
		c.Assert(got.SortOrder, qt.Equals, seed.SortOrder)
		return got
	}

	// Written out of sort order, so the result's order comes from sort_order.
	bags := create(models.SupplyLink{CommodityID: fx.first.ID, Label: "Vacuum bags", URL: "https://shop.example.com/bags", Notes: "pack of ten", SortOrder: 2})
	filter := create(models.SupplyLink{CommodityID: fx.first.ID, Label: "HEPA filter", URL: "https://shop.example.com/filter", Notes: "replace yearly", SortOrder: 0})
	brush := create(models.SupplyLink{CommodityID: fx.first.ID, Label: "Spare brush", URL: "https://shop.example.com/brush", Notes: "fits model 3", SortOrder: 1})
	other := create(models.SupplyLink{CommodityID: fx.second.ID, Label: "Ink cartridge", URL: "https://shop.example.com/ink", Notes: "black", SortOrder: 0})

	testCases := []struct {
		name        string
		commodityID string
		want        []*models.SupplyLink
	}{
		{name: "in sort order", commodityID: fx.first.ID, want: []*models.SupplyLink{filter, brush, bags}},
		{name: "the other item leaves the first item's links out", commodityID: fx.second.ID, want: []*models.SupplyLink{other}},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			got, err := fx.setA.SupplyLinkRegistry.ListByCommodity(fx.ctx, tc.commodityID)
			c.Assert(err, qt.IsNil)
			c.Assert(got, qt.DeepEquals, tc.want)
		})
	}
}
