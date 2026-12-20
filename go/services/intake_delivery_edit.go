package services

import (
	"context"
	"errors"
	"log/slog"

	"go.5x5.cz/inventario/appctx"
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
		SourceName: n.SourceName, SourceURL: n.SourceURL, SourceTitle: n.Title, Candidate: candidate,
	}
	if file != nil {
		// A legacy pending record can have saved an attachment before
		// creating its session. Use the supplied file without changing
		// the legacy attachment, which other records may share.
		prepare.File = s.deliveredFile(n, file)
	}
	prepare.ScanQueueLimit = s.deliveryScanQueueLimit(ctx, file)
	out, err := set.IntakeDocumentRegistry.PrepareDelivery(ctx, result.Document.ID, prepare)
	if errors.Is(err, registry.ErrIntakeQueueFull) && out == nil {
		slog.InfoContext(ctx, "Used draft fallback for delivered document", "document_id", result.Document.ID, "reason", "queue_full")
		prepare.ScanQueueLimit = 0
		out, err = set.IntakeDocumentRegistry.PrepareDelivery(ctx, result.Document.ID, prepare)
	}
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

func (s *IntakeService) deliveryScanQueueLimit(ctx context.Context, file *IntakeDeliveredFile) int {
	group := appctx.GroupFromContext(ctx)
	if group == nil || !group.Settings.ScanDeliveredDocuments() || file == nil || !AllowedMIMETypes[file.MIMEType] {
		return 0
	}
	if !s.scanEnabled(ctx) {
		slog.InfoContext(ctx, "Used draft fallback for delivered document", "group_id", group.ID, "reason", "no_provider")
		return 0
	}
	cfg := s.scan.Config()
	if cfg.MaxPhotoBytes > 0 && file.Size > int64(cfg.MaxPhotoBytes) {
		return 0
	}
	return s.cfg.MaxQueuedPerGroup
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
		SourceTitle: n.Title,
		Values:      values, Candidate: candidate,
	}
	if file != nil {
		edit.File = s.deliveredFile(n, file)
	}
	for result.Document.PayloadHash != hash {
		if err := ctx.Err(); err != nil {
			return err
		}
		if result.Document.Scanned {
			ignoreDelivery(ctx, result, models.IntakeDeliveryScanned)
			return nil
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
		err = s.reviseDraftDelivery(ctx, set, edit, result)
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
	ctx context.Context, set *registry.Set, edit registry.IntakeDeliveryEdit, result *IntakeDeliveryResult,
) error {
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

func ignoreDelivery(ctx context.Context, result *IntakeDeliveryResult, reason models.IntakeDeliveryIgnoredReason) {
	result.Created = false
	result.Delivery = models.IntakeDeliveryIgnored
	result.IgnoredReason = reason
	slog.InfoContext(ctx, "Ignored a changed document delivery", "document_id", result.Document.ID, "reason", reason)
}
