package shared

import (
	"errors"
	"log/slog"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
)

// DBCloseTimeout is how long a command waits at exit for the database
// backends to close.
//
// The close refuses new statements at once, then waits for every connection
// a goroutine still holds: a statement that is running or a transaction that
// is open. A few goroutines outlive the command on purpose: an export, import
// or restore job, a thumbnail job, a tenant deletion started from the back
// office, an email sent after the response. Such work can run for minutes,
// and the exit ends it either way, so the close does not wait for it past
// this deadline. Five seconds lets a running statement finish, and the close
// adds at most that much to the shutdown.
const DBCloseTimeout = 5 * time.Second

// ErrCloseTimedOut is returned by CloseWithin when the close function is
// still running at the deadline.
var ErrCloseTimedOut = errx.NewSentinel("close did not finish in time")

// CloseWithin calls closeFn and waits at most timeout for it to return. On a
// timeout it returns ErrCloseTimedOut and leaves closeFn running in its
// goroutine, which ends with the process.
func CloseWithin(closeFn func() error, timeout time.Duration) error {
	done := make(chan error, 1)
	go func() { done <- closeFn() }()

	timer := time.NewTimer(timeout)
	defer timer.Stop()

	select {
	case err := <-done:
		return err
	case <-timer.C:
		return errxtrace.Classify(ErrCloseTimedOut, errx.Attrs("timeout", timeout))
	}
}

// CloseDBBackends closes the registry backends when a command exits, waiting
// at most DBCloseTimeout. It logs a failure as a warning instead of returning
// it: the command's work is done by then, the exit status reports that work,
// and nobody has to act on a connection that closes with the process.
func CloseDBBackends(cleanup func() error) {
	err := CloseWithin(cleanup, DBCloseTimeout)
	switch {
	case errors.Is(err, ErrCloseTimedOut):
		slog.Warn("Database connections still in use at exit; exiting without waiting for them",
			"timeout", DBCloseTimeout)
	case err != nil:
		slog.Warn("Failed to close the database connections", "error", err)
	}
}
