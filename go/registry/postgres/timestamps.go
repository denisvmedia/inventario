package postgres

import "time"

// dbTime is t as a TIMESTAMP column stores it: in UTC, to the microsecond.
// pgx writes the wall clock of a time into such a column, whatever its zone,
// and drops what is below a microsecond.
func dbTime(t time.Time) time.Time {
	return t.UTC().Truncate(time.Microsecond)
}

// stampCreated prepares the timestamps of a row about to be inserted. The
// store's Insert names every db-tagged column, so a zero time would replace
// the column default with year 1: a zero one becomes now, and both become
// what the column stores, so the caller gets back what a read returns.
func stampCreated(createdAt, updatedAt *time.Time) {
	now := time.Now()
	for _, t := range []*time.Time{createdAt, updatedAt} {
		if t.IsZero() {
			*t = now
		}
		*t = dbTime(*t)
	}
}
