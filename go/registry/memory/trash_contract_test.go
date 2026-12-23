package memory_test

import (
	"testing"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/memory"
	"go.5x5.cz/inventario/registry/registrytest"
)

func TestTrashContract_Memory(t *testing.T) {
	registrytest.RunTrashContract(t, newMemoryTrashEnv)
}

func TestFilePickerContract_Memory(t *testing.T) {
	registrytest.RunFilePickerContract(t, newMemoryTrashEnv)
	t.Run("search in the library", func(t *testing.T) { registrytest.RunFileSearchContract(t, newMemoryTrashEnv) })
}

func TestCoverPhotoContract_Memory(t *testing.T) {
	registrytest.RunCoverPhotoContract(t, newMemoryTrashEnv)
}

func TestCountEachContract_Memory(t *testing.T) {
	registrytest.RunCountEachContract(t, newMemoryTrashEnv)
}

func TestMissingDataContract_Memory(t *testing.T) {
	registrytest.RunMissingDataContract(t, newMemoryTrashEnv)
}

func TestDraftMarkContract_Memory(t *testing.T) {
	registrytest.RunDraftMarkContract(t, newMemoryTrashEnv)
}

func TestBulkPatchContract_Memory(t *testing.T) {
	registrytest.RunBulkPatchContract(t, newMemoryTrashEnv)
}

func TestLocationFilterContract_Memory(t *testing.T) {
	registrytest.RunLocationFilterContract(t, newMemoryTrashEnv)
}

func TestItemDatesContract_Memory(t *testing.T) {
	registrytest.RunItemDatesContract(t, newMemoryTrashEnv)
}

func TestLoanDueContract_Memory(t *testing.T) {
	registrytest.RunLoanDueContract(t, newMemoryTrashEnv)
}

func TestTagRewriteContract_Memory(t *testing.T) {
	registrytest.RunTagRewriteContract(t, newMemoryTrashEnv)
}

// newMemoryTrashEnv returns registries scoped to one empty group, with two
// areas of one location to place items in and an area of a second location.
func newMemoryTrashEnv(t *testing.T) registrytest.TrashEnv {
	c := qt.New(t)

	ctx := appctx.WithUser(t.Context(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "user-1"},
			TenantID: "tenant-1",
		},
	})
	ctx = appctx.WithGroup(ctx, &models.LocationGroup{
		TenantAwareEntityID: models.TenantAwareEntityID{
			EntityID: models.EntityID{ID: "group-1"},
			TenantID: "tenant-1",
		},
		Slug:          "group-1",
		GroupCurrency: "USD",
	})

	fs := memory.NewFactorySet()
	set, err := fs.CreateUserRegistrySet(ctx)
	c.Assert(err, qt.IsNil)
	loc, err := set.LocationRegistry.Create(ctx, models.Location{Name: "Home", Address: "addr"})
	c.Assert(err, qt.IsNil)
	area, err := set.AreaRegistry.Create(ctx, models.Area{Name: "Shed", LocationID: loc.GetID()})
	c.Assert(err, qt.IsNil)
	other, err := set.AreaRegistry.Create(ctx, models.Area{Name: "Attic", LocationID: loc.GetID()})
	c.Assert(err, qt.IsNil)
	cottage, err := set.LocationRegistry.Create(ctx, models.Location{Name: "Cottage", Address: "lake"})
	c.Assert(err, qt.IsNil)
	boathouse, err := set.AreaRegistry.Create(ctx, models.Area{Name: "Boathouse", LocationID: cottage.GetID()})
	c.Assert(err, qt.IsNil)

	return registrytest.TrashEnv{
		Ctx:          ctx,
		Commodities:  set.CommodityRegistry,
		Files:        set.FileRegistry,
		ServiceFiles: fs.FileRegistryFactory.CreateServiceRegistry(),
		Tags:         set.TagRegistry,
		Loans:        set.CommodityLoanRegistry,
		Areas:        set.AreaRegistry,
		AreaID:       area.GetID(),
		OtherAreaID:  other.GetID(),

		LocationID:          loc.GetID(),
		ElsewhereLocationID: cottage.GetID(),
		ElsewhereAreaID:     boathouse.GetID(),
	}
}
