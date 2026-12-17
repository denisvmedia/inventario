package postgres_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// The type and warranty counts read the caller's group only: an item of
// another group of the same tenant shows in neither.
func TestCommodityCounts_Postgres_StayInTheGroup(t *testing.T) {
	c := qt.New(t)
	fx := newTagPGFixture(t)

	seed := func(ctx context.Context, set *registry.Set, areaID string, item models.Commodity) {
		item.ShortName = item.Name
		item.AreaID = new(areaID)
		item.Count = 1
		item.OriginalPriceCurrency = "USD"
		item.Status = models.CommodityStatusInUse
		_, err := set.CommodityRegistry.Create(ctx, item)
		c.Assert(err, qt.IsNil, qt.Commentf("seeding %s", item.Name))
	}
	seed(fx.ctxA, fx.groupASet, fx.areaAID, models.Commodity{Name: "Chair", Type: models.CommodityTypeFurniture})
	seed(fx.ctxB, fx.groupBSet, fx.areaBID, models.Commodity{
		Name: "Laptop", Type: models.CommodityTypeElectronics, WarrantyExpiresAt: models.ToPDate("2099-01-01"),
	})

	for _, tc := range []struct {
		name       string
		ctx        context.Context
		set        *registry.Set
		types      map[models.CommodityType]int
		warranties registry.CommodityWarrantyCounts
	}{
		{
			name:       "group A",
			ctx:        fx.ctxA,
			set:        fx.groupASet,
			types:      map[models.CommodityType]int{models.CommodityTypeFurniture: 1},
			warranties: registry.CommodityWarrantyCounts{None: 1},
		},
		{
			name:       "group B",
			ctx:        fx.ctxB,
			set:        fx.groupBSet,
			types:      map[models.CommodityType]int{models.CommodityTypeElectronics: 1},
			warranties: registry.CommodityWarrantyCounts{Active: 1},
		},
	} {
		c.Run(tc.name, func(c *qt.C) {
			types, err := tc.set.CommodityRegistry.CountTypes(tc.ctx, registry.CommodityListOptions{IncludeInactive: true})
			c.Assert(err, qt.IsNil)
			c.Check(types, qt.DeepEquals, tc.types)

			warranties, err := tc.set.CommodityRegistry.CountWarrantyStatuses(tc.ctx, registry.CommodityListOptions{})
			c.Assert(err, qt.IsNil)
			c.Check(warranties, qt.DeepEquals, tc.warranties)
		})
	}
}
