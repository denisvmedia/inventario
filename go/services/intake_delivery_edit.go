package services

import (
	"context"
	"errors"
	"log/slog"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

func (s *IntakeService) prepareDeliverySession(
	ctx context.Context, set *registry.Set, n normalizedDelivery, file *IntakeDeliveredFile, result *IntakeDeliveryResult,
) (*models.IntakeSession, error) {
	candidate, err := n.candidate()
	if err != nil {
		return nil, err
	}
	prepare := registry.IntakeDeliveryPreparation{
		ExpectedHash: result.Document.PayloadHash, PayloadHash: n.fingerprint(),
		SourceName: n.SourceName, SourceURL: n.SourceURL, Candidate: candidate,
	}
	needsFile, err := deliveryNeedsReplacement(ctx, set, result.Document, file)
	if err != nil {
		return nil, err
	}
	if needsFile {
		prepare.File = s.deliveredFile(n, file)
	}
	out, err := set.IntakeDocumentRegistry.PrepareDelivery(ctx, result.Document.ID, prepare)
	if out != nil {
		result.File = out.File
	}
	if err != nil {
		return nil, err
	}
	result.Document = out.Document
	result.prepared = true
	if prepare.PayloadHash != prepare.ExpectedHash && !result.Created {
		result.Delivery = models.IntakeDeliveryUpdated
	}
	return out.Session, nil
}

func (s *IntakeService) reviseDelivery(
	ctx context.Context, set *registry.Set, n normalizedDelivery, file *IntakeDeliveredFile, hash string, result *IntakeDeliveryResult,
) error {
	candidate, err := n.candidate()
	if err != nil {
		return err
	}
	input := intakeDraftInput{sellers: set.SellerRegistry, types: set.ItemTypeRegistry}
	values, err := intakeDraftValues(ctx, input, &candidate)
	if err != nil {
		return err
	}
	edit := registry.IntakeDeliveryEdit{
		PayloadHash: hash, SourceName: n.SourceName, SourceURL: n.SourceURL,
		Values: values, Candidate: candidate,
	}
	for result.Document.PayloadHash != hash {
		if err := ctx.Err(); err != nil {
			return err
		}
		state, err := s.documentState(ctx, set, result.Document)
		if err != nil {
			return err
		}
		switch state {
		case models.IntakeDocumentItem:
			ignoreDelivery(ctx, result, models.IntakeDeliveryItem)
			return nil
		case models.IntakeDocumentRemoved:
			ignoreDelivery(ctx, result, models.IntakeDeliveryRemoved)
			return nil
		case models.IntakeDocumentPending:
			return registry.ErrRevisionConflict
		}
		if result.Document.DraftRevision == nil {
			ignoreDelivery(ctx, result, models.IntakeDeliveryDraftEdited)
			return nil
		}
		edit.ExpectedHash = result.Document.PayloadHash
		edit.ExpectedRevision = *result.Document.DraftRevision
		err = s.reviseDraftDelivery(ctx, set, n, file, edit, result)
		if !errors.Is(err, registry.ErrRevisionConflict) || result.File != nil {
			return err
		}
		current, err := set.IntakeDocumentRegistry.Get(ctx, result.Document.ID)
		if err != nil {
			return err
		}
		result.Document = current
	}
	return nil
}

func (s *IntakeService) reviseDraftDelivery(
	ctx context.Context, set *registry.Set, n normalizedDelivery, file *IntakeDeliveredFile,
	edit registry.IntakeDeliveryEdit, result *IntakeDeliveryResult,
) error {
	needed, err := deliveryNeedsReplacement(ctx, set, result.Document, file)
	if err != nil {
		return err
	}
	if needed {
		edit.File = s.deliveredFile(n, file)
	}
	out, err := set.IntakeDocumentRegistry.ReviseDelivery(ctx, result.Document.ID, edit)
	if out != nil {
		result.File = out.File
	}
	if err != nil {
		return err
	}
	result.Document = out.Document
	if out.IgnoredReason != "" {
		ignoreDelivery(ctx, result, out.IgnoredReason)
		return nil
	}
	if !result.Created {
		result.Delivery = models.IntakeDeliveryUpdated
	}
	return nil
}

func deliveryNeedsReplacement(ctx context.Context, set *registry.Set, doc *models.IntakeDocument, file *IntakeDeliveredFile) (bool, error) {
	if file == nil {
		return false, nil
	}
	if doc.FileID == nil {
		return true, nil
	}
	previous, err := set.FileRegistry.Get(ctx, *doc.FileID)
	if errors.Is(err, registry.ErrNotFound) {
		// The old attachment may be gone. A pending delivery can still
		// use this upload. A completed draft will be protected by the
		// conditional revision and the transaction will keep no file.
		return true, nil
	}
	if err != nil {
		return false, err
	}
	return previous.File == nil || file.SHA256 != previous.SHA256, nil
}

func ignoreDelivery(ctx context.Context, result *IntakeDeliveryResult, reason models.IntakeDeliveryIgnoredReason) {
	result.Created = false
	result.Delivery = models.IntakeDeliveryIgnored
	result.IgnoredReason = reason
	slog.InfoContext(ctx, "Ignored a changed document delivery", "document_id", result.Document.ID, "reason", reason)
}
