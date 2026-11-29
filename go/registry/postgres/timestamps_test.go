package postgres_test

import (
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/registry/registrytest"
)

func TestTimestampContract_Postgres(t *testing.T) {
	registrytest.RunTimestampContract(t, func(t *testing.T) registrytest.TimestampEnv {
		c := qt.New(t)
		fx := newTagPGFixture(t)
		set, err := fx.factorySet.CreateUserRegistrySet(fx.ctxA)
		c.Assert(err, qt.IsNil)
		return registrytest.TimestampEnv{Ctx: fx.ctxA, Set: set, User: fx.user, GroupID: fx.groupAID}
	})
}
