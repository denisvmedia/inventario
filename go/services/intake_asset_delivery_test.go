package services_test

import (
	"fmt"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/services"
)

func TestIntakeDeliver_ExistingAsset(t *testing.T) {
	tests := []struct {
		name      string
		file      bool
		reference bool
	}{
		{name: "file only", file: true},
		{name: "reference only", reference: true},
		{name: "file and reference", file: true, reference: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)
			f := newIntakeFixture(c)
			regs := must.Must(f.factorySet.CreateUserRegistrySet(f.ctx))
			item := must.Must(regs.CommodityRegistry.Create(f.ctx, models.Commodity{
				Name: "Existing drill", ShortName: "Drill", Type: models.CommodityTypeOther,
				Status: models.CommodityStatusInUse, Count: 1, Tags: models.ValuerSlice[string]{},
			}))
			c.Assert(item.AssetNumber, qt.IsNotNil)
			in := paperlessDelivery("117")
			in.AssetID = models.FormatAssetID(*item.AssetNumber)
			in.DocumentType = "warranty"
			in.WarrantyExpiresAt = "2029-03-16"
			if !tt.reference {
				in.SourceURL = ""
			}
			var upload *services.IntakeDeliveredFile
			if tt.file {
				upload = &services.IntakeDeliveredFile{
					BlobKey: "t/tenant-a/files/warranty.pdf", Name: "warranty.pdf",
					MIMEType: "application/pdf", Size: 128, SHA256: "aaaa",
				}
			}
			delivered := f.deliver(c, in, upload)
			c.Check(delivered.Delivery, qt.Equals, models.IntakeDeliveryCreated)
			c.Check(delivered.State, qt.Equals, models.IntakeDocumentItem)
			c.Check(delivered.Document.DraftID, qt.IsNil)
			c.Check(delivered.Document.SessionID, qt.IsNil)
			c.Assert(delivered.Document.CommodityID, qt.IsNotNil)
			c.Check(*delivered.Document.CommodityID, qt.Equals, item.ID)
			c.Check(must.Must(regs.CommodityRegistry.Get(f.ctx, item.ID)), qt.DeepEquals, item)
			c.Check(f.drafts(c), qt.HasLen, 0)
			attached := must.Must(regs.FileRegistry.ListByLinkedEntity(f.ctx, models.FileLinkCommodity, item.ID))
			if tt.file {
				c.Assert(attached, qt.HasLen, 1)
				c.Check(attached[0].ID, qt.Equals, delivered.File.ID)
				c.Check(attached[0].Tags, qt.ContentEquals, models.StringSlice{"warranty"})
			} else {
				c.Check(attached, qt.HasLen, 0)
			}
			refs := must.Must(regs.DocumentReferenceRegistry.ListByCommodities(f.ctx, item.ID))
			if tt.reference {
				c.Assert(refs, qt.HasLen, 1)
				c.Check(refs[0].Reference.URL, qt.Equals, in.SourceURL)
			} else {
				c.Check(refs, qt.HasLen, 0)
			}
			in.AssetID = fmt.Sprintf("#%d", *item.AssetNumber)
			replay := f.deliver(c, in, upload)
			c.Check(replay.File, qt.IsNil)
			c.Check(replay.Document.ID, qt.Equals, delivered.Document.ID)
			c.Check(replay.Delivery, qt.Equals, models.IntakeDeliveryUnchanged)
			in.AssetID = "999999"
			ignored := f.deliver(c, in, upload)
			c.Check(ignored.File, qt.IsNil)
			c.Check(ignored.Delivery, qt.Equals, models.IntakeDeliveryIgnored)
			c.Check(ignored.IgnoredReason, qt.Equals, models.IntakeDeliveryItem)
			c.Check(*ignored.Document.CommodityID, qt.Equals, item.ID)
		})
	}
}

func TestIntakeDeliver_RefusesMissingTrashedAndEmptyAssetDeliveries(t *testing.T) {
	c := qt.New(t)
	f := newIntakeFixture(c)
	regs := must.Must(f.factorySet.CreateUserRegistrySet(f.ctx))
	item := must.Must(regs.CommodityRegistry.Create(f.ctx, models.Commodity{
		Name: "Existing drill", ShortName: "Drill", Type: models.CommodityTypeOther,
		Status: models.CommodityStatusInUse, Count: 1, Tags: models.ValuerSlice[string]{},
	}))
	in := paperlessDelivery("117")
	in.AssetID = models.FormatAssetID(*item.AssetNumber)
	in.SourceURL = ""
	_, err := f.intake.Deliver(f.ctx, in, nil)
	c.Check(err, qt.ErrorIs, services.ErrIntakeNothingToAttach)
	in.AssetID = "invalid"
	_, err = f.intake.Deliver(f.ctx, in, nil)
	c.Check(err, qt.ErrorMatches, ".*asset_id.*")
	upload := &services.IntakeDeliveredFile{
		BlobKey: "t/tenant-a/files/warranty.pdf", Name: "warranty.pdf", MIMEType: "application/pdf", Size: 128, SHA256: "aaaa",
	}
	in.AssetID = "999999"
	_, err = f.intake.Deliver(f.ctx, in, upload)
	c.Check(err, qt.ErrorIs, services.ErrIntakeAssetNotFound)
	_, err = regs.CommodityRegistry.Trash(f.ctx, item.ID, f.user.ID, time.Now())
	c.Assert(err, qt.IsNil)
	in.AssetID = models.FormatAssetID(*item.AssetNumber)
	_, err = f.intake.Deliver(f.ctx, in, upload)
	c.Check(err, qt.ErrorIs, services.ErrIntakeAssetNotFound)
	c.Check(must.Must(regs.IntakeDocumentRegistry.List(f.ctx)), qt.HasLen, 0)
	c.Check(must.Must(regs.FileRegistry.List(f.ctx)), qt.HasLen, 0)
	c.Check(must.Must(regs.DocumentReferenceRegistry.List(f.ctx)), qt.HasLen, 0)
}

func TestIntakeDeliver_AssetDoesNotRetargetAnExistingDraft(t *testing.T) {
	c := qt.New(t)
	f := newIntakeFixture(c)
	in := paperlessDelivery("117")
	first := f.deliver(c, in, nil)
	in.AssetID = "A-0042"
	ignored := f.deliver(c, in, nil)
	c.Check(ignored.Delivery, qt.Equals, models.IntakeDeliveryIgnored)
	c.Check(ignored.IgnoredReason, qt.Equals, models.IntakeDeliveryTargetChanged)
	c.Check(ignored.Document.DraftID, qt.DeepEquals, first.Document.DraftID)
	c.Check(ignored.Document.CommodityID, qt.IsNil)
}
