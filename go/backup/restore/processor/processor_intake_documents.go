//go:build !legacy_xml_backup

package processor

import (
	"archive/tar"
	"errors"
	"fmt"
	"io"
	"slices"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"

	"go.5x5.cz/inventario/backup/restore/types"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// intakeDocumentsStep is the restore log step of the delivered documents
// member.
const intakeDocumentsStep = "Delivered documents"

// handleIntakeDocumentsMember decodes the delivered documents (format 3.7).
// The records are restored after their item, draft and file IDs are mapped.
func (w *inbWalker) handleIntakeDocumentsMember(hdr *tar.Header, r io.Reader) error {
	if w.intakeDocuments != nil {
		return errx.Classify(fmt.Errorf("duplicate delivered documents member"), ErrMalformedEntity)
	}
	var doc types.INBIntakeDocumentsDoc
	if err := decodeJSONMember(hdr, r, "delivered documents", &doc); err != nil {
		return err
	}
	w.intakeDocuments = &doc
	return nil
}

func (w *inbWalker) restoreIntakeDocuments() error {
	doc := w.intakeDocuments
	if doc == nil || w.proc.factorySet.IntakeDocumentRegistryFactory == nil {
		return nil
	}
	return w.restoreRecords(intakeDocumentsStep, "delivered document", len(doc.Documents), func(i int) (bool, error) {
		return w.applyIntakeDocument(&doc.Documents[i])
	})
}

// applyIntakeDocument recreates the record of one delivered document, or
// keeps the group's record with the same identity (created=false). The draft
// and the item are mapped to the ones the restore made or kept. A document
// whose draft was made but which the restore brings back neither as a draft
// nor as an item gets an empty draft id: the delivery made its draft, and a
// repeat of it must not make another.
func (w *inbWalker) applyIntakeDocument(a *types.INBIntakeDocument) (bool, error) {
	createdAt, updatedAt, err := a.Timestamps()
	if err != nil {
		return false, errx.Classify(errxtrace.Wrap("failed to convert delivered document", err), ErrMalformedEntity)
	}
	doc := models.IntakeDocument{
		ExternalSystem:     a.ExternalSystem,
		ExternalInstance:   a.ExternalInstance,
		ExternalDocumentID: a.ExternalDocumentID,
		SourceName:         a.SourceName,
		SourceURL:          a.SourceURL,
		SourceTitle:        a.SourceTitle,
		ReferenceSynced:    a.ReferenceSynced,
		PayloadHash:        a.PayloadHash,
		Scanned:            a.Scanned,
		CreatedAt:          createdAt,
		UpdatedAt:          updatedAt,
	}
	if err := doc.ValidateFields(w.ctx); err != nil {
		return false, errxtrace.Wrap("invalid delivered document", err, errx.Attrs("intake_document_id", a.ID))
	}
	if doc.PayloadHash == "" {
		return false, fmt.Errorf("delivered document %s has no payload hash", a.ID)
	}
	w.mapIntakeDocumentWork(a, &doc)
	w.mapScannedDocumentTargets(a, &doc)
	if err := w.rebindDeliveryFile(a.FileMetadata, &doc); err != nil {
		return false, err
	}

	reg, err := w.proc.factorySet.IntakeDocumentRegistryFactory.CreateUserRegistry(w.ctx)
	if err != nil {
		return false, errxtrace.Wrap("failed to create intake document registry", err)
	}
	// A dry run of a full replace removes nothing, but the real run would
	// remove the group's records first, so it has nothing to keep.
	if !w.options.DryRun || w.options.Strategy != types.RestoreStrategyFullReplace {
		kept, err := reg.GetByExternalID(w.ctx, doc.ExternalSystem, doc.ExternalInstance, doc.ExternalDocumentID)
		switch {
		case err == nil:
			return false, w.keepIntakeDocument(reg, kept, a.ID)
		case !errors.Is(err, registry.ErrNotFound):
			return false, errxtrace.Wrap("failed to look up delivered document", err, errx.Attrs("intake_document_id", a.ID))
		}
	}
	if w.options.DryRun {
		w.stats.CreatedCount++
		return true, nil
	}
	stored, created, err := reg.CreateOrGet(w.ctx, doc)
	if err != nil {
		return false, errxtrace.Wrap("failed to create delivered document", err, errx.Attrs("intake_document_id", a.ID))
	}
	if !created {
		return false, w.keepIntakeDocument(reg, stored, a.ID)
	}
	w.proc.trackCreatedEntity(stored.ID)
	if err := w.recordPromotedDraft(reg, stored); err != nil {
		return false, errxtrace.Wrap("failed to record the item of a delivered document", err, errx.Attrs("intake_document_id", a.ID))
	}
	w.stats.CreatedCount++
	return true, nil
}

func (w *inbWalker) mapScannedDocumentTargets(a *types.INBIntakeDocument, doc *models.IntakeDocument) {
	for _, id := range a.ScanDraftIDs {
		if mapped := w.draftIDs[id]; mapped != "" {
			doc.ScanDraftIDs = append(doc.ScanDraftIDs, mapped)
		} else if kept := w.keptDrafts[id]; kept != nil {
			doc.ScanDraftIDs = append(doc.ScanDraftIDs, kept.ID)
			if kept.PromotedCommodityID != nil {
				doc.ScanCommodityIDs = append(doc.ScanCommodityIDs, *kept.PromotedCommodityID)
			}
		}
	}
	for _, id := range a.ScanCommodityIDs {
		if mapped := w.idMapping.Commodities[id]; mapped != "" {
			doc.ScanCommodityIDs = append(doc.ScanCommodityIDs, mapped)
		}
	}
}

func (w *inbWalker) rebindDeliveryFile(metadata string, doc *models.IntakeDocument) error {
	if w.options.DryRun || metadata == "" || doc.FileID == nil || doc.DraftID == nil || doc.DraftRevision == nil {
		return nil
	}
	reg, err := w.proc.factorySet.FileRegistryFactory.CreateUserRegistry(w.ctx)
	if err != nil {
		return errxtrace.Wrap("failed to create delivered file registry", err)
	}
	files, err := reg.ListByLinkedEntity(w.ctx, models.FileLinkDraft, *doc.DraftID)
	if err != nil {
		return errxtrace.Wrap("failed to list restored draft attachments", err)
	}
	if len(files) != 1 || files[0].ID != *doc.FileID || models.IntakeFileMetadata(files[0]) != metadata {
		return nil
	}
	for _, link := range files[0].Links {
		if link.EntityType == models.FileLinkDraft && link.EntityID == *doc.DraftID {
			doc.FileMetadata = models.IntakeDraftFileMetadata(metadata, link)
			break
		}
	}
	return nil
}

// keepIntakeDocument keeps the group's record of a document. A record whose
// draft became an item it does not name gets the item, so a restore that
// stored the record and failed to record the item finishes it when it is run
// again. A dry run writes nothing.
func (w *inbWalker) keepIntakeDocument(reg registry.IntakeDocumentRegistry, kept *models.IntakeDocument, archiveID string) error {
	if !w.options.DryRun {
		if err := w.recordPromotedDraft(reg, kept); err != nil {
			return errxtrace.Wrap("failed to record the item of a delivered document", err, errx.Attrs("intake_document_id", archiveID))
		}
	}
	w.stats.SkippedCount++
	return nil
}

// recordPromotedDraft names the item on a document whose draft became one
// that the document does not name: a restored document whose draft was
// promoted while the restore ran, since a promotion records its item only on
// the documents that are there when it commits, or a kept one that an
// earlier restore stored and could not finish.
func (w *inbWalker) recordPromotedDraft(reg registry.IntakeDocumentRegistry, doc *models.IntakeDocument) error {
	if w.proc.factorySet.CommodityDraftRegistryFactory == nil ||
		(!doc.Scanned && (doc.CommodityID != nil || doc.DraftID == nil || *doc.DraftID == "")) {
		return nil
	}
	drafts, err := w.proc.factorySet.CommodityDraftRegistryFactory.CreateUserRegistry(w.ctx)
	if err != nil {
		return err
	}
	if doc.Scanned {
		return w.recordScannedPromotions(reg, drafts, doc)
	}
	draft, err := drafts.Get(w.ctx, *doc.DraftID)
	switch {
	case errors.Is(err, registry.ErrNotFound):
		return nil
	case err != nil:
		return err
	case draft.PromotedCommodityID == nil:
		return nil
	}
	_, err = reg.RecordProgress(w.ctx, doc.ID, registry.IntakeDocumentProgress{CommodityID: draft.PromotedCommodityID})
	return err
}

func (w *inbWalker) recordScannedPromotions(
	reg registry.IntakeDocumentRegistry, drafts registry.CommodityDraftRegistry, doc *models.IntakeDocument,
) error {
	for _, id := range doc.ScanDraftIDs {
		draft, err := drafts.Get(w.ctx, id)
		if errors.Is(err, registry.ErrNotFound) {
			continue
		}
		if err != nil {
			return err
		}
		if draft.PromotedCommodityID != nil && !slices.Contains(doc.ScanCommodityIDs, *draft.PromotedCommodityID) {
			if err := reg.RecordScannedDraft(w.ctx, doc.ID, id); err != nil && !errors.Is(err, registry.ErrNotFound) {
				return err
			}
		}
	}
	return nil
}

// mapIntakeDocumentWork points the document at the draft and the item the
// restore made from the ones the archive names. When a merge kept the
// group's own draft with the archived draft's client key, the document names
// that draft whatever its state: an open draft waits in the inbox, a
// promoted one also gives the item it became unless the archive maps one,
// and one being discarded leaves the document removed.
func (w *inbWalker) mapIntakeDocumentWork(a *types.INBIntakeDocument, doc *models.IntakeDocument) {
	var kept *models.CommodityDraft
	draftID := a.DraftID
	if draftID == "" && !a.DraftMade {
		draftID = w.draftArchiveID[doc.DraftClientKey()]
	}
	if draftID != "" {
		if id := w.draftIDs[draftID]; id != "" {
			doc.DraftID = new(id)
			if a.DraftID != "" {
				doc.DraftRevision = a.DraftRevision
			}
		} else if kept = w.keptDrafts[draftID]; kept != nil {
			doc.DraftID = new(kept.ID)
		}
	}
	if id := w.idMapping.Files[a.FileID]; a.FileID != "" && id != "" {
		doc.FileID = new(id)
	} else if a.FileID != "" {
		doc.DraftRevision = nil
	}
	if id := w.idMapping.Commodities[a.CommodityID]; a.CommodityID != "" && id != "" {
		doc.CommodityID = new(id)
	} else if kept != nil && kept.PromotedCommodityID != nil {
		doc.CommodityID = new(*kept.PromotedCommodityID)
	}
	if (a.DraftMade || draftID != "" || (a.CommodityID != "" && doc.CommodityID == nil)) && doc.DraftID == nil {
		doc.DraftID = new("")
	}
}
