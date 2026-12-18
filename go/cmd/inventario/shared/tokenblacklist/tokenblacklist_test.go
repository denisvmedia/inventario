package tokenblacklist_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/cmd/inventario/shared/tokenblacklist"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/services/admin"
)

func TestConnect_WithoutAURLWiresNothing(t *testing.T) {
	c := qt.New(t)
	svc := admin.NewServiceWithFactorySet(memory.NewFactorySet())

	connected, closeFn, err := tokenblacklist.Connect(context.Background(), tokenblacklist.Config{RedisURL: "  "}, svc)

	c.Assert(err, qt.IsNil)
	c.Assert(connected, qt.IsFalse)
	c.Assert(closeFn(), qt.IsNil)
}

func TestConnect_RefusesAURLThatIsNotRedis(t *testing.T) {
	c := qt.New(t)
	svc := admin.NewServiceWithFactorySet(memory.NewFactorySet())

	_, _, err := tokenblacklist.Connect(context.Background(), tokenblacklist.Config{RedisURL: "http://:secret@example.test"}, svc)

	c.Assert(err, qt.ErrorIs, tokenblacklist.ErrUnreachable)
	c.Assert(err, qt.Not(qt.ErrorMatches), ".*secret.*")
}
