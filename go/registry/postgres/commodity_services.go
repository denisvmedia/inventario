package postgres

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"time"

	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/go-extras/go-kit/must"
	sqlb "github.com/huandu/go-sqlbuilder"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres/store"
)

// CommodityServiceRegistryFactory creates CommodityServiceRegistry instances with proper context.
type CommodityServiceRegistryFactory struct {
	dbx        *sqlx.DB
	tableNames store.TableNames
}

// CommodityServiceRegistry is the postgres-backed group-scoped registry of services.
type CommodityServiceRegistry struct {
	dbx             *sqlx.DB
	tableNames      store.TableNames
	tenantID        string
	groupID         string
	createdByUserID string
	service         bool
}

var (
	_ registry.CommodityServiceRegistry        = (*CommodityServiceRegistry)(nil)
	_ registry.CommodityServiceRegistryFactory = (*CommodityServiceRegistryFactory)(nil)
)

func NewCommodityServiceRegistry(dbx *sqlx.DB) *CommodityServiceRegistryFactory {
	return NewCommodityServiceRegistryWithTableNames(dbx, store.DefaultTableNames)
}

func NewCommodityServiceRegistryWithTableNames(dbx *sqlx.DB, tableNames store.TableNames) *CommodityServiceRegistryFactory {
	return &CommodityServiceRegistryFactory{dbx: dbx, tableNames: tableNames}
}

func (f *CommodityServiceRegistryFactory) MustCreateUserRegistry(ctx context.Context) registry.CommodityServiceRegistry {
	return must.Must(f.CreateUserRegistry(ctx))
}

func (f *CommodityServiceRegistryFactory) CreateUserRegistry(ctx context.Context) (registry.CommodityServiceRegistry, error) {
	user, err := appctx.RequireUserFromContext(ctx)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get user from context", err)
	}
	return &CommodityServiceRegistry{
		dbx:             f.dbx,
		tableNames:      f.tableNames,
		tenantID:        user.TenantID,
		groupID:         appctx.GroupIDFromContext(ctx),
		createdByUserID: user.ID,
		service:         false,
	}, nil
}

func (f *CommodityServiceRegistryFactory) CreateServiceRegistry() registry.CommodityServiceRegistry {
	return &CommodityServiceRegistry{
		dbx:        f.dbx,
		tableNames: f.tableNames,
		service:    true,
	}
}

func (r *CommodityServiceRegistry) newSQLRegistry() *store.RLSGroupRepository[models.CommodityService, *models.CommodityService] {
	if r.service {
		return store.NewGroupServiceSQLRegistry[models.CommodityService](r.dbx, r.tableNames.CommodityServices())
	}
	return store.NewGroupAwareSQLRegistry[models.CommodityService](r.dbx, r.tenantID, r.groupID, r.createdByUserID, r.tableNames.CommodityServices())
}

func (r *CommodityServiceRegistry) Get(ctx context.Context, id string) (*models.CommodityService, error) {
	var svc models.CommodityService
	if err := r.newSQLRegistry().ScanOneByField(ctx, store.Pair("id", id), &svc); err != nil {
		return nil, errxtrace.Wrap("failed to get commodity service", err)
	}
	return &svc, nil
}

// List returns the group's rows of live items; the rows of trashed items are
// left out.
func (r *CommodityServiceRegistry) List(ctx context.Context) ([]*models.CommodityService, error) {
	var out []*models.CommodityService
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		table := string(r.tableNames.CommodityServices())
		query := fmt.Sprintf(`SELECT %s FROM %s WHERE %s`, store.Columns[models.CommodityService](), table,
			liveCommodityOf(string(r.tableNames.Commodities()), table, "commodity_id"))
		var err error
		out, err = scanAll[models.CommodityService](ctx, tx, query)
		return err
	})
	if err != nil {
		return nil, errxtrace.Wrap("failed to list commodity services", err)
	}
	return out, nil
}

// Count counts the group's rows of live items.
func (r *CommodityServiceRegistry) Count(ctx context.Context) (int, error) {
	var cnt int
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		table := string(r.tableNames.CommodityServices())
		query := fmt.Sprintf(`SELECT COUNT(*) FROM %s WHERE %s`, table,
			liveCommodityOf(string(r.tableNames.Commodities()), table, "commodity_id"))
		var err error
		cnt, err = countRows(ctx, tx, query)
		return err
	})
	if err != nil {
		return 0, errxtrace.Wrap("failed to count commodity services", err)
	}
	return cnt, nil
}

func (r *CommodityServiceRegistry) Create(ctx context.Context, svc models.CommodityService) (*models.CommodityService, error) {
	now := time.Now()
	svc.CreatedAt = now
	svc.UpdatedAt = now
	created, err := r.newSQLRegistry().Create(ctx, svc, lockParentCommodity(r.tableNames.Commodities(), svc.CommodityID))
	if err != nil {
		return nil, errxtrace.Wrap("failed to create commodity service", err)
	}
	return &created, nil
}

func (r *CommodityServiceRegistry) Update(ctx context.Context, svc models.CommodityService) (*models.CommodityService, error) {
	svc.UpdatedAt = time.Now()
	if err := r.newSQLRegistry().Update(ctx, &svc, nil); err != nil {
		return nil, errxtrace.Wrap("failed to update commodity service", err)
	}
	return &svc, nil
}

func (r *CommodityServiceRegistry) Delete(ctx context.Context, id string) error {
	return r.newSQLRegistry().Delete(ctx, id, nil)
}

func (r *CommodityServiceRegistry) ListByCommodity(ctx context.Context, commodityID string) ([]*models.CommodityService, error) {
	var services []*models.CommodityService
	reg := r.newSQLRegistry()
	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(
			`SELECT %s FROM %s WHERE commodity_id = $1 ORDER BY sent_at DESC, created_at DESC`,
			store.Columns[models.CommodityService](),
			r.tableNames.CommodityServices())
		rows, err := tx.QueryxContext(ctx, query, commodityID)
		if err != nil {
			return errxtrace.Wrap("failed to query commodity services", err)
		}
		defer rows.Close()
		for rows.Next() {
			var svc models.CommodityService
			if err := rows.StructScan(&svc); err != nil {
				return errxtrace.Wrap("failed to scan commodity service", err)
			}
			s := svc
			services = append(services, &s)
		}
		return rows.Err()
	})
	if err != nil {
		return nil, errxtrace.Wrap("failed to list commodity services for commodity", err)
	}
	return services, nil
}

// GetOpenForCommodity returns the (at most one) open service row for a
// commodity or registry.ErrNotFound if none exists. ORDER BY sent_at DESC
// + LIMIT 1 makes this safe against the rare "two open rows somehow" case.
func (r *CommodityServiceRegistry) GetOpenForCommodity(ctx context.Context, commodityID string) (*models.CommodityService, error) {
	var svc models.CommodityService
	reg := r.newSQLRegistry()
	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(
			`SELECT %s FROM %s WHERE commodity_id = $1 AND returned_at IS NULL ORDER BY sent_at DESC LIMIT 1`,
			store.Columns[models.CommodityService](),
			r.tableNames.CommodityServices())
		err := tx.GetContext(ctx, &svc, query, commodityID)
		if errors.Is(err, sql.ErrNoRows) {
			return registry.ErrNotFound
		}
		if err != nil {
			return errxtrace.Wrap("failed to query open service", err)
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	return &svc, nil
}

func (r *CommodityServiceRegistry) ListPaginated(ctx context.Context, offset, limit int, opts registry.ServiceListOptions) ([]*models.CommodityService, int, error) {
	state := opts.State
	if state == "" {
		state = registry.ServiceStateAll
	}
	now := opts.Now
	if now.IsZero() {
		now = time.Now()
	}

	where := serviceStateWhere(state, now)

	var services []*models.CommodityService
	var total int

	reg := r.newSQLRegistry()
	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		table := string(r.tableNames.CommodityServices())
		live := liveCommodityOf(string(r.tableNames.Commodities()), table, "commodity_id")
		countSB := newSelect().Select("COUNT(*)").From(table)
		countQuery, countArgs := addWhere(countSB, where).Where(live).Build()
		if err := tx.QueryRowContext(ctx, countQuery, countArgs...).Scan(&total); err != nil {
			return errxtrace.Wrap("failed to count commodity services", err)
		}

		dataSB := newSelect().Select(store.Columns[models.CommodityService]()).From(table)
		addWhere(dataSB, where).Where(live).OrderByDesc("sent_at").OrderByDesc("created_at")
		dataQuery, dataArgs := paginate(dataSB, offset, limit).Build()
		rows, err := tx.QueryxContext(ctx, dataQuery, dataArgs...)
		if err != nil {
			return errxtrace.Wrap("failed to query commodity services", err)
		}
		defer rows.Close()
		for rows.Next() {
			var svc models.CommodityService
			if err := rows.StructScan(&svc); err != nil {
				return errxtrace.Wrap("failed to scan commodity service", err)
			}
			s := svc
			services = append(services, &s)
		}
		return rows.Err()
	})
	if err != nil {
		return nil, 0, errxtrace.Wrap("failed to list paginated commodity services", err)
	}
	return services, total, nil
}

// serviceStateWhere is the WHERE clause the service page and its count share,
// nil for ServiceStateAll. Overdue compares expected_return_at against now as
// a calendar date, the format the column stores.
func serviceStateWhere(state registry.ServiceState, now time.Time) *sqlb.WhereClause {
	cond := sqlb.NewCond()
	var exprs []string
	switch state {
	case registry.ServiceStateOpen:
		exprs = append(exprs, "returned_at IS NULL")
	case registry.ServiceStateOverdue:
		exprs = append(exprs,
			"returned_at IS NULL",
			"expected_return_at IS NOT NULL",
			cond.LessThan("expected_return_at", now.UTC().Format(time.DateOnly)),
		)
	case registry.ServiceStateCompleted:
		exprs = append(exprs, "returned_at IS NOT NULL")
	case registry.ServiceStateAll:
		// no filter
	}
	return andWhere(cond, exprs...)
}

func (r *CommodityServiceRegistry) CountOpenByCommodity(ctx context.Context, commodityIDs []string) (map[string]int, error) {
	out := make(map[string]int, len(commodityIDs))
	for _, id := range commodityIDs {
		out[id] = 0
	}
	if len(commodityIDs) == 0 {
		return out, nil
	}

	reg := r.newSQLRegistry()
	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(
			`SELECT commodity_id, COUNT(*)::int
			 FROM %s
			 WHERE commodity_id = ANY($1) AND returned_at IS NULL
			 GROUP BY commodity_id`,
			r.tableNames.CommodityServices())
		rows, err := tx.QueryxContext(ctx, query, commodityIDs)
		if err != nil {
			return errxtrace.Wrap("failed to query open service counts", err)
		}
		defer rows.Close()
		for rows.Next() {
			var commodityID string
			var cnt int
			if err := rows.Scan(&commodityID, &cnt); err != nil {
				return errxtrace.Wrap("failed to scan open service count", err)
			}
			out[commodityID] = cnt
		}
		return rows.Err()
	})
	if err != nil {
		return nil, errxtrace.Wrap("failed to count open services by commodity", err)
	}
	return out, nil
}
