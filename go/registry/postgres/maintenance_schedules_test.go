package postgres_test

import (
	"slices"
	"strings"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// distinctSchedule returns a maintenance schedule whose columns hold values no
// other column of the row holds.
func distinctSchedule(commodityID, title, nextDueAt string, intervalDays int, enabled bool) models.MaintenanceSchedule {
	return models.MaintenanceSchedule{
		CommodityID:  commodityID,
		Title:        title,
		IntervalDays: intervalDays,
		NextDueAt:    models.Date(nextDueAt),
		LastDoneAt:   models.ToPDate("2025-12-24"),
		Notes:        "notes on " + title,
		Enabled:      enabled,
	}
}

// createSchedule stores seed and returns the row as Get reads it back, after
// checking that the stored row holds the seeded values.
func createSchedule(c *qt.C, fx itemRowsFixture, set *registry.Set, seed models.MaintenanceSchedule) *models.MaintenanceSchedule {
	c.Helper()
	created, err := set.MaintenanceScheduleRegistry.Create(fx.ctx, seed)
	c.Assert(err, qt.IsNil)
	got, err := set.MaintenanceScheduleRegistry.Get(fx.ctx, created.ID)
	c.Assert(err, qt.IsNil)

	c.Assert(got.CommodityID, qt.Equals, seed.CommodityID)
	c.Assert(got.Title, qt.Equals, seed.Title)
	c.Assert(got.IntervalDays, qt.Equals, seed.IntervalDays)
	c.Assert(got.NextDueAt, qt.Equals, seed.NextDueAt)
	c.Assert(got.LastDoneAt, qt.DeepEquals, seed.LastDoneAt)
	c.Assert(got.Notes, qt.Equals, seed.Notes)
	c.Assert(got.Enabled, qt.Equals, seed.Enabled)
	return got
}

// TestMaintenanceScheduleRegistry_List lists the group's maintenance
// schedules. The schedule of an item in Trash and another group's schedule
// are left out, and every schedule that comes back must equal the stored row
// field by field.
func TestMaintenanceScheduleRegistry_List(t *testing.T) {
	c := qt.New(t)
	fx := newItemRowsFixture(t)

	first := createSchedule(c, fx, fx.setA, distinctSchedule(fx.first.ID, "Replace the filter", "2026-07-01", 90, true))
	second := createSchedule(c, fx, fx.setA, distinctSchedule(fx.second.ID, "Oil the chain", "2026-08-02", 30, false))
	createSchedule(c, fx, fx.setA, distinctSchedule(fx.third.ID, "Descale", "2026-09-03", 60, true))
	fx.trash(c, fx.third)
	createSchedule(c, fx, fx.setB, distinctSchedule(fx.otherGroup.ID, "Group B check", "2026-10-04", 365, true))

	want := []*models.MaintenanceSchedule{first, second}
	slices.SortFunc(want, func(a, b *models.MaintenanceSchedule) int { return strings.Compare(a.ID, b.ID) })

	got, err := fx.setA.MaintenanceScheduleRegistry.List(fx.ctx)
	c.Assert(err, qt.IsNil)
	// List has no defined order.
	slices.SortFunc(got, func(a, b *models.MaintenanceSchedule) int { return strings.Compare(a.ID, b.ID) })
	c.Assert(got, qt.DeepEquals, want)
}

// TestMaintenanceScheduleRegistry_ListByCommodity lists one item's schedules,
// soonest due first and by title on a tie. Another item's schedule is left
// out, and a trashed item keeps its schedules. Every schedule must equal the
// stored row field by field.
func TestMaintenanceScheduleRegistry_ListByCommodity(t *testing.T) {
	c := qt.New(t)
	fx := newItemRowsFixture(t)

	later := createSchedule(c, fx, fx.setA, distinctSchedule(fx.first.ID, "Annual service", "2026-12-01", 365, true))
	soonB := createSchedule(c, fx, fx.setA, distinctSchedule(fx.first.ID, "Clean the vents", "2026-05-01", 30, false))
	soonA := createSchedule(c, fx, fx.setA, distinctSchedule(fx.first.ID, "Check the belt", "2026-05-01", 45, true))
	createSchedule(c, fx, fx.setA, distinctSchedule(fx.second.ID, "Other item check", "2026-01-01", 10, true))
	trashed := createSchedule(c, fx, fx.setA, distinctSchedule(fx.third.ID, "Trashed item check", "2026-02-01", 20, true))
	fx.trash(c, fx.third)

	testCases := []struct {
		name        string
		commodityID string
		want        []*models.MaintenanceSchedule
	}{
		{name: "soonest due first, title breaks a tie", commodityID: fx.first.ID, want: []*models.MaintenanceSchedule{soonA, soonB, later}},
		{name: "item in Trash keeps its schedules", commodityID: fx.third.ID, want: []*models.MaintenanceSchedule{trashed}},
	}
	for _, tc := range testCases {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			got, err := fx.setA.MaintenanceScheduleRegistry.ListByCommodity(fx.ctx, tc.commodityID)
			c.Assert(err, qt.IsNil)
			c.Assert(got, qt.DeepEquals, tc.want)
		})
	}
}
