//go:build !legacy_xml_backup

package processor

import (
	"archive/tar"
	"errors"
	"io"

	"go.5x5.cz/inventario/backup/restore/types"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

func (w *inbWalker) handleDocumentReferencesMember(hdr *tar.Header, r io.Reader) error {
	if w.documentReferences != nil {
		return errors.New("backup has multiple document references members")
	}
	doc := new(types.INBDocumentReferences)
	if err := decodeJSONMember(hdr, r, "document references", doc); err != nil {
		return err
	}
	w.documentReferences = doc
	return nil
}

func (w *inbWalker) restoreDocumentReferences() error {
	factory := w.proc.factorySet.DocumentReferenceRegistryFactory
	if w.documentReferences == nil || factory == nil {
		return nil
	}
	reg, err := factory.CreateUserRegistry(w.ctx)
	if err != nil {
		return err
	}
	refs := w.documentReferences.References
	return w.restoreRecords("Document references", "document reference", len(refs), func(i int) (bool, error) {
		return w.applyDocumentReference(reg, refs[i])
	})
}

func (w *inbWalker) applyDocumentReference(reg registry.DocumentReferenceRegistry, entry types.INBDocumentReference) (bool, error) {
	ref, err := models.RestoreDocumentReference(w.ctx, entry.URL, entry.Title)
	if err != nil {
		// Avoid echoing an archived URL, which could be a share link.
		return false, errors.New("invalid document reference URL or title")
	}
	ref.CreatedAt, ref.UpdatedAt, err = entry.Timestamps()
	if err != nil {
		return false, errors.New("invalid document reference timestamp")
	}
	if w.options.DryRun {
		return len(entry.CommodityIDs) != 0, nil
	}
	ids := make([]string, 0, len(entry.CommodityIDs))
	for _, alias := range entry.CommodityIDs {
		if id := w.idMapping.Commodities[alias]; id != "" {
			ids = append(ids, id)
		}
	}
	if len(ids) == 0 {
		return false, nil
	}
	_, _, err = reg.AttachAll(w.ctx, ids, *ref)
	if err != nil {
		return false, errors.New("failed to restore document reference links")
	}
	return true, nil
}
