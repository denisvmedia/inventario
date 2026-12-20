package services_test

import (
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services"
)

func TestIntakeDeliver_ReferenceFollowsDraft(t *testing.T) {
	c := qt.New(t)
	f := newIntakeFixture(c)
	set := must.Must(f.factorySet.CreateUserRegistrySet(f.ctx))
	refs := set.DocumentReferenceRegistry
	in := paperlessDelivery("117")
	doc := f.deliver(c, in, nil).Document
	first := must.Must(refs.List(f.ctx))
	c.Assert(first, qt.HasLen, 1)
	c.Check(first[0].Reference.Title, qt.Equals, in.Title)
	c.Check(first[0].DraftIDs, qt.DeepEquals, []string{*doc.DraftID})

	_, err := refs.Rename(f.ctx, first[0].Reference.ID, "Renamed invoice")
	c.Assert(err, qt.IsNil)
	in.Title = "Another delivery title"
	in.SourceURL += "?page=2"
	c.Check(f.deliver(c, in, nil).Delivery, qt.Equals, models.IntakeDeliveryUpdated)
	same := must.Must(refs.List(f.ctx))
	c.Assert(same, qt.HasLen, 1)
	c.Check(same[0].Reference.ID, qt.Equals, first[0].Reference.ID)
	c.Check(same[0].Reference.Title, qt.Equals, "Renamed invoice")

	in.SourceURL = "https://paperless.example/documents/118/details"
	c.Check(f.deliver(c, in, nil).Delivery, qt.Equals, models.IntakeDeliveryUpdated)
	moved := must.Must(refs.List(f.ctx))
	c.Assert(moved, qt.HasLen, 1)
	c.Check(moved[0].Reference.URL, qt.Equals, "https://paperless.example/documents/118/")
	c.Check(moved[0].DraftIDs, qt.DeepEquals, first[0].DraftIDs)
	draft := must.Must(set.CommodityDraftRegistry.Get(f.ctx, *doc.DraftID))
	location := must.Must(set.LocationRegistry.Create(f.ctx, models.Location{Name: "Home"}))
	area := must.Must(set.AreaRegistry.Create(f.ctx, models.Area{Name: "Office", LocationID: location.ID}))
	item, _, err := services.NewCommodityDraftService(f.factorySet).Promote(f.ctx, draft.ID, draft.Revision, "promote", models.Commodity{
		Name: "Drill", ShortName: "Drill", Count: 1, Type: models.CommodityTypeOther,
		AreaID: &area.ID, Status: models.CommodityStatusInUse,
	})
	c.Assert(err, qt.IsNil)
	promoted := must.Must(refs.ListByCommodities(f.ctx, item.ID))
	c.Assert(promoted, qt.HasLen, 1)
	c.Check(promoted[0].Reference.ID, qt.Equals, moved[0].Reference.ID)
	c.Check(promoted[0].DraftIDs, qt.HasLen, 0)
	c.Assert(refs.Detach(f.ctx, item.ID, promoted[0].Reference.ID), qt.IsNil)

	c.Check(f.deliver(c, in, nil).Delivery, qt.Equals, models.IntakeDeliveryUnchanged)
	c.Assert(services.BackfillDeliveredDocumentReferences(f.ctx, f.factorySet), qt.IsNil)
	c.Check(must.Must(refs.List(f.ctx)), qt.HasLen, 0)
}

func TestIntakeDeliver_ReferenceWithoutURLAndAfterDiscard(t *testing.T) {
	c := qt.New(t)
	f := newIntakeFixture(c)
	refs := must.Must(f.factorySet.DocumentReferenceRegistryFactory.CreateUserRegistry(f.ctx))
	in := paperlessDelivery("117")
	in.SourceURL = ""
	doc := f.deliver(c, in, nil).Document
	c.Check(must.Must(refs.List(f.ctx)), qt.HasLen, 0)

	in.SourceURL = "https://paperless.example/documents/117/"
	c.Check(f.deliver(c, in, nil).Delivery, qt.Equals, models.IntakeDeliveryUpdated)
	c.Check(must.Must(refs.List(f.ctx)), qt.HasLen, 1)
	c.Assert(services.NewCommodityDraftService(f.factorySet).Discard(f.ctx, *doc.DraftID), qt.IsNil)
	c.Check(must.Must(refs.List(f.ctx)), qt.HasLen, 0)
	c.Check(f.deliver(c, in, nil).State, qt.Equals, models.IntakeDocumentRemoved)
	c.Assert(services.BackfillDeliveredDocumentReferences(f.ctx, f.factorySet), qt.IsNil)
	c.Check(must.Must(refs.List(f.ctx)), qt.HasLen, 0)
}

func TestBackfillDeliveredDocumentReferences(t *testing.T) {
	c := qt.New(t)
	f := newIntakeFixture(c)
	set := must.Must(f.factorySet.CreateUserRegistrySet(f.ctx))
	draft, _, err := set.CommodityDraftRegistry.CreateOrGet(f.ctx, models.CommodityDraft{
		ClientKey: "historical-draft", Values: models.CommodityDraftValues{"name": "Printer"},
	})
	c.Assert(err, qt.IsNil)
	item := must.Must(set.CommodityRegistry.Create(f.ctx, models.Commodity{
		Name: "Printer", ShortName: "Printer", Count: 1, Type: models.CommodityTypeOther, Status: models.CommodityStatusInUse,
	}))
	doc, _, err := set.IntakeDocumentRegistry.CreateOrGet(f.ctx, models.IntakeDocument{
		ExternalSystem: "paperless-ngx", ExternalDocumentID: "129", SourceURL: "https://paperless.example/documents/129/",
		PayloadHash: "historical", Scanned: true, ScanDraftIDs: models.StringSlice{draft.ID}, ScanCommodityIDs: models.StringSlice{item.ID},
	})
	c.Assert(err, qt.IsNil)
	refs := set.DocumentReferenceRegistry
	c.Check(must.Must(refs.List(f.ctx)), qt.HasLen, 0)
	c.Assert(services.BackfillDeliveredDocumentReferences(f.ctx, f.factorySet), qt.IsNil)
	first := must.Must(refs.List(f.ctx))
	c.Assert(first, qt.HasLen, 1)
	c.Check(first[0].Reference.Title, qt.Equals, "Paperless-ngx document 129")
	c.Check(first[0].DraftIDs, qt.DeepEquals, []string{draft.ID})
	c.Check(first[0].CommodityIDs, qt.DeepEquals, []string{item.ID})
	c.Check(must.Must(set.IntakeDocumentRegistry.Get(f.ctx, doc.ID)).ReferenceSynced, qt.IsTrue)

	c.Assert(services.BackfillDeliveredDocumentReferences(f.ctx, f.factorySet), qt.IsNil)
	c.Check(must.Must(refs.List(f.ctx)), qt.DeepEquals, first)
	c.Assert(refs.Detach(f.ctx, item.ID, first[0].Reference.ID), qt.IsNil)
	c.Assert(set.IntakeDocumentRegistry.RecordScannedDraft(f.ctx, doc.ID, draft.ID), qt.IsNil)
	c.Assert(services.BackfillDeliveredDocumentReferences(f.ctx, f.factorySet), qt.IsNil)
	c.Check(must.Must(refs.ListByCommodities(f.ctx, item.ID)), qt.HasLen, 0)
}
