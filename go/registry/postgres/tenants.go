package postgres

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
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

var _ registry.TenantRegistry = (*TenantRegistry)(nil)

// tenantDomainIndex is the unique index on tenants.domain. A unique violation
// on it is a domain another tenant already has, reported as
// registry.ErrDomainAlreadyExists. The callers check the domain before they
// write, so this is what a write that raced past that check gets.
const tenantDomainIndex = "tenants_domain_unique_idx"

// tenantSlugIndex and tenantSlugConstraint both keep tenants.slug unique. A
// write that takes a slug another tenant has fails on one of them, reported
// as registry.ErrSlugAlreadyExists.
const (
	tenantSlugIndex      = "tenants_slug_idx"
	tenantSlugConstraint = "tenants_slug_key"
)

type TenantRegistry struct {
	dbx        *sqlx.DB
	tableNames store.TableNames
}

func NewTenantRegistry(dbx *sqlx.DB) *TenantRegistry {
	return NewTenantRegistryWithTableNames(dbx, store.DefaultTableNames)
}

func NewTenantRegistryWithTableNames(dbx *sqlx.DB, tableNames store.TableNames) *TenantRegistry {
	return &TenantRegistry{
		dbx:        dbx,
		tableNames: tableNames,
	}
}

func (r *TenantRegistry) newSQLRegistry() *store.NonRLSRepository[models.Tenant, *models.Tenant] {
	return store.NewSQLRegistry[models.Tenant, *models.Tenant](r.dbx, r.tableNames.Tenants())
}

func (r *TenantRegistry) Get(ctx context.Context, id string) (*models.Tenant, error) {
	if id == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "ID"))
	}

	var tenant models.Tenant
	reg := r.newSQLRegistry()
	err := reg.ScanOneByField(ctx, store.Pair("id", id), &tenant)
	if err != nil {
		if errors.Is(err, store.ErrNotFound) {
			return nil, errxtrace.Classify(registry.ErrNotFound, errx.Attrs(
				"entity_type", "Tenant",
				"entity_id", id,
			))
		}
		return nil, errxtrace.Wrap("failed to get entity", err)
	}

	return &tenant, nil
}

// SetSettingsKey writes one key of tenants.settings with jsonb_set, or
// removes it, so a concurrent change of another column or key is kept. With
// expectedRevision, the UPDATE matches only while the key's "revision" is
// the expected one, so the check and the write are one statement.
func (r *TenantRegistry) SetSettingsKey(ctx context.Context, tenantID, key string, value json.RawMessage, expectedRevision *int) error {
	if tenantID == "" {
		return errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "ID"))
	}
	table := r.tableNames.Tenants()
	args := []any{tenantID, key}
	set := `COALESCE(settings, '{}'::jsonb) - $2::text`
	if value != nil {
		args = append(args, string(value))
		set = fmt.Sprintf(`jsonb_set(COALESCE(settings, '{}'::jsonb), ARRAY[$2::text], $%d::jsonb, true)`, len(args))
	}
	where := `id = $1`
	if expectedRevision != nil {
		// A revision that is missing or not a number counts as 0.
		args = append(args, *expectedRevision)
		where += fmt.Sprintf(` AND COALESCE(CASE WHEN jsonb_typeof(settings->$2::text->'revision') = 'number' THEN (settings->$2::text->>'revision')::int END, 0) = $%d`, len(args))
	}
	query := fmt.Sprintf(`UPDATE %s SET settings = %s, updated_at = CURRENT_TIMESTAMP WHERE %s`, table, set, where)
	res, err := r.dbx.ExecContext(ctx, query, args...)
	if err != nil {
		return errxtrace.Wrap("failed to update tenant settings", err)
	}
	n, err := res.RowsAffected()
	if err != nil {
		return errxtrace.Wrap("failed to update tenant settings", err)
	}
	if n > 0 {
		return nil
	}
	if _, err := r.Get(ctx, tenantID); err != nil {
		return err
	}
	return errxtrace.Classify(registry.ErrSettingsConflict, errx.Attrs("entity_type", "Tenant", "entity_id", tenantID, "key", key))
}

func (r *TenantRegistry) List(ctx context.Context) ([]*models.Tenant, error) {
	var tenants []*models.Tenant

	reg := r.newSQLRegistry()

	// Query the database for all tenants (atomic operation)
	for tenant, err := range reg.Scan(ctx) {
		if err != nil {
			return nil, errxtrace.Wrap("failed to list tenants", err)
		}
		tenants = append(tenants, &tenant)
	}

	return tenants, nil
}

func (r *TenantRegistry) Count(ctx context.Context) (int, error) {
	reg := r.newSQLRegistry()

	count, err := reg.Count(ctx)
	if err != nil {
		return 0, errxtrace.Wrap("failed to count tenants", err)
	}

	return count, nil
}

func (r *TenantRegistry) Create(ctx context.Context, tenant models.Tenant) (*models.Tenant, error) {
	if tenant.Name == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Name"))
	}

	if tenant.Slug == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Slug"))
	}

	// Default the registration mode to closed so INSERTs stay aligned with the
	// fail-closed schema default and never persist an empty/unknown mode.
	if tenant.RegistrationMode == "" {
		tenant.RegistrationMode = models.RegistrationModeClosed
	}

	// ID and timestamps are set by NonRLSRepository.Create

	reg := r.newSQLRegistry()

	createdTenant, err := reg.Create(ctx, tenant, func(ctx context.Context, tx *sqlx.Tx) error {
		// Check if a tenant with the same slug already exists
		var existingTenant models.Tenant
		txReg := store.NewTxRegistry[models.Tenant](tx, r.tableNames.Tenants())
		err := txReg.ScanOneByField(ctx, store.Pair("slug", tenant.Slug), &existingTenant)
		if err == nil {
			return errxtrace.Classify(registry.ErrSlugAlreadyExists, errx.Attrs("slug", tenant.Slug))
		} else if !errors.Is(err, store.ErrNotFound) {
			return errxtrace.Wrap("failed to check for existing tenant", err)
		}
		return nil
	})
	if err != nil {
		if isUniqueViolationOn(err, tenantDomainIndex) {
			return nil, errxtrace.Classify(registry.ErrDomainAlreadyExists, errx.Attrs("domain", tenantDomain(tenant)))
		}
		return nil, errxtrace.Wrap("failed to create tenant", err)
	}

	return &createdTenant, nil
}

func (r *TenantRegistry) Update(ctx context.Context, tenant models.Tenant) (*models.Tenant, error) {
	if tenant.GetID() == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "ID"))
	}

	if tenant.Name == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Name"))
	}

	if tenant.Slug == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Slug"))
	}

	if tenant.RegistrationMode == "" {
		tenant.RegistrationMode = models.RegistrationModeClosed
	}

	reg := r.newSQLRegistry()

	// The store keeps the stored created_at and sets updated_at to now.
	err := reg.Update(ctx, &tenant, func(ctx context.Context, tx *sqlx.Tx) error {
		// The unique index on slug would refuse a taken slug too, with an
		// error that names the index; this gives the same sentinel Create
		// returns.
		var existingTenant models.Tenant
		txReg := store.NewTxRegistry[models.Tenant](tx, r.tableNames.Tenants())
		err := txReg.ScanOneByField(ctx, store.Pair("slug", tenant.Slug), &existingTenant)
		switch {
		case err == nil && existingTenant.ID != tenant.GetID():
			return errxtrace.Classify(registry.ErrSlugAlreadyExists, errx.Attrs("slug", tenant.Slug))
		case err != nil && !errors.Is(err, store.ErrNotFound):
			return errxtrace.Wrap("failed to check for existing tenant", err)
		}
		return nil
	})
	if err != nil {
		if errors.Is(err, store.ErrNotFound) {
			return nil, errxtrace.Classify(registry.ErrNotFound, errx.Attrs("entity_type", "Tenant", "entity_id", tenant.GetID()))
		}
		if isUniqueViolationOn(err, tenantDomainIndex) {
			return nil, errxtrace.Classify(registry.ErrDomainAlreadyExists, errx.Attrs("domain", tenantDomain(tenant)))
		}
		return nil, errxtrace.Wrap("failed to update tenant", err)
	}

	return &tenant, nil
}

// UpdateFields writes the named columns in one UPDATE that matches the row by
// id, and reads the row back from the same statement, so a column the write
// does not name keeps what the row holds when the statement runs.
func (r *TenantRegistry) UpdateFields(ctx context.Context, tenant models.Tenant, fields ...registry.TenantField) (*models.Tenant, error) {
	if err := registry.CheckTenantFieldsUpdate(tenant, fields); err != nil {
		return nil, err
	}

	args := []any{tenant.ID}
	sets := make([]string, 0, len(fields)+1)
	written := make(map[registry.TenantField]bool, len(fields))
	for _, field := range fields {
		if written[field] {
			continue
		}
		written[field] = true
		args = append(args, tenantFieldValue(tenant, field))
		sets = append(sets, fmt.Sprintf("%s = $%d", field, len(args)))
	}
	args = append(args, models.DBTime(time.Now()))
	sets = append(sets, fmt.Sprintf("updated_at = $%d", len(args)))

	var stored models.Tenant
	reg := r.newSQLRegistry()
	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`UPDATE %s SET %s WHERE id = $1 RETURNING %s`,
			r.tableNames.Tenants(), strings.Join(sets, ", "), store.Columns[models.Tenant]())
		err := tx.GetContext(ctx, &stored, query, args...)
		if errors.Is(err, sql.ErrNoRows) {
			return errxtrace.Classify(registry.ErrNotFound, errx.Attrs("entity_type", "Tenant", "entity_id", tenant.ID))
		}
		if err != nil {
			return errxtrace.Wrap("failed to update the tenant", err)
		}
		return nil
	})
	switch {
	case err == nil:
		return &stored, nil
	case isUniqueViolationOn(err, tenantDomainIndex):
		return nil, errxtrace.Classify(registry.ErrDomainAlreadyExists, errx.Attrs("domain", tenantDomain(tenant)))
	case isUniqueViolationOn(err, tenantSlugIndex), isUniqueViolationOn(err, tenantSlugConstraint):
		return nil, errxtrace.Classify(registry.ErrSlugAlreadyExists, errx.Attrs("slug", tenant.Slug))
	default:
		return nil, err
	}
}

// tenantFieldValue is the value UpdateFields writes for field.
func tenantFieldValue(tenant models.Tenant, field registry.TenantField) any {
	switch field {
	case registry.TenantFieldName:
		return tenant.Name
	case registry.TenantFieldSlug:
		return tenant.Slug
	case registry.TenantFieldDomain:
		return tenant.Domain
	case registry.TenantFieldStatus:
		return string(tenant.Status)
	case registry.TenantFieldSettings:
		return tenant.Settings
	case registry.TenantFieldRegistrationMode:
		return string(tenant.RegistrationMode)
	}
	// CheckTenantFieldsUpdate refused every other field before the query.
	return nil
}

// tenantDomain is the tenant's domain for an error attribute, empty when it
// has none.
func tenantDomain(tenant models.Tenant) string {
	if tenant.Domain == nil {
		return ""
	}
	return *tenant.Domain
}

func (r *TenantRegistry) Delete(ctx context.Context, id string) error {
	if id == "" {
		return errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "ID"))
	}

	reg := r.newSQLRegistry()

	err := reg.Delete(ctx, id, nil)
	if err != nil {
		return errxtrace.Wrap("failed to delete tenant", err)
	}

	return nil
}

// GetDefault returns the tenant marked as the system default (is_default = true).
func (r *TenantRegistry) GetDefault(ctx context.Context) (*models.Tenant, error) {
	var tenant models.Tenant
	reg := r.newSQLRegistry()

	err := reg.ScanOneByField(ctx, store.Pair("is_default", true), &tenant)
	if err != nil {
		if errors.Is(err, store.ErrNotFound) {
			return nil, errxtrace.Classify(registry.ErrNotFound, errx.Attrs("entity_type", "Tenant"))
		}
		return nil, errxtrace.Wrap("failed to get default tenant", err)
	}

	return &tenant, nil
}

// GetBySlug returns a tenant by its slug
func (r *TenantRegistry) GetBySlug(ctx context.Context, slug string) (*models.Tenant, error) {
	if slug == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Slug"))
	}

	var tenant models.Tenant
	reg := r.newSQLRegistry()

	err := reg.ScanOneByField(ctx, store.Pair("slug", slug), &tenant)
	if err != nil {
		if errors.Is(err, store.ErrNotFound) {
			return nil, errxtrace.Classify(registry.ErrNotFound, errx.Attrs(
				"entity_type", "Tenant",
				"slug", slug,
			))
		}
		return nil, errxtrace.Wrap("failed to get tenant by slug", err)
	}

	return &tenant, nil
}

// ListAdmin returns paginated, filtered, sorted tenants for the
// `/api/v1/admin/tenants` listing (#1746) along with per-row computed
// user_count and group_count.
//
// The `tenants` table has no RLS enabled (it IS the tenant boundary),
// but the correlated COUNT subqueries hit the RLS-enabled `users` /
// `location_groups` tables. To make those counts cross-tenant the whole
// query runs inside store.DoAsAdmin — under the inventario_admin role,
// which carries the BYPASSRLS attribute. inventario_app traffic never
// assumes that role, so per-tenant isolation is unaffected.
//
// Two queries are issued under the same tx so total + page rows stay
// consistent with one another. The COUNT/page split exists because
// applying the same correlated subqueries inside the count query is
// wasteful — `SELECT count(*)` on the filter-only predicate is enough.
func (r *TenantRegistry) ListAdmin(ctx context.Context, opts registry.AdminTenantListOptions) ([]*registry.AdminTenantListItem, int, error) {
	countSB, pageSB := adminTenantListQueries(r.tableNames, opts)
	countQuery, countArgs := countSB.Build()
	pageQuery, pageArgs := pageSB.Build()

	var (
		items []*registry.AdminTenantListItem
		total int
	)
	err := store.DoAsAdmin(ctx, r.dbx, func(ctx context.Context, tx *sqlx.Tx) error {
		if err := tx.QueryRowContext(ctx, countQuery, countArgs...).Scan(&total); err != nil {
			return errxtrace.Wrap("failed to count admin tenants", err)
		}

		rows, err := tx.QueryxContext(ctx, pageQuery, pageArgs...)
		if err != nil {
			return errxtrace.Wrap("failed to list admin tenants", err)
		}
		defer rows.Close()

		for rows.Next() {
			// Scan into a wide struct that embeds Tenant plus the
			// two correlated counts. Keeping the counts on the same
			// row means the page query stays a single round-trip.
			var row struct {
				models.Tenant
				UserCount  int `db:"_user_count"`
				GroupCount int `db:"_group_count"`
			}
			if scanErr := rows.StructScan(&row); scanErr != nil {
				return errxtrace.Wrap("failed to scan admin tenant row", scanErr)
			}
			tenant := row.Tenant
			items = append(items, &registry.AdminTenantListItem{
				Tenant:     &tenant,
				UserCount:  row.UserCount,
				GroupCount: row.GroupCount,
			})
		}
		if rowsErr := rows.Err(); rowsErr != nil {
			return errxtrace.Wrap("failed during admin tenant row iteration", rowsErr)
		}
		return nil
	})
	if err != nil {
		return nil, 0, err
	}
	return items, total, nil
}

// adminTenantListQueries builds the count and the page query of ListAdmin.
// Both carry the same WHERE clause, so the total describes the filtered set
// the page is cut from. The search term matches the name, the slug or the
// domain.
func adminTenantListQueries(tables store.TableNames, opts registry.AdminTenantListOptions) (countSB, pageSB *sqlb.SelectBuilder) {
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
		sortField = registry.AdminTenantSortName
	}

	from := string(tables.Tenants()) + " AS t"
	cond := sqlb.NewCond()
	var exprs []string
	if q := strings.TrimSpace(opts.Query); q != "" {
		pattern := "%" + q + "%"
		exprs = append(exprs, cond.Or(
			cond.ILike("t.name", pattern),
			cond.ILike("t.slug", pattern),
			cond.ILike("t.domain", pattern),
		))
	}
	where := andWhere(cond, exprs...)

	countSB = addWhere(newSelect().Select("COUNT(*)").From(from), where)

	userCount := newSelect().Select("COUNT(*)").From(string(tables.Users()) + " AS u").Where("u.tenant_id = t.id")
	groupCount := newSelect().Select("COUNT(*)").From(string(tables.LocationGroups()) + " AS g").Where("g.tenant_id = t.id")
	pageSB = newSelect()
	pageSB.Select(
		store.AliasedColumns[models.Tenant]("t"),
		pageSB.BuilderAs(userCount, "_user_count"),
		pageSB.BuilderAs(groupCount, "_group_count"),
	).From(from)
	addWhere(pageSB, where)
	primary := pageSB.OrderByAsc
	if opts.SortDesc {
		primary = pageSB.OrderByDesc
	}
	primary("t." + string(sortField)).OrderByAsc("t.id")
	paginate(pageSB, (page-1)*perPage, perPage)
	return countSB, pageSB
}

// GetAdmin returns a single tenant detail row with the same computed
// counts the listing surfaces. Runs one tx under the inventario_admin
// (BYPASSRLS) role with COUNT subqueries instead of materialising the
// full user / group row sets — keeps the detail endpoint O(constant)
// regardless of tenant size.
func (r *TenantRegistry) GetAdmin(ctx context.Context, tenantID string) (*registry.AdminTenantListItem, error) {
	if tenantID == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "TenantID"))
	}

	tenantsTable := r.tableNames.Tenants()
	usersTable := r.tableNames.Users()
	groupsTable := r.tableNames.LocationGroups()

	var (
		tenant     models.Tenant
		userCount  int
		groupCount int
		found      bool
	)
	err := store.DoAsAdmin(ctx, r.dbx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`
			SELECT %s,
				(SELECT COUNT(*) FROM %s AS u WHERE u.tenant_id = t.id) AS _user_count,
				(SELECT COUNT(*) FROM %s AS g WHERE g.tenant_id = t.id) AS _group_count
			FROM %s AS t
			WHERE t.id = $1`,
			store.AliasedColumns[models.Tenant]("t"),
			usersTable, groupsTable, tenantsTable,
		)
		var row struct {
			models.Tenant
			UserCount  int `db:"_user_count"`
			GroupCount int `db:"_group_count"`
		}
		scanErr := tx.QueryRowxContext(ctx, query, tenantID).StructScan(&row)
		if scanErr != nil {
			if errors.Is(scanErr, sql.ErrNoRows) {
				return nil
			}
			return errxtrace.Wrap("failed to load admin tenant detail", scanErr)
		}
		tenant = row.Tenant
		userCount = row.UserCount
		groupCount = row.GroupCount
		found = true
		return nil
	})
	if err != nil {
		return nil, err
	}
	if !found {
		return nil, errxtrace.Classify(registry.ErrNotFound, errx.Attrs(
			"entity_type", "Tenant",
			"entity_id", tenantID,
		))
	}
	return &registry.AdminTenantListItem{
		Tenant:     &tenant,
		UserCount:  userCount,
		GroupCount: groupCount,
	}, nil
}

// GetByDomain returns a tenant by its domain
func (r *TenantRegistry) GetByDomain(ctx context.Context, domain string) (*models.Tenant, error) {
	if domain == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Domain"))
	}

	var tenant models.Tenant
	reg := r.newSQLRegistry()

	err := reg.ScanOneByField(ctx, store.Pair("domain", domain), &tenant)
	if err != nil {
		if errors.Is(err, store.ErrNotFound) {
			return nil, errxtrace.Classify(registry.ErrNotFound, errx.Attrs(
				"entity_type", "Tenant",
				"domain", domain,
			))
		}
		return nil, errxtrace.Wrap("failed to get tenant by domain", err)
	}

	return &tenant, nil
}
