package shared

import "time"

// UnknownTime is what FormatTime prints for a timestamp the row does not
// carry.
const UnknownTime = "<unknown>"

// FormatTime formats t with layout, or returns UnknownTime when t is the zero
// time. A row whose created_at or updated_at holds the zero time records no
// real moment, and printing it as year 1 reads as a real date.
func FormatTime(t time.Time, layout string) string {
	if t.IsZero() {
		return UnknownTime
	}
	return t.Format(layout)
}
