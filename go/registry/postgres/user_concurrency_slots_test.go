package postgres_test

import (
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
)

// CleanupExpiredSlots removes the slots created before the bound it is given
// and keeps the newer ones (#3134).
func TestUserConcurrencySlotRegistry_CleanupExpiredSlots(t *testing.T) {
	c := qt.New(t)
	fx := newFileLinkPGFixture(t)
	slots := fx.factorySet.UserConcurrencySlotRegistryFactory.CreateServiceRegistry()

	create := func(name string, createdAt time.Time) string {
		job, err := fx.set.ThumbnailGenerationJobRegistry.Create(fx.ctx, models.ThumbnailGenerationJob{
			FileID:      fx.file(c, name, 1).ID,
			Status:      models.ThumbnailStatusPending,
			MaxAttempts: 3,
		})
		c.Assert(err, qt.IsNil)
		_, err = fx.set.UserConcurrencySlotRegistry.Create(fx.ctx, models.UserConcurrencySlot{
			JobID:     job.ID,
			Status:    models.SlotStatusActive,
			CreatedAt: createdAt,
		})
		c.Assert(err, qt.IsNil)
		return job.ID
	}
	// The old slot is past the bound by minutes, not hours, so a cleanup that
	// keeps a longer cutoff of its own keeps the slot and fails the test.
	create("slot-old", models.DBTime(time.Now().Add(-20*time.Minute)))
	newJob := create("slot-new", models.DBTime(time.Now()))

	c.Assert(slots.CleanupExpiredSlots(fx.ctx, 10*time.Minute), qt.IsNil)

	held, err := slots.GetUserSlots(fx.ctx, fx.user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(held, qt.HasLen, 1)
	c.Assert(held[0].JobID, qt.Equals, newJob)
}
