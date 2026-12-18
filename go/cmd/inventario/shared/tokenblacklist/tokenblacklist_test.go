package tokenblacklist_test

import (
	"bytes"
	"context"
	"io"
	"testing"
	"time"

	"github.com/alicebob/miniredis/v2"
	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/cmd/inventario/shared/tokenblacklist"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services/admin"
)

func TestConnect_WithoutAURLWiresNothing(t *testing.T) {
	c := qt.New(t)
	svc := admin.NewServiceWithFactorySet(memory.NewFactorySet())

	connected, closeFn, err := tokenblacklist.Connect(context.Background(), tokenblacklist.Config{RedisURL: "  "}, svc, io.Discard)

	c.Assert(err, qt.IsNil)
	c.Assert(connected, qt.IsFalse)
	c.Assert(closeFn(), qt.IsNil)
}

func TestConnect_RefusesAURLThatIsNotRedis(t *testing.T) {
	c := qt.New(t)
	svc := admin.NewServiceWithFactorySet(memory.NewFactorySet())

	_, _, err := tokenblacklist.Connect(context.Background(), tokenblacklist.Config{RedisURL: "http://:secret@example.test"}, svc, io.Discard)

	c.Assert(err, qt.ErrorIs, tokenblacklist.ErrUnreachable)
	c.Assert(err, qt.Not(qt.ErrorMatches), ".*secret.*")
}

// connectAt connects to a Redis whose clock reads now plus offset and returns
// what Connect wrote to stderr.
func connectAt(c *qt.C, offset time.Duration) string {
	c.Helper()
	mr := miniredis.RunT(c.TB)
	mr.SetTime(time.Now().Add(offset))
	svc := admin.NewServiceWithFactorySet(memory.NewFactorySet())
	var stderr bytes.Buffer

	connected, closeFn, err := tokenblacklist.Connect(context.Background(), tokenblacklist.Config{RedisURL: "redis://" + mr.Addr()}, svc, &stderr)

	c.Assert(err, qt.IsNil)
	c.Assert(connected, qt.IsTrue)
	c.Assert(closeFn(), qt.IsNil)
	return stderr.String()
}

func TestConnect_WarnsWhenTheClocksDiffer(t *testing.T) {
	c := qt.New(t)

	c.Assert(connectAt(c, 5*time.Second), qt.Matches, `Warning: the clock of this host is (4\.9|5|5\.1)s behind the clock of the token blacklist's Redis\. .*\n`)
	c.Assert(connectAt(c, -5*time.Second), qt.Matches, `Warning: the clock of this host is (4\.9|5|5\.1)s ahead of the clock of the token blacklist's Redis\. .*\n`)
}

func TestConnect_StaysQuietWhenTheClocksAgree(t *testing.T) {
	c := qt.New(t)

	c.Assert(connectAt(c, 0), qt.Equals, "")
}
