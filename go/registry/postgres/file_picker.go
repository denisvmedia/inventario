package postgres

import (
	"context"
	"fmt"
	"strings"

	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/internal/filepicker"
	"go.5x5.cz/inventario/registry/postgres/store"
)

func (r *FileRegistry) ListForAttachment(ctx context.Context, query registry.AttachmentQuery, offset, limit int) ([]*models.FileEntity, int, error) {
	if r.groupID == "" {
		return nil, 0, registry.ErrFieldRequired
	}
	var files []*models.FileEntity
	var total int
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		var err error
		files, total, err = r.attachmentPage(ctx, tx, query, offset, limit)
		return err
	})
	if err != nil {
		return nil, 0, errxtrace.Wrap("failed to list attachment candidates", err)
	}
	return files, total, nil
}

func (r *FileRegistry) attachmentPage(ctx context.Context, tx *sqlx.Tx, query registry.AttachmentQuery, offset, limit int) ([]*models.FileEntity, int, error) {
	t := r.tableNames
	eligible := fmt.Sprintf(`f.tenant_id = $1 AND f.group_id = $2 AND f.deleted_at IS NULL
		AND NOT EXISTS (SELECT 1 FROM %s x WHERE x.file_id = f.id AND x.entity_type = 'export')`, t.FileLinks())
	selectFiles := fmt.Sprintf("SELECT %s FROM %s f WHERE ", store.AliasedColumns[models.FileEntity]("f"), t.Files()) + eligible
	if strings.TrimSpace(query.Search) == "" {
		// Browsing needs no text matching or entity names. Page in SQL so
		// only the visible page of metadata and links leaves the database.
		var total int
		count := fmt.Sprintf("SELECT COUNT(*) FROM %s f WHERE ", t.Files()) + eligible
		if err := tx.QueryRowContext(ctx, count, r.tenantID, r.groupID).Scan(&total); err != nil {
			return nil, 0, err
		}
		order := fmt.Sprintf(` ORDER BY EXISTS (SELECT 1 FROM %s l WHERE l.file_id = f.id
			AND l.entity_type IN ('commodity', 'area', 'location')), f.created_at DESC, f.id DESC LIMIT $3 OFFSET $4`, t.FileLinks())
		files, err := r.queryFiles(ctx, tx, selectFiles+order, r.tenantID, r.groupID, limit, offset)
		return files, total, err
	}

	ranking, err := r.rankAttachments(ctx, tx, query, eligible)
	if err != nil {
		return nil, 0, err
	}
	ids, total := ranking.Page(offset, limit)
	if len(ids) == 0 {
		return nil, total, nil
	}
	files, err := r.queryFiles(ctx, tx, selectFiles+" AND f.id = ANY($3::text[]) ORDER BY array_position($3::text[], f.id::text)", r.tenantID, r.groupID, ids)
	return files, total, err
}

// Stream only the fields needed by the shared Unicode matcher. Aggregate
// ordinary links once instead of looking up each name with a separate read.
// A trashed item's link remains ordinary, but its name is not searchable.
func (r *FileRegistry) rankAttachments(ctx context.Context, tx *sqlx.Tx, query registry.AttachmentQuery, eligible string) (*filepicker.Ranking, error) {
	t := r.tableNames
	stmt := fmt.Sprintf(`
		SELECT f.id, f.created_at, COALESCE(f.title, ''), COALESCE(f.description, ''),
		       f.path, f.ext, f.category, f.type, f.tags, COUNT(l.file_id) > 0,
		       jsonb_agg(COALESCE(c.name, a.name, p.name, ''))
		FROM %s f
		LEFT JOIN %s l ON l.file_id = f.id AND l.entity_type IN ('commodity', 'area', 'location')
		LEFT JOIN %s c ON l.entity_type = 'commodity' AND c.id = l.entity_id AND c.group_id = f.group_id AND c.deleted_at IS NULL
		LEFT JOIN %s a ON l.entity_type = 'area' AND a.id = l.entity_id AND a.group_id = f.group_id
		LEFT JOIN %s p ON l.entity_type = 'location' AND p.id = l.entity_id AND p.group_id = f.group_id
		WHERE %s GROUP BY f.id`, t.Files(), t.FileLinks(), t.Commodities(), t.Areas(), t.Locations(), eligible)
	rows, err := tx.QueryContext(ctx, stmt, r.tenantID, r.groupID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	ranking := filepicker.New(query)
	for rows.Next() {
		f := models.FileEntity{File: &models.File{}}
		var linked bool
		var names models.StringSlice
		if err := rows.Scan(&f.ID, &f.CreatedAt, &f.Title, &f.Description, &f.Path, &f.Ext,
			&f.Category, &f.Type, &f.Tags, &linked, &names); err != nil {
			return nil, err
		}
		ranking.Add(&f, linked, names)
	}
	return ranking, rows.Err()
}
