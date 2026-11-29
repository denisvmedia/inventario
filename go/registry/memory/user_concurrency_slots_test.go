package memory_test

import (
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/memory"
)

// CleanupExpiredSlots removes the slots created before the bound it is given
// and keeps the newer ones (#3134).
func TestUserConcurrencySlotRegistry_CleanupExpiredSlots(t *testing.T) {
	c := qt.New(t)
	ctx := c.Context()
	slots := memory.NewUserConcurrencySlotRegistryFactory().CreateServiceRegistry()

	create := func(jobID string, createdAt time.Time) {
		_, err := slots.Create(ctx, models.UserConcurrencySlot{
			TenantUserAwareEntityID: models.TenantUserAwareEntityID{TenantID: "tenant-1", UserID: "user-1"},
			JobID:                   jobID,
			Status:                  models.SlotStatusActive,
			CreatedAt:               createdAt,
		})
		c.Assert(err, qt.IsNil)
	}
	// The old slot is past the bound by minutes, not hours, so a cleanup that
	// keeps a longer cutoff of its own keeps the slot and fails the test.
	create("job-old", models.DBTime(time.Now().Add(-20*time.Minute)))
	create("job-new", models.DBTime(time.Now()))

	c.Assert(slots.CleanupExpiredSlots(ctx, 10*time.Minute), qt.IsNil)

	held, err := slots.GetUserSlots(ctx, "user-1")
	c.Assert(err, qt.IsNil)
	c.Assert(held, qt.HasLen, 1)
	c.Assert(held[0].JobID, qt.Equals, "job-new")
}
