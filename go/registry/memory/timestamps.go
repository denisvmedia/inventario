package memory

import "time"

// dbTime is t as the postgres registry stores it in a TIMESTAMP column: in
// UTC, to the microsecond. Both backends return the same value for a row.
func dbTime(t time.Time) time.Time {
	return t.UTC().Truncate(time.Microsecond)
}

// stampCreated prepares the timestamps of a new row as the postgres registry
// does: a zero one becomes now, and both become what that registry stores.
func stampCreated(createdAt, updatedAt *time.Time) {
	now := time.Now()
	for _, t := range []*time.Time{createdAt, updatedAt} {
		if t.IsZero() {
			*t = now
		}
		*t = dbTime(*t)
	}
}
