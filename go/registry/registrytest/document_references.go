package registrytest

import (
	"context"
	"slices"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

func RunDocumentReferenceContract(t *testing.T, ctx context.Context, set *registry.Set) {
	c := qt.New(t)
	items := set.CommodityRegistry
	newItem := func(name string) *models.Commodity {
		row, err := items.Create(ctx, models.Commodity{
			Name: name, ShortName: name, Type: models.CommodityTypeOther, Count: 1,
			Status: models.CommodityStatusInUse, Tags: models.ValuerSlice[string]{},
		})
		c.Assert(err, qt.IsNil)
		return row
	}
	first := newItem("First drill")
	second := newItem("Second drill")
	refs := set.DocumentReferenceRegistry
	a, err := models.NewDocumentReference(ctx, "HTTPS://docs.example/documents/32/details?x=3", "Invoice")
	c.Assert(err, qt.IsNil)
	b, err := models.NewDocumentReference(ctx, "https://docs.example/documents/32/notes", "Same invoice")
	c.Assert(err, qt.IsNil)
	var writes sync.WaitGroup
	var added [2]registry.LinkedDocumentReference
	var created [2]bool
	var failures [2]error
	for i, entry := range []*models.DocumentReference{a, b} {
		writes.Go(func() {
			id := []string{first.ID, second.ID}[i]
			added[i], created[i], failures[i] = refs.Attach(ctx, id, *entry)
		})
	}
	writes.Wait()
	c.Assert(failures[0], qt.IsNil)
	c.Assert(failures[1], qt.IsNil)
	c.Check(created[0], qt.Not(qt.Equals), created[1])
	c.Check(added[0].Reference.ID, qt.Equals, added[1].Reference.ID)
	repeat, made, err := refs.Attach(ctx, first.ID, *a)
	c.Assert(err, qt.IsNil)
	c.Check(made, qt.IsFalse)
	want := []string{first.ID, second.ID}
	slices.Sort(want)
	c.Check(repeat.CommodityIDs, qt.DeepEquals, want)
	list, err := refs.ListByCommodities(ctx, second.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(list, qt.HasLen, 1)
	c.Check(list[0].CommodityIDs, qt.DeepEquals, want)
	c.Check(list[0].Reference.URL, qt.Equals, "https://docs.example/documents/32/")
	preview, err := refs.FindByURL(ctx, *b)
	c.Assert(err, qt.IsNil)
	c.Check(preview.Reference.ID, qt.Equals, repeat.Reference.ID)
	c.Check(preview.CommodityIDs, qt.DeepEquals, want)

	renamed, err := refs.Rename(ctx, repeat.Reference.ID, "Warranty invoice")
	c.Assert(err, qt.IsNil)
	c.Check(renamed.Reference.Title, qt.Equals, "Warranty invoice")
	_, err = refs.Rename(ctx, repeat.Reference.ID, "")
	c.Check(err, qt.IsNotNil)

	_, err = items.Trash(ctx, first.ID, first.CreatedByUserID, time.Now())
	c.Assert(err, qt.IsNil)
	_, err = items.Restore(ctx, first.ID)
	c.Assert(err, qt.IsNil)
	list, err = refs.ListByCommodities(ctx, first.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(list, qt.HasLen, 1)
	c.Check(list[0].CommodityIDs, qt.DeepEquals, want)
	_, err = items.Trash(ctx, first.ID, first.CreatedByUserID, time.Now())
	c.Assert(err, qt.IsNil)
	purged, err := items.PurgeTrashed(ctx, first.ID)
	c.Assert(err, qt.IsNil)
	c.Check(purged, qt.IsTrue)
	list, err = refs.ListByCommodities(ctx, second.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(list, qt.HasLen, 1)
	c.Check(list[0].CommodityIDs, qt.DeepEquals, []string{second.ID})
	c.Assert(refs.Detach(ctx, second.ID, repeat.Reference.ID), qt.IsNil)
	_, err = refs.FindByURL(ctx, *b)
	c.Check(err, qt.ErrorIs, registry.ErrNotFound)
	list, err = refs.List(ctx)
	c.Assert(err, qt.IsNil)
	c.Check(list, qt.HasLen, 0)
}

func RunDraftDocumentReferenceContract(t *testing.T, ctx context.Context, set *registry.Set) {
	c := qt.New(t)
	makeDraft := func(key string) *models.CommodityDraft {
		draft, _, err := set.CommodityDraftRegistry.CreateOrGet(ctx, models.CommodityDraft{
			ClientKey: key, Values: models.CommodityDraftValues{"name": "Drill"},
		})
		c.Assert(err, qt.IsNil)
		return draft
	}
	draft := makeDraft("valid-draft-reference")
	discard := makeDraft("discarded-draft-reference")
	refs := set.DocumentReferenceRegistry
	ref, err := models.NewDocumentReference(ctx, "https://docs.example/documents/55/", "Invoice")
	c.Assert(err, qt.IsNil)
	first, created, err := refs.AttachDraft(ctx, draft.ID, *ref)
	c.Assert(err, qt.IsNil)
	c.Check(created, qt.IsTrue)
	c.Check(first.DraftIDs, qt.DeepEquals, []string{draft.ID})
	c.Check(first.CommodityIDs, qt.HasLen, 0)
	repeat, created, err := refs.AttachDraft(ctx, draft.ID, *ref)
	c.Assert(err, qt.IsNil)
	c.Check(created, qt.IsFalse)
	c.Check(repeat.DraftIDs, qt.DeepEquals, []string{draft.ID})
	_, _, err = refs.AttachDraft(ctx, "missing-draft", *ref)
	c.Check(err, qt.ErrorIs, registry.ErrNotFound)
	c.Assert(refs.DetachDraft(ctx, draft.ID, first.Reference.ID), qt.IsNil)
	second, _, err := refs.AttachDraft(ctx, draft.ID, *ref)
	c.Assert(err, qt.IsNil)
	promoted, err := set.CommodityDraftRegistry.Promote(ctx, draft.ID, draft.Revision, "promote-with-reference", models.Commodity{
		Name: "Drill", ShortName: "Drill", Type: models.CommodityTypeOther, Count: 1,
		Status: models.CommodityStatusInUse, Tags: models.ValuerSlice[string]{},
	})
	c.Assert(err, qt.IsNil)
	linked, err := refs.ListByCommodities(ctx, promoted.Commodity.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(linked, qt.HasLen, 1)
	c.Check(linked[0].Reference.ID, qt.Equals, second.Reference.ID)
	c.Check(linked[0].DraftIDs, qt.HasLen, 0)
	_, _, err = refs.AttachDraft(ctx, draft.ID, *ref)
	c.Check(err, qt.ErrorIs, registry.ErrDraftPromoted)

	ref, err = models.NewDocumentReference(ctx, "https://docs.example/documents/56/", "Unused")
	c.Assert(err, qt.IsNil)
	_, _, err = refs.AttachDraft(ctx, discard.ID, *ref)
	c.Assert(err, qt.IsNil)
	_, err = set.CommodityDraftRegistry.MarkDiscarding(ctx, discard.ID)
	c.Assert(err, qt.IsNil)
	_, _, err = refs.AttachDraft(ctx, discard.ID, *ref)
	c.Check(err, qt.ErrorIs, registry.ErrDraftDiscarded)
	c.Assert(set.CommodityDraftRegistry.DeleteDiscarding(ctx, discard.ID), qt.IsNil)
	all, err := refs.List(ctx)
	c.Assert(err, qt.IsNil)
	c.Assert(all, qt.HasLen, 1)
	c.Check(all[0].Reference.ID, qt.Equals, second.Reference.ID)
}
