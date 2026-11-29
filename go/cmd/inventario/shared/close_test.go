package shared_test

import (
	"errors"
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
