package memory

import (
	"time"

	"go.5x5.cz/inventario/models"
)

// stampCreated prepares the timestamps of a new row as the postgres store does
// on insert (see models.CreateStamper), so both backends return the same
// values for a row. A registry with its own map calls it before storing the
// row; the base Registry calls it in Create.
func stampCreated[T any](item *T, now time.Time) {
	if s, ok := any(item).(models.CreateStamper); ok {
		s.StampCreated(now)
	}
}

// stampUpdated prepares the timestamps of a row about to replace stored, as
// the postgres store does on update (see models.UpdateStamper).
func stampUpdated[T any](item, stored *T, now time.Time) {
	if s, ok := any(item).(models.UpdateStamper[T]); ok {
		s.StampUpdated(now, stored)
	}
}
