package services

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// BackfillDeliveredDocumentReferences repairs deliveries from older
// versions and deliveries restored from backups that predate references.
// Each pass walks bounded pages. The registry makes a concurrent pass
// or retry idempotent and preserves later removals by a member.
func BackfillDeliveredDocumentReferences(ctx context.Context, factory *registry.FactorySet) error {
	if factory.IntakeDocumentRegistryFactory == nil || factory.DocumentReferenceRegistryFactory == nil {
		return nil
	}
	service := factory.IntakeDocumentRegistryFactory.CreateServiceRegistry()
	const pageSize = 100
	var after string
	for ctx.Err() == nil {
		docs, err := service.ReferenceBackfillPage(ctx, after, pageSize)
		if err != nil {
			return err
		}
		for _, doc := range docs {
			if err := backfillDeliveryReference(ctx, factory.IntakeDocumentRegistryFactory, doc); err != nil &&
				!errors.Is(err, registry.ErrNotFound) {
				// Addresses can be public share links. Keep them out of the log.
				slog.WarnContext(ctx, "could not backfill delivered document reference", "intake_document_id", doc.ID)
			}
			after = doc.ID
		}
		if len(docs) < pageSize {
			return nil
		}
	}
	return ctx.Err()
}

func backfillDeliveryReference(ctx context.Context, factory registry.IntakeDocumentRegistryFactory, doc *models.IntakeDocument) error {
	ctx = appctx.WithUser(ctx, &models.User{TenantAwareEntityID: models.TenantAwareEntityID{
		EntityID: models.EntityID{ID: doc.CreatedByUserID}, TenantID: doc.TenantID,
	}})
	ctx = appctx.WithGroup(ctx, &models.LocationGroup{TenantAwareEntityID: models.TenantAwareEntityID{
		EntityID: models.EntityID{ID: doc.GroupID}, TenantID: doc.TenantID,
	}})
	scoped, err := factory.CreateUserRegistry(ctx)
	if err != nil {
		return err
	}
	return scoped.SyncDocumentReference(ctx, doc.ID)
}

func RunDocumentReferenceBackfill(ctx context.Context, factory *registry.FactorySet) {
	for ctx.Err() == nil {
		if err := BackfillDeliveredDocumentReferences(ctx, factory); err != nil && ctx.Err() == nil {
			slog.WarnContext(ctx, "could not scan deliveries for missing document references")
		}
		if !sleepCtx(ctx, time.Minute) {
			return
		}
	}
}
