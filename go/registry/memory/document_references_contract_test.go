package memory_test

import (
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/registry/registrytest"
)

func TestDocumentReferenceContract_Memory(t *testing.T) {
	c := qt.New(t)
	ctx := appctx.WithUser(t.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{EntityID: models.EntityID{ID: "author"}, TenantID: "tenant"},
	})
	ctx = appctx.WithGroup(ctx, &models.LocationGroup{
		TenantAwareEntityID: models.TenantAwareEntityID{EntityID: models.EntityID{ID: "group"}, TenantID: "tenant"},
		GroupCurrency:       "USD",
	})
	set, err := memory.NewFactorySet().CreateUserRegistrySet(ctx)
	c.Assert(err, qt.IsNil)
	registrytest.RunDocumentReferenceContract(t, ctx, set)
	registrytest.RunDraftDocumentReferenceContract(t, ctx, set)
}
