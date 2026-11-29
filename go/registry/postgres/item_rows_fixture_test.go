package postgres_test

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// itemRowsFixture is the item hierarchy the tests of item-owned rows (events,
// services, maintenance schedules, supply links) seed their rows under: three
// items in the test group, one of which a test may move to Trash, and one item
// in a second group of the same tenant.
type itemRowsFixture struct {
	ctx                  context.Context
	user                 *models.User
	setA, setB           *registry.Set
	first, second, third *models.Commodity
	otherGroup           *models.Commodity
}

func newItemRowsFixture(t *testing.T) itemRowsFixture {
	t.Helper()
	c := qt.New(t)

	setA, cleanup := setupTestRegistrySet(t)
	t.Cleanup(cleanup)
	user := getTestUser(c, setA)
	ctx := appctx.WithUser(c.Context(), user)

	location := createTestLocation(c, setA)
	area := createTestArea(c, setA, location.ID)

	setB, _ := newSecondGroupSet(t, user)
	locationB, err := setB.LocationRegistry.Create(ctx, models.Location{Name: "Group B location"})
	c.Assert(err, qt.IsNil)
	areaB, err := setB.AreaRegistry.Create(ctx, models.Area{Name: "Group B area", LocationID: locationB.ID})
	c.Assert(err, qt.IsNil)

	return itemRowsFixture{
		ctx:        ctx,
		user:       user,
		setA:       setA,
		setB:       setB,
		first:      createTestCommodity(c, setA, area.ID),
		second:     createTestCommodity(c, setA, area.ID),
		third:      createTestCommodity(c, setA, area.ID),
		otherGroup: createTestCommodity(c, setB, areaB.ID),
	}
}

// trash moves item to Trash.
func (fx itemRowsFixture) trash(c *qt.C, item *models.Commodity) {
	c.Helper()
	_, err := fx.setA.CommodityRegistry.Trash(fx.ctx, item.ID, fx.user.ID, time.Now())
	c.Assert(err, qt.IsNil)
}
