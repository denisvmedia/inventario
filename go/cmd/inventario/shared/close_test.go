package shared_test

import (
	"bytes"
	"errors"
	"log/slog"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/cmd/inventario/shared"
)

func TestCloseWithin_ReturnsTheCloseError(t *testing.T) {
	c := qt.New(t)
	closeErr := errors.New("close failed")

	err := shared.CloseWithin(func() error { return closeErr }, time.Minute)

	c.Assert(err, qt.ErrorIs, closeErr)
}

func TestCloseWithin_ReturnsNilWhenTheCloseSucceeds(t *testing.T) {
	c := qt.New(t)

	err := shared.CloseWithin(func() error { return nil }, time.Minute)

	c.Assert(err, qt.IsNil)
}

func TestCloseWithin_StopsWaitingAtTheTimeout(t *testing.T) {
	c := qt.New(t)
	release := make(chan struct{})
	c.Cleanup(func() { close(release) })

	err := shared.CloseWithin(func() error {
		<-release
		return nil
	}, 10*time.Millisecond)

	c.Assert(err, qt.ErrorIs, shared.ErrCloseTimedOut)
}

// A close that fails at exit is logged, not raised: the command's work is
// done, and its exit status reports that work.
func TestCloseDBBackends_LogsACloseError(t *testing.T) {
	c := qt.New(t)
	logs := captureSlog(c)

	shared.CloseDBBackends(func() error { return errors.New("close failed") })

	c.Assert(logs.String(), qt.Contains, "level=WARN")
	c.Assert(logs.String(), qt.Contains, "Failed to close the database connections")
	c.Assert(logs.String(), qt.Contains, "close failed")
}

// captureSlog swaps the default slog logger for one writing to a buffer for the
// duration of the test, returning the buffer.
func captureSlog(c *qt.C) *bytes.Buffer {
	var buf bytes.Buffer
	prev := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(&buf, &slog.HandlerOptions{Level: slog.LevelDebug})))
	c.Cleanup(func() { slog.SetDefault(prev) })
	return &buf
}
