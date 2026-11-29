package postgres_test

import (
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
)

// TestCommodityEventRegistry_List lists the group's events: newest first, with
// another group's event left out by RLS. Every event must equal the stored row
// field by field, the JSONB payloads included, so a column scanned into the
// wrong field fails the test.
func TestCommodityEventRegistry_List(t *testing.T) {
	c := qt.New(t)
	fx := newItemRowsFixture(t)

	seeds := []models.CommodityEvent{
		{
			CommodityID: fx.first.ID,
			Kind:        models.CommodityEventKindMoved,
			OccurredAt:  time.Date(2026, 3, 1, 10, 0, 0, 123456789, time.UTC),
			Before:      models.CommodityEventPayload{"area_id": "area-before", "count": float64(2)},
			After:       models.CommodityEventPayload{"area_id": "area-after", "detail": map[string]any{"shelf": "top"}},
			Note:        "moved to the garage",
		},
		{
			CommodityID: fx.second.ID,
			Kind:        models.CommodityEventKindPriceChanged,
			OccurredAt:  time.Date(2026, 3, 2, 11, 0, 0, 234567891, time.UTC),
			Before:      models.CommodityEventPayload{"current_price": "10.00"},
			After:       models.CommodityEventPayload{"current_price": "12.50", "repriced": true},
			Note:        "price went up",
		},
		{
			CommodityID: fx.first.ID,
			Kind:        models.CommodityEventKindStatusChanged,
			OccurredAt:  time.Date(2026, 2, 28, 9, 0, 0, 345678912, time.UTC),
			Before:      models.CommodityEventPayload{"status": "in_use"},
			After:       models.CommodityEventPayload{"status": "lost"},
			Note:        "could not find it",
		},
	}
	stored := make([]*models.CommodityEvent, len(seeds))
	for i, seed := range seeds {
		created, err := fx.setA.CommodityEventRegistry.Create(fx.ctx, seed)
		c.Assert(err, qt.IsNil)
		got, err := fx.setA.CommodityEventRegistry.Get(fx.ctx, created.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(got.CommodityID, qt.Equals, seed.CommodityID)
		c.Assert(got.Kind, qt.Equals, seed.Kind)
		c.Assert(got.OccurredAt, qt.DeepEquals, models.DBTime(seed.OccurredAt))
		c.Assert(got.Before, qt.DeepEquals, seed.Before)
		c.Assert(got.After, qt.DeepEquals, seed.After)
		c.Assert(got.Note, qt.Equals, seed.Note)
		stored[i] = got
	}

	_, err := fx.setB.CommodityEventRegistry.Create(fx.ctx, models.CommodityEvent{
		CommodityID: fx.otherGroup.ID,
		Kind:        models.CommodityEventKindCreated,
		OccurredAt:  time.Date(2026, 3, 3, 12, 0, 0, 0, time.UTC),
		Note:        "group B event",
	})
	c.Assert(err, qt.IsNil)

	got, err := fx.setA.CommodityEventRegistry.List(fx.ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(got, qt.DeepEquals, []*models.CommodityEvent{stored[1], stored[0], stored[2]})
}
