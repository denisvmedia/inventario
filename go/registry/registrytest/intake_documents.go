package registrytest

import (
	"context"
	"fmt"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// IntakeDocumentEnv is what RunIntakeDocumentContract needs from a backend:
// the user registry of delivered documents of one empty group with the
// context that carries the group scope, the service registry, and the
// group's drafts with an area an item can be promoted into.
type IntakeDocumentEnv struct {
	Ctx       context.Context
	Documents registry.IntakeDocumentRegistry
	Service   registry.IntakeDocumentRegistry
	Drafts    registry.CommodityDraftRegistry
	Files     registry.FileRegistry
	Tags      registry.TagRegistry
	AreaID    string
}

// RunIntakeDocumentContract checks the record of delivered documents a
// backend's IntakeDocumentRegistry implements (#2809): one document per
// external identity in the group, progress recorded once, the lookups by
// draft and by item, the item a promotion records, and the refusal of the
// service registry. newEnv is called once per subtest and must return an
// empty group.
func RunIntakeDocumentContract(t *testing.T, newEnv func(t *testing.T) IntakeDocumentEnv) {
	tests := []struct {
		name string
		run  func(t *testing.T, env IntakeDocumentEnv)
	}{
		{"create or get keeps one document per identity", intakeDocumentContractCreateOrGet},
		{"concurrent creates store one document", intakeDocumentContractConcurrentCreate},
		{"progress is recorded once", intakeDocumentContractProgress},
		{"editing a delivery requires the latest fingerprint and draft revision", intakeDocumentContractEdit},
		{"a corrected file kind keeps the same blob and updates the baseline", intakeDocumentContractRetag},
		{"documents list by draft and by item", intakeDocumentContractLists},
		{"a promotion records the item", intakeDocumentContractPromotion},
		{"a scan records all of its drafts and promoted items", intakeDocumentContractScanLinks},
		{"recording a promoted draft records its item", intakeDocumentContractPromotedFirst},
		{"a promotion finds the document that names no draft yet", intakeDocumentContractPromotionByKey},
		{"a promotion leaves a document with no session alone", intakeDocumentContractPromotionSkipsNewRecord},
		{"the service registry is refused", intakeDocumentContractNeedsGroup},
		{"restored timestamps are kept", intakeDocumentContractTimestamps},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			tc.run(t, newEnv(t))
		})
	}
}

func contractIntakeDocument(id string) models.IntakeDocument {
	return models.IntakeDocument{
		ExternalSystem:     "paperless-ngx",
		ExternalInstance:   "home",
		ExternalDocumentID: id,
		SourceName:         "Paperless-ngx",
		SourceURL:          "https://paperless.example/documents/" + id + "/",
		PayloadHash:        "hash-" + id,
	}
}

func intakeDocumentContractEdit(t *testing.T, env IntakeDocumentEnv) {
	c := qt.New(t)
	doc, _, err := env.Documents.CreateOrGet(env.Ctx, contractIntakeDocument("edit"))
	c.Assert(err, qt.IsNil)
	draft, _, err := env.Drafts.CreateOrGet(env.Ctx, models.CommodityDraft{
		ClientKey: doc.DraftClientKey(), Values: models.CommodityDraftValues{"name": "Original"},
	})
	c.Assert(err, qt.IsNil)
	doc, err = env.Documents.RecordProgress(env.Ctx, doc.ID, registry.IntakeDocumentProgress{
		DraftID: &draft.ID, DraftRevision: &draft.Revision,
	})
	c.Assert(err, qt.IsNil)
	c.Assert(doc.DraftRevision, qt.DeepEquals, &draft.Revision)

	var calls sync.WaitGroup
	type revision struct {
		write *registry.IntakeDeliveryWrite
		err   error
	}
	results := make(chan revision, 2)
	for _, name := range []string{"First update", "Second update"} {
		calls.Go(func() {
			updated, err := env.Documents.ReviseDelivery(env.Ctx, doc.ID, registry.IntakeDeliveryEdit{
				ExpectedHash: doc.PayloadHash, ExpectedRevision: draft.Revision, PayloadHash: name,
				Values: models.CommodityDraftValues{"name": name},
			})
			results <- revision{write: updated, err: err}
		})
	}
	calls.Wait()
	close(results)
	var winner *models.IntakeDocument
	for result := range results {
		if result.err != nil {
			c.Check(result.err, qt.ErrorIs, registry.ErrRevisionConflict)
			continue
		}
		c.Assert(winner, qt.IsNil)
		c.Check(result.write.IgnoredReason, qt.Equals, models.IntakeDeliveryIgnoredReason(""))
		winner = result.write.Document
	}
	c.Assert(winner, qt.IsNotNil)
	c.Assert(winner.DraftRevision, qt.IsNotNil)
	c.Check(*winner.DraftRevision, qt.Equals, draft.Revision+1)

	stale := registry.IntakeDeliveryEdit{
		ExpectedHash: doc.PayloadHash, ExpectedRevision: draft.Revision, PayloadHash: "Stale file decision",
	}
	back, err := env.Documents.ReviseDelivery(env.Ctx, doc.ID, registry.IntakeDeliveryEdit{
		ExpectedHash: winner.PayloadHash, ExpectedRevision: *winner.DraftRevision, PayloadHash: doc.PayloadHash,
		Values: models.CommodityDraftValues{"name": "Original"},
	})
	c.Assert(err, qt.IsNil)
	_, err = env.Documents.ReviseDelivery(env.Ctx, doc.ID, stale)
	c.Assert(err, qt.ErrorIs, registry.ErrRevisionConflict)

	current, err := env.Drafts.Get(env.Ctx, draft.ID)
	c.Assert(err, qt.IsNil)
	c.Check(current.Values["name"], qt.Equals, "Original")
	memberEdit, err := env.Drafts.SaveValues(env.Ctx, draft.ID, current.Revision, models.CommodityDraftValues{"name": "Member edit"})
	c.Assert(err, qt.IsNil)
	ignored, err := env.Documents.ReviseDelivery(env.Ctx, doc.ID, registry.IntakeDeliveryEdit{
		ExpectedHash: back.Document.PayloadHash, ExpectedRevision: *back.Document.DraftRevision,
		PayloadHash: "ignored", Values: models.CommodityDraftValues{"name": "Provider edit"},
		File: &models.FileEntity{
			Title: "Another invoice", Type: models.FileTypeDocument, Category: models.FileCategoryDocuments,
			Tags: models.StringSlice{"warranty"},
			File: &models.File{OriginalPath: "t/tenant/files/another.pdf", MIMEType: "application/pdf"},
		},
	})
	c.Assert(err, qt.IsNil)
	c.Check(ignored.IgnoredReason, qt.Equals, models.IntakeDeliveryDraftEdited)
	c.Check(ignored.Document.PayloadHash, qt.Equals, back.Document.PayloadHash)
	c.Check(ignored.File, qt.IsNil)
	files, err := env.Files.List(env.Ctx)
	c.Assert(err, qt.IsNil)
	c.Check(files, qt.HasLen, 0)
	_, err = env.Tags.GetBySlug(env.Ctx, models.TagKindFile, "warranty")
	c.Check(err, qt.ErrorIs, registry.ErrNotFound)
	current, err = env.Drafts.Get(env.Ctx, draft.ID)
	c.Assert(err, qt.IsNil)
	c.Check(current.Revision, qt.Equals, memberEdit.Revision)
	c.Check(current.Values["name"], qt.Equals, "Member edit")
}

func intakeDocumentContractRetag(t *testing.T, env IntakeDocumentEnv) {
	c := qt.New(t)
	doc, _, err := env.Documents.CreateOrGet(env.Ctx, contractIntakeDocument("retag"))
	c.Assert(err, qt.IsNil)
	prepared, err := env.Documents.PrepareDelivery(env.Ctx, doc.ID, registry.IntakeDeliveryPreparation{
		ExpectedHash: doc.PayloadHash, PayloadHash: doc.PayloadHash,
		Candidate: models.IntakeCandidate{Fields: models.IntakeFields{"name": {Value: "Invoice", Confidence: 1}}, Quantity: 1},
		File: &models.FileEntity{Title: "Invoice", Type: models.FileTypeDocument, Category: models.FileCategoryDocuments,
			Tags: models.StringSlice{"warranty"}, File: &models.File{OriginalPath: "t/tenant/files/invoice.pdf", MIMEType: "application/pdf", SHA256: "same-bytes"}},
	})
	c.Assert(err, qt.IsNil)
	draft, _, err := env.Drafts.CreateOrGet(env.Ctx, models.CommodityDraft{
		ClientKey: doc.DraftClientKey(), Values: models.CommodityDraftValues{"name": "Invoice"},
	})
	c.Assert(err, qt.IsNil)
	link, linked, err := env.Drafts.AttachDeliveredFile(env.Ctx, draft.ID, doc.ID, models.FileLink{
		FileID: prepared.File.ID, Meta: models.FileLinkMetaDocuments,
	})
	c.Assert(err, qt.IsNil)
	c.Assert(linked, qt.IsTrue)
	current, err := env.Documents.RecordProgress(env.Ctx, doc.ID, registry.IntakeDocumentProgress{
		DraftID: &draft.ID, DraftRevision: &draft.Revision,
	})
	c.Assert(err, qt.IsNil)
	upload := *prepared.File
	upload.File = new(*prepared.File.File)
	upload.OriginalPath = "t/tenant/files/repeated-invoice.pdf"
	for i, tags := range []models.StringSlice{{"invoice"}, {}} {
		upload.Tags = tags
		out, reviseErr := env.Documents.ReviseDelivery(env.Ctx, doc.ID, registry.IntakeDeliveryEdit{
			ExpectedHash: current.PayloadHash, ExpectedRevision: *current.DraftRevision,
			PayloadHash: fmt.Sprintf("revision-%d", i), File: &upload,
			Values: models.CommodityDraftValues{"name": "Invoice"},
		})
		c.Assert(reviseErr, qt.IsNil)
		c.Check(out.IgnoredReason, qt.Equals, models.IntakeDeliveryIgnoredReason(""))
		c.Check(out.File, qt.IsNil)
		c.Check(out.Document.FileID, qt.DeepEquals, current.FileID)
		current = out.Document
		file, fileErr := env.Files.Get(env.Ctx, prepared.File.ID)
		c.Assert(fileErr, qt.IsNil)
		c.Check(file.Tags, qt.ContentEquals, tags)
		c.Check(file.OriginalPath, qt.Equals, prepared.File.OriginalPath)
		c.Check(current.FileMetadata, qt.Equals, models.IntakeDraftFileMetadata(models.IntakeFileMetadata(file), *link))
	}
	otherDraft, _, err := env.Drafts.CreateOrGet(env.Ctx, models.CommodityDraft{
		ClientKey: "another-draft", Values: models.CommodityDraftValues{"name": "Other item"},
	})
	c.Assert(err, qt.IsNil)
	_, linked, err = env.Drafts.AttachFile(env.Ctx, otherDraft.ID, models.FileLink{
		FileID: prepared.File.ID, Meta: models.FileLinkMetaDocuments,
	})
	c.Assert(err, qt.IsNil)
	c.Assert(linked, qt.IsTrue)
	upload.Tags = models.StringSlice{"manual"}
	out, err := env.Documents.ReviseDelivery(env.Ctx, doc.ID, registry.IntakeDeliveryEdit{
		ExpectedHash: current.PayloadHash, ExpectedRevision: *current.DraftRevision,
		PayloadHash: "revision-shared", File: &upload, Values: models.CommodityDraftValues{"name": "Invoice"},
	})
	c.Assert(err, qt.IsNil)
	c.Assert(out.File, qt.IsNotNil)
	c.Check(out.File.ID, qt.Not(qt.Equals), prepared.File.ID)
	c.Check(out.File.Tags, qt.ContentEquals, upload.Tags)
	c.Check(*out.Document.FileID, qt.Equals, out.File.ID)
	otherFiles, err := env.Files.ListByLinkedEntity(env.Ctx, models.FileLinkDraft, otherDraft.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(otherFiles, qt.HasLen, 1)
	c.Check(otherFiles[0].ID, qt.Equals, prepared.File.ID)
	c.Check(otherFiles[0].Tags, qt.HasLen, 0)
	c.Check(otherFiles[0].IsTrashed(), qt.IsFalse)
}

func intakeDocumentContractCreateOrGet(t *testing.T, env IntakeDocumentEnv) {
	c := qt.New(t)
	doc, created, err := env.Documents.CreateOrGet(env.Ctx, contractIntakeDocument("7"))
	c.Assert(err, qt.IsNil)
	c.Assert(created, qt.IsTrue)
	c.Assert(doc.ID, qt.Not(qt.Equals), "")
	c.Assert(doc.GroupID, qt.Not(qt.Equals), "")
	c.Assert(doc.CreatedAt.IsZero(), qt.IsFalse)
	c.Assert(doc.DraftID, qt.IsNil)

	again := contractIntakeDocument("7")
	again.PayloadHash = "another-hash"
	same, created, err := env.Documents.CreateOrGet(env.Ctx, again)
	c.Assert(err, qt.IsNil)
	c.Assert(created, qt.IsFalse)
	c.Assert(same.ID, qt.Equals, doc.ID)
	c.Assert(same.PayloadHash, qt.Equals, "hash-7")

	// A document without a fingerprint is refused.
	unhashed := contractIntakeDocument("8")
	unhashed.PayloadHash = ""
	_, _, err = env.Documents.CreateOrGet(env.Ctx, unhashed)
	c.Assert(err, qt.IsNotNil)
	_, err = env.Documents.GetByExternalID(env.Ctx, "paperless-ngx", "home", "8")
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)

	// Another instance or document id is another document.
	other := contractIntakeDocument("7")
	other.ExternalInstance = "office"
	_, created, err = env.Documents.CreateOrGet(env.Ctx, other)
	c.Assert(err, qt.IsNil)
	c.Assert(created, qt.IsTrue)

	found, err := env.Documents.GetByExternalID(env.Ctx, "paperless-ngx", "home", "7")
	c.Assert(err, qt.IsNil)
	c.Assert(found.ID, qt.Equals, doc.ID)
	_, err = env.Documents.GetByExternalID(env.Ctx, "paperless-ngx", "home", "8")
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)

	_, err = env.Documents.Create(env.Ctx, contractIntakeDocument("7"))
	c.Assert(err, qt.ErrorIs, registry.ErrAlreadyExists)

	bad := contractIntakeDocument("9")
	bad.SourceURL = "ftp://paperless.example/9"
	_, _, err = env.Documents.CreateOrGet(env.Ctx, bad)
	c.Assert(err, qt.IsNotNil)
}

func intakeDocumentContractConcurrentCreate(t *testing.T, env IntakeDocumentEnv) {
	c := qt.New(t)
	const n = 8
	ids := make([]string, n)
	created := make([]bool, n)
	errs := make([]error, n)
	var wg sync.WaitGroup
	for i := range n {
		wg.Go(func() {
			doc, isNew, err := env.Documents.CreateOrGet(env.Ctx, contractIntakeDocument("race"))
			errs[i], created[i] = err, isNew
			if doc != nil {
				ids[i] = doc.ID
			}
		})
	}
	wg.Wait()
	made := 0
	for i := range n {
		c.Assert(errs[i], qt.IsNil)
		c.Assert(ids[i], qt.Equals, ids[0])
		if created[i] {
			made++
		}
	}
	c.Assert(made, qt.Equals, 1)
}

func intakeDocumentContractProgress(t *testing.T, env IntakeDocumentEnv) {
	c := qt.New(t)
	doc, _, err := env.Documents.CreateOrGet(env.Ctx, contractIntakeDocument("7"))
	c.Assert(err, qt.IsNil)

	got, err := env.Documents.RecordProgress(env.Ctx, doc.ID, registry.IntakeDocumentProgress{SessionID: new("session-1")})
	c.Assert(err, qt.IsNil)
	c.Assert(*got.SessionID, qt.Equals, "session-1")
	c.Assert(got.DraftID, qt.IsNil)

	got, err = env.Documents.RecordProgress(env.Ctx, doc.ID, registry.IntakeDocumentProgress{
		SessionID: new("session-2"),
		DraftID:   new("draft-1"),
		FileID:    new("file-1"),
	})
	c.Assert(err, qt.IsNil)
	c.Assert(*got.SessionID, qt.Equals, "session-1")
	c.Assert(*got.DraftID, qt.Equals, "draft-1")
	c.Assert(*got.FileID, qt.Equals, "file-1")

	recorded := got.UpdatedAt
	got, err = env.Documents.RecordProgress(env.Ctx, doc.ID, registry.IntakeDocumentProgress{DraftID: new("draft-2")})
	c.Assert(err, qt.IsNil)
	c.Assert(*got.DraftID, qt.Equals, "draft-1")
	// A repeat that changes nothing leaves the update time.
	c.Assert(got.UpdatedAt.Equal(recorded), qt.IsTrue, qt.Commentf("updated_at %v, recorded %v", got.UpdatedAt, recorded))

	_, err = env.Documents.RecordProgress(env.Ctx, "missing", registry.IntakeDocumentProgress{DraftID: new("draft-1")})
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)

	got, err = env.Documents.RecordProgress(env.Ctx, doc.ID, registry.IntakeDocumentProgress{CommodityID: new("item-1")})
	c.Assert(err, qt.IsNil)
	c.Assert(*got.CommodityID, qt.Equals, "item-1")
	got, err = env.Documents.RecordProgress(env.Ctx, doc.ID, registry.IntakeDocumentProgress{CommodityID: new("item-2")})
	c.Assert(err, qt.IsNil)
	c.Assert(*got.CommodityID, qt.Equals, "item-1")
}

func intakeDocumentContractLists(t *testing.T, env IntakeDocumentEnv) {
	c := qt.New(t)
	// The newer document is stored first, so the order comes from the
	// creation times and not from the order of the writes.
	at := time.Date(2026, 3, 14, 12, 0, 0, 0, time.UTC)
	newer := contractIntakeDocument("2")
	newer.CreatedAt = at.Add(time.Hour)
	second, _, err := env.Documents.CreateOrGet(env.Ctx, newer)
	c.Assert(err, qt.IsNil)
	older := contractIntakeDocument("1")
	older.CreatedAt = at
	first, _, err := env.Documents.CreateOrGet(env.Ctx, older)
	c.Assert(err, qt.IsNil)
	_, err = env.Documents.RecordProgress(env.Ctx, first.ID, registry.IntakeDocumentProgress{DraftID: new("draft-a")})
	c.Assert(err, qt.IsNil)
	_, err = env.Documents.RecordProgress(env.Ctx, second.ID, registry.IntakeDocumentProgress{DraftID: new("draft-b")})
	c.Assert(err, qt.IsNil)

	docs, err := env.Documents.ListByDrafts(env.Ctx, "draft-b", "draft-a", "draft-c")
	c.Assert(err, qt.IsNil)
	c.Assert(docs, qt.HasLen, 2)
	c.Assert(docs[0].ID, qt.Equals, first.ID)
	c.Assert(docs[1].ID, qt.Equals, second.ID)

	docs, err = env.Documents.ListByDrafts(env.Ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(docs, qt.HasLen, 0)
	docs, err = env.Documents.ListByCommodities(env.Ctx, "item-x")
	c.Assert(err, qt.IsNil)
	c.Assert(docs, qt.HasLen, 0)
}

func intakeDocumentContractScanLinks(t *testing.T, env IntakeDocumentEnv) {
	c := qt.New(t)
	input := contractIntakeDocument("scanned")
	input.Scanned = true
	doc, _, err := env.Documents.CreateOrGet(env.Ctx, input)
	c.Assert(err, qt.IsNil)
	var draftIDs, commodityIDs []string
	for i, name := range []string{"Drill", "Driver"} {
		draft, _, err := env.Drafts.CreateOrGet(env.Ctx, models.CommodityDraft{
			ClientKey: "intake:test-" + name, Values: models.CommodityDraftValues{"name": name},
		})
		c.Assert(err, qt.IsNil)
		if i == 0 {
			c.Assert(env.Documents.RecordScannedDraft(env.Ctx, doc.ID, draft.ID), qt.IsNil)
		}
		promotion, err := env.Drafts.Promote(env.Ctx, draft.ID, draft.Revision, "promote-"+name, models.Commodity{
			Name: name, ShortName: name, Type: models.CommodityTypeOther, AreaID: new(env.AreaID),
			Count: 1, Status: models.CommodityStatusInUse, Tags: models.ValuerSlice[string]{},
		})
		c.Assert(err, qt.IsNil)
		if i == 1 {
			c.Assert(env.Documents.RecordScannedDraft(env.Ctx, doc.ID, draft.ID), qt.IsNil)
		}
		draftIDs = append(draftIDs, draft.ID)
		commodityIDs = append(commodityIDs, promotion.Commodity.ID)
	}
	stored, err := env.Documents.Get(env.Ctx, doc.ID)
	c.Assert(err, qt.IsNil)
	c.Check(stored.ScanDraftIDs, qt.DeepEquals, models.StringSlice(draftIDs))
	c.Check(stored.ScanCommodityIDs, qt.DeepEquals, models.StringSlice(commodityIDs))
	byDraft, err := env.Documents.ListByDrafts(env.Ctx, draftIDs...)
	c.Assert(err, qt.IsNil)
	c.Assert(byDraft, qt.HasLen, 1)
	c.Check(byDraft[0].ID, qt.Equals, doc.ID)
	byCommodity, err := env.Documents.ListByCommodities(env.Ctx, commodityIDs...)
	c.Assert(err, qt.IsNil)
	c.Assert(byCommodity, qt.HasLen, 1)
	c.Check(byCommodity[0].ID, qt.Equals, doc.ID)
}

func intakeDocumentContractPromotion(t *testing.T, env IntakeDocumentEnv) {
	c := qt.New(t)
	draft, _, err := env.Drafts.CreateOrGet(env.Ctx, models.CommodityDraft{
		ClientKey: "intake:candidate-1",
		Values:    models.CommodityDraftValues{"name": "Drill"},
	})
	c.Assert(err, qt.IsNil)
	doc, _, err := env.Documents.CreateOrGet(env.Ctx, contractIntakeDocument("7"))
	c.Assert(err, qt.IsNil)
	_, err = env.Documents.RecordProgress(env.Ctx, doc.ID, registry.IntakeDocumentProgress{DraftID: &draft.ID})
	c.Assert(err, qt.IsNil)
	// A document of another draft is left alone.
	other, _, err := env.Documents.CreateOrGet(env.Ctx, contractIntakeDocument("8"))
	c.Assert(err, qt.IsNil)
	_, err = env.Documents.RecordProgress(env.Ctx, other.ID, registry.IntakeDocumentProgress{DraftID: new("draft-other")})
	c.Assert(err, qt.IsNil)

	promotion, err := env.Drafts.Promote(env.Ctx, draft.ID, draft.Revision, "promotion-1", models.Commodity{
		Name:      "Drill",
		ShortName: "Drill",
		Type:      models.CommodityTypeOther,
		AreaID:    new(env.AreaID),
		Count:     1,
		Status:    models.CommodityStatusInUse,
		Tags:      models.ValuerSlice[string]{},
	})
	c.Assert(err, qt.IsNil)
	c.Assert(promotion.Commodity, qt.IsNotNil)

	docs, err := env.Documents.ListByCommodities(env.Ctx, promotion.Commodity.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(docs, qt.HasLen, 1)
	c.Assert(docs[0].ID, qt.Equals, doc.ID)
	c.Assert(*docs[0].DraftID, qt.Equals, draft.ID)

	untouched, err := env.Documents.Get(env.Ctx, other.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(untouched.CommodityID, qt.IsNil)
}

// intakeDocumentContractPromotionByKey: the delivery made the draft and did
// not record it. Promoting the draft records the draft and the item on the
// document whose identity gives the draft's key. A document of another
// identity, and one recorded without a draft, are left alone.
func intakeDocumentContractPromotionByKey(t *testing.T, env IntakeDocumentEnv) {
	c := qt.New(t)
	doc, _, err := env.Documents.CreateOrGet(env.Ctx, contractIntakeDocument("7"))
	c.Assert(err, qt.IsNil)
	_, err = env.Documents.RecordProgress(env.Ctx, doc.ID, registry.IntakeDocumentProgress{SessionID: new("session-1")})
	c.Assert(err, qt.IsNil)
	other, _, err := env.Documents.CreateOrGet(env.Ctx, contractIntakeDocument("8"))
	c.Assert(err, qt.IsNil)
	withoutDraft, _, err := env.Documents.CreateOrGet(env.Ctx, contractIntakeDocument("9"))
	c.Assert(err, qt.IsNil)
	_, err = env.Documents.RecordProgress(env.Ctx, withoutDraft.ID, registry.IntakeDocumentProgress{DraftID: new("")})
	c.Assert(err, qt.IsNil)

	draft, _, err := env.Drafts.CreateOrGet(env.Ctx, models.CommodityDraft{
		ClientKey: doc.DraftClientKey(),
		Values:    models.CommodityDraftValues{"name": "Drill"},
	})
	c.Assert(err, qt.IsNil)
	promotion, err := env.Drafts.Promote(env.Ctx, draft.ID, draft.Revision, "promotion-1", models.Commodity{
		Name:      "Drill",
		ShortName: "Drill",
		Type:      models.CommodityTypeOther,
		AreaID:    new(env.AreaID),
		Count:     1,
		Status:    models.CommodityStatusInUse,
		Tags:      models.ValuerSlice[string]{},
	})
	c.Assert(err, qt.IsNil)

	got, err := env.Documents.Get(env.Ctx, doc.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.DraftID, qt.IsNotNil)
	c.Assert(*got.DraftID, qt.Equals, draft.ID)
	c.Assert(got.CommodityID, qt.IsNotNil)
	c.Assert(*got.CommodityID, qt.Equals, promotion.Commodity.ID)
	c.Assert(*got.SessionID, qt.Equals, "session-1")
	docs, err := env.Documents.ListByCommodities(env.Ctx, promotion.Commodity.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(docs, qt.HasLen, 1)

	for _, id := range []string{other.ID, withoutDraft.ID} {
		untouched, err := env.Documents.Get(env.Ctx, id)
		c.Assert(err, qt.IsNil)
		c.Assert(untouched.CommodityID, qt.IsNil)
	}
	untouched, err := env.Documents.Get(env.Ctx, other.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(untouched.DraftID, qt.IsNil)
}

// intakeDocumentContractPromotionSkipsNewRecord: the group lost the record
// of the delivery that made the draft, and a later delivery of the document
// made a new record that has no session yet (#3008). Promoting the old draft
// leaves that record alone: what the draft was made from is not known, and a
// delivery records its session before it makes a draft.
func intakeDocumentContractPromotionSkipsNewRecord(t *testing.T, env IntakeDocumentEnv) {
	c := qt.New(t)
	doc, _, err := env.Documents.CreateOrGet(env.Ctx, contractIntakeDocument("7"))
	c.Assert(err, qt.IsNil)
	draft, _, err := env.Drafts.CreateOrGet(env.Ctx, models.CommodityDraft{
		ClientKey: doc.DraftClientKey(),
		Values:    models.CommodityDraftValues{"name": "Drill"},
	})
	c.Assert(err, qt.IsNil)
	promotion, err := env.Drafts.Promote(env.Ctx, draft.ID, draft.Revision, "promotion-1", models.Commodity{
		Name:      "Drill",
		ShortName: "Drill",
		Type:      models.CommodityTypeOther,
		AreaID:    new(env.AreaID),
		Count:     1,
		Status:    models.CommodityStatusInUse,
		Tags:      models.ValuerSlice[string]{},
	})
	c.Assert(err, qt.IsNil)

	got, err := env.Documents.Get(env.Ctx, doc.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.DraftID, qt.IsNil)
	c.Assert(got.CommodityID, qt.IsNil)
	docs, err := env.Documents.ListByCommodities(env.Ctx, promotion.Commodity.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(docs, qt.HasLen, 0)
}

// intakeDocumentContractPromotedFirst: the draft became an item before the
// delivery recorded it, so the promotion found no document to update.
// Recording the draft records the item with it; a document that already
// names another draft is left alone.
func intakeDocumentContractPromotedFirst(t *testing.T, env IntakeDocumentEnv) {
	c := qt.New(t)
	draft, _, err := env.Drafts.CreateOrGet(env.Ctx, models.CommodityDraft{
		ClientKey: "intake:candidate-1",
		Values:    models.CommodityDraftValues{"name": "Drill"},
	})
	c.Assert(err, qt.IsNil)
	promotion, err := env.Drafts.Promote(env.Ctx, draft.ID, draft.Revision, "promotion-1", models.Commodity{
		Name:      "Drill",
		ShortName: "Drill",
		Type:      models.CommodityTypeOther,
		AreaID:    new(env.AreaID),
		Count:     1,
		Status:    models.CommodityStatusInUse,
		Tags:      models.ValuerSlice[string]{},
	})
	c.Assert(err, qt.IsNil)

	doc, _, err := env.Documents.CreateOrGet(env.Ctx, contractIntakeDocument("7"))
	c.Assert(err, qt.IsNil)
	got, err := env.Documents.RecordProgress(env.Ctx, doc.ID, registry.IntakeDocumentProgress{DraftID: &draft.ID})
	c.Assert(err, qt.IsNil)
	c.Assert(*got.DraftID, qt.Equals, draft.ID)
	c.Assert(got.CommodityID, qt.IsNotNil)
	c.Assert(*got.CommodityID, qt.Equals, promotion.Commodity.ID)

	other, _, err := env.Documents.CreateOrGet(env.Ctx, contractIntakeDocument("8"))
	c.Assert(err, qt.IsNil)
	_, err = env.Documents.RecordProgress(env.Ctx, other.ID, registry.IntakeDocumentProgress{DraftID: new("draft-other")})
	c.Assert(err, qt.IsNil)
	got, err = env.Documents.RecordProgress(env.Ctx, other.ID, registry.IntakeDocumentProgress{DraftID: &draft.ID})
	c.Assert(err, qt.IsNil)
	c.Assert(*got.DraftID, qt.Equals, "draft-other")
	c.Assert(got.CommodityID, qt.IsNil)
}

func intakeDocumentContractNeedsGroup(t *testing.T, env IntakeDocumentEnv) {
	c := qt.New(t)
	doc, _, err := env.Documents.CreateOrGet(env.Ctx, contractIntakeDocument("7"))
	c.Assert(err, qt.IsNil)

	_, _, err = env.Service.CreateOrGet(env.Ctx, contractIntakeDocument("8"))
	c.Assert(err, qt.ErrorIs, registry.ErrFieldRequired)
	_, err = env.Service.GetByExternalID(env.Ctx, "paperless-ngx", "home", "7")
	c.Assert(err, qt.ErrorIs, registry.ErrFieldRequired)
	_, err = env.Service.RecordProgress(env.Ctx, doc.ID, registry.IntakeDocumentProgress{DraftID: new("d")})
	c.Assert(err, qt.ErrorIs, registry.ErrFieldRequired)
	_, err = env.Service.ListByDrafts(env.Ctx, "d")
	c.Assert(err, qt.ErrorIs, registry.ErrFieldRequired)
	_, err = env.Service.ListByCommodities(env.Ctx, "i")
	c.Assert(err, qt.ErrorIs, registry.ErrFieldRequired)

	// The embedded registry serves the purges across groups.
	all, err := env.Service.List(env.Ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(all, qt.HasLen, 1)
	c.Assert(env.Service.Delete(env.Ctx, doc.ID), qt.IsNil)
	_, err = env.Documents.Get(env.Ctx, doc.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
}

func intakeDocumentContractTimestamps(t *testing.T, env IntakeDocumentEnv) {
	c := qt.New(t)
	at := time.Date(2025, 3, 14, 10, 0, 0, 0, time.UTC)
	doc := contractIntakeDocument("7")
	doc.CreatedAt = at
	doc.UpdatedAt = at.Add(time.Hour)
	stored, _, err := env.Documents.CreateOrGet(env.Ctx, doc)
	c.Assert(err, qt.IsNil)
	got, err := env.Documents.Get(env.Ctx, stored.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.CreatedAt.Equal(at), qt.IsTrue, qt.Commentf("created_at %s", got.CreatedAt))
	c.Assert(got.UpdatedAt.Equal(at.Add(time.Hour)), qt.IsTrue, qt.Commentf("updated_at %s", got.UpdatedAt))
}
