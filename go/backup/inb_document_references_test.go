//go:build !legacy_xml_backup

package backup_test

import (
	"context"
	"encoding/json"
	"sync"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/backup/restore/types"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

func TestINBRoundTrip_DocumentReferences(t *testing.T) {
	c := qt.New(t)
	signer := testSigner(c)
	f := newInbFixture(c)
	items := must.Must(f.fs.CommodityRegistryFactory.CreateUserRegistry(f.ctx))
	first := must.Must(items.List(f.ctx))[0]
	secondUUID := f.addUnassignedCommodity(c, "Second drill")
	second := f.commodityByUUID(c, secondUUID)
	refs := must.Must(f.fs.DocumentReferenceRegistryFactory.CreateUserRegistry(f.ctx))
	ref := must.Must(models.NewDocumentReference(f.ctx, "https://docs.example/documents/32/notes", "Shared invoice"))
	_, _, err := refs.Attach(f.ctx, first.ID, *ref)
	c.Assert(err, qt.IsNil)
	link, _, err := refs.Attach(f.ctx, second.ID, *ref)
	c.Assert(err, qt.IsNil)

	_, archive := f.runExportRow(c, signer, models.Export{
		TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{TenantID: "tenant-a", GroupID: f.group.ID, CreatedByUserID: f.user.ID},
		Type:                     models.ExportTypeSelectedItems,
		Status:                   models.ExportStatusPending,
		SelectedItems: models.ValuerSlice[models.ExportSelectedItem]{
			{ID: first.ID, Type: models.ExportSelectedItemTypeCommodity, Name: first.Name},
		},
	})
	_, jsons := innerMembers(c, archive)
	var selected types.INBDocumentReferences
	c.Assert(json.Unmarshal(jsons[types.INBDocumentReferencesMember], &selected), qt.IsNil)
	c.Assert(selected.References, qt.HasLen, 1)
	c.Check(selected.References[0].CommodityIDs, qt.DeepEquals, []string{first.UUID})

	blobKey, _ := f.runExport(c, signer)
	c.Assert(refs.Detach(f.ctx, first.ID, link.Reference.ID), qt.IsNil)
	c.Assert(refs.Detach(f.ctx, second.ID, link.Reference.ID), qt.IsNil)
	result, err := restoreInb(c, f, signer, blobKey)
	c.Assert(err, qt.IsNil)
	c.Assert(result.Status, qt.Equals, models.RestoreStatusCompleted, qt.Commentf("errors: %v", result.ErrorMessage))
	stored := must.Must(refs.List(f.ctx))
	c.Assert(stored, qt.HasLen, 1)
	c.Check(stored[0].Reference.URL, qt.Equals, "https://docs.example/documents/32/")
	c.Check(stored[0].Reference.Title, qt.Equals, "Shared invoice")
	c.Check(stored[0].Reference.CreatedAt, qt.Equals, link.Reference.CreatedAt)
	c.Check(stored[0].CommodityIDs, qt.ContentEquals, []string{
		f.commodityByUUID(c, first.UUID).ID, f.commodityByUUID(c, secondUUID).ID,
	})
}

type promoteAfterItemsRead struct {
	registry.CommodityRegistryFactory
	once sync.Once
	run  func()
}

type promoteAfterItemsReadRegistry struct {
	registry.CommodityRegistry
	callback *promoteAfterItemsRead
}

func (f *promoteAfterItemsRead) CreateUserRegistry(ctx context.Context) (registry.CommodityRegistry, error) {
	reg, err := f.CommodityRegistryFactory.CreateUserRegistry(ctx)
	return &promoteAfterItemsReadRegistry{CommodityRegistry: reg, callback: f}, err
}

func (r *promoteAfterItemsReadRegistry) List(ctx context.Context) ([]*models.Commodity, error) {
	items, err := r.CommodityRegistry.List(ctx)
	r.callback.once.Do(r.callback.run)
	return items, err
}

func TestINBExport_DeliveredLinkSurvivesPromotionAfterItemRead(t *testing.T) {
	c := qt.New(t)
	f := newInbFixture(c)
	intake := services.NewIntakeService(f.fs, nil, services.IntakeConfig{})
	doc := must.Must(intake.Deliver(f.ctx, delivery("32"), nil)).Document
	drafts := must.Must(f.fs.CommodityDraftRegistryFactory.CreateUserRegistry(f.ctx))
	draft := must.Must(drafts.Get(f.ctx, *doc.DraftID))
	items := f.fs.CommodityRegistryFactory
	f.fs.CommodityRegistryFactory = &promoteAfterItemsRead{CommodityRegistryFactory: items, run: func() {
		_, _, err := services.NewCommodityDraftService(f.fs).Promote(f.ctx, draft.ID, draft.Revision, "promote", models.Commodity{
			Name: "Invoice 32", ShortName: "Invoice", Type: models.CommodityTypeOther, Count: 1,
			Status: models.CommodityStatusInUse, OriginalPriceCurrency: "USD", AreaID: &f.areaID,
		})
		c.Assert(err, qt.IsNil)
	}}

	signer := testSigner(c)
	key, _ := f.runExport(c, signer)
	f.fs.CommodityRegistryFactory = items
	restored, err := restoreInb(c, f, signer, key)
	c.Assert(err, qt.IsNil)
	c.Assert(restored.Status, qt.Equals, models.RestoreStatusCompleted)
	restoredDraft := must.Must(drafts.GetByClientKey(f.ctx, draft.ClientKey))
	c.Assert(restoredDraft.Status, qt.Equals, models.CommodityDraftOpen)
	refs := must.Must(f.fs.DocumentReferenceRegistryFactory.CreateUserRegistry(f.ctx))
	links := must.Must(refs.List(f.ctx))
	c.Assert(links, qt.HasLen, 1)
	c.Check(links[0].Reference.URL, qt.Equals, doc.SourceURL)
	c.Check(links[0].DraftIDs, qt.DeepEquals, []string{restoredDraft.ID})
}

func TestINBRestore_BackfillsOlderDeliveredDocumentReference(t *testing.T) {
	c := qt.New(t)
	f := newInbFixture(c)
	set := must.Must(f.fs.CreateUserRegistrySet(f.ctx))
	item := must.Must(set.CommodityRegistry.List(f.ctx))[0]
	_, _, err := set.IntakeDocumentRegistry.CreateOrGet(f.ctx, models.IntakeDocument{
		SourceURL: "https://paperless.example/documents/32/", ExternalSystem: "paperless-ngx",
		ExternalDocumentID: "32", CommodityID: &item.ID, PayloadHash: "historic",
	})
	c.Assert(err, qt.IsNil)
	c.Check(must.Must(set.DocumentReferenceRegistry.List(f.ctx)), qt.HasLen, 0)

	signer := testSigner(c)
	key, _ := f.runExport(c, signer)
	restored, err := restoreInb(c, f, signer, key)
	c.Assert(err, qt.IsNil)
	c.Assert(restored.Status, qt.Equals, models.RestoreStatusCompleted)
	c.Assert(services.BackfillDeliveredDocumentReferences(f.ctx, f.fs), qt.IsNil)
	restoredItem := f.commodityByUUID(c, item.UUID)
	refs := must.Must(set.DocumentReferenceRegistry.ListByCommodities(f.ctx, restoredItem.ID))
	c.Assert(refs, qt.HasLen, 1)
	c.Check(refs[0].Reference.URL, qt.Equals, "https://paperless.example/documents/32/")

	// A later backup preserves a member's unlink.
	c.Assert(set.DocumentReferenceRegistry.Detach(f.ctx, restoredItem.ID, refs[0].Reference.ID), qt.IsNil)
	key, _ = f.runExport(c, signer)
	restored, err = restoreInb(c, f, signer, key)
	c.Assert(err, qt.IsNil)
	c.Assert(restored.Status, qt.Equals, models.RestoreStatusCompleted)
	c.Assert(services.BackfillDeliveredDocumentReferences(f.ctx, f.fs), qt.IsNil)
	c.Check(must.Must(set.DocumentReferenceRegistry.List(f.ctx)), qt.HasLen, 0)
}

type backfillOnDeliveryRestore struct {
	registry.IntakeDocumentRegistryFactory
	run func()
}

type backfillOnDeliveryRestoreRegistry struct {
	registry.IntakeDocumentRegistry
	run func()
}

func (f *backfillOnDeliveryRestore) CreateUserRegistry(ctx context.Context) (registry.IntakeDocumentRegistry, error) {
	reg, err := f.IntakeDocumentRegistryFactory.CreateUserRegistry(ctx)
	return &backfillOnDeliveryRestoreRegistry{IntakeDocumentRegistry: reg, run: f.run}, err
}

func (r *backfillOnDeliveryRestoreRegistry) CreateOrGet(ctx context.Context, doc models.IntakeDocument) (*models.IntakeDocument, bool, error) {
	stored, created, err := r.IntakeDocumentRegistry.CreateOrGet(ctx, doc)
	if created && err == nil {
		r.run()
	}
	return stored, created, err
}

func TestINBRestore_PreservesArchivedReferenceWhenBackfillRuns(t *testing.T) {
	c := qt.New(t)
	f := newInbFixture(c)
	set := must.Must(f.fs.CreateUserRegistrySet(f.ctx))
	item := must.Must(set.CommodityRegistry.List(f.ctx))[0]
	in := delivery("32")
	_, _, err := set.IntakeDocumentRegistry.CreateOrGet(f.ctx, models.IntakeDocument{
		SourceURL: in.SourceURL, ExternalSystem: in.SourceSystem, ExternalDocumentID: in.DocumentID,
		CommodityID: &item.ID, PayloadHash: "historic",
	})
	c.Assert(err, qt.IsNil)
	archiveRef := must.Must(models.NewDocumentReference(f.ctx, in.SourceURL, "Manual invoice title"))
	link, _, err := set.DocumentReferenceRegistry.Attach(f.ctx, item.ID, *archiveRef)
	c.Assert(err, qt.IsNil)
	signer := testSigner(c)
	key, _ := f.runExport(c, signer)

	factory := f.fs.IntakeDocumentRegistryFactory
	f.fs.IntakeDocumentRegistryFactory = &backfillOnDeliveryRestore{
		IntakeDocumentRegistryFactory: factory,
		run: func() {
			c.Assert(services.BackfillDeliveredDocumentReferences(f.ctx, f.fs), qt.IsNil)
		},
	}
	restored, err := restoreInb(c, f, signer, key)
	c.Assert(err, qt.IsNil)
	c.Assert(restored.Status, qt.Equals, models.RestoreStatusCompleted)
	refs := must.Must(set.DocumentReferenceRegistry.List(f.ctx))
	c.Assert(refs, qt.HasLen, 1)
	c.Check(refs[0].Reference.Title, qt.Equals, link.Reference.Title)
	c.Check(refs[0].Reference.CreatedAt, qt.Equals, link.Reference.CreatedAt)
}
