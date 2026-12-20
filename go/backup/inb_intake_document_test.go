//go:build !legacy_xml_backup

package backup_test

import (
	"context"
	"encoding/json"
	"errors"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"
	"gocloud.dev/blob"

	"go.5x5.cz/inventario/backup/export"
	"go.5x5.cz/inventario/backup/restore/types"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// The record of the documents other systems delivered is in a whole-group
// backup (#2809, format 3.7), so a delivery repeated after a restore makes no
// second draft.

// deliveredFixture is an inbFixture with three delivered documents: one whose
// draft waits in the inbox, one whose draft became an item, and one whose
// draft was discarded.
type deliveredFixture struct {
	*inbFixture
	intake    *services.IntakeService
	open      *models.IntakeDocument
	finished  *models.IntakeDocument
	discarded *models.IntakeDocument
	itemUUID  string
}

func TestINBRoundTrip_ScannedDeliveryTargetsAreRestored(t *testing.T) {
	c := qt.New(t)
	f := newInbFixture(c)
	draftRegistry := must.Must(f.fs.CommodityDraftRegistryFactory.CreateUserRegistry(f.ctx))
	draft, _, err := draftRegistry.CreateOrGet(f.ctx, models.CommodityDraft{
		ClientKey: "intake:test-candidate", Values: models.CommodityDraftValues{"name": "Review me"},
	})
	c.Assert(err, qt.IsNil)
	item := must.Must(must.Must(f.fs.CommodityRegistryFactory.CreateUserRegistry(f.ctx)).List(f.ctx))[0]
	docRegistry := must.Must(f.fs.IntakeDocumentRegistryFactory.CreateUserRegistry(f.ctx))
	_, _, err = docRegistry.CreateOrGet(f.ctx, models.IntakeDocument{
		ExternalSystem: "paperless-ngx", ExternalDocumentID: "scanned-7", SourceName: "Paperless-ngx",
		PayloadHash: "fingerprint", Scanned: true, ScanDraftIDs: models.StringSlice{draft.ID},
		ScanCommodityIDs: models.StringSlice{item.ID},
	})
	c.Assert(err, qt.IsNil)
	signer := testSigner(c)
	blobKey, _ := f.runExport(c, signer)
	result, err := restoreInb(c, f, signer, blobKey)
	c.Assert(err, qt.IsNil)
	c.Assert(result.Status, qt.Equals, models.RestoreStatusCompleted, qt.Commentf("errors: %v", result.ErrorMessage))
	stored := must.Must(docRegistry.GetByExternalID(f.ctx, "paperless-ngx", "", "scanned-7"))
	restoredDraft := must.Must(draftRegistry.GetByClientKey(f.ctx, draft.ClientKey))
	restoredItem := f.commodityByUUID(c, item.UUID)
	c.Check(stored.Scanned, qt.IsTrue)
	c.Check(stored.SessionID, qt.IsNil)
	c.Check(stored.ScanDraftIDs, qt.DeepEquals, models.StringSlice{restoredDraft.ID})
	c.Check(stored.ScanCommodityIDs, qt.DeepEquals, models.StringSlice{restoredItem.ID})
}

func TestInbIntakeDocumentFileUpdatedAfterRestore(t *testing.T) {
	c := qt.New(t)
	f := newDeliveredFixture(c)
	const key = "t/tenant-a/files/delivered-invoice.pdf"
	body := []byte("Delivered invoice")
	bucket := must.Must(blob.OpenBucket(f.ctx, inbUploadLocation))
	defer bucket.Close()
	c.Assert(bucket.WriteAll(f.ctx, key, body, nil), qt.IsNil)
	initial, err := f.intake.Deliver(f.ctx, delivery("with-file"), &services.IntakeDeliveredFile{
		BlobKey: key, Name: "invoice.pdf", MIMEType: "application/pdf", Size: int64(len(body)), SHA256: "aaaa",
	})
	c.Assert(err, qt.IsNil)
	c.Assert(initial.File, qt.IsNotNil)

	signer := testSigner(c)
	backup, _ := f.runExport(c, signer)
	restored, err := restoreInb(c, f.inbFixture, signer, backup)
	c.Assert(err, qt.IsNil)
	c.Assert(restored.Status, qt.Equals, models.RestoreStatusCompleted)
	doc := f.documents(c)["with-file"]
	c.Assert(doc, qt.IsNotNil)
	c.Assert(doc.FileID, qt.IsNotNil)
	c.Check(*doc.FileID, qt.Not(qt.Equals), initial.File.ID)
	c.Check(doc.HasDeliveredDraftLink(), qt.IsTrue)
	c.Check(doc.DraftRevision, qt.DeepEquals, initial.Document.DraftRevision)

	corrected := delivery("with-file")
	corrected.Title = "Corrected invoice"
	updated, err := f.intake.Deliver(f.ctx, corrected, nil)
	c.Assert(err, qt.IsNil)
	c.Assert(updated.Delivery, qt.Equals, models.IntakeDeliveryUpdated)
	c.Check(updated.Document.FileID, qt.DeepEquals, doc.FileID)
	files := must.Must(f.fs.FileRegistryFactory.CreateUserRegistry(f.ctx))
	attached := must.Must(files.ListByLinkedEntity(f.ctx, models.FileLinkDraft, *updated.Document.DraftID))
	c.Assert(attached, qt.HasLen, 1)
	c.Check(attached[0].ID, qt.Equals, *doc.FileID)
}

func delivery(id string) services.IntakeDelivery {
	return services.IntakeDelivery{
		Title:        "Invoice " + id,
		SourceSystem: "paperless-ngx",
		DocumentID:   id,
		SourceURL:    "https://paperless.example/documents/" + id + "/",
		SourceName:   "Paperless-ngx",
	}
}

func TestINBRoundTrip_IntakeDeliveryToExistingItem(t *testing.T) {
	c := qt.New(t)
	f := newInbFixture(c)
	items := must.Must(f.fs.CommodityRegistryFactory.CreateUserRegistry(f.ctx))
	item := must.Must(items.Create(f.ctx, models.Commodity{
		Name: "Existing drill", ShortName: "Drill", Count: 1, Type: models.CommodityTypeOther,
		Status: models.CommodityStatusInUse, OriginalPriceCurrency: "USD",
	}))
	c.Assert(item.AssetNumber, qt.IsNotNil)
	in := delivery("185")
	in.AssetID = models.FormatAssetID(*item.AssetNumber)
	intake := services.NewIntakeService(f.fs, nil, services.IntakeConfig{})
	first := must.Must(intake.Deliver(f.ctx, in, nil))
	c.Assert(first.State, qt.Equals, models.IntakeDocumentItem)

	signer := testSigner(c)
	archive, _ := f.runExport(c, signer)
	restored, err := restoreInb(c, f, signer, archive)
	c.Assert(err, qt.IsNil)
	c.Assert(restored.Status, qt.Equals, models.RestoreStatusCompleted)
	restoredItem := f.commodityByUUID(c, item.UUID)
	refs := must.Must(f.fs.DocumentReferenceRegistryFactory.CreateUserRegistry(f.ctx))
	links := must.Must(refs.ListByCommodities(f.ctx, restoredItem.ID))
	c.Assert(links, qt.HasLen, 1)
	c.Check(links[0].Reference.URL, qt.Equals, in.SourceURL)

	replay := must.Must(intake.Deliver(f.ctx, in, nil))
	c.Assert(replay.State, qt.Equals, models.IntakeDocumentItem)
	c.Check(replay.Delivery, qt.Equals, models.IntakeDeliveryUnchanged)
	c.Check(replay.Document.CommodityID, qt.DeepEquals, &restoredItem.ID)
	c.Check(replay.Document.DraftID, qt.IsNil)

	// The next archive omits the item in Trash, but preserves the receipt
	// that prevents future deliveries of the same document making drafts.
	_, err = items.Trash(f.ctx, restoredItem.ID, f.user.ID, time.Now())
	c.Assert(err, qt.IsNil)
	archive, _ = f.runExport(c, signer)
	restored, err = restoreInb(c, f, signer, archive)
	c.Assert(err, qt.IsNil)
	c.Assert(restored.Status, qt.Equals, models.RestoreStatusCompleted)
	c.Check(must.Must(intake.Deliver(f.ctx, in, nil)).State, qt.Equals, models.IntakeDocumentRemoved)
	in.AssetID = ""
	changed := must.Must(intake.Deliver(f.ctx, in, nil))
	c.Check(changed.State, qt.Equals, models.IntakeDocumentRemoved)
	c.Check(changed.Delivery, qt.Equals, models.IntakeDeliveryIgnored)
	c.Check(changed.IgnoredReason, qt.Equals, models.IntakeDeliveryRemoved)
}

func newDeliveredFixture(c *qt.C) *deliveredFixture {
	f := newInbFixture(c)
	intake := services.NewIntakeService(f.fs, nil, services.IntakeConfig{})
	drafts := services.NewCommodityDraftService(f.fs)
	deliver := func(id string) *models.IntakeDocument {
		result, err := intake.Deliver(f.ctx, delivery(id), nil)
		c.Assert(err, qt.IsNil)
		c.Assert(result.State, qt.Equals, models.IntakeDocumentDraft)
		return result.Document
	}
	open := deliver("1")
	finished := deliver("2")
	discarded := deliver("3")

	draftReg := must.Must(f.fs.CommodityDraftRegistryFactory.CreateUserRegistry(f.ctx))
	draft := must.Must(draftReg.Get(f.ctx, *finished.DraftID))
	item, _, err := drafts.Promote(f.ctx, draft.ID, draft.Revision, "promotion-1", models.Commodity{
		Name: "Invoice 2", ShortName: "invoice", Type: models.CommodityTypeOther, Count: 1,
		Status: models.CommodityStatusInUse, OriginalPriceCurrency: "USD", AreaID: new(f.areaID),
	})
	c.Assert(err, qt.IsNil)
	c.Assert(drafts.Discard(f.ctx, *discarded.DraftID), qt.IsNil)

	return &deliveredFixture{inbFixture: f, intake: intake, open: open, finished: finished, discarded: discarded, itemUUID: item.UUID}
}

func (f *deliveredFixture) documents(c *qt.C) map[string]*models.IntakeDocument {
	reg := must.Must(f.fs.IntakeDocumentRegistryFactory.CreateUserRegistry(f.ctx))
	out := map[string]*models.IntakeDocument{}
	for _, doc := range must.Must(reg.List(f.ctx)) {
		out[doc.ExternalDocumentID] = doc
	}
	return out
}

func TestINBExport_IntakeDocuments(t *testing.T) {
	c := qt.New(t)
	signer := testSigner(c)
	f := newDeliveredFixture(c)

	_, archive := f.runExport(c, signer)
	order, jsons := innerMembers(c, archive)

	var manifest types.INBManifest
	c.Assert(json.Unmarshal(jsons["manifest.json"], &manifest), qt.IsNil)
	c.Check(manifest.Version, qt.Equals, export.INBFormatVersion)
	c.Check(manifest.IntakeDocumentsFile, qt.Equals, types.INBIntakeDocumentsMember)

	// After the drafts, before the files document.
	position := map[string]int{}
	for i, name := range order {
		position[name] = i
	}
	at, ok := position[types.INBIntakeDocumentsMember]
	c.Assert(ok, qt.IsTrue, qt.Commentf("members: %v", order))
	c.Check(position[types.INBDraftsMember] < at, qt.IsTrue)
	if files, ok := position[types.INBFilesMember]; ok {
		c.Check(at < files, qt.IsTrue)
	}

	var doc types.INBIntakeDocumentsDoc
	c.Assert(json.Unmarshal(jsons[types.INBIntakeDocumentsMember], &doc), qt.IsNil)
	c.Assert(doc.Documents, qt.HasLen, 3)
	byID := map[string]types.INBIntakeDocument{}
	for _, d := range doc.Documents {
		byID[d.ExternalDocumentID] = d
	}
	openDraft := must.Must(must.Must(f.fs.CommodityDraftRegistryFactory.CreateUserRegistry(f.ctx)).Get(f.ctx, *f.open.DraftID))
	c.Check(byID["1"].ID, qt.Equals, f.open.UUID)
	c.Check(byID["1"].DraftID, qt.Equals, openDraft.UUID)
	c.Check(byID["1"].DraftMade, qt.IsTrue)
	c.Check(byID["1"].PayloadHash, qt.Equals, f.open.PayloadHash)
	c.Check(byID["1"].DraftRevision, qt.DeepEquals, f.open.DraftRevision)
	c.Check(byID["1"].SourceURL, qt.Equals, "https://paperless.example/documents/1/")
	c.Check(byID["1"].CreatedAt, qt.Equals, f.open.CreatedAt.UTC().Format(time.RFC3339))
	// The promoted draft is not in the archive, the item is.
	c.Check(byID["2"].DraftID, qt.Equals, "")
	c.Check(byID["2"].CommodityID, qt.Equals, f.itemUUID)
	c.Check(byID["2"].DraftMade, qt.IsTrue)
	c.Check(byID["3"].DraftID, qt.Equals, "")
	c.Check(byID["3"].CommodityID, qt.Equals, "")
	c.Check(byID["3"].DraftMade, qt.IsTrue)
	// Database ids stay out of the archive.
	c.Check(string(jsons[types.INBIntakeDocumentsMember]), qt.Not(qt.Contains), f.open.ID)
	c.Check(string(jsons[types.INBIntakeDocumentsMember]), qt.Not(qt.Contains), *f.open.SessionID)
}

func TestINBExport_SelectedItemsCarryNoIntakeDocuments(t *testing.T) {
	c := qt.New(t)
	signer := testSigner(c)
	f := newDeliveredFixture(c)

	tv := f.commodityByUUID(c, f.itemUUID)
	_, archive := f.runExportRow(c, signer, models.Export{
		TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{TenantID: "tenant-a", GroupID: f.group.ID, CreatedByUserID: f.user.ID},
		Type:                     models.ExportTypeSelectedItems,
		Status:                   models.ExportStatusPending,
		Description:              "selected backup",
		SelectedItems: models.ValuerSlice[models.ExportSelectedItem]{
			{ID: tv.ID, Type: models.ExportSelectedItemTypeCommodity, Name: tv.Name},
		},
	})
	order, jsons := innerMembers(c, archive)
	c.Check(order, qt.Not(qt.Contains), types.INBIntakeDocumentsMember)
	var manifest types.INBManifest
	c.Assert(json.Unmarshal(jsons["manifest.json"], &manifest), qt.IsNil)
	c.Check(manifest.IntakeDocumentsFile, qt.Equals, "")
}

// TestINBRoundTrip_IntakeDocumentsAreRestored: a full replace recreates the
// record with the restored draft and item, and a delivery repeated after it
// makes nothing, also for the document whose draft is gone.
func TestINBRoundTrip_IntakeDocumentsAreRestored(t *testing.T) {
	c := qt.New(t)
	signer := testSigner(c)
	f := newDeliveredFixture(c)
	blobKey, _ := f.runExport(c, signer)

	final, err := restoreInb(c, f.inbFixture, signer, blobKey)
	c.Assert(err, qt.IsNil)
	c.Assert(final.Status, qt.Equals, models.RestoreStatusCompleted, qt.Commentf("errors: %v", final.ErrorMessage))
	c.Assert(final.ErrorCount, qt.Equals, 0)

	docs := f.documents(c)
	c.Assert(docs, qt.HasLen, 3)
	drafts := must.Must(must.Must(f.fs.CommodityDraftRegistryFactory.CreateUserRegistry(f.ctx)).List(f.ctx))
	c.Assert(drafts, qt.HasLen, 1)
	c.Check(docs["1"].ID, qt.Not(qt.Equals), f.open.ID)
	c.Check(docs["1"].PayloadHash, qt.Equals, f.open.PayloadHash)
	c.Check(docs["1"].DraftRevision, qt.DeepEquals, f.open.DraftRevision)
	c.Check(docs["1"].SourceName, qt.Equals, "Paperless-ngx")
	c.Check(docs["1"].CreatedAt.Equal(f.open.CreatedAt.Truncate(time.Second)), qt.IsTrue)
	c.Assert(docs["1"].DraftID, qt.IsNotNil)
	c.Check(*docs["1"].DraftID, qt.Equals, drafts[0].ID)
	c.Check(docs["1"].SessionID, qt.IsNil)
	c.Assert(docs["2"].CommodityID, qt.IsNotNil)
	c.Check(*docs["2"].CommodityID, qt.Equals, f.commodityByUUID(c, f.itemUUID).ID)
	// The draft made for document 3 is gone; the record still says one was
	// made.
	c.Assert(docs["3"].DraftID, qt.IsNotNil)
	c.Check(*docs["3"].DraftID, qt.Equals, "")

	want := map[string]models.IntakeDocumentState{
		"1": models.IntakeDocumentDraft,
		"2": models.IntakeDocumentItem,
		"3": models.IntakeDocumentRemoved,
	}
	for id, state := range want {
		result, err := f.intake.Deliver(f.ctx, delivery(id), nil)
		c.Assert(err, qt.IsNil)
		c.Check(result.Created, qt.IsFalse)
		c.Check(result.State, qt.Equals, state, qt.Commentf("document %s", id))
	}
	c.Check(must.Must(must.Must(f.fs.CommodityDraftRegistryFactory.CreateUserRegistry(f.ctx)).List(f.ctx)), qt.HasLen, 1)

	steps := must.Must(f.fs.RestoreStepRegistryFactory.CreateServiceRegistry().ListByRestoreOperation(f.ctx, final.ID))
	var reasons []string
	for _, s := range steps {
		if s.Name == "Delivered documents" {
			reasons = append(reasons, s.Reason)
		}
	}
	c.Check(reasons, qt.DeepEquals, []string{"3 restored, 0 kept as they were, 0 failed"})
}

// TestINBRestore_MergeKeepsTheGroupsIntakeDocument: a merge keeps the group's
// record of a document and brings back the one the group no longer has.
func TestINBRestore_MergeKeepsTheGroupsIntakeDocument(t *testing.T) {
	c := qt.New(t)
	signer := testSigner(c)
	f := newDeliveredFixture(c)
	blobKey, _ := f.runExport(c, signer)

	reg := must.Must(f.fs.IntakeDocumentRegistryFactory.CreateUserRegistry(f.ctx))
	c.Assert(reg.Delete(f.ctx, f.discarded.ID), qt.IsNil)

	final, err := restoreInbWithOptions(c, f.inbFixture, signer, blobKey, models.RestoreOptions{Strategy: string(types.RestoreStrategyMergeAdd)})
	c.Assert(err, qt.IsNil)
	c.Assert(final.Status, qt.Equals, models.RestoreStatusCompleted, qt.Commentf("errors: %v", final.ErrorMessage))
	c.Assert(final.ErrorCount, qt.Equals, 0)

	docs := f.documents(c)
	c.Assert(docs, qt.HasLen, 3)
	c.Check(docs["1"].ID, qt.Equals, f.open.ID)
	c.Check(docs["2"].ID, qt.Equals, f.finished.ID)
	c.Check(docs["3"].ID, qt.Not(qt.Equals), f.discarded.ID)
	c.Assert(docs["3"].DraftID, qt.IsNotNil)
	c.Check(*docs["3"].DraftID, qt.Equals, "")
}

func TestINBRestore_DryRunWritesNoIntakeDocuments(t *testing.T) {
	for _, strategy := range []types.RestoreStrategy{types.RestoreStrategyFullReplace, types.RestoreStrategyMergeAdd} {
		t.Run(string(strategy), func(t *testing.T) {
			c := qt.New(t)
			signer := testSigner(c)
			f := newDeliveredFixture(c)
			blobKey, _ := f.runExport(c, signer)
			before := f.documents(c)

			final, err := restoreInbWithOptions(c, f.inbFixture, signer, blobKey, models.RestoreOptions{Strategy: string(strategy), DryRun: true})
			c.Assert(err, qt.IsNil)
			c.Assert(final.Status, qt.Equals, models.RestoreStatusCompleted, qt.Commentf("errors: %v", final.ErrorMessage))

			after := f.documents(c)
			c.Assert(after, qt.HasLen, len(before))
			for id, doc := range before {
				c.Check(after[id].ID, qt.Equals, doc.ID)
			}
		})
	}
}

// TestINBRestore_FullReplaceFromAnArchiveWithoutIntakeDocuments: a full
// replace from a backup made before the record was in backups removes it
// with the drafts and items it named.
func TestINBRestore_FullReplaceFromAnArchiveWithoutIntakeDocuments(t *testing.T) {
	c := qt.New(t)
	signer := testSigner(c)
	f := newDeliveredFixture(c)

	key := versionGateArchive(c, f.inbFixture, signer, `{"version":"3.5"}`)
	final, err := restoreInb(c, f.inbFixture, signer, key)
	c.Assert(err, qt.IsNil)
	c.Assert(final.Status, qt.Equals, models.RestoreStatusCompleted, qt.Commentf("errors: %v", final.ErrorMessage))
	c.Check(f.documents(c), qt.HasLen, 0)
}

// TestINBRestore_MergeNamesTheKeptDraft: the group lost its record of two
// documents but kept their drafts, which a merge keeps instead of the
// archived copies. Each restored record names the group's draft: the open
// one, and the one that became an item with its item.
func TestINBRestore_MergeNamesTheKeptDraft(t *testing.T) {
	c := qt.New(t)
	signer := testSigner(c)
	f := newDeliveredFixture(c)
	promoted := must.Must(f.intake.Deliver(f.ctx, delivery("4"), nil)).Document
	blobKey, _ := f.runExport(c, signer)

	drafts := services.NewCommodityDraftService(f.fs)
	draftReg := must.Must(f.fs.CommodityDraftRegistryFactory.CreateUserRegistry(f.ctx))
	draft := must.Must(draftReg.Get(f.ctx, *promoted.DraftID))
	item, _, err := drafts.Promote(f.ctx, draft.ID, draft.Revision, "promotion-4", models.Commodity{
		Name: "Invoice 4", ShortName: "invoice", Type: models.CommodityTypeOther, Count: 1,
		Status: models.CommodityStatusInUse, OriginalPriceCurrency: "USD", AreaID: new(f.areaID),
	})
	c.Assert(err, qt.IsNil)
	reg := must.Must(f.fs.IntakeDocumentRegistryFactory.CreateUserRegistry(f.ctx))
	for _, doc := range []*models.IntakeDocument{f.open, promoted} {
		c.Assert(reg.Delete(f.ctx, doc.ID), qt.IsNil)
	}

	final, err := restoreInbWithOptions(c, f.inbFixture, signer, blobKey, models.RestoreOptions{Strategy: string(types.RestoreStrategyMergeAdd)})
	c.Assert(err, qt.IsNil)
	c.Assert(final.Status, qt.Equals, models.RestoreStatusCompleted, qt.Commentf("errors: %v", final.ErrorMessage))
	c.Assert(final.ErrorCount, qt.Equals, 0)

	docs := f.documents(c)
	c.Assert(docs["1"].DraftID, qt.IsNotNil)
	c.Check(*docs["1"].DraftID, qt.Equals, *f.open.DraftID)
	c.Assert(docs["4"].DraftID, qt.IsNotNil)
	c.Check(*docs["4"].DraftID, qt.Equals, *promoted.DraftID)
	c.Assert(docs["4"].CommodityID, qt.IsNotNil)
	c.Check(*docs["4"].CommodityID, qt.Equals, item.ID)
	states, err := f.intake.DocumentStates(f.ctx, []*models.IntakeDocument{docs["1"], docs["4"]})
	c.Assert(err, qt.IsNil)
	c.Check(states, qt.DeepEquals, map[string]models.IntakeDocumentState{
		docs["1"].ID: models.IntakeDocumentDraft,
		docs["4"].ID: models.IntakeDocumentItem,
	})
	// No archived draft came back next to the kept ones.
	open := 0
	for _, d := range must.Must(draftReg.List(f.ctx)) {
		if d.Status == models.CommodityDraftOpen {
			open++
		}
	}
	c.Check(open, qt.Equals, 1)
}

// promoteOnList promotes a draft the first time the export lists the drafts:
// before that read, as a promotion that commits between the documents read
// and the drafts read would, or after it, as one that commits between the
// drafts read and the items read would.
type promoteOnList struct {
	registry.CommodityDraftRegistryFactory
	after bool
	once  sync.Once
	run   func()
}

type promoteOnListRegistry struct {
	registry.CommodityDraftRegistry
	f *promoteOnList
}

func (p *promoteOnList) CreateUserRegistry(ctx context.Context) (registry.CommodityDraftRegistry, error) {
	reg, err := p.CommodityDraftRegistryFactory.CreateUserRegistry(ctx)
	return &promoteOnListRegistry{CommodityDraftRegistry: reg, f: p}, err
}

func (r *promoteOnListRegistry) List(ctx context.Context) ([]*models.CommodityDraft, error) {
	if !r.f.after {
		r.f.once.Do(r.f.run)
	}
	drafts, err := r.CommodityDraftRegistry.List(ctx)
	if r.f.after {
		r.f.once.Do(r.f.run)
	}
	return drafts, err
}

// A promotion while the export reads: the document was read naming the open
// draft, and the item is in the items read. The archive names the item, so
// the restored item keeps its document.
func TestINBExport_PromotionBetweenTheReads(t *testing.T) {
	tests := []struct {
		name           string
		after, scanned bool
	}{
		{name: "before the drafts read"},
		{name: "before the items read", after: true},
		{name: "scanned before the drafts read", scanned: true},
		{name: "scanned before the items read", after: true, scanned: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			signer := testSigner(c)
			f := newDeliveredFixture(c)
			if tt.scanned {
				reg := must.Must(f.fs.IntakeDocumentRegistryFactory.CreateUserRegistry(f.ctx))
				c.Assert(reg.Delete(f.ctx, f.open.ID), qt.IsNil)
				_, _, err := reg.CreateOrGet(f.ctx, models.IntakeDocument{
					ExternalSystem: f.open.ExternalSystem, ExternalDocumentID: f.open.ExternalDocumentID,
					PayloadHash: f.open.PayloadHash, Scanned: true, ScanDraftIDs: models.StringSlice{*f.open.DraftID},
				})
				c.Assert(err, qt.IsNil)
			}
			orig := f.fs.CommodityDraftRegistryFactory
			wrap := &promoteOnList{CommodityDraftRegistryFactory: orig, after: tt.after}
			var item *models.Commodity
			wrap.run = func() {
				draft := must.Must(must.Must(orig.CreateUserRegistry(f.ctx)).Get(f.ctx, *f.open.DraftID))
				f.fs.CommodityDraftRegistryFactory = orig
				defer func() { f.fs.CommodityDraftRegistryFactory = wrap }()
				var err error
				item, _, err = services.NewCommodityDraftService(f.fs).Promote(f.ctx, draft.ID, draft.Revision, "promotion-between", models.Commodity{
					Name: "Invoice 1", ShortName: "invoice", Type: models.CommodityTypeOther, Count: 1,
					Status: models.CommodityStatusInUse, OriginalPriceCurrency: "USD", AreaID: new(f.areaID),
				})
				c.Assert(err, qt.IsNil)
			}
			f.fs.CommodityDraftRegistryFactory = wrap
			blobKey, _ := f.runExport(c, signer)
			f.fs.CommodityDraftRegistryFactory = orig
			c.Assert(item, qt.IsNotNil)

			final, err := restoreInb(c, f.inbFixture, signer, blobKey)
			c.Assert(err, qt.IsNil)
			c.Assert(final.Status, qt.Equals, models.RestoreStatusCompleted, qt.Commentf("errors: %v", final.ErrorMessage))
			restored := f.commodityByUUID(c, item.UUID)
			c.Assert(restored, qt.IsNotNil)
			docs := must.Must(f.intake.ListDocuments(f.ctx, nil, []string{restored.ID}))
			c.Assert(docs, qt.HasLen, 1)
			c.Check(docs[0].Scanned, qt.Equals, tt.scanned)
			states := must.Must(f.intake.DocumentStates(f.ctx, docs))
			c.Assert(states[docs[0].ID], qt.Equals, models.IntakeDocumentItem)
			refs := must.Must(f.fs.DocumentReferenceRegistryFactory.CreateUserRegistry(f.ctx))
			linked := must.Must(refs.ListByCommodities(f.ctx, restored.ID))
			c.Assert(linked, qt.HasLen, 1)
			c.Check(linked[0].Reference.URL, qt.Equals, f.open.SourceURL)
		})
	}
}

// draftNotRecordedYet lists the documents as an export reads them while a
// delivery has made the draft of document "1" and not recorded it yet.
type draftNotRecordedYet struct {
	registry.IntakeDocumentRegistryFactory
}

type draftNotRecordedYetRegistry struct {
	registry.IntakeDocumentRegistry
}

func (d *draftNotRecordedYet) CreateUserRegistry(ctx context.Context) (registry.IntakeDocumentRegistry, error) {
	reg, err := d.IntakeDocumentRegistryFactory.CreateUserRegistry(ctx)
	return &draftNotRecordedYetRegistry{IntakeDocumentRegistry: reg}, err
}

func (r *draftNotRecordedYetRegistry) List(ctx context.Context) ([]*models.IntakeDocument, error) {
	docs, err := r.IntakeDocumentRegistry.List(ctx)
	for i, doc := range docs {
		if doc.ExternalDocumentID == "1" {
			docs[i] = new(*doc)
			docs[i].DraftID = nil
		}
	}
	return docs, err
}

// A document exported before its delivery recorded the draft: the archive
// carries the draft, the record names none. The restore recovers the draft
// by its client key, and a repeat of the delivery makes no session.
func TestINBRoundTrip_DraftNotRecordedAtTheExport(t *testing.T) {
	c := qt.New(t)
	signer := testSigner(c)
	f := newDeliveredFixture(c)
	orig := f.fs.IntakeDocumentRegistryFactory
	f.fs.IntakeDocumentRegistryFactory = &draftNotRecordedYet{orig}
	blobKey, _ := f.runExport(c, signer)
	f.fs.IntakeDocumentRegistryFactory = orig

	final, err := restoreInb(c, f.inbFixture, signer, blobKey)
	c.Assert(err, qt.IsNil)
	c.Assert(final.Status, qt.Equals, models.RestoreStatusCompleted, qt.Commentf("errors: %v", final.ErrorMessage))
	drafts := must.Must(must.Must(f.fs.CommodityDraftRegistryFactory.CreateUserRegistry(f.ctx)).List(f.ctx))
	c.Assert(drafts, qt.HasLen, 1)
	c.Assert(*f.documents(c)["1"].DraftID, qt.Equals, drafts[0].ID)
	sessions := must.Must(f.fs.IntakeRegistryFactory.CreateUserRegistry(f.ctx))
	before := len(must.Must(sessions.List(f.ctx)))

	result, err := f.intake.Deliver(f.ctx, delivery("1"), nil)
	c.Assert(err, qt.IsNil)
	c.Assert(result.State, qt.Equals, models.IntakeDocumentDraft)
	c.Assert(*result.Document.DraftID, qt.Equals, drafts[0].ID)
	c.Assert(must.Must(sessions.List(f.ctx)), qt.HasLen, before)
}

// promoteBeforeInsert runs hook once, in the first CreateOrGet of a
// delivered document, before the document is stored. With loseLink, the
// item a document is to record is lost, as a write lost to the database
// would be.
type promoteBeforeInsert struct {
	registry.IntakeDocumentRegistryFactory
	once     sync.Once
	hook     func()
	loseLink bool
}

type promoteBeforeInsertRegistry struct {
	registry.IntakeDocumentRegistry
	f *promoteBeforeInsert
}

func (p *promoteBeforeInsert) CreateUserRegistry(ctx context.Context) (registry.IntakeDocumentRegistry, error) {
	reg, err := p.IntakeDocumentRegistryFactory.CreateUserRegistry(ctx)
	return &promoteBeforeInsertRegistry{IntakeDocumentRegistry: reg, f: p}, err
}

func (r *promoteBeforeInsertRegistry) CreateOrGet(ctx context.Context, doc models.IntakeDocument) (*models.IntakeDocument, bool, error) {
	r.f.once.Do(r.f.hook)
	return r.IntakeDocumentRegistry.CreateOrGet(ctx, doc)
}

var errItemLinkLost = errors.New("the item link was lost")

func (r *promoteBeforeInsertRegistry) RecordProgress(ctx context.Context, id string, progress registry.IntakeDocumentProgress) (*models.IntakeDocument, error) {
	if r.f.loseLink && progress.CommodityID != nil {
		return nil, errItemLinkLost
	}
	return r.IntakeDocumentRegistry.RecordProgress(ctx, id, progress)
}

// A merge keeps the group's open draft, which becomes an item after the
// restore read it and before it stored the document. The restored document
// names the item.
func TestINBRestore_MergeKeptDraftPromotedDuringTheRestore(t *testing.T) {
	c := qt.New(t)
	signer := testSigner(c)
	f := newDeliveredFixture(c)
	blobKey, _ := f.runExport(c, signer)
	reg := must.Must(f.fs.IntakeDocumentRegistryFactory.CreateUserRegistry(f.ctx))
	c.Assert(reg.Delete(f.ctx, f.open.ID), qt.IsNil)

	orig := f.fs.IntakeDocumentRegistryFactory
	var item *models.Commodity
	f.fs.IntakeDocumentRegistryFactory = &promoteBeforeInsert{IntakeDocumentRegistryFactory: orig, hook: func() {
		draft := must.Must(must.Must(f.fs.CommodityDraftRegistryFactory.CreateUserRegistry(f.ctx)).Get(f.ctx, *f.open.DraftID))
		var err error
		item, _, err = services.NewCommodityDraftService(f.fs).Promote(f.ctx, draft.ID, draft.Revision, "promotion-during", models.Commodity{
			Name: "Invoice 1", ShortName: "invoice", Type: models.CommodityTypeOther, Count: 1,
			Status: models.CommodityStatusInUse, OriginalPriceCurrency: "USD", AreaID: new(f.areaID),
		})
		c.Assert(err, qt.IsNil)
	}}
	final, err := restoreInbWithOptions(c, f.inbFixture, signer, blobKey, models.RestoreOptions{Strategy: string(types.RestoreStrategyMergeAdd)})
	f.fs.IntakeDocumentRegistryFactory = orig
	c.Assert(err, qt.IsNil)
	c.Assert(final.Status, qt.Equals, models.RestoreStatusCompleted, qt.Commentf("errors: %v", final.ErrorMessage))
	c.Assert(item, qt.IsNotNil)

	doc := f.documents(c)["1"]
	c.Assert(doc.DraftID, qt.IsNotNil)
	c.Assert(*doc.DraftID, qt.Equals, *f.open.DraftID)
	c.Assert(doc.CommodityID, qt.IsNotNil)
	c.Assert(*doc.CommodityID, qt.Equals, item.ID)
	c.Assert(must.Must(f.intake.ListDocuments(f.ctx, nil, []string{item.ID})), qt.HasLen, 1)
}

// TestINBRestore_RepeatedMergeRecordsTheItem: a merge stored the record of a
// document whose kept draft became an item during the restore and could not
// record the item on it. A second merge of the archive keeps that record and
// records the item.
func TestINBRestore_RepeatedMergeRecordsTheItem(t *testing.T) {
	c := qt.New(t)
	signer := testSigner(c)
	f := newDeliveredFixture(c)
	blobKey, _ := f.runExport(c, signer)
	reg := must.Must(f.fs.IntakeDocumentRegistryFactory.CreateUserRegistry(f.ctx))
	c.Assert(reg.Delete(f.ctx, f.open.ID), qt.IsNil)

	orig := f.fs.IntakeDocumentRegistryFactory
	var item *models.Commodity
	f.fs.IntakeDocumentRegistryFactory = &promoteBeforeInsert{IntakeDocumentRegistryFactory: orig, loseLink: true, hook: func() {
		draft := must.Must(must.Must(f.fs.CommodityDraftRegistryFactory.CreateUserRegistry(f.ctx)).Get(f.ctx, *f.open.DraftID))
		var err error
		item, _, err = services.NewCommodityDraftService(f.fs).Promote(f.ctx, draft.ID, draft.Revision, "promotion-during", models.Commodity{
			Name: "Invoice 1", ShortName: "invoice", Type: models.CommodityTypeOther, Count: 1,
			Status: models.CommodityStatusInUse, OriginalPriceCurrency: "USD", AreaID: new(f.areaID),
		})
		c.Assert(err, qt.IsNil)
	}}
	merge := models.RestoreOptions{Strategy: string(types.RestoreStrategyMergeAdd)}
	first, err := restoreInbWithOptions(c, f.inbFixture, signer, blobKey, merge)
	f.fs.IntakeDocumentRegistryFactory = orig
	c.Assert(err, qt.IsNil)
	c.Assert(first.Status, qt.Equals, models.RestoreStatusCompleted, qt.Commentf("errors: %v", first.ErrorMessage))
	c.Assert(first.ErrorCount, qt.Equals, 1)
	c.Assert(item, qt.IsNotNil)
	c.Assert(f.documents(c)["1"].CommodityID, qt.IsNil, qt.Commentf("the first merge lost the item link"))

	second, err := restoreInbWithOptions(c, f.inbFixture, signer, blobKey, merge)
	c.Assert(err, qt.IsNil)
	c.Assert(second.Status, qt.Equals, models.RestoreStatusCompleted, qt.Commentf("errors: %v", second.ErrorMessage))
	c.Assert(second.ErrorCount, qt.Equals, 0)
	doc := f.documents(c)["1"]
	c.Assert(doc.ID, qt.Not(qt.Equals), f.open.ID)
	c.Assert(doc.CommodityID, qt.IsNotNil)
	c.Assert(*doc.CommodityID, qt.Equals, item.ID)
	c.Assert(must.Must(f.intake.ListDocuments(f.ctx, nil, []string{item.ID})), qt.HasLen, 1)
}
func TestINBRestore_ScannedDraftPromotedBeforeDocumentInsert(t *testing.T) {
	c := qt.New(t)
	f := newInbFixture(c)
	draftRegistry := must.Must(f.fs.CommodityDraftRegistryFactory.CreateUserRegistry(f.ctx))
	draft, _, err := draftRegistry.CreateOrGet(f.ctx, models.CommodityDraft{
		ClientKey: "intake:test-candidate", Values: models.CommodityDraftValues{"name": "Review me"},
	})
	c.Assert(err, qt.IsNil)
	docRegistry := must.Must(f.fs.IntakeDocumentRegistryFactory.CreateUserRegistry(f.ctx))
	doc, _, err := docRegistry.CreateOrGet(f.ctx, models.IntakeDocument{
		ExternalSystem: "paperless-ngx", ExternalDocumentID: "scanned-7", SourceName: "Paperless-ngx",
		PayloadHash: "fingerprint", Scanned: true, ScanDraftIDs: models.StringSlice{draft.ID},
	})
	c.Assert(err, qt.IsNil)
	signer := testSigner(c)
	blobKey, _ := f.runExport(c, signer)
	c.Assert(docRegistry.Delete(f.ctx, doc.ID), qt.IsNil)
	original := f.fs.IntakeDocumentRegistryFactory
	var item *models.Commodity
	f.fs.IntakeDocumentRegistryFactory = &promoteBeforeInsert{IntakeDocumentRegistryFactory: original, hook: func() {
		var promoteErr error
		item, _, promoteErr = services.NewCommodityDraftService(f.fs).Promote(f.ctx, draft.ID, draft.Revision, "promote-during", models.Commodity{
			Name: "Review me", ShortName: "review", Type: models.CommodityTypeOther, Count: 1,
			Status: models.CommodityStatusInUse, OriginalPriceCurrency: "USD", AreaID: new(f.areaID),
		})
		c.Assert(promoteErr, qt.IsNil)
	}}
	defer func() { f.fs.IntakeDocumentRegistryFactory = original }()
	result, err := restoreInbWithOptions(c, f, signer, blobKey, models.RestoreOptions{Strategy: string(types.RestoreStrategyMergeAdd)})
	c.Assert(err, qt.IsNil)
	c.Assert(result.Status, qt.Equals, models.RestoreStatusCompleted, qt.Commentf("errors: %v", result.ErrorMessage))
	c.Assert(item, qt.IsNotNil)
	stored := must.Must(docRegistry.GetByExternalID(f.ctx, "paperless-ngx", "", "scanned-7"))
	c.Check(stored.ScanCommodityIDs, qt.DeepEquals, models.StringSlice{item.ID})
}
