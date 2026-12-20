//go:build !legacy_xml_backup

package processor

import (
	"archive/tar"
	"errors"
	"io"
	"slices"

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
	known := make(map[string][]string)
	if w.options.Strategy != types.RestoreStrategyFullReplace {
		existing, err := reg.List(w.ctx)
		if err != nil {
			return err
		}
		for _, reference := range existing {
			known[reference.Reference.URL] = reference.CommodityIDs
		}
	}
	refs := w.documentReferences.References
	return w.restoreRecords("Document references", "document reference", len(refs), func(i int) (bool, error) {
		return w.applyDocumentReference(reg, refs[i], known)
	})
}

func (w *inbWalker) applyDocumentReference(
	reg registry.DocumentReferenceRegistry, entry types.INBDocumentReference, known map[string][]string,
) (bool, error) {
	ref, err := models.RestoreDocumentReference(w.ctx, entry.URL, entry.Title)
	if err != nil {
		// Avoid echoing an archived URL, which could be a share link.
		return false, errors.New("invalid document reference URL or title")
	}
	ref.CreatedAt, ref.UpdatedAt, err = entry.Timestamps()
	if err != nil {
		return false, errors.New("invalid document reference timestamp")
	}
	linked := known[ref.URL]
	ids := make([]string, 0, len(entry.CommodityIDs))
	for _, alias := range entry.CommodityIDs {
		id := w.idMapping.Commodities[alias]
		if !w.referenceItems[alias] || slices.Contains(linked, id) {
			continue
		}
		if w.options.DryRun {
			return true, nil
		}
		if id != "" {
			ids = append(ids, id)
		}
	}
	if len(ids) == 0 {
		return false, nil
	}
	stored, _, err := reg.AttachAll(w.ctx, ids, *ref)
	if err != nil {
		return false, errors.New("failed to restore document reference links")
	}
	known[ref.URL] = stored.CommodityIDs
	return true, nil
}
