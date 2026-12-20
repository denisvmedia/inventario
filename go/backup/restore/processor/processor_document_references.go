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
	known := make(map[string]registry.LinkedDocumentReference)
	if w.options.Strategy != types.RestoreStrategyFullReplace {
		existing, err := reg.List(w.ctx)
		if err != nil {
			return err
		}
		for _, reference := range existing {
			known[reference.Reference.URL] = reference
		}
	}
	refs := w.documentReferences.References
	return w.restoreRecords("Document references", "document reference", len(refs), func(i int) (bool, error) {
		return w.applyDocumentReference(reg, refs[i], known)
	})
}

func (w *inbWalker) applyDocumentReference(
	reg registry.DocumentReferenceRegistry, entry types.INBDocumentReference, known map[string]registry.LinkedDocumentReference,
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
		if !w.referenceItems[alias] || slices.Contains(linked.CommodityIDs, id) {
			continue
		}
		if w.options.DryRun {
			return true, nil
		}
		if id != "" {
			ids = append(ids, id)
		}
	}
	if w.options.DryRun {
		return w.previewDraftReferenceLinks(entry.DraftIDs, linked)
	}
	if len(ids) != 0 {
		stored, _, err := reg.AttachAll(w.ctx, ids, *ref)
		if err != nil {
			return false, errors.New("failed to restore document reference links")
		}
		known[ref.URL] = stored
	}
	draftsAttached, err := w.restoreDraftReferenceLinks(reg, entry.DraftIDs, *ref, known)
	return len(ids) != 0 || draftsAttached, err
}

func (w *inbWalker) restoreDraftReferenceLinks(
	reg registry.DocumentReferenceRegistry, aliases []string, ref models.DocumentReference, known map[string]registry.LinkedDocumentReference,
) (bool, error) {
	var attached bool
	for _, alias := range aliases {
		id := w.draftIDs[alias]
		if kept := w.keptDrafts[alias]; id == "" && kept != nil {
			id = kept.ID
		}
		linked := known[ref.URL]
		if id == "" || slices.Contains(linked.DraftIDs, id) {
			continue
		}
		stored, err := w.restoreDraftReference(reg, id, ref, linked.CommodityIDs)
		if err != nil {
			return false, err
		}
		if stored.Reference != nil {
			known[ref.URL] = stored
			attached = true
		}
	}
	return attached, nil
}

func (w *inbWalker) previewDraftReferenceLinks(aliases []string, linked registry.LinkedDocumentReference) (bool, error) {
	for _, alias := range aliases {
		if w.previewReferenceDrafts[alias] {
			return true, nil
		}
		draft := w.keptDrafts[alias]
		if draft == nil || slices.Contains(linked.DraftIDs, draft.ID) {
			continue
		}
		changed, err := w.previewKeptDraftReference(draft.ID, linked.CommodityIDs)
		if changed || err != nil {
			return changed, err
		}
	}
	return false, nil
}

// A draft may have been promoted since the restore resolved its client key.
// Check the current target before counting a link the group already has.
func (w *inbWalker) previewKeptDraftReference(draftID string, linkedItems []string) (bool, error) {
	drafts, err := w.proc.factorySet.CommodityDraftRegistryFactory.CreateUserRegistry(w.ctx)
	if err != nil {
		return false, err
	}
	draft, err := drafts.Get(w.ctx, draftID)
	if errors.Is(err, registry.ErrNotFound) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if draft.Status == models.CommodityDraftOpen {
		return true, nil
	}
	id := draft.PromotedCommodityID
	if id == nil || slices.Contains(linkedItems, *id) {
		return false, nil
	}
	commodities, err := w.proc.factorySet.CommodityRegistryFactory.CreateUserRegistry(w.ctx)
	if err != nil {
		return false, err
	}
	_, err = commodities.Get(w.ctx, *id)
	if errors.Is(err, registry.ErrNotFound) {
		return false, nil
	}
	return err == nil, err
}

func (w *inbWalker) restoreDraftReference(
	reg registry.DocumentReferenceRegistry, draftID string, ref models.DocumentReference, linkedItems []string,
) (registry.LinkedDocumentReference, error) {
	stored, _, err := reg.AttachDraft(w.ctx, draftID, ref)
	if errors.Is(err, registry.ErrDraftPromoted) {
		drafts, readErr := w.proc.factorySet.CommodityDraftRegistryFactory.CreateUserRegistry(w.ctx)
		if readErr != nil {
			return stored, readErr
		}
		draft, readErr := drafts.Get(w.ctx, draftID)
		if readErr != nil {
			return stored, readErr
		}
		if draft.PromotedCommodityID != nil {
			if slices.Contains(linkedItems, *draft.PromotedCommodityID) {
				return stored, nil
			}
			stored, _, err = reg.Attach(w.ctx, *draft.PromotedCommodityID, ref)
		}
	}
	if errors.Is(err, registry.ErrNotFound) || errors.Is(err, registry.ErrDraftDiscarded) {
		return stored, nil
	}
	if err != nil {
		return stored, errors.New("failed to restore draft document reference")
	}
	return stored, nil
}
