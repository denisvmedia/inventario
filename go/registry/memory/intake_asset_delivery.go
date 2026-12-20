package memory

import (
	"context"
	"time"

	"github.com/google/uuid"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

func (r *IntakeDocumentRegistry) DeliverToAsset(ctx context.Context, delivery registry.IntakeAssetDelivery) (*registry.IntakeDeliveryWrite, bool, error) {
	if err := r.requireGroup(); err != nil {
		return nil, false, err
	}
	if err := delivery.Document.ValidateFields(ctx); err != nil {
		return nil, false, err
	}
	if delivery.Reference != nil {
		if err := delivery.Reference.ValidateFields(ctx); err != nil {
			return nil, false, err
		}
	}
	user, err := appctx.RequireUserFromContext(ctx)
	if err != nil {
		return nil, false, err
	}
	drafts := r.factory.drafts
	if drafts == nil {
		return nil, false, registry.ErrDeliveryAssetNotFound
	}
	files, err := drafts.fileFactory.createUserFileRegistry(ctx)
	if err != nil {
		return nil, false, err
	}
	refs := drafts.commodityFactory.documentReferences
	if delivery.Reference != nil && refs == nil {
		return nil, false, registry.ErrNotFound
	}
	if delivery.File != nil && len(delivery.File.Tags) != 0 {
		tagAtomicMu.Lock()
		defer tagAtomicMu.Unlock()
	}
	items := drafts.commodityFactory.baseCommodityRegistry
	items.lock.RLock()
	defer items.lock.RUnlock()
	r.factory.writes.Lock()
	defer r.factory.writes.Unlock()
	r.lock.Lock()
	defer r.lock.Unlock()

	doc := delivery.Document
	if existing := r.find(doc.ExternalSystem, doc.ExternalInstance, doc.ExternalDocumentID); existing != nil {
		return &registry.IntakeDeliveryWrite{Document: new(*existing)}, false, nil
	}
	itemID := deliveryAssetItemID(items, r.groupID, user.TenantID, delivery.AssetNumber)
	if itemID == "" {
		return nil, false, registry.ErrDeliveryAssetNotFound
	}
	now := time.Now().UTC()
	doc.TenantGroupAwareEntityID = models.TenantGroupAwareEntityID{
		EntityID: models.EntityID{ID: uuid.NewString(), UUID: uuid.NewString()},
		TenantID: user.TenantID, GroupID: r.groupID, CreatedByUserID: user.ID,
	}
	doc.CreatedAt = now
	doc.UpdatedAt = now
	doc.CommodityID = &itemID

	result := &registry.IntakeDeliveryWrite{Document: &doc}
	if delivery.File != nil {
		files.lock.Lock()
		defer files.lock.Unlock()
		file := r.insertDeliveryFileLocked(files, &doc, delivery.File, now)
		files.addLinkLocked(file, models.FileLink{
			EntityType: models.FileLinkCommodity, EntityID: itemID,
			Meta: models.DefaultFileLinkMeta(models.FileLinkCommodity, file.Category),
		})
		doc.FileID = &file.ID
		doc.FileMetadata = models.IntakeFileMetadata(file)
		result.File = copyDeliveryFile(file)
	}
	if delivery.Reference != nil {
		group := &DocumentReferenceRegistry{factory: refs, tenantID: doc.TenantID, groupID: doc.GroupID, userID: user.ID}
		group.attachLocked(models.DocumentReferenceEntityCommodity, []string{itemID}, *delivery.Reference)
	}
	r.items.Set(doc.ID, new(doc))
	return result, true, nil
}

func deliveryAssetItemID(items *Registry[models.Commodity, *models.Commodity], groupID, tenantID string, number int) string {
	for pair := items.items.Oldest(); pair != nil; pair = pair.Next() {
		item := pair.Value
		if item.GroupID == groupID && item.TenantID == tenantID && !item.IsTrashed() && !item.Draft &&
			item.AssetNumber != nil && *item.AssetNumber == number {
			return item.ID
		}
	}
	return ""
}
