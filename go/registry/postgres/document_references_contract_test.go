package postgres_test

import (
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/registrytest"
)

func TestDocumentReferenceContract_Postgres(t *testing.T) {
	fx := newFileLinkPGFixture(t)
	registrytest.RunDocumentReferenceContract(t, fx.ctx, fx.set)
}

func TestDocumentReferences_Postgres_GroupMove(t *testing.T) {
	c := qt.New(t)
	fx := newTagPGFixture(t)
	move := groupMoveItem(c, fx, "Moving drill", nil)
	stay := groupMoveItem(c, fx, "Other drill", nil)
	destination := must.Must(fx.groupBSet.CommodityRegistry.Create(fx.ctxB, models.Commodity{
		Name: "Destination drill", ShortName: "Destination drill", Type: models.CommodityTypeOther,
		Count: 1, Status: models.CommodityStatusInUse, Tags: models.ValuerSlice[string]{},
	}))
	a := fx.groupASet.DocumentReferenceRegistry
	b := fx.groupBSet.DocumentReferenceRegistry
	ref := must.Must(models.NewDocumentReference(fx.ctxA, "https://records.example/documents/32/", "Group A title"))
	first, _, err := a.Attach(fx.ctxA, move.ID, *ref)
	c.Assert(err, qt.IsNil)
	_, _, err = a.Attach(fx.ctxA, stay.ID, *ref)
	c.Assert(err, qt.IsNil)
	_, err = b.Rename(fx.ctxB, first.Reference.ID, "Wrong group")
	c.Check(err, qt.ErrorIs, registry.ErrNotFound)
	_, _, err = b.Attach(fx.ctxB, move.ID, *ref)
	c.Check(err, qt.ErrorIs, registry.ErrNotFound)
	ref.Title = "Group B title"
	existing, _, err := b.Attach(fx.ctxB, destination.ID, *ref)
	c.Assert(err, qt.IsNil)
	private := must.Must(models.NewDocumentReference(fx.ctxA, "https://records.example/documents/33/", "Only one item"))
	_, _, err = a.Attach(fx.ctxA, move.ID, *private)
	c.Assert(err, qt.IsNil)

	_, err = fx.factorySet.CommodityGroupMover.MoveCommodityToGroup(fx.ctxA, groupMoveRequest(fx, move.ID))
	c.Assert(err, qt.IsNil)
	sourceRefs := must.Must(a.List(fx.ctxA))
	c.Assert(sourceRefs, qt.HasLen, 1)
	c.Check(sourceRefs[0].CommodityIDs, qt.DeepEquals, []string{stay.ID})
	targetRefs := must.Must(b.ListByCommodities(fx.ctxB, move.ID))
	c.Assert(targetRefs, qt.HasLen, 2)
	c.Check(targetRefs[0].Reference.ID, qt.Equals, existing.Reference.ID)
	c.Check(targetRefs[0].Reference.Title, qt.Equals, "Group B title")
	c.Check(targetRefs[0].CommodityIDs, qt.ContentEquals, []string{move.ID, destination.ID})
	c.Check(targetRefs[1].CommodityIDs, qt.DeepEquals, []string{move.ID})
}
