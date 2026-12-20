package postgres

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"sort"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/google/uuid"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres/store"
)

var _ registry.CommodityGroupMover = (*CommodityGroupMover)(nil)

// AuditActionCommodityGroupMove is the audit_logs action of a move of an item
// to another group.
const AuditActionCommodityGroupMove = "commodity.group_move"

// CommodityGroupMover is the postgres implementation of
// registry.CommodityGroupMover. A move runs in one background-worker
// transaction, because the row-level security of the app role keeps every
// statement inside one group, and a move writes rows of two groups. The
// worker role checks nothing, so every statement here names the tenant and
// the group it may touch.
type CommodityGroupMover struct {
	dbx        *sqlx.DB
	tableNames store.TableNames
}

// NewCommodityGroupMover returns a mover bound to the default table names.
func NewCommodityGroupMover(dbx *sqlx.DB) *CommodityGroupMover {
	return NewCommodityGroupMoverWithTableNames(dbx, store.DefaultTableNames)
}

// NewCommodityGroupMoverWithTableNames returns a mover bound to tableNames.
func NewCommodityGroupMoverWithTableNames(dbx *sqlx.DB, tableNames store.TableNames) *CommodityGroupMover {
	return &CommodityGroupMover{dbx: dbx, tableNames: tableNames}
}

// commodityGroupMoveChildren are the per-item tables whose rows follow the
// item to the target group as they are.
var commodityGroupMoveChildren = []func(t store.TableNames) store.TableName{
	func(t store.TableNames) store.TableName { return t.CommodityEvents() },
	func(t store.TableNames) store.TableName { return t.CommodityLoans() },
	func(t store.TableNames) store.TableName { return t.CommodityServices() },
	func(t store.TableNames) store.TableName { return t.CommoditySupplyLinks() },
	func(t store.TableNames) store.TableName { return t.WarrantyReminders() },
	func(t store.TableNames) store.TableName { return t.CommodityReminders() },
	func(t store.TableNames) store.TableName { return t.MaintenanceSchedules() },
}

// MoveCommodityToGroup implements registry.CommodityGroupMover.
func (m *CommodityGroupMover) MoveCommodityToGroup(ctx context.Context, req registry.CommodityGroupMove) (*registry.CommodityGroupMoveResult, error) {
	for name, value := range map[string]string{
		"TenantID":      req.TenantID,
		"SourceGroupID": req.SourceGroupID,
		"TargetGroupID": req.TargetGroupID,
		"UserID":        req.UserID,
		"CommodityID":   req.CommodityID,
	} {
		if value == "" {
			return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", name))
		}
	}
	if req.SourceGroupID == req.TargetGroupID {
		return nil, errxtrace.Classify(registry.ErrSameGroup, errx.Attrs("group_id", req.TargetGroupID))
	}

	var result *registry.CommodityGroupMoveResult
	err := store.DoAsBackgroundWorkerInGroup(ctx, m.dbx, req.TenantID, req.TargetGroupID, func(ctx context.Context, tx *sqlx.Tx) error {
		mv := &commodityGroupMove{tx: tx, t: m.tableNames, req: req, now: time.Now()}
		var err error
		result, err = mv.run(ctx)
		return err
	})
	if err != nil {
		return nil, errxtrace.Wrap("failed to move item to another group", err,
			errx.Attrs("commodity_id", req.CommodityID, "target_group_id", req.TargetGroupID))
	}
	return result, nil
}

// commodityGroupMove is the state of one move inside its transaction.
type commodityGroupMove struct {
	tx  *sqlx.Tx
	t   store.TableNames
	req registry.CommodityGroupMove
	now time.Time
}

type groupMoveGroup struct {
	ID       string                     `db:"id"`
	Name     string                     `db:"name"`
	Currency models.Currency            `db:"group_currency"`
	Status   models.LocationGroupStatus `db:"status"`
}

type groupMoveLink struct {
	ID     string `db:"id"`
	FileID string `db:"file_id"`
}

func (mv *commodityGroupMove) run(ctx context.Context) (*registry.CommodityGroupMoveResult, error) {
	links, row, err := mv.lockItem(ctx)
	if err != nil {
		return nil, err
	}
	// Read under the currency-migration locks, so the currencies are the
	// ones the prices are written in.
	source, target, err := mv.loadGroups(ctx)
	if err != nil {
		return nil, err
	}
	before := *row
	if err := mv.prepareRow(ctx, row, source, target); err != nil {
		return nil, err
	}
	result := &registry.CommodityGroupMoveResult{}
	copies, err := mv.moveFiles(ctx, links, result)
	if err != nil {
		return nil, err
	}
	if row.CoverFileID != nil {
		if id, ok := copies[*row.CoverFileID]; ok {
			row.CoverFileID = &id
		}
	}
	if result.DroppedFieldValues, err = mv.moveCustomFieldValues(ctx); err != nil {
		return nil, err
	}
	stored, err := mv.updateCommodity(ctx, row)
	if err != nil {
		return nil, err
	}
	if err := mv.finish(ctx, &before, stored, source, target); err != nil {
		return nil, err
	}
	result.Commodity = stored
	return result, nil
}

// lockItem makes the tags the item and its files use in the target group,
// takes the currency-migration locks of both groups and locks the item. A
// first look, without locks, gives the tags: tag rows are locked before item
// rows everywhere (see ensureTagRowsInTx). It refuses an item in Trash or
// lent out.
func (mv *commodityGroupMove) lockItem(ctx context.Context) ([]groupMoveLink, *models.Commodity, error) {
	peek, err := mv.readCommodity(ctx, "")
	if err != nil {
		return nil, nil, err
	}
	links, err := mv.loadLinks(ctx)
	if err != nil {
		return nil, nil, err
	}
	fileTags, err := mv.loadFileTags(ctx, links)
	if err != nil {
		return nil, nil, err
	}
	if err := mv.copyTags(ctx, models.TagKindCommodity, peek.Tags); err != nil {
		return nil, nil, err
	}
	if err := mv.copyTags(ctx, models.TagKindFile, fileTags); err != nil {
		return nil, nil, err
	}

	// A currency migration of either group must not run while the item moves.
	groups := []string{mv.req.SourceGroupID, mv.req.TargetGroupID}
	sort.Strings(groups)
	for _, id := range groups {
		if err := lockGroupCurrencyMigration(ctx, mv.tx, id); err != nil {
			return nil, nil, err
		}
	}

	row, err := mv.readCommodity(ctx, " FOR UPDATE")
	if err != nil {
		return nil, nil, err
	}
	if row.DeletedAt != nil {
		return nil, nil, errxtrace.Classify(registry.ErrCommodityInTrash, errx.Attrs("commodity_id", row.ID))
	}
	if !slices.Equal(row.Tags, peek.Tags) {
		if err := mv.copyTags(ctx, models.TagKindCommodity, row.Tags); err != nil {
			return nil, nil, err
		}
	}
	if err := mv.refuseOpenLoan(ctx); err != nil {
		return nil, nil, err
	}
	// An attachment waits for the item's lock (see FileRegistry.AddLink), so
	// the links read now are all of them.
	links, err = mv.loadLinks(ctx)
	if err != nil {
		return nil, nil, err
	}
	lockedTags, err := mv.loadFileTags(ctx, links)
	if err != nil {
		return nil, nil, err
	}
	if err := mv.copyTags(ctx, models.TagKindFile, lockedTags); err != nil {
		return nil, nil, err
	}
	return links, row, nil
}

// prepareRow gives the item its area, seller, type, prices and asset number
// in the target group, and validates it there.
func (mv *commodityGroupMove) prepareRow(ctx context.Context, row *models.Commodity, source, target groupMoveGroup) error {
	if err := mv.setArea(ctx, row); err != nil {
		return err
	}
	if err := mv.remapSeller(ctx, row); err != nil {
		return err
	}
	if err := mv.remapType(ctx, row); err != nil {
		return err
	}
	mv.setPrices(row, source, target)

	requested := 0
	if row.AssetNumber != nil {
		requested = *row.AssetNumber
	}
	row.SetGroupID(mv.req.TargetGroupID)
	if err := assignAssetNumberInTx(ctx, mv.tx, mv.t.Commodities(), row, requested); err != nil {
		return err
	}
	if mv.req.Validate != nil {
		return mv.req.Validate(ctx, row)
	}
	return nil
}

// finish moves the item's other rows and records the move.
func (mv *commodityGroupMove) finish(ctx context.Context, before, stored *models.Commodity, source, target groupMoveGroup) error {
	if err := mv.moveChildren(ctx); err != nil {
		return err
	}
	if err := mv.moveDocumentReferences(ctx); err != nil {
		return errxtrace.Wrap("failed to move document references", err)
	}
	if err := mv.insertEvent(ctx, before, stored, source, target); err != nil {
		return err
	}
	if err := mv.insertAuditLog(ctx, source, target, stored); err != nil {
		return err
	}
	return loadCustomFieldValuesInTx(ctx, mv.tx, mv.t, stored)
}

// loadGroups reads both groups. The target group stays locked FOR SHARE, so
// it cannot start its deletion while the item moves in; a group being
// deleted is refused, and so is a target currency other than the expected
// one.
func (mv *commodityGroupMove) loadGroups(ctx context.Context) (source, target groupMoveGroup, err error) {
	query := fmt.Sprintf(`SELECT id, name, group_currency, status FROM %s WHERE id = $1 AND tenant_id = $2`, mv.t.LocationGroups())
	if err := mv.tx.GetContext(ctx, &source, query, mv.req.SourceGroupID, mv.req.TenantID); err != nil {
		return source, target, notFound(err, "source group")
	}
	if err := mv.tx.GetContext(ctx, &target, query+" FOR SHARE", mv.req.TargetGroupID, mv.req.TenantID); err != nil {
		return source, target, notFound(err, "target group")
	}
	if target.Status != models.LocationGroupStatusActive {
		return source, target, errxtrace.Classify(registry.ErrTargetGroupNotActive, errx.Attrs("group_id", target.ID))
	}
	if mv.req.ExpectedTargetCurrency != "" && target.Currency != mv.req.ExpectedTargetCurrency {
		return source, target, errxtrace.Classify(registry.ErrTargetCurrencyChanged,
			errx.Attrs("expected", string(mv.req.ExpectedTargetCurrency), "actual", string(target.Currency)))
	}
	return source, target, nil
}

// readCommodity reads the item in the source group; suffix ends the query
// (empty, or " FOR UPDATE").
func (mv *commodityGroupMove) readCommodity(ctx context.Context, suffix string) (*models.Commodity, error) {
	query := fmt.Sprintf(`SELECT %s FROM %s WHERE id = $1 AND tenant_id = $2 AND group_id = $3`,
		store.Columns[models.Commodity](), mv.t.Commodities()) + suffix
	var row models.Commodity
	if err := scanOne(ctx, mv.tx, &row, query, mv.req.CommodityID, mv.req.TenantID, mv.req.SourceGroupID); err != nil {
		return nil, errxtrace.Wrap("failed to read item", err, errx.Attrs("commodity_id", mv.req.CommodityID))
	}
	return &row, nil
}

func (mv *commodityGroupMove) loadLinks(ctx context.Context) ([]groupMoveLink, error) {
	var links []groupMoveLink
	query := fmt.Sprintf(`SELECT id, file_id FROM %s
		WHERE entity_type = $1 AND entity_id = $2 AND tenant_id = $3 AND group_id = $4 ORDER BY created_at, id`,
		mv.t.FileLinks())
	if err := mv.tx.SelectContext(ctx, &links, query, models.FileLinkCommodity, mv.req.CommodityID,
		mv.req.TenantID, mv.req.SourceGroupID); err != nil {
		return nil, errxtrace.Wrap("failed to list the item's files", err)
	}
	return links, nil
}

func (mv *commodityGroupMove) loadFileTags(ctx context.Context, links []groupMoveLink) ([]string, error) {
	var tags []string
	for _, l := range links {
		var raw models.StringSlice
		query := fmt.Sprintf(`SELECT COALESCE(tags, '[]'::jsonb) FROM %s WHERE id = $1 AND tenant_id = $2`, mv.t.Files())
		if err := mv.tx.GetContext(ctx, &raw, query, l.FileID, mv.req.TenantID); err != nil {
			return nil, notFound(err, "file")
		}
		tags = append(tags, raw...)
	}
	return tags, nil
}

// copyTags makes sure the target group has a tag row of kind for every slug,
// with the label and color of the source group's row when it has one.
func (mv *commodityGroupMove) copyTags(ctx context.Context, kind models.TagKind, slugs []string) error {
	cleaned := slices.Clone(slugs)
	slices.Sort(cleaned)
	cleaned = slices.Compact(cleaned)
	tags := mv.t.Tags()
	for _, slug := range cleaned {
		if slug == "" {
			continue
		}
		if err := acquireTagAdvisoryLock(ctx, mv.tx, mv.req.TargetGroupID, tagSlugLockKey(kind, slug)); err != nil {
			return err
		}
		var exists bool
		if err := mv.tx.GetContext(ctx, &exists, fmt.Sprintf(
			`SELECT EXISTS (SELECT 1 FROM %s WHERE group_id = $1 AND kind = $2 AND slug = $3 FOR UPDATE)`, tags),
			mv.req.TargetGroupID, kind, slug); err != nil {
			return errxtrace.Wrap("failed to look up tag", err, errx.Attrs("slug", slug))
		}
		if exists {
			continue
		}
		label, color := defaultTagLabelFromSlug(slug), string(models.DefaultTagColor)
		var src struct {
			Label string `db:"label"`
			Color string `db:"color"`
		}
		err := mv.tx.GetContext(ctx, &src, fmt.Sprintf(
			`SELECT label, color FROM %s WHERE group_id = $1 AND tenant_id = $2 AND kind = $3 AND slug = $4`, tags),
			mv.req.SourceGroupID, mv.req.TenantID, kind, slug)
		switch {
		case err == nil:
			label, color = src.Label, src.Color
		case !errors.Is(err, sql.ErrNoRows):
			return errxtrace.Wrap("failed to read source tag", err, errx.Attrs("slug", slug))
		}
		if _, err := mv.tx.ExecContext(ctx, fmt.Sprintf(`
			INSERT INTO %s (id, tenant_id, group_id, kind, slug, label, color, created_by_user_id)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
			ON CONFLICT (group_id, kind, slug) DO NOTHING`, tags),
			uuid.New().String(), mv.req.TenantID, mv.req.TargetGroupID, kind, slug, label, color, mv.req.UserID); err != nil {
			return errxtrace.Wrap("failed to create tag", err, errx.Attrs("slug", slug))
		}
	}
	return nil
}

func (mv *commodityGroupMove) refuseOpenLoan(ctx context.Context) error {
	var open bool
	query := fmt.Sprintf(`SELECT EXISTS (SELECT 1 FROM %s WHERE commodity_id = $1 AND returned_at IS NULL)`, mv.t.CommodityLoans())
	if err := mv.tx.GetContext(ctx, &open, query, mv.req.CommodityID); err != nil {
		return errxtrace.Wrap("failed to look up open loans", err)
	}
	if open {
		return errxtrace.Classify(registry.ErrCommodityLentOut, errx.Attrs("commodity_id", mv.req.CommodityID))
	}
	return nil
}

func (mv *commodityGroupMove) setArea(ctx context.Context, row *models.Commodity) error {
	row.DeletedFromAreaID = nil
	if mv.req.TargetAreaID == "" {
		row.AreaID = nil
		return nil
	}
	var exists bool
	query := fmt.Sprintf(`SELECT EXISTS (SELECT 1 FROM %s WHERE id = $1 AND tenant_id = $2 AND group_id = $3 FOR SHARE)`, mv.t.Areas())
	if err := mv.tx.GetContext(ctx, &exists, query, mv.req.TargetAreaID, mv.req.TenantID, mv.req.TargetGroupID); err != nil {
		return errxtrace.Wrap("failed to look up area", err)
	}
	if !exists {
		return errxtrace.Classify(registry.ErrTargetAreaNotFound, errx.Attrs("area_id", mv.req.TargetAreaID))
	}
	areaID := mv.req.TargetAreaID
	row.AreaID = &areaID
	return nil
}

// remapSeller points the item at the target group's seller of the same name,
// made from the source seller when the target group has none.
func (mv *commodityGroupMove) remapSeller(ctx context.Context, row *models.Commodity) error {
	if row.SellerID == nil || *row.SellerID == "" {
		return nil
	}
	sellers := mv.t.Sellers()
	var src models.Seller
	err := mv.tx.GetContext(ctx, &src, fmt.Sprintf(
		`SELECT name, name_key, website, contact, note FROM %s WHERE id = $1 AND tenant_id = $2 AND group_id = $3`, sellers),
		*row.SellerID, mv.req.TenantID, mv.req.SourceGroupID)
	if errors.Is(err, sql.ErrNoRows) {
		row.SellerID = nil
		return nil
	}
	if err != nil {
		return errxtrace.Wrap("failed to read seller", err)
	}
	var id string
	err = mv.tx.GetContext(ctx, &id, fmt.Sprintf(
		`SELECT id FROM %s WHERE group_id = $1 AND tenant_id = $2 AND name_key = $3 FOR SHARE`, sellers),
		mv.req.TargetGroupID, mv.req.TenantID, src.NameKey)
	switch {
	case err == nil:
	case errors.Is(err, sql.ErrNoRows):
		id = uuid.New().String()
		if _, err := mv.tx.ExecContext(ctx, fmt.Sprintf(`
			INSERT INTO %s (id, tenant_id, group_id, created_by_user_id, name, name_key, website, contact, note)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)`, sellers),
			id, mv.req.TenantID, mv.req.TargetGroupID, mv.req.UserID,
			src.Name, src.NameKey, src.Website, src.Contact, src.Note); err != nil {
			return errxtrace.Wrap("failed to create seller", err)
		}
	default:
		return errxtrace.Wrap("failed to look up seller", err)
	}
	row.SellerID = &id
	return nil
}

// remapType gives the item a type of the target group: the same slug, else
// the type of the same name, else a copy of the source type, else "other".
func (mv *commodityGroupMove) remapType(ctx context.Context, row *models.Commodity) error {
	types := mv.t.ItemTypes()
	if row.Type.IsBuiltin() {
		err := checkCommodityTypeInTx(ctx, mv.tx, mv.t, mv.req.TenantID, mv.req.TargetGroupID, row.Type)
		if err == nil || !errors.Is(err, registry.ErrUnknownItemType) {
			return err
		}
	}
	found, err := mv.targetTypeSlug(ctx, "slug", string(row.Type))
	if err != nil || found != "" {
		return err
	}
	var src models.ItemType
	err = mv.tx.GetContext(ctx, &src, fmt.Sprintf(
		`SELECT slug, name, name_key, icon FROM %s WHERE group_id = $1 AND tenant_id = $2 AND slug = $3`, types),
		mv.req.SourceGroupID, mv.req.TenantID, string(row.Type))
	switch {
	case errors.Is(err, sql.ErrNoRows):
		return mv.fallBackToOther(ctx, row)
	case err != nil:
		return errxtrace.Wrap("failed to read item type", err)
	}
	if found, err = mv.targetTypeSlug(ctx, "name_key", src.NameKey); err != nil || found != "" {
		row.Type = models.CommodityType(found)
		return err
	}
	var count int
	if err := mv.tx.GetContext(ctx, &count, fmt.Sprintf(`SELECT count(*) FROM %s WHERE group_id = $1`, types),
		mv.req.TargetGroupID); err != nil {
		return errxtrace.Wrap("failed to count item types", err)
	}
	if count >= models.MaxItemTypesPerGroup {
		return mv.fallBackToOther(ctx, row)
	}
	if _, err := mv.tx.ExecContext(ctx, fmt.Sprintf(`
		INSERT INTO %s (id, tenant_id, group_id, created_by_user_id, slug, name, name_key, icon)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`, types),
		uuid.New().String(), mv.req.TenantID, mv.req.TargetGroupID, mv.req.UserID,
		string(src.Slug), src.Name, src.NameKey, src.Icon); err != nil {
		return errxtrace.Wrap("failed to create item type", err)
	}
	return nil
}

// targetTypeSlug returns the slug of the target group's type whose column
// (slug or name_key) is value, or "" when there is none.
func (mv *commodityGroupMove) targetTypeSlug(ctx context.Context, column, value string) (string, error) {
	var slug string
	err := mv.tx.GetContext(ctx, &slug, fmt.Sprintf(
		`SELECT slug FROM %s WHERE group_id = $1 AND tenant_id = $2 AND %s = $3 FOR SHARE`, mv.t.ItemTypes(), column),
		mv.req.TargetGroupID, mv.req.TenantID, value)
	if errors.Is(err, sql.ErrNoRows) {
		return "", nil
	}
	if err != nil {
		return "", errxtrace.Wrap("failed to look up item type", err)
	}
	return slug, nil
}

func (mv *commodityGroupMove) fallBackToOther(ctx context.Context, row *models.Commodity) error {
	row.Type = models.CommodityTypeOther
	return checkCommodityTypeInTx(ctx, mv.tx, mv.t, mv.req.TenantID, mv.req.TargetGroupID, row.Type)
}

// setPrices puts the item's group-currency prices in the target currency. The
// purchase price stays in the currency it was paid in.
func (mv *commodityGroupMove) setPrices(row *models.Commodity, source, target groupMoveGroup) {
	if mv.req.Prices == nil && source.Currency == target.Currency {
		return
	}
	row.ConvertedOriginalPrice, row.CurrentPrice = nil, nil
	if mv.req.Prices != nil {
		row.ConvertedOriginalPrice = mv.req.Prices.ConvertedOriginalPrice
		row.CurrentPrice = mv.req.Prices.CurrentPrice
	}
	if row.OriginalPriceCurrency == target.Currency {
		row.ConvertedOriginalPrice = nil
	}
}

// moveFiles takes the item's files along. A file attached to nothing else
// moves; a file also attached to other things of the source group stays
// there, and the item gets a copy of it that shares the stored blob. It
// returns the copies by the id of their original.
func (mv *commodityGroupMove) moveFiles(ctx context.Context, links []groupMoveLink, result *registry.CommodityGroupMoveResult) (map[string]string, error) {
	files, fileLinks := mv.t.Files(), mv.t.FileLinks()
	copies := map[string]string{}
	for _, l := range links {
		// The file is locked before its links are counted: an attachment
		// holds it FOR SHARE while it writes a link, so the count includes
		// every link committed before the move goes on.
		var locked string
		if err := mv.tx.GetContext(ctx, &locked, fmt.Sprintf(
			`SELECT id FROM %s WHERE id = $1 AND tenant_id = $2 FOR UPDATE`, files), l.FileID, mv.req.TenantID); err != nil {
			return nil, notFound(err, "file")
		}
		var others int
		if err := mv.tx.GetContext(ctx, &others, fmt.Sprintf(
			`SELECT count(*) FROM %s WHERE file_id = $1 AND id <> $2`, fileLinks), l.FileID, l.ID); err != nil {
			return nil, errxtrace.Wrap("failed to count file links", err)
		}
		fileID := l.FileID
		if others == 0 {
			if _, err := mv.tx.ExecContext(ctx, fmt.Sprintf(
				`UPDATE %s SET group_id = $1, updated_at = $2 WHERE id = $3 AND tenant_id = $4 AND group_id = $5`, files),
				mv.req.TargetGroupID, mv.now, l.FileID, mv.req.TenantID, mv.req.SourceGroupID); err != nil {
				return nil, errxtrace.Wrap("failed to move file", err)
			}
			result.MovedFileIDs = append(result.MovedFileIDs, l.FileID)
		} else {
			fileID = uuid.New().String()
			if _, err := mv.tx.ExecContext(ctx, fmt.Sprintf(`
				INSERT INTO %[1]s (id, tenant_id, group_id, created_by_user_id, title, description, type, category, tags,
					path, original_path, ext, mime_type, size_bytes, sha256, deleted_at, deleted_by, deleted_with_commodity_id,
					created_at, updated_at)
				SELECT $1, tenant_id, $2, $3, title, description, type, category, tags,
					path, original_path, ext, mime_type, size_bytes, sha256, deleted_at, deleted_by, deleted_with_commodity_id,
					$4, $4
				FROM %[1]s WHERE id = $5 AND tenant_id = $6`, files),
				fileID, mv.req.TargetGroupID, mv.req.UserID, mv.now, l.FileID, mv.req.TenantID); err != nil {
				return nil, errxtrace.Wrap("failed to copy file", err)
			}
			copies[l.FileID] = fileID
			result.CopiedFileIDs = append(result.CopiedFileIDs, fileID)
		}
		if _, err := mv.tx.ExecContext(ctx, fmt.Sprintf(
			`UPDATE %s SET file_id = $1, group_id = $2 WHERE id = $3`, fileLinks),
			fileID, mv.req.TargetGroupID, l.ID); err != nil {
			return nil, errxtrace.Wrap("failed to move file link", err)
		}
	}
	return copies, nil
}

type groupMoveFieldValue struct {
	ID      string                                       `db:"id"`
	FieldID string                                       `db:"field_id"`
	Select  *string                                      `db:"value_select"`
	ItemID  *string                                      `db:"value_item_id"`
	Name    string                                       `db:"name"`
	NameKey string                                       `db:"name_key"`
	Type    models.CustomFieldType                       `db:"type"`
	Options models.ValuerSlice[models.CustomFieldOption] `db:"options"`
}

// moveCustomFieldValues takes the item's custom field values along. Each
// value goes to the target group's field of the same name and type, made from
// the source field when the target group has none. A value that cannot be
// kept is dropped: a link to another item of the source group, or a value
// whose field name the target group uses with another type. Links from other
// items of the source group to this item are dropped too. It returns how many
// values of the item were dropped.
func (mv *commodityGroupMove) moveCustomFieldValues(ctx context.Context) (int, error) {
	values, defs := mv.t.CustomFieldValues(), mv.t.CustomFieldDefinitions()
	if _, err := mv.tx.ExecContext(ctx, fmt.Sprintf(
		`DELETE FROM %s WHERE value_item_id = $1 AND commodity_id <> $1`, values), mv.req.CommodityID); err != nil {
		return 0, errxtrace.Wrap("failed to drop links to the item", err)
	}
	var rows []groupMoveFieldValue
	if err := mv.tx.SelectContext(ctx, &rows, fmt.Sprintf(`
		SELECT v.id, v.field_id, v.value_select, v.value_item_id, d.name, d.name_key, d.type, d.options
		FROM %s v JOIN %s d ON d.id = v.field_id
		WHERE v.commodity_id = $1 ORDER BY d.name_key`, values, defs), mv.req.CommodityID); err != nil {
		return 0, errxtrace.Wrap("failed to read custom field values", err)
	}
	dropped := 0
	drop := func(id string) error {
		dropped++
		_, err := mv.tx.ExecContext(ctx, fmt.Sprintf(`DELETE FROM %s WHERE id = $1`, values), id)
		return err
	}
	for _, v := range rows {
		if v.ItemID != nil {
			if err := drop(v.ID); err != nil {
				return 0, errxtrace.Wrap("failed to drop item link value", err)
			}
			continue
		}
		target, ok, err := mv.targetField(ctx, v)
		if err != nil {
			return 0, err
		}
		if !ok {
			if err := drop(v.ID); err != nil {
				return 0, errxtrace.Wrap("failed to drop custom field value", err)
			}
			continue
		}
		selected := v.Select
		if v.Select != nil {
			id, err := mv.targetOption(ctx, v, target)
			if err != nil {
				return 0, err
			}
			selected = &id
		}
		if _, err := mv.tx.ExecContext(ctx, fmt.Sprintf(
			`UPDATE %s SET group_id = $1, field_id = $2, value_select = $3 WHERE id = $4`, values),
			mv.req.TargetGroupID, target.ID, selected, v.ID); err != nil {
			return 0, errxtrace.Wrap("failed to move custom field value", err)
		}
	}
	return dropped, nil
}

type groupMoveField struct {
	ID      string                                       `db:"id"`
	Type    models.CustomFieldType                       `db:"type"`
	Options models.ValuerSlice[models.CustomFieldOption] `db:"options"`
}

// targetField finds or makes the target group's field for v. It reports false
// when the target group has a field of that name with another type, or has as
// many fields as it may keep.
func (mv *commodityGroupMove) targetField(ctx context.Context, v groupMoveFieldValue) (groupMoveField, bool, error) {
	defs := mv.t.CustomFieldDefinitions()
	var f groupMoveField
	err := mv.tx.GetContext(ctx, &f, fmt.Sprintf(
		`SELECT id, type, COALESCE(options, '[]'::jsonb) AS options FROM %s
		WHERE group_id = $1 AND tenant_id = $2 AND name_key = $3 FOR UPDATE`, defs),
		mv.req.TargetGroupID, mv.req.TenantID, v.NameKey)
	switch {
	case err == nil:
		return f, f.Type == v.Type, nil
	case !errors.Is(err, sql.ErrNoRows):
		return f, false, errxtrace.Wrap("failed to look up custom field", err)
	}
	var count int
	if err := mv.tx.GetContext(ctx, &count, fmt.Sprintf(`SELECT count(*) FROM %s WHERE group_id = $1`, defs),
		mv.req.TargetGroupID); err != nil {
		return f, false, errxtrace.Wrap("failed to count custom fields", err)
	}
	if count >= models.MaxCustomFieldsPerGroup {
		return f, false, nil
	}
	f = groupMoveField{ID: uuid.New().String(), Type: v.Type, Options: v.Options}
	if _, err := mv.tx.ExecContext(ctx, fmt.Sprintf(`
		INSERT INTO %s (id, tenant_id, group_id, created_by_user_id, name, name_key, type, options)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)`, defs),
		f.ID, mv.req.TenantID, mv.req.TargetGroupID, mv.req.UserID, v.Name, v.NameKey, v.Type, f.Options); err != nil {
		return f, false, errxtrace.Wrap("failed to create custom field", err)
	}
	return f, true, nil
}

// targetOption returns the id of the target field's option with the label of
// v's selected option, adding the option to the field when it has none.
func (mv *commodityGroupMove) targetOption(ctx context.Context, v groupMoveFieldValue, f groupMoveField) (string, error) {
	label := ""
	for _, o := range v.Options {
		if o.ID == *v.Select {
			label = o.Label
		}
	}
	key := models.CustomFieldNameKey(label)
	for _, o := range f.Options {
		if o.ID == *v.Select && models.CustomFieldNameKey(o.Label) == key {
			return o.ID, nil
		}
	}
	for _, o := range f.Options {
		if models.CustomFieldNameKey(o.Label) == key {
			return o.ID, nil
		}
	}
	option := models.CustomFieldOption{ID: *v.Select, Label: label}
	for _, o := range f.Options {
		if o.ID == option.ID {
			option.ID = uuid.New().String()[:8]
		}
	}
	options := append(slices.Clone(f.Options), option)
	encoded, err := json.Marshal(options)
	if err != nil {
		return "", errxtrace.Wrap("failed to encode options", err)
	}
	if _, err := mv.tx.ExecContext(ctx, fmt.Sprintf(`UPDATE %s SET options = $1, updated_at = $2 WHERE id = $3`,
		mv.t.CustomFieldDefinitions()), string(encoded), mv.now, f.ID); err != nil {
		return "", errxtrace.Wrap("failed to add custom field option", err)
	}
	return option.ID, nil
}

func (mv *commodityGroupMove) updateCommodity(ctx context.Context, row *models.Commodity) (*models.Commodity, error) {
	var stored models.Commodity
	query := fmt.Sprintf(`
		UPDATE %s SET group_id = $2, area_id = $3, seller_id = $4, type = $5, asset_number = $6, cover_file_id = $7,
			converted_original_price = $8, current_price = $9, deleted_from_area_id = NULL,
			revision = revision + 1, last_modified_date = $10
		WHERE id = $1 AND tenant_id = $11 AND group_id = $12 RETURNING %s`,
		mv.t.Commodities(), store.Columns[models.Commodity]())
	if err := scanOne(ctx, mv.tx, &stored, query, row.ID,
		mv.req.TargetGroupID, row.AreaID, row.SellerID, row.Type, row.AssetNumber, row.CoverFileID,
		row.ConvertedOriginalPrice, row.CurrentPrice, models.NewDate(mv.now),
		mv.req.TenantID, mv.req.SourceGroupID); err != nil {
		return nil, errxtrace.Wrap("failed to move item", err)
	}
	return &stored, nil
}

func (mv *commodityGroupMove) moveChildren(ctx context.Context) error {
	for _, table := range commodityGroupMoveChildren {
		name := table(mv.t)
		if _, err := mv.tx.ExecContext(ctx, fmt.Sprintf(
			`UPDATE %s SET group_id = $1 WHERE commodity_id = $2 AND tenant_id = $3`, name),
			mv.req.TargetGroupID, mv.req.CommodityID, mv.req.TenantID); err != nil {
			return errxtrace.Wrap("failed to move item rows", err, errx.Attrs("table", string(name)))
		}
	}
	if _, err := mv.tx.ExecContext(ctx, fmt.Sprintf(
		`UPDATE %s SET group_id = $1 WHERE schedule_id IN (SELECT id FROM %s WHERE commodity_id = $2)`,
		mv.t.MaintenanceReminders(), mv.t.MaintenanceSchedules()),
		mv.req.TargetGroupID, mv.req.CommodityID); err != nil {
		return errxtrace.Wrap("failed to move maintenance reminders", err)
	}
	if _, err := mv.tx.ExecContext(ctx, fmt.Sprintf(
		`UPDATE %s SET group_id = $1 WHERE reminder_id IN (SELECT id FROM %s WHERE commodity_id = $2)`,
		mv.t.CommodityReminderSends(), mv.t.CommodityReminders()),
		mv.req.TargetGroupID, mv.req.CommodityID); err != nil {
		return errxtrace.Wrap("failed to move reminder sends", err)
	}
	return nil
}

func (mv *commodityGroupMove) insertEvent(ctx context.Context, before, after *models.Commodity, source, target groupMoveGroup) error {
	payload := func(g groupMoveGroup, c *models.Commodity) models.CommodityEventPayload {
		p := models.CommodityEventPayload{
			"group_id":   g.ID,
			"group_name": g.Name,
			"area_id":    groupMovePtr(c.AreaID),
		}
		if c.AssetNumber != nil {
			p["asset_number"] = *c.AssetNumber
		}
		return p
	}
	event := models.CommodityEvent{
		CommodityID: mv.req.CommodityID,
		Kind:        models.CommodityEventKindGroupMoved,
		OccurredAt:  mv.now,
		Before:      payload(source, before),
		After:       payload(target, after),
	}
	event.SetTenantID(mv.req.TenantID)
	event.SetGroupID(mv.req.TargetGroupID)
	event.SetCreatedByUserID(mv.req.UserID)
	event.ID = uuid.New().String()
	event.UUID = uuid.New().String()
	if err := store.NewTxRegistry[models.CommodityEvent](mv.tx, mv.t.CommodityEvents()).Insert(ctx, &event); err != nil {
		return errxtrace.Wrap("failed to record the move in the item's history", err)
	}
	return nil
}

func (mv *commodityGroupMove) insertAuditLog(ctx context.Context, source, target groupMoveGroup, stored *models.Commodity) error {
	userID, tenantID, entityType, entityID := mv.req.UserID, mv.req.TenantID, "commodity", stored.ID
	entry := models.AuditLog{
		Timestamp:  mv.now,
		Action:     AuditActionCommodityGroupMove,
		Success:    true,
		UserID:     &userID,
		TenantID:   &tenantID,
		EntityType: &entityType,
		EntityID:   &entityID,
	}
	if encoded, err := json.Marshal(map[string]any{
		"source_group_id": source.ID,
		"target_group_id": target.ID,
	}); err == nil {
		entry.UserAgent = string(encoded)
	}
	entry.ID = uuid.New().String()
	entry.UUID = uuid.New().String()
	if err := store.NewTxRegistry[models.AuditLog](mv.tx, mv.t.AuditLogs()).Insert(ctx, &entry); err != nil {
		return errxtrace.Wrap("failed to insert audit_logs row", err)
	}
	return nil
}

// groupMovePtr renders an optional id for an event payload.
func groupMovePtr(p *string) string {
	if p == nil {
		return ""
	}
	return *p
}

// notFound turns sql.ErrNoRows into registry.ErrNotFound.
func notFound(err error, what string) error {
	if errors.Is(err, sql.ErrNoRows) || errors.Is(err, registry.ErrNotFound) {
		return errxtrace.Classify(registry.ErrNotFound, errx.Attrs("entity", what))
	}
	return errxtrace.Wrap("failed to read "+what, err)
}

// lockParentCommodity returns a check for a new row that belongs to an item
// (a loan, a service, a history event, ...). Run in the row's insert
// transaction under the app role, it takes a share lock on the item, which
// waits for a move of the item to another group (it holds the item FOR
// UPDATE) and then finds the item gone from the group, so the row is not
// written into the group the item left.
func lockParentCommodity(table store.TableName, commodityID string) func(context.Context, *sqlx.Tx) error {
	return func(ctx context.Context, tx *sqlx.Tx) error {
		var id string
		err := tx.GetContext(ctx, &id, fmt.Sprintf(`SELECT id FROM %s WHERE id = $1 FOR SHARE`, table), commodityID)
		if errors.Is(err, sql.ErrNoRows) {
			return errxtrace.Classify(registry.ErrNotFound, errx.Attrs("entity_type", "commodity", "entity_id", commodityID))
		}
		if err != nil {
			return errxtrace.Wrap("failed to lock item", err)
		}
		return nil
	}
}
