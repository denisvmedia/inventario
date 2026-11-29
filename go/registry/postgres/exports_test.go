package postgres_test

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// TestExportRegistry_Postgres_DeleteClearsRestorePipeline is the #2118
// regression: restore_operations.export_id is a NOT NULL NO ACTION FK to
// exports(id), and restore_steps.restore_operation_id is a NO ACTION FK to
// restore_operations(id). Before the fix, ExportRegistry.Delete issued a
// bare DELETE FROM exports, which tripped the FK and 500'd for any user who
// had run a restore from that export. The fix clears the referencing restore
// pipeline (steps, then operations) inside the same transaction before the
// export row is removed. This test seeds an export with a restore_operation
// and a restore_step, then asserts Delete succeeds (no FK error) and all
// three rows are gone.
func TestExportRegistry_Postgres_DeleteClearsRestorePipeline(t *testing.T) {
	c := qt.New(t)

	set, _ := setupTestRegistrySet(t)
	user := getTestUser(c, set)

	ctx := appctx.WithUser(context.Background(), user)

	// Seed an export.
	export, err := set.ExportRegistry.Create(ctx, models.Export{
		Type:        models.ExportTypeFullDatabase,
		Status:      models.ExportStatusCompleted,
		Description: "Export with restore pipeline",
		CreatedDate: models.PNow(),
	})
	c.Assert(err, qt.IsNil)

	// Seed a restore_operation referencing the export (the NO ACTION FK that
	// blocks the bare DELETE FROM exports).
	restoreOp, err := set.RestoreOperationRegistry.Create(ctx, models.RestoreOperation{
		ExportID:    export.ID,
		Description: "Restore from export",
		Status:      models.RestoreStatusCompleted,
		Options: models.RestoreOptions{
			Strategy: "full_replace",
		},
		CreatedDate: models.PNow(),
	})
	c.Assert(err, qt.IsNil)

	// Seed a restore_step referencing the operation (the deepest child, whose
	// own NO ACTION FK means it must be cleared first).
	restoreStep, err := set.RestoreStepRegistry.Create(ctx, models.RestoreStep{
		RestoreOperationID: restoreOp.ID,
		Name:               "restore-locations",
		Result:             models.RestoreStepResultSuccess,
		CreatedDate:        models.PNow(),
		UpdatedDate:        models.PNow(),
	})
	c.Assert(err, qt.IsNil)

	// Seed a SECOND export with its own restore pipeline (same tenant/group).
	// This exercises the export_id-subquery scoping the production comment
	// claims: deleting the first export must NOT touch the second export's
	// restore_operation/restore_step. Without this sibling the test would
	// still pass even if the export_id bound were dropped from the DELETEs,
	// because there would be no other rows to wrongly remove.
	otherExport, err := set.ExportRegistry.Create(ctx, models.Export{
		Type:        models.ExportTypeFullDatabase,
		Status:      models.ExportStatusCompleted,
		Description: "Sibling export that must survive",
		CreatedDate: models.PNow(),
	})
	c.Assert(err, qt.IsNil)

	otherOp, err := set.RestoreOperationRegistry.Create(ctx, models.RestoreOperation{
		ExportID:    otherExport.ID,
		Description: "Restore from sibling export",
		Status:      models.RestoreStatusCompleted,
		Options: models.RestoreOptions{
			Strategy: "full_replace",
		},
		CreatedDate: models.PNow(),
	})
	c.Assert(err, qt.IsNil)

	otherStep, err := set.RestoreStepRegistry.Create(ctx, models.RestoreStep{
		RestoreOperationID: otherOp.ID,
		Name:               "restore-locations",
		Result:             models.RestoreStepResultSuccess,
		CreatedDate:        models.PNow(),
		UpdatedDate:        models.PNow(),
	})
	c.Assert(err, qt.IsNil)

	// Delete the export. Before the fix this returned a foreign-key violation;
	// the fix clears the restore pipeline in FK-safe order first.
	err = set.ExportRegistry.Delete(ctx, export.ID)
	c.Assert(err, qt.IsNil)

	// The export is gone.
	_, err = set.ExportRegistry.Get(ctx, export.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)

	// The referencing restore_operation is gone.
	_, err = set.RestoreOperationRegistry.Get(ctx, restoreOp.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)

	// The referencing restore_step is gone.
	_, err = set.RestoreStepRegistry.Get(ctx, restoreStep.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)

	// The sibling export's pipeline is untouched: the export_id-scoped
	// DELETEs only cleared the deleted export's restore rows.
	_, err = set.ExportRegistry.Get(ctx, otherExport.ID)
	c.Assert(err, qt.IsNil)
	_, err = set.RestoreOperationRegistry.Get(ctx, otherOp.ID)
	c.Assert(err, qt.IsNil)
	_, err = set.RestoreStepRegistry.Get(ctx, otherStep.ID)
	c.Assert(err, qt.IsNil)
}

// exportListFixture holds exports as Get reads them back, by description:
// live and deleted exports of the test group, and one of each in a second
// group.
type exportListFixture struct {
	ctx    context.Context
	set    *registry.Set
	stored map[string]*models.Export
}

// newExportListFixture seeds exports whose columns hold values no other
// column of the row holds. Create stamps created_date to the second, so each
// export is then updated to a created_date (and deleted_at) of its own, which
// gives the list orders something to sort on.
func newExportListFixture(t *testing.T) exportListFixture {
	t.Helper()
	c := qt.New(t)

	set, cleanup := setupTestRegistrySet(t)
	t.Cleanup(cleanup)
	user := getTestUser(c, set)
	ctx := appctx.WithUser(context.Background(), user)
	setB, _ := newSecondGroupSet(t, user)

	file, err := set.FileRegistry.Create(ctx, models.FileEntity{
		Title:    "export archive",
		Type:     models.FileTypeDocument,
		Category: models.FileCategoryDocuments,
		File:     &models.File{Path: "export-archive", OriginalPath: "export-archive.xml", Ext: ".xml", MIMEType: "application/xml"},
	})
	c.Assert(err, qt.IsNil)

	at := func(day, hour int) models.PTimestamp {
		return models.NewPTimestamp(time.Date(2026, 4, day, hour, 0, 0, 0, time.UTC))
	}
	specs := []struct {
		set         *registry.Set
		description string
		typ         models.ExportType
		status      models.ExportStatus
		createdDay  int
		deletedAt   models.PTimestamp
		fileID      *string
	}{
		{set: set, description: "live-oldest", typ: models.ExportTypeFullDatabase, status: models.ExportStatusCompleted, createdDay: 5, fileID: new(file.ID)},
		{set: set, description: "live-newest", typ: models.ExportTypeSelectedItems, status: models.ExportStatusFailed, createdDay: 7},
		{set: set, description: "live-middle", typ: models.ExportTypeLocations, status: models.ExportStatusPending, createdDay: 6},
		{set: set, description: "deleted-first", typ: models.ExportTypeAreas, status: models.ExportStatusCompleted, createdDay: 3, deletedAt: at(9, 5)},
		{set: set, description: "deleted-last", typ: models.ExportTypeCommodities, status: models.ExportStatusCompleted, createdDay: 4, deletedAt: at(11, 5)},
		{set: setB, description: "group-b-live", typ: models.ExportTypeFullDatabase, status: models.ExportStatusCompleted, createdDay: 10},
		{set: setB, description: "group-b-deleted", typ: models.ExportTypeFullDatabase, status: models.ExportStatusCompleted, createdDay: 1, deletedAt: at(12, 5)},
	}
	stored := make(map[string]*models.Export, len(specs))
	for _, spec := range specs {
		seed := models.Export{
			Type:            spec.typ,
			Status:          spec.status,
			IncludeFileData: true,
			SelectedItems: models.ValuerSlice[models.ExportSelectedItem]{
				{ID: "loc-" + spec.description, Type: models.ExportSelectedItemTypeLocation, Name: "location of " + spec.description, IncludeAll: true},
				{ID: "area-" + spec.description, Type: models.ExportSelectedItemTypeArea, Name: "area of " + spec.description, LocationID: "loc-" + spec.description},
			},
			FileID:         spec.fileID,
			FilePath:       "exports/" + spec.description + ".xml",
			CompletedDate:  at(spec.createdDay, 2),
			ErrorMessage:   "error of " + spec.description,
			Description:    spec.description,
			Imported:       true,
			FileSize:       int64(1000 + spec.createdDay),
			LocationCount:  1,
			AreaCount:      2,
			CommodityCount: 3,
			ImageCount:     4,
			InvoiceCount:   5,
			ManualCount:    6,
			FileCount:      7,
			BinaryDataSize: int64(90000 + spec.createdDay),
			AttemptCount:   8,
			HeartbeatAt:    at(spec.createdDay, 3),
			DiscardedAt:    at(spec.createdDay, 4),
			SourceFileName: "source of " + spec.description,
		}
		created, err := spec.set.ExportRegistry.Create(ctx, seed)
		c.Assert(err, qt.IsNil)
		created.CreatedDate = at(spec.createdDay, 1)
		created.DeletedAt = spec.deletedAt
		_, err = spec.set.ExportRegistry.Update(ctx, *created)
		c.Assert(err, qt.IsNil)

		got, err := spec.set.ExportRegistry.Get(ctx, created.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(got.Type, qt.Equals, seed.Type)
		c.Assert(got.Status, qt.Equals, seed.Status)
		c.Assert(got.IncludeFileData, qt.Equals, seed.IncludeFileData)
		c.Assert(got.SelectedItems, qt.DeepEquals, seed.SelectedItems)
		c.Assert(got.FileID, qt.DeepEquals, seed.FileID)
		c.Assert(got.FilePath, qt.Equals, seed.FilePath)
		c.Assert(got.CreatedDate, qt.DeepEquals, created.CreatedDate)
		c.Assert(got.CompletedDate, qt.DeepEquals, seed.CompletedDate)
		c.Assert(got.DeletedAt, qt.DeepEquals, created.DeletedAt)
		c.Assert(got.ErrorMessage, qt.Equals, seed.ErrorMessage)
		c.Assert(got.Description, qt.Equals, seed.Description)
		c.Assert(got.Imported, qt.Equals, seed.Imported)
		c.Assert(got.FileSize, qt.Equals, seed.FileSize)
		c.Assert([]int{got.LocationCount, got.AreaCount, got.CommodityCount, got.ImageCount, got.InvoiceCount, got.ManualCount, got.FileCount, got.AttemptCount},
			qt.DeepEquals, []int{1, 2, 3, 4, 5, 6, 7, 8})
		c.Assert(got.BinaryDataSize, qt.Equals, seed.BinaryDataSize)
		c.Assert(got.HeartbeatAt, qt.DeepEquals, seed.HeartbeatAt)
		c.Assert(got.DiscardedAt, qt.DeepEquals, seed.DiscardedAt)
		c.Assert(got.SourceFileName, qt.Equals, seed.SourceFileName)
		stored[spec.description] = got
	}

	return exportListFixture{ctx: ctx, set: set, stored: stored}
}

// TestExportRegistry_Postgres_List lists the group's live exports, newest
// first. Deleted exports and another group's export are left out, and every
// export must equal the stored row field by field.
func TestExportRegistry_Postgres_List(t *testing.T) {
	c := qt.New(t)
	fx := newExportListFixture(t)

	got, err := fx.set.ExportRegistry.List(fx.ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(got, qt.DeepEquals, []*models.Export{fx.stored["live-newest"], fx.stored["live-middle"], fx.stored["live-oldest"]})
}

// TestExportRegistry_Postgres_ListDeleted lists the group's deleted exports,
// most recently deleted first. Live exports and another group's deleted export
// are left out, and every export must equal the stored row field by field.
func TestExportRegistry_Postgres_ListDeleted(t *testing.T) {
	c := qt.New(t)
	fx := newExportListFixture(t)

	got, err := fx.set.ExportRegistry.ListDeleted(fx.ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(got, qt.DeepEquals, []*models.Export{fx.stored["deleted-last"], fx.stored["deleted-first"]})
}
