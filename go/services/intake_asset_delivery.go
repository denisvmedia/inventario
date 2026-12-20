package services

import (
	"context"
	"errors"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

func (s *IntakeService) deliverToAsset(
	ctx context.Context, set *registry.Set, n normalizedDelivery, doc models.IntakeDocument, file *IntakeDeliveredFile,
) (*IntakeDeliveryResult, error) {
	reg := set.IntakeDocumentRegistry
	current, err := reg.GetByExternalID(ctx, doc.ExternalSystem, doc.ExternalInstance, doc.ExternalDocumentID)
	if err == nil {
		return s.existingAssetDeliveryResult(ctx, set, doc, current)
	}
	if !errors.Is(err, registry.ErrNotFound) {
		return nil, err
	}
	if file == nil && n.SourceURL == "" {
		return nil, ErrIntakeNothingToAttach
	}
	doc.ReferenceSynced = true
	input := registry.IntakeAssetDelivery{AssetNumber: n.AssetNumber, Document: doc}
	if file != nil {
		input.File = s.deliveredFile(n, file)
	}
	if n.SourceURL != "" {
		ref, err := models.NewDocumentReference(ctx, n.SourceURL, n.Title)
		if err != nil {
			return nil, err
		}
		input.Reference = ref
	}
	written, created, err := reg.DeliverToAsset(ctx, input)
	if errors.Is(err, registry.ErrDeliveryAssetNotFound) {
		return nil, ErrIntakeAssetNotFound
	}
	if err != nil {
		if written != nil {
			return &IntakeDeliveryResult{Document: written.Document, File: written.File}, err
		}
		return nil, err
	}
	if created {
		return &IntakeDeliveryResult{
			Document: written.Document, File: written.File, State: models.IntakeDocumentItem,
			Created: true, Delivery: models.IntakeDeliveryCreated,
		}, nil
	}
	return s.existingAssetDeliveryResult(ctx, set, doc, written.Document)
}

func (s *IntakeService) existingAssetDeliveryResult(
	ctx context.Context, set *registry.Set, incoming models.IntakeDocument, current *models.IntakeDocument,
) (*IntakeDeliveryResult, error) {
	result := &IntakeDeliveryResult{
		Document: current, Delivery: models.IntakeDeliveryUnchanged,
	}
	state, err := s.documentState(ctx, set, current)
	if err != nil {
		return result, err
	}
	result.State = state
	if incoming.PayloadHash != current.PayloadHash {
		reason := models.IntakeDeliveryTargetChanged
		switch state {
		case models.IntakeDocumentItem:
			reason = models.IntakeDeliveryItem
		case models.IntakeDocumentBatch:
			reason = models.IntakeDeliveryScanned
		case models.IntakeDocumentRemoved:
			reason = models.IntakeDeliveryRemoved
		}
		ignoreDelivery(ctx, result, reason)
	}
	return result, nil
}
