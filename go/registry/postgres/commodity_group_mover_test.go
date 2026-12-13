package postgres_test

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/shopspring/decimal"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// groupMoveItem creates an item in group A with a tag, a seller and the given
// custom field values.
func groupMoveItem(c *qt.C, fx tagPGFixture, name string, fields models.CustomFieldValues) *models.Commodity {
	c.Helper()
	seller, err := fx.groupASet.SellerRegistry.GetByName(fx.ctxA, "Alza")
	if err != nil {
		seller, err = fx.groupASet.SellerRegistry.Create(fx.ctxA, models.Seller{Name: "Alza", Website: "https://alza.cz"})
	}
	c.Assert(err, qt.IsNil)
	item, err := fx.groupASet.CommodityRegistry.Create(fx.ctxA, models.Commodity{
		Name: name, ShortName: name, Type: models.CommodityTypeElectronics, AreaID: new(fx.areaAID),
		Count: 1, Status: models.CommodityStatusInUse, Tags: models.ValuerSlice[string]{"kitchen"},
		OriginalPrice: new(decimal.NewFromInt(100)), OriginalPriceCurrency: "USD",
		CurrentPrice: new(decimal.NewFromInt(80)), PurchaseDate: models.ToPDate("2024-01-02"),
		SellerID: new(seller.ID), CustomFields: fields,
	})
	c.Assert(err, qt.IsNil)
	return item
}

func groupMoveFile(c *qt.C, fx tagPGFixture, name string, links ...models.FileLink) *models.FileEntity {
	c.Helper()
	file, err := fx.groupASet.FileRegistry.Create(fx.ctxA, models.FileEntity{
		Title: name, Type: models.FileTypeImage, Category: models.FileCategoryImages,
		Tags: models.StringSlice{"invoice"}, Links: links,
		File: &models.File{Path: name, OriginalPath: "t/x/files/" + name, Ext: ".jpg", MIMEType: "image/jpeg", SizeBytes: 10},
	})
	c.Assert(err, qt.IsNil)
	return file
}

func groupMoveRequest(fx tagPGFixture, itemID string) registry.CommodityGroupMove {
	return registry.CommodityGroupMove{
		TenantID: fx.user.TenantID, SourceGroupID: fx.groupAID, TargetGroupID: fx.groupBID,
		UserID: fx.user.ID, CommodityID: itemID, TargetAreaID: fx.areaBID,
	}
}

// A move takes the item, its files, history, loans and custom field values to
// the target group, remaps its tags, seller and fields there, and leaves the
// files that other items of the source group use behind, with a copy for the
// item.
func TestCommodityGroupMover_Postgres_MovesEverything(t *testing.T) {
	c := qt.New(t)
	fx := newTagPGFixture(t)

	serial, err := fx.groupASet.CustomFieldRegistry.Create(fx.ctxA, models.CustomFieldDefinition{Name: "Serial", Type: models.CustomFieldTypeText})
	c.Assert(err, qt.IsNil)
	fuel, err := fx.groupASet.CustomFieldRegistry.Create(fx.ctxA, models.CustomFieldDefinition{
		Name: "Fuel", Type: models.CustomFieldTypeSelect,
		Options: models.ValuerSlice[models.CustomFieldOption]{{ID: "p1", Label: "Petrol"}, {ID: "d1", Label: "Diesel"}},
	})
	c.Assert(err, qt.IsNil)
	link, err := fx.groupASet.CustomFieldRegistry.Create(fx.ctxA, models.CustomFieldDefinition{Name: "Part of", Type: models.CustomFieldTypeItemLink})
	c.Assert(err, qt.IsNil)
	// Group B already has a Fuel field, with Diesel under another id.
	_, err = fx.groupBSet.CustomFieldRegistry.Create(fx.ctxB, models.CustomFieldDefinition{
		Name: "fuel", Type: models.CustomFieldTypeSelect,
		Options: models.ValuerSlice[models.CustomFieldOption]{{ID: "x9", Label: "Diesel"}},
	})
	c.Assert(err, qt.IsNil)

	other := groupMoveItem(c, fx, "Stays", nil)
	item := groupMoveItem(c, fx, "Moves", models.CustomFieldValues{
		serial.ID: []byte(`"S-1"`),
		fuel.ID:   []byte(`"d1"`),
		link.ID:   []byte(`"` + other.ID + `"`),
	})
	// Another item of group A links to the moving one.
	_, err = fx.groupASet.CommodityRegistry.Update(fx.ctxA, func() models.Commodity {
		o := *other
		o.CustomFields = models.CustomFieldValues{link.ID: []byte(`"` + item.ID + `"`)}
		return o
	}())
	c.Assert(err, qt.IsNil)

	own := groupMoveFile(c, fx, "own.jpg", models.FileLink{EntityType: models.FileLinkCommodity, EntityID: item.ID, Meta: "images"})
	shared := groupMoveFile(c, fx, "shared.jpg",
		models.FileLink{EntityType: models.FileLinkCommodity, EntityID: item.ID, Meta: "documents"},
		models.FileLink{EntityType: models.FileLinkCommodity, EntityID: other.ID, Meta: "documents"})

	_, err = fx.groupASet.CommodityLoanRegistry.Create(fx.ctxA, models.CommodityLoan{
		CommodityID: item.ID, BorrowerName: "Alice", LentAt: models.Date("2024-02-01"), ReturnedAt: models.ToPDate("2024-02-05"),
	})
	c.Assert(err, qt.IsNil)

	result, err := fx.factorySet.CommodityGroupMover.MoveCommodityToGroup(t.Context(), groupMoveRequest(fx, item.ID))
	c.Assert(err, qt.IsNil)
	c.Check(result.MovedFileIDs, qt.DeepEquals, []string{own.ID})
	c.Assert(result.CopiedFileIDs, qt.HasLen, 1)
	c.Check(result.DroppedFieldValues, qt.Equals, 1)

	// The item is in group B, with its asset number, in the chosen area.
	_, err = fx.groupASet.CommodityRegistry.Get(fx.ctxA, item.ID)
	c.Check(err, qt.ErrorIs, registry.ErrNotFound)
	moved, err := fx.groupBSet.CommodityRegistry.Get(fx.ctxB, item.ID)
	c.Assert(err, qt.IsNil)
	c.Check(moved.GroupID, qt.Equals, fx.groupBID)
	c.Check(*moved.AreaID, qt.Equals, fx.areaBID)
	c.Check(moved.AssetNumber, qt.DeepEquals, item.AssetNumber)
	c.Check(moved.CurrentPrice.String(), qt.Equals, "80")

	// Its seller and tag exist in group B now.
	sellerB, err := fx.groupBSet.SellerRegistry.GetByName(fx.ctxB, "alza")
	c.Assert(err, qt.IsNil)
	c.Check(*moved.SellerID, qt.Equals, sellerB.ID)
	c.Check(sellerB.Website, qt.Equals, "https://alza.cz")
	_, err = fx.groupBSet.TagRegistry.GetBySlug(fx.ctxB, models.TagKindCommodity, "kitchen")
	c.Check(err, qt.IsNil)
	_, err = fx.groupBSet.TagRegistry.GetBySlug(fx.ctxB, models.TagKindFile, "invoice")
	c.Check(err, qt.IsNil)

	// Custom fields: Serial was made in group B, Fuel matched by name with
	// Diesel by label, and the item link was dropped.
	fieldsB, err := fx.groupBSet.CustomFieldRegistry.List(fx.ctxB)
	c.Assert(err, qt.IsNil)
	byName := map[string]*models.CustomFieldDefinition{}
	for _, f := range fieldsB {
		byName[f.Name] = f
	}
	c.Assert(byName["Serial"], qt.IsNotNil)
	c.Assert(byName["fuel"], qt.IsNotNil)
	c.Check(byName["Part of"], qt.IsNil)
	c.Check(string(moved.CustomFields[byName["Serial"].ID]), qt.Equals, `"S-1"`)
	c.Check(string(moved.CustomFields[byName["fuel"].ID]), qt.Equals, `"x9"`)
	c.Check(moved.CustomFields, qt.HasLen, 2)
	stayed, err := fx.groupASet.CommodityRegistry.Get(fx.ctxA, other.ID)
	c.Assert(err, qt.IsNil)
	c.Check(stayed.CustomFields, qt.HasLen, 0)

	// The own file moved; the shared one stayed with the other item, and the
	// moved item has a copy of it.
	ownB, err := fx.groupBSet.FileRegistry.Get(fx.ctxB, own.ID)
	c.Assert(err, qt.IsNil)
	c.Check(ownB.Links, qt.HasLen, 1)
	c.Check(ownB.Links[0].GroupID, qt.Equals, fx.groupBID)
	sharedA, err := fx.groupASet.FileRegistry.Get(fx.ctxA, shared.ID)
	c.Assert(err, qt.IsNil)
	c.Check(pgLinkKeys(sharedA), qt.DeepEquals, []string{"commodity/" + other.ID + "/documents"})
	copyB, err := fx.groupBSet.FileRegistry.Get(fx.ctxB, result.CopiedFileIDs[0])
	c.Assert(err, qt.IsNil)
	c.Check(copyB.OriginalPath, qt.Equals, shared.OriginalPath)
	c.Check(pgLinkKeys(copyB), qt.DeepEquals, []string{"commodity/" + item.ID + "/documents"})

	// The loan moved, and the history has the move.
	loans, err := fx.groupBSet.CommodityLoanRegistry.ListByCommodity(fx.ctxB, item.ID)
	c.Assert(err, qt.IsNil)
	c.Check(loans, qt.HasLen, 1)
	events, _, err := fx.groupBSet.CommodityEventRegistry.ListByCommodity(fx.ctxB, item.ID, 0, 50, registry.CommodityEventListOptions{})
	c.Assert(err, qt.IsNil)
	kinds := map[models.CommodityEventKind]bool{}
	for _, e := range events {
		kinds[e.Kind] = true
	}
	c.Check(kinds[models.CommodityEventKindGroupMoved], qt.IsTrue)
}

func TestCommodityGroupMover_Postgres_Refusals(t *testing.T) {
	c := qt.New(t)
	fx := newTagPGFixture(t)

	t.Run("lent out", func(t *testing.T) {
		c := qt.New(t)
		item := groupMoveItem(c, fx, "Lent", nil)
		_, err := fx.groupASet.CommodityLoanRegistry.Create(fx.ctxA, models.CommodityLoan{
			CommodityID: item.ID, BorrowerName: "Bob", LentAt: models.Date("2024-02-01"),
		})
		c.Assert(err, qt.IsNil)
		_, err = fx.factorySet.CommodityGroupMover.MoveCommodityToGroup(t.Context(), groupMoveRequest(fx, item.ID))
		c.Check(err, qt.ErrorIs, registry.ErrCommodityLentOut)
	})

	t.Run("in Trash", func(t *testing.T) {
		c := qt.New(t)
		item := groupMoveItem(c, fx, "Trashed", nil)
		_, err := fx.groupASet.CommodityRegistry.Trash(fx.ctxA, item.ID, fx.user.ID, time.Now())
		c.Assert(err, qt.IsNil)
		_, err = fx.factorySet.CommodityGroupMover.MoveCommodityToGroup(t.Context(), groupMoveRequest(fx, item.ID))
		c.Check(err, qt.ErrorIs, registry.ErrCommodityInTrash)
	})

	t.Run("area of the source group", func(t *testing.T) {
		c := qt.New(t)
		item := groupMoveItem(c, fx, "Wrong area", nil)
		req := groupMoveRequest(fx, item.ID)
		req.TargetAreaID = fx.areaAID
		_, err := fx.factorySet.CommodityGroupMover.MoveCommodityToGroup(t.Context(), req)
		c.Check(err, qt.ErrorIs, registry.ErrTargetAreaNotFound)
		_, err = fx.groupASet.CommodityRegistry.Get(fx.ctxA, item.ID)
		c.Check(err, qt.IsNil)
	})

	t.Run("item of another group", func(t *testing.T) {
		c := qt.New(t)
		item := groupMoveItem(c, fx, "Mine", nil)
		req := groupMoveRequest(fx, item.ID)
		req.SourceGroupID, req.TargetGroupID = fx.groupBID, fx.groupAID
		_, err := fx.factorySet.CommodityGroupMover.MoveCommodityToGroup(t.Context(), req)
		c.Check(err, qt.ErrorIs, registry.ErrNotFound)
	})

	t.Run("validation", func(t *testing.T) {
		c := qt.New(t)
		item := groupMoveItem(c, fx, "Invalid", nil)
		req := groupMoveRequest(fx, item.ID)
		req.Validate = func(_ context.Context, _ *models.Commodity) error { return registry.ErrInvalidInput }
		_, err := fx.factorySet.CommodityGroupMover.MoveCommodityToGroup(t.Context(), req)
		c.Check(err, qt.ErrorIs, registry.ErrInvalidInput)
		_, err = fx.groupASet.CommodityRegistry.Get(fx.ctxA, item.ID)
		c.Check(err, qt.IsNil)
	})
	_ = c
}

// The old asset number is kept when it is free in the target group, and the
// next one is taken otherwise. Prices in the group currency are replaced when
// the request gives them.
func TestCommodityGroupMover_Postgres_AssetNumberAndPrices(t *testing.T) {
	c := qt.New(t)
	fx := newTagPGFixture(t)

	first := groupMoveItem(c, fx, "First", nil)
	_, err := fx.groupBSet.CommodityRegistry.Create(fx.ctxB, models.Commodity{
		Name: "Taken", ShortName: "Taken", Type: models.CommodityTypeOther, AreaID: new(fx.areaBID),
		Count: 1, Status: models.CommodityStatusInUse, Draft: true,
	})
	c.Assert(err, qt.IsNil)

	req := groupMoveRequest(fx, first.ID)
	req.TargetAreaID = ""
	req.Prices = &registry.CommodityGroupMovePrices{CurrentPrice: new(decimal.NewFromInt(55))}
	result, err := fx.factorySet.CommodityGroupMover.MoveCommodityToGroup(t.Context(), req)
	c.Assert(err, qt.IsNil)
	c.Check(*result.Commodity.AssetNumber, qt.Equals, 2)
	c.Check(result.Commodity.AreaID, qt.IsNil)
	c.Check(result.Commodity.CurrentPrice.String(), qt.Equals, "55")
	c.Check(result.Commodity.ConvertedOriginalPrice, qt.IsNil)
	c.Check(result.Commodity.OriginalPrice.String(), qt.Equals, "100")
}

// The target group is read under the move's locks: a group being deleted is
// refused, and so is a currency other than the one the caller expected.
func TestCommodityGroupMover_Postgres_TargetState(t *testing.T) {
	fx := newTagPGFixture(t)

	t.Run("currency changed", func(t *testing.T) {
		c := qt.New(t)
		item := groupMoveItem(c, fx, "Currency", nil)
		req := groupMoveRequest(fx, item.ID)
		req.ExpectedTargetCurrency = "EUR"
		_, err := fx.factorySet.CommodityGroupMover.MoveCommodityToGroup(t.Context(), req)
		c.Check(err, qt.ErrorIs, registry.ErrTargetCurrencyChanged)
		req.ExpectedTargetCurrency = "USD"
		_, err = fx.factorySet.CommodityGroupMover.MoveCommodityToGroup(t.Context(), req)
		c.Check(err, qt.IsNil)
	})

	t.Run("group being deleted", func(t *testing.T) {
		c := qt.New(t)
		item := groupMoveItem(c, fx, "Deleting", nil)
		_, err := fx.dbx.ExecContext(t.Context(), `UPDATE location_groups SET status = 'pending_deletion' WHERE id = $1`, fx.groupBID)
		c.Assert(err, qt.IsNil)
		defer func() {
			_, err := fx.dbx.ExecContext(context.Background(), `UPDATE location_groups SET status = 'active' WHERE id = $1`, fx.groupBID)
			c.Assert(err, qt.IsNil)
		}()
		_, err = fx.factorySet.CommodityGroupMover.MoveCommodityToGroup(t.Context(), groupMoveRequest(fx, item.ID))
		c.Check(err, qt.ErrorIs, registry.ErrTargetGroupNotActive)
		_, err = fx.groupASet.CommodityRegistry.Get(fx.ctxA, item.ID)
		c.Check(err, qt.IsNil)
	})
}

// A shared file in Trash stays in Trash as the moved item's copy, and rows
// written for the item from its old group after the move are refused.
func TestCommodityGroupMover_Postgres_TrashedCopyAndLateWrites(t *testing.T) {
	c := qt.New(t)
	fx := newTagPGFixture(t)
	other := groupMoveItem(c, fx, "Stays", nil)
	item := groupMoveItem(c, fx, "Moves", nil)
	shared := groupMoveFile(c, fx, "shared.jpg",
		models.FileLink{EntityType: models.FileLinkCommodity, EntityID: item.ID, Meta: "documents"},
		models.FileLink{EntityType: models.FileLinkCommodity, EntityID: other.ID, Meta: "documents"})
	c.Assert(fx.groupASet.FileRegistry.Trash(fx.ctxA, shared.ID, fx.user.ID, "", time.Now()), qt.IsNil)
	loose := groupMoveFile(c, fx, "loose.jpg")

	result, err := fx.factorySet.CommodityGroupMover.MoveCommodityToGroup(t.Context(), groupMoveRequest(fx, item.ID))
	c.Assert(err, qt.IsNil)
	c.Assert(result.CopiedFileIDs, qt.HasLen, 1)
	_, err = fx.groupBSet.FileRegistry.Get(fx.ctxB, result.CopiedFileIDs[0])
	c.Check(err, qt.ErrorIs, registry.ErrNotFound)
	trashed, err := fx.groupBSet.FileRegistry.GetTrashed(fx.ctxB, result.CopiedFileIDs[0])
	c.Assert(err, qt.IsNil)
	c.Check(trashed.OriginalPath, qt.Equals, shared.OriginalPath)

	// From the old group, the item is gone: a loan or an attachment for it
	// is refused instead of landing in the group it left.
	_, err = fx.groupASet.CommodityLoanRegistry.Create(fx.ctxA, models.CommodityLoan{
		CommodityID: item.ID, BorrowerName: "Late", LentAt: models.Date("2024-03-01"),
	})
	c.Check(err, qt.ErrorIs, registry.ErrNotFound)
	_, _, err = fx.groupASet.FileRegistry.AddLink(fx.ctxA, models.FileLink{
		FileID: loose.ID, EntityType: models.FileLinkCommodity, EntityID: item.ID, Meta: "images",
	})
	c.Check(err, qt.ErrorIs, registry.ErrNotFound)
}
