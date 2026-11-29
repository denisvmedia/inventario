package memory_test

import (
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/registry/registrytest"
)

func TestTimestampContract_Memory(t *testing.T) {
	registrytest.RunTimestampContract(t, func(t *testing.T) registrytest.TimestampEnv {
		c := qt.New(t)
		fs := memory.NewFactorySet()

		user, err := fs.UserRegistry.Create(t.Context(), models.User{
			TenantAwareEntityID: models.TenantAwareEntityID{TenantID: "tenant-1"},
			Email:               "timestamps@example.com",
			Name:                "Timestamps",
			IsActive:            true,
		})
		c.Assert(err, qt.IsNil)
		group, err := fs.LocationGroupRegistry.Create(t.Context(), models.LocationGroup{
			TenantAwareEntityID: models.TenantAwareEntityID{TenantID: user.TenantID},
			Name:                "Timestamps",
			Slug:                "timestamps",
			Status:              models.LocationGroupStatusActive,
			CreatedBy:           user.ID,
			GroupCurrency:       "USD",
		})
		c.Assert(err, qt.IsNil)

		ctx := appctx.WithGroup(appctx.WithUser(t.Context(), user), group)
		set, err := fs.CreateUserRegistrySet(ctx)
		c.Assert(err, qt.IsNil)
		return registrytest.TimestampEnv{Ctx: ctx, Set: set, User: user, GroupID: group.ID}
	})
}
