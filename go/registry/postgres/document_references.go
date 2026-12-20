package postgres

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"slices"
	"strings"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres/store"
)

type DocumentReferenceRegistryFactory struct {
	dbx *sqlx.DB
}

func NewDocumentReferenceRegistry(dbx *sqlx.DB) *DocumentReferenceRegistryFactory {
	return &DocumentReferenceRegistryFactory{dbx: dbx}
}

func (f *DocumentReferenceRegistryFactory) CreateUserRegistry(ctx context.Context) (registry.DocumentReferenceRegistry, error) {
	user, err := appctx.RequireUserFromContext(ctx)
	if err != nil {
		return nil, err
	}
	return &DocumentReferenceRegistry{
		dbx: f.dbx, tableNames: store.DefaultTableNames, tenantID: user.TenantID,
		groupID: appctx.GroupIDFromContext(ctx), userID: user.ID,
	}, nil
}

func (f *DocumentReferenceRegistryFactory) CreateServiceRegistry() registry.DocumentReferenceRegistry {
	return &DocumentReferenceRegistry{dbx: f.dbx, tableNames: store.DefaultTableNames, service: true}
}

type DocumentReferenceRegistry struct {
	dbx        *sqlx.DB
	tableNames store.TableNames
	tenantID   string
	groupID    string
	userID     string
	service    bool
}

func (r *DocumentReferenceRegistry) newSQLRegistry() *store.RLSGroupRepository[models.DocumentReference, *models.DocumentReference] {
	if r.service {
		return store.NewGroupServiceSQLRegistry[models.DocumentReference](r.dbx, r.tableNames.DocumentReferences())
	}
	return store.NewGroupAwareSQLRegistry[models.DocumentReference](r.dbx, r.tenantID, r.groupID, r.userID, r.tableNames.DocumentReferences())
}

func (r *DocumentReferenceRegistry) requireGroup() error {
	if r.groupID == "" || r.service {
		return errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "GroupID"))
	}
	return nil
}

func (r *DocumentReferenceRegistry) List(ctx context.Context) ([]registry.LinkedDocumentReference, error) {
	return r.list(ctx, nil)
}

func (r *DocumentReferenceRegistry) ListByCommodities(ctx context.Context, ids ...string) ([]registry.LinkedDocumentReference, error) {
	if err := r.requireGroup(); err != nil {
		return nil, err
	}
	if len(ids) == 0 {
		return []registry.LinkedDocumentReference{}, nil
	}
	return r.list(ctx, ids)
}

func (r *DocumentReferenceRegistry) list(ctx context.Context, commodityIDs []string) ([]registry.LinkedDocumentReference, error) {
	result := []registry.LinkedDocumentReference{}
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`SELECT %s FROM %s`, store.Columns[models.DocumentReference](), r.tableNames.DocumentReferences())
		var args []any
		if len(commodityIDs) != 0 {
			query += fmt.Sprintf(` WHERE id IN (SELECT reference_id FROM %s WHERE entity_type = $1 AND entity_id = ANY($2))`, r.tableNames.DocumentReferenceLinks())
			args = []any{models.DocumentReferenceEntityCommodity, commodityIDs}
		}
		var refs []models.DocumentReference
		if err := tx.SelectContext(ctx, &refs, query+" ORDER BY title, id", args...); err != nil {
			return err
		}
		ids := make([]string, len(refs))
		for i := range refs {
			ids[i] = refs[i].ID
		}
		linked, err := r.loadReferenceTargets(ctx, tx, ids)
		if err != nil {
			return err
		}
		for i := range refs {
			entry := linked[refs[i].ID]
			entry.Reference = &refs[i]
			result = append(result, entry)
		}
		return nil
	})
	return result, err
}

func (r *DocumentReferenceRegistry) loadReferenceTargets(ctx context.Context, tx *sqlx.Tx, referenceIDs []string) (map[string]registry.LinkedDocumentReference, error) {
	query := fmt.Sprintf(`
		SELECT reference_id, entity_type, entity_id FROM %s
		WHERE reference_id = ANY($1) ORDER BY entity_id`, r.tableNames.DocumentReferenceLinks())
	rows, err := tx.QueryxContext(ctx, query, referenceIDs)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make(map[string]registry.LinkedDocumentReference, len(referenceIDs))
	for _, id := range referenceIDs {
		out[id] = registry.LinkedDocumentReference{CommodityIDs: []string{}}
	}
	for rows.Next() {
		var ref, kind, id string
		if err := rows.Scan(&ref, &kind, &id); err != nil {
			return nil, err
		}
		entry := out[ref]
		switch kind {
		case models.DocumentReferenceEntityCommodity:
			entry.CommodityIDs = append(entry.CommodityIDs, id)
		case models.DocumentReferenceEntityDraft:
			entry.DraftIDs = append(entry.DraftIDs, id)
		}
		out[ref] = entry
	}
	return out, rows.Err()
}

func (r *DocumentReferenceRegistry) Attach(
	ctx context.Context, commodityID string, reference models.DocumentReference,
) (registry.LinkedDocumentReference, bool, error) {
	return r.AttachAll(ctx, []string{commodityID}, reference)
}

func (r *DocumentReferenceRegistry) AttachAll(
	ctx context.Context, commodityIDs []string, reference models.DocumentReference,
) (registry.LinkedDocumentReference, bool, error) {
	if err := r.requireGroup(); err != nil {
		return registry.LinkedDocumentReference{}, false, err
	}
	if err := reference.ValidateFields(ctx); err != nil {
		return registry.LinkedDocumentReference{}, false, err
	}
	if len(commodityIDs) == 0 {
		return registry.LinkedDocumentReference{}, false, registry.ErrFieldRequired
	}
	items := slices.Clone(commodityIDs)
	slices.Sort(items)
	items = slices.Compact(items)
	var result registry.LinkedDocumentReference
	var created bool
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		if err := r.lockReferenceItems(ctx, tx, items); err != nil {
			return err
		}
		var err error
		result, created, err = r.attachReferenceTargets(ctx, tx, models.DocumentReferenceEntityCommodity, items, reference)
		return err
	})
	return result, created, err
}

func (r *DocumentReferenceRegistry) AttachDraft(ctx context.Context, draftID string, reference models.DocumentReference) (registry.LinkedDocumentReference, bool, error) {
	if err := r.requireGroup(); err != nil {
		return registry.LinkedDocumentReference{}, false, err
	}
	if err := reference.ValidateFields(ctx); err != nil {
		return registry.LinkedDocumentReference{}, false, err
	}
	var result registry.LinkedDocumentReference
	var created bool
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		if err := r.lockReferenceDraft(ctx, tx, draftID); err != nil {
			return err
		}
		var err error
		result, created, err = r.attachReferenceTargets(ctx, tx, models.DocumentReferenceEntityDraft, []string{draftID}, reference)
		return err
	})
	return result, created, err
}

func (r *DocumentReferenceRegistry) lockReferenceDraft(ctx context.Context, tx *sqlx.Tx, id string) error {
	drafts := &CommodityDraftRegistry{tableNames: r.tableNames, groupID: r.groupID}
	draft, err := drafts.lockDraft(ctx, tx, id)
	if err != nil {
		return err
	}
	return checkOpen(draft)
}

// attachReferenceTargets runs after the caller has locked the target rows.
func (r *DocumentReferenceRegistry) attachReferenceTargets(
	ctx context.Context, tx *sqlx.Tx, kind string, ids []string, reference models.DocumentReference,
) (registry.LinkedDocumentReference, bool, error) {
	stored, created, err := r.createOrLockReference(ctx, tx, reference)
	if err != nil {
		return registry.LinkedDocumentReference{}, false, err
	}
	query := fmt.Sprintf(`
		INSERT INTO %s (id, uuid, tenant_id, group_id, created_by_user_id, reference_id, entity_type, entity_id)
		SELECT gen_random_uuid()::text, gen_random_uuid()::text, $1, $2, $3, $4, $5, target
		FROM unnest($6::text[]) AS target
		ON CONFLICT (reference_id, entity_type, entity_id) DO NOTHING`, r.tableNames.DocumentReferenceLinks())
	if _, err := tx.ExecContext(ctx, query, r.tenantID, r.groupID, r.userID, stored.ID, kind, ids); err != nil {
		return registry.LinkedDocumentReference{}, false, err
	}
	var result registry.LinkedDocumentReference
	err = r.fillReference(ctx, tx, stored, &result)
	return result, created, err
}

func (r *DocumentReferenceRegistry) lockReferenceItems(ctx context.Context, tx *sqlx.Tx, items []string) error {
	query := fmt.Sprintf(`SELECT id FROM %s WHERE id = ANY($1) AND %s ORDER BY id FOR SHARE`,
		r.tableNames.Commodities(), liveRow)
	var locked []string
	if err := tx.SelectContext(ctx, &locked, query, items); err != nil {
		return err
	}
	if len(locked) != len(items) {
		return registry.ErrNotFound
	}
	return nil
}

func (r *DocumentReferenceRegistry) createOrLockReference(
	ctx context.Context, tx *sqlx.Tx, input models.DocumentReference,
) (*models.DocumentReference, bool, error) {
	insert := fmt.Sprintf(`
		INSERT INTO %s (id, uuid, tenant_id, group_id, created_by_user_id, url, url_key, title, source_system, source_name,
			external_document_id, created_at, updated_at)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13)
		ON CONFLICT (group_id, url_key) DO NOTHING RETURNING %s`,
		r.tableNames.DocumentReferences(), store.Columns[models.DocumentReference]())
	find := fmt.Sprintf(`SELECT %s FROM %s WHERE group_id = $1 AND url_key = $2 FOR UPDATE`,
		store.Columns[models.DocumentReference](), r.tableNames.DocumentReferences())
	key := input.IndexURL()
	if input.UUID == "" {
		input.UUID = generateID()
	}
	input.StampCreated(time.Now())
	for {
		var ref models.DocumentReference
		err := tx.QueryRowxContext(ctx, insert, generateID(), input.UUID, r.tenantID, r.groupID, r.userID,
			input.URL, key, input.Title, input.SourceSystem, input.SourceName, input.ExternalDocumentID,
			input.CreatedAt, input.UpdatedAt).StructScan(&ref)
		if err == nil || !errors.Is(err, sql.ErrNoRows) {
			return &ref, err == nil, err
		}
		err = tx.QueryRowxContext(ctx, find, r.groupID, key).StructScan(&ref)
		if err == nil {
			if ref.URL != input.URL {
				return nil, false, registry.ErrAlreadyExists
			}
			return &ref, false, nil
		}
		if !errors.Is(err, sql.ErrNoRows) {
			return nil, false, err
		}
		// The last link was removed after the first insert found the row.
		// Try the insert again while the item remains locked.
	}
}

func (r *DocumentReferenceRegistry) fillReference(
	ctx context.Context, tx *sqlx.Tx, ref *models.DocumentReference, result *registry.LinkedDocumentReference,
) error {
	linked, err := r.loadReferenceTargets(ctx, tx, []string{ref.ID})
	if err != nil {
		return err
	}
	*result = linked[ref.ID]
	result.Reference = ref
	return nil
}

func (r *DocumentReferenceRegistry) FindByURL(ctx context.Context, reference models.DocumentReference) (registry.LinkedDocumentReference, error) {
	if err := r.requireGroup(); err != nil {
		return registry.LinkedDocumentReference{}, err
	}
	var result registry.LinkedDocumentReference
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`SELECT %s FROM %s WHERE group_id = $1 AND url_key = $2 AND url = $3`,
			store.Columns[models.DocumentReference](), r.tableNames.DocumentReferences())
		var found models.DocumentReference
		err := tx.GetContext(ctx, &found, query, r.groupID, reference.IndexURL(), reference.URL)
		if errors.Is(err, sql.ErrNoRows) {
			return registry.ErrNotFound
		}
		if err != nil {
			return err
		}
		return r.fillReference(ctx, tx, &found, &result)
	})
	return result, err
}

func (r *DocumentReferenceRegistry) Rename(ctx context.Context, id, title string) (registry.LinkedDocumentReference, error) {
	if err := r.requireGroup(); err != nil {
		return registry.LinkedDocumentReference{}, err
	}
	var result registry.LinkedDocumentReference
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		ref, err := r.lockReference(ctx, tx, id)
		if err != nil {
			return err
		}
		ref.Title = strings.TrimSpace(title)
		if err := ref.ValidateFields(ctx); err != nil {
			return err
		}
		ref.StampUpdated(time.Now(), ref)
		query := fmt.Sprintf(`UPDATE %s SET title = $1, updated_at = $2 WHERE id = $3`, r.tableNames.DocumentReferences())
		if _, err := tx.ExecContext(ctx, query, ref.Title, ref.UpdatedAt, id); err != nil {
			return err
		}
		return r.fillReference(ctx, tx, ref, &result)
	})
	return result, err
}

func (r *DocumentReferenceRegistry) lockReference(ctx context.Context, tx *sqlx.Tx, id string) (*models.DocumentReference, error) {
	query := fmt.Sprintf(`SELECT %s FROM %s WHERE id = $1 FOR UPDATE`,
		store.Columns[models.DocumentReference](), r.tableNames.DocumentReferences())
	var ref models.DocumentReference
	err := tx.QueryRowxContext(ctx, query, id).StructScan(&ref)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, errxtrace.Classify(registry.ErrNotFound, errx.Attrs("entity_type", "document_reference", "entity_id", id))
	}
	return &ref, err
}

func (r *DocumentReferenceRegistry) Detach(ctx context.Context, commodityID, referenceID string) error {
	return r.detachReferenceTarget(ctx, models.DocumentReferenceEntityCommodity, commodityID, referenceID,
		lockParentCommodity(r.tableNames.Commodities(), commodityID))
}

func (r *DocumentReferenceRegistry) DetachDraft(ctx context.Context, draftID, referenceID string) error {
	return r.detachReferenceTarget(ctx, models.DocumentReferenceEntityDraft, draftID, referenceID,
		func(ctx context.Context, tx *sqlx.Tx) error { return r.lockReferenceDraft(ctx, tx, draftID) })
}

func (r *DocumentReferenceRegistry) detachReferenceTarget(
	ctx context.Context, kind, id, referenceID string, lockTarget func(context.Context, *sqlx.Tx) error,
) error {
	if err := r.requireGroup(); err != nil {
		return err
	}
	return r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		if err := lockTarget(ctx, tx); err != nil {
			return err
		}
		if _, err := r.lockReference(ctx, tx, referenceID); err != nil {
			return err
		}
		query := fmt.Sprintf(`DELETE FROM %s WHERE reference_id = $1 AND entity_type = $2 AND entity_id = $3`,
			r.tableNames.DocumentReferenceLinks())
		deleted, err := execAffected(ctx, tx, query, referenceID, kind, id)
		if err != nil {
			return err
		}
		if !deleted {
			return registry.ErrNotFound
		}
		return deleteUnusedDocumentReferences(ctx, tx, r.tableNames, []string{referenceID})
	})
}

func deleteUnusedDocumentReferences(ctx context.Context, tx *sqlx.Tx, tables store.TableNames, ids []string) error {
	query := fmt.Sprintf(`
		DELETE FROM %s AS d WHERE d.id = ANY($1)
		  AND NOT EXISTS (SELECT 1 FROM %s AS l WHERE l.reference_id = d.id)`,
		tables.DocumentReferences(), tables.DocumentReferenceLinks())
	_, err := tx.ExecContext(ctx, query, ids)
	return err
}

func dropCommodityDocumentReferences(ctx context.Context, tx *sqlx.Tx, tables store.TableNames, commodityID string) error {
	return dropDocumentReferenceTarget(ctx, tx, tables, models.DocumentReferenceEntityCommodity, commodityID)
}

// dropDocumentReferenceTarget holds affected references in ID order.
// Attachment to another target keeps the reference live.
func dropDocumentReferenceTarget(ctx context.Context, tx *sqlx.Tx, tables store.TableNames, kind, id string) error {
	return dropDocumentReferenceTargets(ctx, tx, tables, kind, []string{id})
}

func dropDocumentReferenceTargets(ctx context.Context, tx *sqlx.Tx, tables store.TableNames, kind string, ids []string) error {
	if len(ids) == 0 {
		return nil
	}
	lock := fmt.Sprintf(`
		SELECT id FROM %s WHERE id IN (
			SELECT reference_id FROM %s WHERE entity_type = $1 AND entity_id = ANY($2)
		) ORDER BY id FOR UPDATE`, tables.DocumentReferences(), tables.DocumentReferenceLinks())
	var refs []string
	if err := tx.SelectContext(ctx, &refs, lock, kind, ids); err != nil {
		return err
	}
	if len(refs) == 0 {
		return nil
	}
	detach := fmt.Sprintf(`DELETE FROM %s WHERE entity_type = $1 AND entity_id = ANY($2)`, tables.DocumentReferenceLinks())
	if _, err := tx.ExecContext(ctx, detach, kind, ids); err != nil {
		return err
	}
	return deleteUnusedDocumentReferences(ctx, tx, tables, refs)
}

func promoteDraftDocumentReferences(ctx context.Context, tx *sqlx.Tx, tables store.TableNames, draftID, itemID string) error {
	query := fmt.Sprintf(`UPDATE %s SET entity_type = $1, entity_id = $2
		WHERE entity_type = $3 AND entity_id = $4`, tables.DocumentReferenceLinks())
	_, err := tx.ExecContext(ctx, query, models.DocumentReferenceEntityCommodity, itemID, models.DocumentReferenceEntityDraft, draftID)
	return err
}

// moveDocumentReferences carries only this item's links across groups and
// reuses any matching destination references. Locking both groups' rows in
// the same ID order as item purges prevents competing multi-row locks.
func (mv *commodityGroupMove) moveDocumentReferences(ctx context.Context) error {
	req := mv.req
	query := fmt.Sprintf(`
		SELECT %s FROM %s WHERE group_id IN ($1, $2) AND url_key IN (
			SELECT src.url_key FROM %s AS src JOIN %s AS link ON link.reference_id = src.id
			WHERE src.group_id = $1 AND link.group_id = $1 AND link.entity_type = $3 AND link.entity_id = $4
		) ORDER BY id FOR UPDATE`,
		store.Columns[models.DocumentReference](), mv.t.DocumentReferences(), mv.t.DocumentReferences(), mv.t.DocumentReferenceLinks())
	var rows []models.DocumentReference
	if err := mv.tx.SelectContext(ctx, &rows, query, req.SourceGroupID, req.TargetGroupID,
		models.DocumentReferenceEntityCommodity, req.CommodityID); err != nil {
		return err
	}
	if len(rows) == 0 {
		return nil
	}
	target := &DocumentReferenceRegistry{
		tableNames: mv.t, tenantID: req.TenantID, groupID: req.TargetGroupID, userID: req.UserID,
	}
	shift := fmt.Sprintf(`
		UPDATE %s SET group_id = $1, reference_id = $2
		WHERE group_id = $3 AND reference_id = $4 AND entity_type = $5 AND entity_id = $6`, mv.t.DocumentReferenceLinks())
	var priorIDs []string
	for _, row := range rows {
		if row.GroupID != req.SourceGroupID {
			continue
		}
		row.UUID = ""
		destination, _, err := target.createOrLockReference(ctx, mv.tx, row)
		if err != nil {
			return err
		}
		if _, err := mv.tx.ExecContext(ctx, shift, req.TargetGroupID, destination.ID, req.SourceGroupID,
			row.ID, models.DocumentReferenceEntityCommodity, req.CommodityID); err != nil {
			return err
		}
		priorIDs = append(priorIDs, row.ID)
	}
	return deleteUnusedDocumentReferences(ctx, mv.tx, mv.t, priorIDs)
}
