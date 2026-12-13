package postgres

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"strings"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	sqlb "github.com/huandu/go-sqlbuilder"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres/store"
)

var _ registry.LocationGroupRegistry = (*LocationGroupRegistry)(nil)

type LocationGroupRegistry struct {
	dbx        *sqlx.DB
	tableNames store.TableNames
}

func NewLocationGroupRegistry(dbx *sqlx.DB) *LocationGroupRegistry {
	return &LocationGroupRegistry{
		dbx:        dbx,
		tableNames: store.DefaultTableNames,
	}
}

// newSQLRegistry returns an RLSRepository in service mode. location_groups has
// RLS enabled with a tenant-isolation policy on inventario_app, so running via
// the background-worker role (which has a bypass policy) is how we reach this
// tenant-scoped table from flows that manage tenant scoping in application
// code — the GroupService layer passes tenant_id explicitly to GetBySlug /
// ListByTenant / the slug-uniqueness check. Same pattern as RefreshTokenRegistry.
func (r *LocationGroupRegistry) newSQLRegistry() *store.RLSRepository[models.LocationGroup, *models.LocationGroup] {
	return store.NewServiceSQLRegistry[models.LocationGroup, *models.LocationGroup](r.dbx, r.tableNames.LocationGroups())
}

func (r *LocationGroupRegistry) Get(ctx context.Context, id string) (*models.LocationGroup, error) {
	if id == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "ID"))
	}

	var group models.LocationGroup
	reg := r.newSQLRegistry()

	err := reg.ScanOneByField(ctx, store.Pair("id", id), &group)
	if err != nil {
		if errors.Is(err, store.ErrNotFound) {
			return nil, errxtrace.Classify(registry.ErrNotFound, errx.Attrs(
				"entity_type", "LocationGroup",
				"entity_id", id,
			))
		}
		return nil, errxtrace.Wrap("failed to get location group", err)
	}

	return &group, nil
}

func (r *LocationGroupRegistry) List(ctx context.Context) ([]*models.LocationGroup, error) {
	var groups []*models.LocationGroup

	reg := r.newSQLRegistry()

	for group, err := range reg.Scan(ctx) {
		if err != nil {
			return nil, errxtrace.Wrap("failed to list location groups", err)
		}
		groups = append(groups, &group)
	}

	return groups, nil
}

func (r *LocationGroupRegistry) Count(ctx context.Context) (int, error) {
	reg := r.newSQLRegistry()

	count, err := reg.Count(ctx)
	if err != nil {
		return 0, errxtrace.Wrap("failed to count location groups", err)
	}

	return count, nil
}

func (r *LocationGroupRegistry) Create(ctx context.Context, group models.LocationGroup) (*models.LocationGroup, error) {
	if group.Name == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Name"))
	}

	if group.Slug == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Slug"))
	}

	if group.TenantID == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "TenantID"))
	}

	// CreatedBy and UserID are NOT NULL columns (schema-level FK to users.id).
	// Without this check, a caller constructing a LocationGroup without
	// setting CreatedBy would silently insert an empty string and blow up
	// at the FK violation rather than here with a meaningful field_name.
	if group.CreatedBy == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "CreatedBy"))
	}

	reg := r.newSQLRegistry()

	createdGroup, err := reg.Create(ctx, group, func(ctx context.Context, tx *sqlx.Tx) error {
		// Scope the slug-uniqueness lookup to the (tenant_id, slug) unique
		// index directly instead of scanning every row that happens to match
		// the slug — much cheaper on a tenant with many groups.
		var existing models.LocationGroup
		txReg := store.NewTxRegistry[models.LocationGroup](tx, r.tableNames.LocationGroups())
		err := txReg.ScanOneByFields(ctx, []store.FieldValue{
			store.Pair("tenant_id", group.TenantID),
			store.Pair("slug", group.Slug),
		}, &existing)
		if err == nil {
			return errxtrace.Classify(registry.ErrSlugAlreadyExists, errx.Attrs("slug", group.Slug))
		}
		if !errors.Is(err, store.ErrNotFound) {
			return errxtrace.Wrap("failed to check for existing group", err)
		}
		return nil
	})
	if err != nil {
		return nil, errxtrace.Wrap("failed to create location group", err)
	}

	return &createdGroup, nil
}

func (r *LocationGroupRegistry) Update(ctx context.Context, group models.LocationGroup) (*models.LocationGroup, error) {
	if group.GetID() == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "ID"))
	}

	if group.Name == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Name"))
	}

	reg := r.newSQLRegistry()

	err := reg.Update(ctx, &group, nil)
	if err != nil {
		return nil, errxtrace.Wrap("failed to update location group", err)
	}

	return &group, nil
}

func (r *LocationGroupRegistry) Delete(ctx context.Context, id string) error {
	if id == "" {
		return errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "ID"))
	}

	reg := r.newSQLRegistry()

	err := reg.Delete(ctx, id, nil)
	if err != nil {
		return errxtrace.Wrap("failed to delete location group", err)
	}

	return nil
}

func (r *LocationGroupRegistry) GetBySlug(ctx context.Context, tenantID, slug string) (*models.LocationGroup, error) {
	if slug == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Slug"))
	}

	if tenantID == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "TenantID"))
	}

	reg := r.newSQLRegistry()

	for group, err := range reg.ScanByField(ctx, store.Pair("slug", slug)) {
		if err != nil {
			return nil, errxtrace.Wrap("failed to get location group by slug", err)
		}
		if group.TenantID == tenantID {
			return &group, nil
		}
	}

	return nil, errxtrace.Classify(registry.ErrNotFound, errx.Attrs(
		"entity_type", "LocationGroup",
		"slug", slug,
	))
}

func (r *LocationGroupRegistry) ListByTenant(ctx context.Context, tenantID string) ([]*models.LocationGroup, error) {
	if tenantID == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "TenantID"))
	}

	var groups []*models.LocationGroup
	reg := r.newSQLRegistry()

	for group, err := range reg.ScanByField(ctx, store.Pair("tenant_id", tenantID)) {
		if err != nil {
			return nil, errxtrace.Wrap("failed to list location groups by tenant", err)
		}
		groups = append(groups, &group)
	}

	return groups, nil
}

// ListAdmin returns paginated, filtered, sorted location groups for the
// `/api/v1/admin/groups` listing (#1748) along with the per-row computed
// member_count from a correlated subquery on group_memberships.
//
// The endpoint crosses tenants by design — a system admin lists every
// tenant's groups. The query runs inside store.DoAsAdmin, i.e. under the
// inventario_admin role, which carries the BYPASSRLS attribute so the
// per-tenant isolation policies on location_groups / group_memberships /
// tenants are skipped for this transaction only. Normal inventario_app
// traffic never assumes that role and stays RLS-enforced. Same rationale
// as TenantRegistry.ListAdmin / UserRegistry.ListAdminByTenant.
//
// Total is post-filter, pre-pagination.
func (r *LocationGroupRegistry) ListAdmin(ctx context.Context, opts registry.AdminGroupListOptions) ([]*registry.AdminGroupListItem, int, error) {
	countSB, pageSB := adminGroupListQueries(r.tableNames, opts)
	countQuery, countArgs := countSB.Build()
	pageQuery, pageArgs := pageSB.Build()

	var (
		items []*registry.AdminGroupListItem
		total int
	)
	err := store.DoAsAdmin(ctx, r.dbx, func(ctx context.Context, tx *sqlx.Tx) error {
		if scanErr := tx.QueryRowContext(ctx, countQuery, countArgs...).Scan(&total); scanErr != nil {
			return errxtrace.Wrap("failed to count admin groups", scanErr)
		}

		rows, err := tx.QueryxContext(ctx, pageQuery, pageArgs...)
		if err != nil {
			return errxtrace.Wrap("failed to list admin groups", err)
		}
		defer rows.Close()

		for rows.Next() {
			var row struct {
				models.LocationGroup
				MemberCount int            `db:"_member_count"`
				TenantID    sql.NullString `db:"_tenant_id"`
				TenantName  sql.NullString `db:"_tenant_name"`
				TenantSlug  sql.NullString `db:"_tenant_slug"`
			}
			if scanErr := rows.StructScan(&row); scanErr != nil {
				return errxtrace.Wrap("failed to scan admin group row", scanErr)
			}
			group := row.LocationGroup
			items = append(items, &registry.AdminGroupListItem{
				Group:       &group,
				MemberCount: row.MemberCount,
				Tenant:      tenantFromNullableColumns(row.TenantID, row.TenantName, row.TenantSlug),
			})
		}
		if rowsErr := rows.Err(); rowsErr != nil {
			return errxtrace.Wrap("failed during admin group row iteration", rowsErr)
		}
		return nil
	})
	if err != nil {
		return nil, 0, err
	}
	return items, total, nil
}

// adminGroupListQueries builds the count and the page query of ListAdmin. Both
// carry the same WHERE clause, so the total describes the filtered set the
// page is cut from.
//
// tenants is JOINed (not a correlated subquery) so each row carries the
// owning-tenant chip — the cross-tenant admin list renders the tenant name per
// row without an FE N+1 lookup. Both queries run in the same tx, so the JOIN is
// read under the same inventario_admin (BYPASSRLS) role.
//
// LEFT JOIN, not INNER: AdminGroupListItem.Tenant is *models.Tenant (nullable
// by contract). An INNER JOIN would silently DROP a group whose tenant row is
// missing/corrupt — the worst behavior for a cross-tenant admin debugging
// surface, where an admin most needs to SEE orphaned groups. With LEFT JOIN
// the tenant columns scan NULL and Tenant is left nil.
func adminGroupListQueries(tables store.TableNames, opts registry.AdminGroupListOptions) (countSB, pageSB *sqlb.SelectBuilder) {
	page := opts.Page
	if page <= 0 {
		page = 1
	}
	perPage := opts.PerPage
	if perPage <= 0 {
		perPage = 50
	}
	// A validated enum value, so the ORDER BY column never comes from the
	// request.
	sortField := opts.SortField
	if !sortField.IsValid() {
		sortField = registry.AdminGroupSortName
	}

	from := string(tables.LocationGroups()) + " AS g"
	cond := sqlb.NewCond()
	var exprs []string
	if q := strings.TrimSpace(opts.Query); q != "" {
		pattern := "%" + q + "%"
		exprs = append(exprs, cond.Or(cond.ILike("g.name", pattern), cond.ILike("g.slug", pattern)))
	}
	if t := strings.TrimSpace(opts.TenantID); t != "" {
		exprs = append(exprs, cond.Equal("g.tenant_id", t))
	}
	if s := strings.TrimSpace(opts.Status); s != "" {
		exprs = append(exprs, cond.Equal("g.status", s))
	}
	where := andWhere(cond, exprs...)

	countSB = addWhere(newSelect().Select("COUNT(*)").From(from), where)

	memberCount := newSelect().
		Select("COUNT(*)").
		From(string(tables.GroupMemberships()) + " AS m").
		Where("m.group_id = g.id")
	pageSB = newSelect()
	pageSB.Select(
		store.AliasedColumns[models.LocationGroup]("g"),
		pageSB.BuilderAs(memberCount, "_member_count"),
		"t.id AS _tenant_id", "t.name AS _tenant_name", "t.slug AS _tenant_slug",
	).
		From(from).
		JoinWithOption(sqlb.LeftJoin, string(tables.Tenants())+" AS t", "t.id = g.tenant_id")
	addWhere(pageSB, where)
	primary := pageSB.OrderByAsc
	if opts.SortDesc {
		primary = pageSB.OrderByDesc
	}
	primary("g." + string(sortField)).OrderByAsc("g.id")
	paginate(pageSB, (page-1)*perPage, perPage)
	return countSB, pageSB
}

// GetAdmin returns a single group detail row with the computed
// member_count plus the owning tenant (joined so the detail handler can
// render the tenant chip in one round-trip). Runs under the
// inventario_admin (BYPASSRLS) role for the same cross-tenant rationale
// as ListAdmin.
func (r *LocationGroupRegistry) GetAdmin(ctx context.Context, groupID string) (*registry.AdminGroupDetail, error) {
	if groupID == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "GroupID"))
	}

	var detail *registry.AdminGroupDetail
	err := store.DoAsAdmin(ctx, r.dbx, func(ctx context.Context, tx *sqlx.Tx) error {
		var loadErr error
		detail, loadErr = r.loadAdminGroupDetailTx(ctx, tx, groupID)
		return loadErr
	})
	if err != nil {
		return nil, err
	}
	if detail == nil {
		return nil, errxtrace.Classify(registry.ErrNotFound, errx.Attrs(
			"entity_type", "LocationGroup",
			"entity_id", groupID,
		))
	}
	return detail, nil
}

// loadAdminGroupDetailTx loads the admin group detail row (group +
// member_count + tenant chip) within the supplied tx. It is the shared
// detail-shaping query used by both GetAdmin and MarkPendingDeletionAdmin
// so the post-delete row carries exactly the shape the detail handler
// renders without a second round-trip. Returns (nil, nil) when the group
// id doesn't exist — callers map that to ErrNotFound. The caller is
// responsible for running the tx under the inventario_admin (BYPASSRLS)
// role via store.DoAsAdmin.
func (r *LocationGroupRegistry) loadAdminGroupDetailTx(ctx context.Context, tx *sqlx.Tx, groupID string) (*registry.AdminGroupDetail, error) {
	groupsTable := r.tableNames.LocationGroups()
	membershipsTable := r.tableNames.GroupMemberships()
	tenantsTable := r.tableNames.Tenants()

	// LEFT JOIN, not INNER: AdminGroupDetail.Tenant is *models.Tenant
	// (nullable by contract). An INNER JOIN would drop the row entirely
	// when the group's tenant is missing/corrupt, making GetAdmin return
	// ErrNotFound (404) for a group that genuinely exists — exactly the
	// orphaned group an admin needs to see. With LEFT JOIN the group row
	// is still returned; the tenant columns scan NULL and Tenant is nil.
	// ErrNotFound stays reserved for a genuinely absent group row.
	query := fmt.Sprintf(`
		SELECT %s,
			(SELECT COUNT(*) FROM %s AS m WHERE m.group_id = g.id) AS _member_count,
			t.id AS _tenant_id, t.name AS _tenant_name, t.slug AS _tenant_slug
		FROM %s AS g
		LEFT JOIN %s AS t ON t.id = g.tenant_id
		WHERE g.id = $1`,
		store.AliasedColumns[models.LocationGroup]("g"),
		membershipsTable, groupsTable, tenantsTable,
	)
	var row struct {
		models.LocationGroup
		MemberCount int            `db:"_member_count"`
		TenantID    sql.NullString `db:"_tenant_id"`
		TenantName  sql.NullString `db:"_tenant_name"`
		TenantSlug  sql.NullString `db:"_tenant_slug"`
	}
	scanErr := tx.QueryRowxContext(ctx, query, groupID).StructScan(&row)
	if scanErr != nil {
		if errors.Is(scanErr, sql.ErrNoRows) {
			return nil, nil
		}
		return nil, errxtrace.Wrap("failed to load admin group detail", scanErr)
	}
	group := row.LocationGroup
	return &registry.AdminGroupDetail{
		Group:       &group,
		MemberCount: row.MemberCount,
		Tenant:      tenantFromNullableColumns(row.TenantID, row.TenantName, row.TenantSlug),
	}, nil
}

// tenantFromNullableColumns builds the owning-tenant chip from the
// LEFT-JOINed tenant columns of an admin group query. When the tenant row
// is absent (group orphaned / tenant corrupt) the columns scan NULL and
// this returns nil — never a synthesized empty &models.Tenant{} — so the
// nullable AdminGroup*.Tenant contract holds and the FE omits the chip.
func tenantFromNullableColumns(id, name, slug sql.NullString) *models.Tenant {
	if !id.Valid {
		return nil
	}
	return &models.Tenant{
		EntityID: models.EntityID{ID: id.String},
		Name:     name.String,
		Slug:     slug.String,
	}
}

// MarkPendingDeletionAdmin flips a group to pending_deletion for the
// cross-tenant admin soft-delete (#1748). The status-transition logic is
// identical to GroupService.InitiateGroupDeletion — Status set to
// pending_deletion and UpdatedAt bumped — so the existing
// group_purge_worker finishes the hard-delete with no parallel code path.
//
// The whole read-decide-write-reload runs inside one background-worker tx
// so two concurrent admin deletes can't both observe `active` and race,
// and the returned detail row is the committed post-transition state. The
// in-tx reload (instead of a follow-up GetAdmin) closes a TOCTOU window:
// between the soft-delete commit and a separate re-fetch the
// group_purge_worker could hard-delete the now-pending row, turning a
// successful DELETE into a spurious 404. Idempotent: an already-pending
// group returns (detail, true, nil) without re-writing the row.
func (r *LocationGroupRegistry) MarkPendingDeletionAdmin(ctx context.Context, groupID string) (*registry.AdminGroupDetail, bool, error) {
	if groupID == "" {
		return nil, false, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "GroupID"))
	}

	groupsTable := r.tableNames.LocationGroups()

	var (
		alreadyPending bool
		detail         *registry.AdminGroupDetail
	)
	err := store.DoAsAdmin(ctx, r.dbx, func(ctx context.Context, tx *sqlx.Tx) error {
		// Cross-tenant admin write: the system admin soft-deletes a group
		// in any tenant. Runs under the inventario_admin (BYPASSRLS) role
		// like ListAdmin / GetAdmin.
		var currentStatus string
		selectQuery := fmt.Sprintf("SELECT status FROM %s WHERE id = $1 FOR UPDATE", groupsTable)
		scanErr := tx.QueryRowContext(ctx, selectQuery, groupID).Scan(&currentStatus)
		if scanErr != nil {
			if errors.Is(scanErr, sql.ErrNoRows) {
				return nil
			}
			return errxtrace.Wrap("failed to load location group for soft-delete", scanErr)
		}
		if currentStatus == string(models.LocationGroupStatusPendingDeletion) {
			alreadyPending = true
		} else {
			updateQuery := fmt.Sprintf("UPDATE %s SET status = $1, updated_at = $2 WHERE id = $3", groupsTable)
			if _, execErr := tx.ExecContext(ctx, updateQuery,
				string(models.LocationGroupStatusPendingDeletion), models.DBTime(time.Now()), groupID); execErr != nil {
				return errxtrace.Wrap("failed to mark location group pending_deletion", execErr)
			}
		}
		// Reload the post-transition detail row in the SAME tx — the row is
		// still pinned by the FOR UPDATE lock above, so this reflects the
		// committed state and cannot race the purge worker.
		var loadErr error
		detail, loadErr = r.loadAdminGroupDetailTx(ctx, tx, groupID)
		return loadErr
	})
	if err != nil {
		return nil, false, err
	}
	if detail == nil {
		return nil, false, errxtrace.Classify(registry.ErrNotFound, errx.Attrs(
			"entity_type", "LocationGroup",
			"entity_id", groupID,
		))
	}
	return detail, alreadyPending, nil
}

// SetHiddenSections writes hidden_sections and updated_at of an active group
// in one statement, so the columns a concurrent rename or deletion writes
// are not overwritten (see registry.LocationGroupRegistry.SetHiddenSections).
func (r *LocationGroupRegistry) SetHiddenSections(ctx context.Context, groupID string, sections models.GroupSections, updatedAt time.Time) (*models.LocationGroup, bool, error) {
	if groupID == "" {
		return nil, false, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "GroupID"))
	}
	return r.updateActiveGroup(ctx, groupID, "set hidden sections",
		"hidden_sections = $1, updated_at = $2", sections.Normalize(), models.DBTime(updatedAt))
}

// SetSettingsKey writes one key of an active group's settings in one
// statement (see registry.LocationGroupRegistry.SetSettingsKey).
func (r *LocationGroupRegistry) SetSettingsKey(ctx context.Context, groupID, key string, value json.RawMessage, expectedRevision *int) error {
	if groupID == "" {
		return errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "GroupID"))
	}
	groupsTable := r.tableNames.LocationGroups()
	args := []any{groupID, key, string(models.LocationGroupStatusActive)}
	set := `COALESCE(settings, '{}'::jsonb) - $2::text`
	if value != nil {
		args = append(args, string(value))
		set = fmt.Sprintf(`jsonb_set(COALESCE(settings, '{}'::jsonb), ARRAY[$2::text], $%d::jsonb, true)`, len(args))
	}
	where := `id = $1 AND status = $3`
	if expectedRevision != nil {
		// A revision that is missing or not a number counts as 0.
		args = append(args, *expectedRevision)
		where += fmt.Sprintf(` AND COALESCE(CASE WHEN jsonb_typeof(settings->$2::text->'revision') = 'number' THEN (settings->$2::text->>'revision')::int END, 0) = $%d`, len(args))
	}
	var applied bool
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		res, err := tx.ExecContext(ctx, fmt.Sprintf(`UPDATE %s SET settings = %s WHERE %s`, groupsTable, set, where), args...)
		if err != nil {
			return errxtrace.Wrap("failed to update group settings", err)
		}
		n, err := res.RowsAffected()
		if err != nil {
			return errxtrace.Wrap("failed to update group settings", err)
		}
		if n > 0 {
			applied = true
			return nil
		}
		var status string
		err = tx.GetContext(ctx, &status, fmt.Sprintf(`SELECT status FROM %s WHERE id = $1`, groupsTable), groupID)
		if errors.Is(err, sql.ErrNoRows) || (err == nil && status != string(models.LocationGroupStatusActive)) {
			return errxtrace.Classify(registry.ErrNotFound, errx.Attrs("entity_type", "LocationGroup", "entity_id", groupID))
		}
		if err != nil {
			return errxtrace.Wrap("failed to read location group", err)
		}
		return nil
	})
	if err != nil {
		return err
	}
	if !applied {
		return errxtrace.Classify(registry.ErrSettingsConflict, errx.Attrs("entity_type", "LocationGroup", "entity_id", groupID, "key", key))
	}
	return nil
}

// UpdateDetails writes the name, icon, description, the hidden sections when
// given, and updated_at of an active group in one statement (see
// registry.LocationGroupRegistry.UpdateDetails).
func (r *LocationGroupRegistry) UpdateDetails(ctx context.Context, groupID string, details registry.GroupDetails, updatedAt time.Time) (*models.LocationGroup, bool, error) {
	if groupID == "" {
		return nil, false, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "GroupID"))
	}
	if details.Name == "" {
		return nil, false, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Name"))
	}

	set := "name = $1, icon = $2, description = $3, updated_at = $4"
	args := []any{details.Name, details.Icon, details.Description, models.DBTime(updatedAt)}
	if details.HiddenSections != nil {
		set += ", hidden_sections = $5"
		args = append(args, details.HiddenSections.Normalize())
	}
	return r.updateActiveGroup(ctx, groupID, "update location group", set, args...)
}

// MarkPendingDeletion moves an active group to pending_deletion in one
// statement (see registry.LocationGroupRegistry.MarkPendingDeletion).
func (r *LocationGroupRegistry) MarkPendingDeletion(ctx context.Context, groupID string, updatedAt time.Time) (*models.LocationGroup, bool, error) {
	if groupID == "" {
		return nil, false, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "GroupID"))
	}
	return r.updateActiveGroup(ctx, groupID, "mark location group pending_deletion",
		"status = $1, updated_at = $2", string(models.LocationGroupStatusPendingDeletion), models.DBTime(updatedAt))
}

// SetCurrencyMigrationID writes currency_migration_id of an active group
// while the migration is pending or running (see
// registry.LocationGroupRegistry.SetCurrencyMigrationID).
//
// The worker that finishes a migration updates the group row (clearing the
// id) before it marks the migration completed, in one transaction. The row
// is locked first so that the UPDATE, a statement of its own, takes its
// snapshot after that transaction committed. A single UPDATE with the
// migration check would wait on the same row lock and then evaluate the
// check against the snapshot it took before the wait, which still shows the
// migration running, and write the cleared id back.
func (r *LocationGroupRegistry) SetCurrencyMigrationID(ctx context.Context, groupID, migrationID string) (bool, error) {
	if groupID == "" {
		return false, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "GroupID"))
	}
	if migrationID == "" {
		return false, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "MigrationID"))
	}

	groupsTable := r.tableNames.LocationGroups()
	var applied bool
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		var status string
		err := tx.GetContext(ctx, &status, fmt.Sprintf(`SELECT status FROM %s WHERE id = $1 FOR UPDATE`, groupsTable), groupID)
		if errors.Is(err, sql.ErrNoRows) {
			return errxtrace.Classify(registry.ErrNotFound, errx.Attrs("entity_type", "LocationGroup", "entity_id", groupID))
		}
		if err != nil {
			return errxtrace.Wrap("failed to lock location group", err)
		}
		if status != string(models.LocationGroupStatusActive) {
			return nil
		}

		update := fmt.Sprintf(
			`UPDATE %s SET currency_migration_id = $1
			  WHERE id = $2
			    AND EXISTS (SELECT 1 FROM %s WHERE id = $1 AND status IN ($3, $4))`,
			groupsTable, r.tableNames.CurrencyMigrations(),
		)
		res, err := tx.ExecContext(ctx, update, migrationID, groupID,
			string(models.CurrencyMigrationStatusPending), string(models.CurrencyMigrationStatusRunning))
		if err != nil {
			return errxtrace.Wrap("failed to set currency migration id", err)
		}
		n, err := res.RowsAffected()
		if err != nil {
			return errxtrace.Wrap("failed to set currency migration id", err)
		}
		applied = n == 1
		return nil
	})
	if err != nil {
		return false, err
	}
	return applied, nil
}

// updateActiveGroup runs `UPDATE ... SET <set> WHERE id = ? AND status =
// 'active' RETURNING <columns>` as one statement and returns the stored group. set
// refers to args as $1..$n. A write that queues behind another one on the
// row re-checks the status against the row that one left, so it cannot bring
// back a group whose deletion committed meanwhile. When no active row
// matches, the row is read to tell a missing group (ErrNotFound) from one
// that is not active (applied=false).
func (r *LocationGroupRegistry) updateActiveGroup(ctx context.Context, groupID, what, set string, args ...any) (*models.LocationGroup, bool, error) {
	groupsTable := r.tableNames.LocationGroups()
	var (
		group   models.LocationGroup
		applied bool
	)
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		n := len(args)
		update := fmt.Sprintf(`UPDATE %s SET %s WHERE id = $%d AND status = $%d RETURNING %s`, groupsTable, set, n+1, n+2, store.Columns[models.LocationGroup]())
		err := tx.GetContext(ctx, &group, update, slices.Concat(args, []any{groupID, string(models.LocationGroupStatusActive)})...)
		if err == nil {
			applied = true
			return nil
		}
		if !errors.Is(err, sql.ErrNoRows) {
			return errxtrace.Wrap("failed to "+what, err)
		}
		err = tx.GetContext(ctx, &group, fmt.Sprintf(`SELECT %s FROM %s WHERE id = $1`, store.Columns[models.LocationGroup](), groupsTable), groupID)
		if errors.Is(err, sql.ErrNoRows) {
			return errxtrace.Classify(registry.ErrNotFound, errx.Attrs("entity_type", "LocationGroup", "entity_id", groupID))
		}
		if err != nil {
			return errxtrace.Wrap("failed to load location group", err)
		}
		return nil
	})
	if err != nil {
		return nil, false, err
	}
	return &group, applied, nil
}
