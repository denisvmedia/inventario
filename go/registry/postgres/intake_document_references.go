package postgres

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"slices"

	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres/store"
)

func (r *IntakeDocumentRegistry) ReferenceBackfillPage(ctx context.Context, after string, limit int) ([]*models.IntakeDocument, error) {
	var docs []*models.IntakeDocument
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`SELECT %s FROM %s
			WHERE id > $1 AND NOT reference_synced AND source_url <> ''
			AND (draft_id IS NOT NULL OR commodity_id IS NOT NULL
				OR jsonb_array_length(scan_draft_ids) > 0 OR jsonb_array_length(scan_commodity_ids) > 0)
			ORDER BY id LIMIT $2`, store.Columns[models.IntakeDocument](), r.tableNames.IntakeDocuments())
		return tx.SelectContext(ctx, &docs, query, after, limit)
	})
	return docs, err
}

func (r *IntakeDocumentRegistry) SyncDocumentReference(ctx context.Context, id string) error {
	if err := r.requireGroup(); err != nil {
		return err
	}
	doc, err := r.Get(ctx, id)
	if err != nil || doc.ReferenceSynced || doc.SourceURL == "" {
		return err
	}
	draftIDs, itemIDs := doc.ReferenceTargets()
	if len(draftIDs)+len(itemIDs) == 0 {
		return nil
	}
	return r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		// Target rows come first, as in promotion, change of delivery,
		// and reference attachment. Recheck the delivery under its lock
		// before using the targets read before the transaction.
		openDrafts, items, err := r.lockDeliveryReferenceTargets(ctx, tx, draftIDs, itemIDs)
		if err != nil {
			return err
		}
		current, err := r.lockReferenceDelivery(ctx, tx, id)
		if err != nil {
			return err
		}
		currentDrafts, currentItems := current.ReferenceTargets()
		if current.ReferenceSynced || current.SourceURL != doc.SourceURL ||
			!slices.Equal(currentDrafts, draftIDs) || !slices.Equal(currentItems, itemIDs) {
			return nil
		}
		if err := r.attachDeliveredReference(ctx, tx, current, openDrafts, items); err != nil {
			return err
		}
		update := fmt.Sprintf(`UPDATE %s SET reference_synced = true WHERE id = $1`, r.tableNames.IntakeDocuments())
		_, err = tx.ExecContext(ctx, update, current.ID)
		return err
	})
}

func (r *IntakeDocumentRegistry) lockReferenceDelivery(ctx context.Context, tx *sqlx.Tx, id string) (*models.IntakeDocument, error) {
	doc := new(models.IntakeDocument)
	query := fmt.Sprintf(`SELECT %s FROM %s WHERE id = $1 AND group_id = $2 FOR UPDATE`,
		store.Columns[models.IntakeDocument](), r.tableNames.IntakeDocuments())
	if err := tx.GetContext(ctx, doc, query, id, r.groupID); err != nil {
		if errors.Is(err, sql.ErrNoRows) {
			return nil, intakeDocumentNotFound(id)
		}
		return nil, err
	}
	return doc, nil
}

func (r *IntakeDocumentRegistry) lockDeliveryReferenceTargets(
	ctx context.Context, tx *sqlx.Tx, draftIDs, itemIDs []string,
) (openDrafts, items []string, err error) {
	if len(draftIDs) > 0 {
		var drafts []struct {
			ID                  string                      `db:"id"`
			Status              models.CommodityDraftStatus `db:"status"`
			PromotedCommodityID *string                     `db:"promoted_commodity_id"`
		}
		query := fmt.Sprintf(`SELECT id, status, promoted_commodity_id FROM %s
			WHERE id = ANY($1) AND group_id = $2 ORDER BY id FOR UPDATE`, r.tableNames.CommodityDrafts())
		if err := tx.SelectContext(ctx, &drafts, query, draftIDs, r.groupID); err != nil {
			return nil, nil, err
		}
		itemIDs = slices.Clone(itemIDs)
		for _, draft := range drafts {
			if draft.Status == models.CommodityDraftOpen {
				openDrafts = append(openDrafts, draft.ID)
			} else if draft.PromotedCommodityID != nil {
				itemIDs = append(itemIDs, *draft.PromotedCommodityID)
			}
		}
	}
	if len(itemIDs) > 0 {
		query := fmt.Sprintf(`SELECT id FROM %s WHERE id = ANY($1) AND group_id = $2 ORDER BY id FOR SHARE`,
			r.tableNames.Commodities())
		err = tx.SelectContext(ctx, &items, query, itemIDs, r.groupID)
	}
	return openDrafts, items, err
}

func (r *IntakeDocumentRegistry) attachDeliveredReference(
	ctx context.Context, tx *sqlx.Tx, doc *models.IntakeDocument, draftIDs, itemIDs []string,
) error {
	if doc.SourceURL == "" || len(draftIDs)+len(itemIDs) == 0 {
		return nil
	}
	ref, err := models.NewDocumentReference(ctx, doc.SourceURL, doc.SourceTitle)
	if err != nil {
		return err
	}
	refs := &DocumentReferenceRegistry{
		tableNames: r.tableNames, tenantID: r.tenantID, groupID: r.groupID, userID: r.createdByUserID,
	}
	if len(draftIDs) > 0 {
		if _, _, err := refs.attachReferenceTargets(ctx, tx, models.DocumentReferenceEntityDraft, draftIDs, *ref); err != nil {
			return err
		}
	}
	if len(itemIDs) > 0 {
		_, _, err = refs.attachReferenceTargets(ctx, tx, models.DocumentReferenceEntityCommodity, itemIDs, *ref)
	}
	return err
}

func (r *IntakeDocumentRegistry) reviseDeliveryReference(
	ctx context.Context, tx *sqlx.Tx, doc *models.IntakeDocument, draftID string, edit registry.IntakeDeliveryEdit,
) error {
	if doc.ReferenceSynced && doc.SourceURL == edit.SourceURL {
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

	refs := &DocumentReferenceRegistry{
		tableNames: r.tableNames, tenantID: r.tenantID, groupID: r.groupID, userID: r.createdByUserID,
	}
	if old != nil && (next == nil || old.URL != next.URL) {
		if err := refs.unlinkReplacedDraftReference(ctx, tx, draftID, old, next); err != nil {
			return err
		}
	}
	if next != nil {
		_, _, err := refs.attachReferenceTargets(ctx, tx, models.DocumentReferenceEntityDraft, []string{draftID}, *next)
		return err
	}
	return nil
}

func (r *DocumentReferenceRegistry) unlinkReplacedDraftReference(
	ctx context.Context, tx *sqlx.Tx, draftID string, previous, next *models.DocumentReference,
) error {
	keys := []string{previous.IndexURL()}
	if next != nil {
		keys = append(keys, next.IndexURL())
	}
	// Opposite URL changes on two drafts use the same reference lock order.
	query := fmt.Sprintf(`SELECT id, url FROM %s WHERE group_id = $1 AND url_key = ANY($2) ORDER BY id FOR UPDATE`,
		r.tableNames.DocumentReferences())
	var existing []struct {
		ID  string `db:"id"`
		URL string `db:"url"`
	}
	if err := tx.SelectContext(ctx, &existing, query, r.groupID, keys); err != nil {
		return err
	}
	for _, row := range existing {
		if row.URL == previous.URL {
			del := fmt.Sprintf(`DELETE FROM %s WHERE reference_id = $1 AND entity_type = $2 AND entity_id = $3`,
				r.tableNames.DocumentReferenceLinks())
			if _, err := tx.ExecContext(ctx, del, row.ID, models.DocumentReferenceEntityDraft, draftID); err != nil {
				return err
			}
			return deleteUnusedDocumentReferences(ctx, tx, r.tableNames, []string{row.ID})
		}
	}
	return nil
}
