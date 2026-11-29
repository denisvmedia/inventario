package store

import (
	"time"

	"go.5x5.cz/inventario/models"
)

// stampCreated prepares the timestamps of a row about to be inserted. Insert
// names every db-tagged column, so a zero created_at or updated_at would
// replace the column's CURRENT_TIMESTAMP default with year 1.
func stampCreated[T any](entity *T, now time.Time) {
	if s, ok := any(entity).(models.CreateStamper); ok {
		s.StampCreated(now)
	}
}

// stampUpdated prepares the timestamps of a row about to be written over the
// stored one: by default the stored created_at is kept and updated_at becomes
// now (see models.UpdateStamper).
func stampUpdated[T any](entity, stored *T, now time.Time) {
	if s, ok := any(entity).(models.UpdateStamper[T]); ok {
		s.StampUpdated(now, stored)
	}
}
