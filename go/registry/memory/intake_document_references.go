package memory

import (
	"context"
	"slices"
	"strings"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

func (r *IntakeDocumentRegistry) ReferenceBackfillPage(ctx context.Context, after string, limit int) ([]*models.IntakeDocument, error) {
	docs, err := r.List(ctx)
	if err != nil {
		return nil, err
	}
	docs = slices.DeleteFunc(docs, func(doc *models.IntakeDocument) bool {
		draftIDs, itemIDs := doc.ReferenceTargets()
		return doc.ID <= after || doc.ReferenceSynced || doc.SourceURL == "" ||
			len(draftIDs)+len(itemIDs) == 0
	})
	slices.SortFunc(docs, func(a, b *models.IntakeDocument) int { return strings.Compare(a.ID, b.ID) })
	return docs[:min(len(docs), max(limit, 0))], nil
}

func (r *IntakeDocumentRegistry) SyncDocumentReference(ctx context.Context, id string) error {
	if err := r.requireGroup(); err != nil {
		return err
	}
	user, err := appctx.RequireUserFromContext(ctx)
	if err != nil {
		return err
	}
	drafts := r.factory.drafts
	if drafts == nil || drafts.commodityFactory.documentReferences == nil {
		return nil
	}
	factory := drafts.commodityFactory.documentReferences
	drafts.writes.Lock()
	defer drafts.writes.Unlock()
	factory.items.lock.RLock()
	defer factory.items.lock.RUnlock()
	r.factory.writes.Lock()
	defer r.factory.writes.Unlock()
	r.lock.Lock()
	defer r.lock.Unlock()
	doc, ok := r.items.Get(id)
	if !ok || doc.GroupID != r.groupID || doc.TenantID != user.TenantID {
		return intakeDocumentNotFound(id)
	}
	draftIDs, itemIDs := doc.ReferenceTargets()
	if doc.ReferenceSynced || doc.SourceURL == "" || len(draftIDs)+len(itemIDs) == 0 {
		return nil
	}
	openDrafts, items := liveDeliveryReferenceTargets(drafts, factory, doc, draftIDs, itemIDs)
	if err := r.attachDeliveredReference(ctx, factory, doc, openDrafts, items); err != nil {
		return err
	}
	updated := new(*doc)
	updated.ReferenceSynced = true
	r.items.Set(id, updated)
	return nil
}

// liveDeliveryReferenceTargets resolves recorded drafts and items while their
// registries are locked against promotion and removal.
func liveDeliveryReferenceTargets(
	drafts *CommodityDraftRegistryFactory, refs *DocumentReferenceRegistryFactory,
	doc *models.IntakeDocument, draftIDs, itemIDs []string,
) (openDrafts, items []string) {
	itemIDs = slices.Clone(itemIDs)
	drafts.base.lock.RLock()
	for _, id := range draftIDs {
		draft, ok := drafts.base.items.Get(id)
		if !ok || draft.GroupID != doc.GroupID || draft.TenantID != doc.TenantID {
			continue
		}
		if draft.Status == models.CommodityDraftOpen {
			openDrafts = append(openDrafts, id)
		} else if draft.PromotedCommodityID != nil {
			itemIDs = append(itemIDs, *draft.PromotedCommodityID)
		}
	}
	drafts.base.lock.RUnlock()
	for _, id := range itemIDs {
		if item, ok := refs.items.items.Get(id); ok && item.GroupID == doc.GroupID && item.TenantID == doc.TenantID {
			items = append(items, id)
		}
	}
	return openDrafts, items
}

func (r *IntakeDocumentRegistry) attachScannedDraftReference(
	ctx context.Context, refs *DocumentReferenceRegistryFactory, doc *models.IntakeDocument, draft *models.CommodityDraft,
) error {
	// Defer all links to the same sweep when the earlier targets need
	// backfill, preserving any unlinks made after references appear.
	if !doc.ReferenceSynced && len(doc.ScanDraftIDs)+len(doc.ScanCommodityIDs) != 0 {
		return nil
	}
	var draftIDs, itemIDs []string
	if draft.Status == models.CommodityDraftOpen {
		draftIDs = []string{draft.ID}
	} else if refs != nil && draft.PromotedCommodityID != nil {
		if stored, ok := refs.items.items.Get(*draft.PromotedCommodityID); ok && stored.GroupID == doc.GroupID && stored.TenantID == doc.TenantID {
			itemIDs = []string{stored.ID}
		}
	}
	if err := r.attachDeliveredReference(ctx, refs, doc, draftIDs, itemIDs); err != nil {
		return err
	}
	doc.ReferenceSynced = true
	return nil
}

func (r *IntakeDocumentRegistry) attachDeliveredReference(
	ctx context.Context, factory *DocumentReferenceRegistryFactory, doc *models.IntakeDocument, draftIDs, itemIDs []string,
) error {
	if factory == nil || doc.SourceURL == "" || len(draftIDs)+len(itemIDs) == 0 {
		return nil
	}
	ref, err := models.NewDocumentReference(ctx, doc.SourceURL, doc.SourceTitle)
	if err != nil {
		return err
	}
	refs := &DocumentReferenceRegistry{factory: factory, tenantID: doc.TenantID, groupID: doc.GroupID, userID: r.userID}
	factory.mu.Lock()
	defer factory.mu.Unlock()
	if len(draftIDs) > 0 {
		refs.attachTargets(models.DocumentReferenceEntityDraft, draftIDs, *ref)
	}
	if len(itemIDs) > 0 {
		refs.attachTargets(models.DocumentReferenceEntityCommodity, itemIDs, *ref)
	}
	return nil
}

func (r *IntakeDocumentRegistry) reviseDeliveryReference(
	ctx context.Context, drafts *CommodityDraftRegistryFactory, doc *models.IntakeDocument, draftID string, edit registry.IntakeDeliveryEdit,
) error {
	if doc.ReferenceSynced && doc.SourceURL == edit.SourceURL {
		return nil
	}
	factory := drafts.commodityFactory.documentReferences
	if factory == nil {
		return nil
	}
	old, _ := models.NewDocumentReference(ctx, doc.SourceURL, "")
	var next *models.DocumentReference
	if edit.SourceURL != "" {
		var err error
		next, err = models.NewDocumentReference(ctx, edit.SourceURL, edit.SourceTitle)
		if err != nil {
			return err
		}
	}
	if doc.ReferenceSynced && old != nil && next != nil && old.URL == next.URL {
		return nil
	}
	refs := &DocumentReferenceRegistry{factory: factory, tenantID: doc.TenantID, groupID: doc.GroupID, userID: r.userID}
	factory.mu.Lock()
	defer factory.mu.Unlock()
	if old != nil && (next == nil || old.URL != next.URL) {
		if row := refs.findByURL(old.URL); row != nil {
			delete(row.links, documentLinkTarget{models.DocumentReferenceEntityDraft, draftID})
			if len(row.links) == 0 {
				delete(factory.rows, row.reference.ID)
			}
		}
	}
	if next != nil {
		refs.attachTargets(models.DocumentReferenceEntityDraft, []string{draftID}, *next)
	}
	return nil
}
