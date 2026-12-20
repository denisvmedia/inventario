package services_test

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/internal/aivision"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

func TestDeliveredDocumentScan_ReviewAndCreateDrafts(t *testing.T) {
	tests := []struct {
		name         string
		file         string
		product      string
		productCount int
		amount       string
		currency     string
		productPrice any
	}{
		{name: "one", file: "drill-photo", productCount: 1, amount: "EUR129.90"},
		{name: "one with only currency", file: "drill-photo", product: "Sample Wireless Headphones", productCount: 1, currency: "EUR"},
		{name: "several", file: "receipt-coffee", product: "Espresso Machine", productCount: 3, amount: "EUR500", productPrice: "449.00"},
		{name: "currency mismatch", file: "receipt-coffee", product: "Espresso Machine", productCount: 3, amount: "USD500"},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			f := newIntakeFixture(c)
			f.group.Settings = models.GroupSettings{models.ScanDeliveredDocumentsKey: true}
			file := f.photo(c, tt.file)
			input := paperlessDelivery("117")
			input.Amount = tt.amount
			input.Currency = tt.currency
			input.SourceName = "Paperless-ngx"
			input.DocumentType = "invoice"
			input.SerialNumber = "Delivered serial"
			input.WarrantyExpiresAt = "2028-07-14"
			blob := &services.IntakeDeliveredFile{
				BlobKey: file.OriginalPath, Name: tt.file + ".jpg", MIMEType: file.MIMEType, Size: file.SizeBytes, SHA256: "aaaa",
			}
			delivery := f.deliver(c, input, blob)
			c.Assert(delivery.State, qt.Equals, models.IntakeDocumentBatch)
			c.Check(delivery.Delivery, qt.Equals, models.IntakeDeliveryCreated)
			c.Check(delivery.File.Tags, qt.DeepEquals, models.StringSlice{models.FileTagInvoice})
			c.Check(f.drafts(c), qt.HasLen, 0)
			c.Assert(delivery.Document.SessionID, qt.IsNotNil)
			sessionID := *delivery.Document.SessionID
			batch := f.get(c, f.ctx, sessionID)
			c.Check(batch.Session.SourceName, qt.Equals, "Paperless-ngx")
			c.Check(batch.Sources[0].Source.Status, qt.Equals, models.IntakeSourcePending)
			c.Assert(f.worker.Tick(context.Background()), qt.Equals, 1)
			batch = f.get(c, f.ctx, sessionID)
			c.Assert(batch.Candidates, qt.HasLen, tt.productCount)
			if tt.product != "" {
				c.Check(candidateNamed(batch, tt.product), qt.IsNotNil)
			}
			for _, candidate := range batch.Candidates {
				c.Check(candidate.Fields[aivision.FieldNameSeller].Value, qt.Equals, "Hardware Store")
				c.Check(candidate.Fields[aivision.FieldNamePurchaseDate].Value, qt.Equals, input.PurchaseDate)
				if tt.productCount == 1 {
					c.Check(candidate.Fields[aivision.FieldNameSerialNumber].Value, qt.Equals, input.SerialNumber)
					c.Check(candidate.Fields[aivision.FieldNameWarrantyExpiresAt].Value, qt.Equals, input.WarrantyExpiresAt)
				}
			}
			c.Assert(f.deliver(c, input, blob).Delivery, qt.Equals, models.IntakeDeliveryUnchanged)
			input.Title = "Changed after scan"
			ignored := f.deliver(c, input, blob)
			c.Check(ignored.Delivery, qt.Equals, models.IntakeDeliveryIgnored)
			c.Check(ignored.IgnoredReason, qt.Equals, models.IntakeDeliveryScanned)
			_, err := f.intake.Rescan(f.ctx, sessionID, batch.Sources[0].Source.ID)
			c.Assert(err, qt.IsNil)
			c.Assert(f.worker.Tick(context.Background()), qt.Equals, 1)

			latest := f.get(c, f.ctx, sessionID)
			for _, candidate := range latest.Candidates {
				_, err := f.intake.ReviewCandidate(f.ctx, sessionID, candidate.ID, registry.IntakeCandidateReview{Selected: new(true)})
				c.Assert(err, qt.IsNil)
			}
			_, err = f.intake.CreateDrafts(f.ctx, sessionID)
			c.Assert(err, qt.IsNil)
			drafts := f.drafts(c)
			c.Assert(drafts, qt.HasLen, tt.productCount)
			refs := must.Must(f.factorySet.DocumentReferenceRegistryFactory.CreateUserRegistry(f.ctx))
			shared := must.Must(refs.List(f.ctx))
			c.Assert(shared, qt.HasLen, 1)
			c.Check(shared[0].Reference.URL, qt.Equals, input.SourceURL)
			c.Check(shared[0].DraftIDs, qt.HasLen, tt.productCount)
			for _, draft := range drafts {
				c.Check(shared[0].DraftIDs, qt.Contains, draft.ID)
				if draft.Values["name"] == tt.product {
					currency := tt.currency
					if currency == "" {
						currency = tt.amount[:3]
					}
					c.Check(draft.Values["original_price_currency"], qt.Equals, currency)
					c.Check(draft.Values["original_price"], qt.Equals, tt.productPrice)
				}
				docs, err := f.intake.ListDocuments(f.ctx, []string{draft.ID}, nil)
				c.Assert(err, qt.IsNil)
				c.Assert(docs, qt.HasLen, 1)
				c.Check(docs[0].ID, qt.Equals, delivery.Document.ID)
			}
		})
	}
}

func TestDeliveredDocumentScan_RescanRecoversInterruptedDraft(t *testing.T) {
	c := qt.New(t)
	f := newIntakeFixture(c)
	f.group.Settings = models.GroupSettings{models.ScanDeliveredDocumentsKey: true}
	file := f.photo(c, "drill-photo")
	delivery := f.deliver(c, paperlessDelivery("117"), &services.IntakeDeliveredFile{
		BlobKey: file.OriginalPath, Name: "drill.jpg", MIMEType: file.MIMEType, Size: file.SizeBytes, SHA256: "aaaa",
	})
	c.Assert(f.worker.Tick(context.Background()), qt.Equals, 1)
	session := f.get(c, f.ctx, *delivery.Document.SessionID)
	c.Assert(session.Candidates, qt.HasLen, 1)
	regs := must.Must(f.factorySet.CreateUserRegistrySet(f.ctx))
	draft, _, err := regs.CommodityDraftRegistry.CreateOrGet(f.ctx, models.CommodityDraft{
		ClientKey: session.Candidates[0].DraftClientKey(), Values: models.CommodityDraftValues{"name": "Drill"},
	})
	c.Assert(err, qt.IsNil)

	_, err = f.intake.Rescan(f.ctx, session.Session.ID, session.Sources[0].Source.ID)
	c.Assert(err, qt.ErrorIs, registry.ErrIntakeSourceHasDrafts)
	c.Check(f.get(c, f.ctx, session.Session.ID).Summary.DraftsCreated, qt.Equals, 1)
	docs := must.Must(f.intake.ListDocuments(f.ctx, []string{draft.ID}, nil))
	c.Assert(docs, qt.HasLen, 1)
	c.Check(docs[0].ID, qt.Equals, delivery.Document.ID)
	attached := must.Must(regs.FileRegistry.ListByLinkedEntity(f.ctx, models.FileLinkDraft, draft.ID))
	c.Assert(attached, qt.HasLen, 1)
	c.Check(attached[0].ID, qt.Equals, delivery.File.ID)

	location := must.Must(regs.LocationRegistry.Create(f.ctx, models.Location{Name: "Home"}))
	area := must.Must(regs.AreaRegistry.Create(f.ctx, models.Area{Name: "Office", LocationID: location.ID}))
	item, _, err := services.NewCommodityDraftService(f.factorySet).Promote(f.ctx, draft.ID, draft.Revision, "promote", models.Commodity{
		Name: "Drill", ShortName: "Drill", Type: models.CommodityTypeOther, AreaID: &area.ID,
		Count: 1, Status: models.CommodityStatusInUse, Tags: models.ValuerSlice[string]{},
	})
	c.Assert(err, qt.IsNil)
	docs = must.Must(f.intake.ListDocuments(f.ctx, nil, []string{item.ID}))
	c.Assert(docs, qt.HasLen, 1)
	c.Check(docs[0].ID, qt.Equals, delivery.Document.ID)
}

func TestDeliveredDocumentScan_RetryKeepsRemovedAttachment(t *testing.T) {
	for _, action := range []string{"create drafts", "rescan"} {
		t.Run(action, func(t *testing.T) {
			c := qt.New(t)
			f := newIntakeFixture(c)
			f.group.Settings = models.GroupSettings{models.ScanDeliveredDocumentsKey: true}
			file := f.photo(c, "drill-photo")
			delivery := f.deliver(c, paperlessDelivery("117"), &services.IntakeDeliveredFile{
				BlobKey: file.OriginalPath, Name: "drill.jpg", MIMEType: file.MIMEType, Size: file.SizeBytes, SHA256: "aaaa",
			})
			c.Assert(f.worker.Tick(context.Background()), qt.Equals, 1)
			sessionID := *delivery.Document.SessionID
			failed := false
			interruptedSet := *f.factorySet
			interruptedSet.IntakeRegistryFactory = outcomeFailingFactory{IntakeRegistryFactory: f.factorySet.IntakeRegistryFactory, failed: &failed}
			interrupted := services.NewIntakeService(&interruptedSet, f.scan, services.IntakeConfig{})
			_, err := interrupted.CreateDrafts(f.ctx, sessionID)
			c.Assert(err, qt.ErrorIs, context.Canceled)

			draft := f.drafts(c)[0]
			regs := must.Must(f.factorySet.CreateUserRegistrySet(f.ctx))
			references := must.Must(regs.DocumentReferenceRegistry.List(f.ctx))
			c.Assert(references, qt.HasLen, 1)
			c.Assert(regs.DocumentReferenceRegistry.DetachDraft(f.ctx, draft.ID, references[0].Reference.ID), qt.IsNil)
			linked := must.Must(regs.FileRegistry.Get(f.ctx, delivery.File.ID))
			for _, link := range linked.Links {
				if link.EntityType == models.FileLinkDraft && link.EntityID == draft.ID {
					_, err := regs.FileRegistry.RemoveLink(f.ctx, linked.ID, link.ID)
					c.Assert(err, qt.IsNil)
				}
			}
			c.Check(must.Must(regs.FileRegistry.ListByLinkedEntity(f.ctx, models.FileLinkDraft, draft.ID)), qt.HasLen, 0)
			if action == "rescan" {
				src := f.get(c, f.ctx, sessionID).Sources[0].Source
				_, err := f.intake.Rescan(f.ctx, sessionID, src.ID)
				c.Check(err, qt.ErrorIs, registry.ErrIntakeSourceHasDrafts)
			} else {
				_, err := f.intake.CreateDrafts(f.ctx, sessionID)
				c.Check(err, qt.IsNil)
			}
			c.Check(f.get(c, f.ctx, sessionID).Summary.DraftsCreated, qt.Equals, 1)
			c.Check(must.Must(regs.FileRegistry.ListByLinkedEntity(f.ctx, models.FileLinkDraft, draft.ID)), qt.HasLen, 0)
			c.Check(must.Must(regs.DocumentReferenceRegistry.List(f.ctx)), qt.HasLen, 0)
		})
	}
}

func TestDeliveredDocumentScan_Fallbacks(t *testing.T) {
	for _, reason := range []string{"disabled", "provider", "queue", "type", "size", "no file"} {
		t.Run(reason, func(t *testing.T) {
			c := qt.New(t)
			cfg := services.IntakeConfig{MaxQueuedPerGroup: 1}
			f := newIntakeFixtureWith(c, services.CommodityScanConfig{MaxPhotos: 5, MaxPhotoBytes: 64}, cfg)
			f.group.Settings = models.GroupSettings{models.ScanDeliveredDocumentsKey: reason != "disabled"}
			blob := &services.IntakeDeliveredFile{
				BlobKey: "t/tenant-a/files/invoice.pdf", Name: "invoice.pdf", MIMEType: "application/pdf", Size: 64, SHA256: "aaaa",
			}
			switch reason {
			case "provider":
				f.intake = services.NewIntakeService(f.factorySet, nil, cfg)
			case "queue":
				f.create(c, "fills-queue", source(f.photo(c, "will-scan")))
			case "size":
				blob.Size = 65
			case "type":
				blob.MIMEType = "text/plain"
				blob.Name = "invoice.txt"
			case "no file":
				blob = nil
			}
			delivery := f.deliver(c, paperlessDelivery("117"), blob)
			c.Assert(delivery.State, qt.Equals, models.IntakeDocumentDraft)
			c.Check(delivery.Document.Scanned, qt.IsFalse)
			detail := f.get(c, f.ctx, *delivery.Document.SessionID)
			_, err := f.intake.Rescan(f.ctx, detail.Session.ID, detail.Sources[0].Source.ID)
			if reason == "provider" {
				c.Check(err, qt.ErrorIs, services.ErrScanProviderDisabled)
			} else {
				c.Check(err, qt.ErrorIs, services.ErrIntakeSourceDelivered)
			}
			c.Check(must.Must(must.Must(f.factorySet.IntakeDocumentRegistryFactory.CreateUserRegistry(f.ctx)).List(f.ctx)), qt.HasLen, 1)
		})
	}
}
