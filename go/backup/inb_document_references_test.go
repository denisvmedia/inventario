//go:build !legacy_xml_backup

package backup_test

import (
	"encoding/json"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/backup/restore/types"
	"go.5x5.cz/inventario/models"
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
