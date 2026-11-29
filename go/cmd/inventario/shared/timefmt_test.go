package shared_test

import (
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/cmd/inventario/shared"
)

func TestFormatTime(t *testing.T) {
	tests := []struct {
		name string
		in   time.Time
		want string
	}{
		{name: "a stored time", in: time.Date(2026, time.November, 29, 7, 8, 9, 0, time.UTC), want: "2026-11-29 07:08:09"},
		{name: "the zero time", in: time.Time{}, want: shared.UnknownTime},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			c.Assert(shared.FormatTime(tt.in, "2006-01-02 15:04:05"), qt.Equals, tt.want)
		})
	}
}
