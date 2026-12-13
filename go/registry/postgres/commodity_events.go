package postgres

import (
	"context"
	"database/sql"
	"errors"
	"fmt"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/go-extras/go-kit/must"
	sqlb "github.com/huandu/go-sqlbuilder"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres/store"
)

// CommodityEventRegistryFactory creates CommodityEventRegistry instances with proper context.
type CommodityEventRegistryFactory struct {
	dbx        *sqlx.DB
	tableNames store.TableNames
}

// CommodityEventRegistry is the postgres-backed audit log for commodity state changes.
type CommodityEventRegistry struct {
	dbx             *sqlx.DB
	tableNames      store.TableNames
	tenantID        string
	groupID         string
	createdByUserID string
	service         bool
}

var (
	_ registry.CommodityEventRegistry        = (*CommodityEventRegistry)(nil)
	_ registry.CommodityEventRegistryFactory = (*CommodityEventRegistryFactory)(nil)
)

func NewCommodityEventRegistry(dbx *sqlx.DB) *CommodityEventRegistryFactory {
	return NewCommodityEventRegistryWithTableNames(dbx, store.DefaultTableNames)
}

func NewCommodityEventRegistryWithTableNames(dbx *sqlx.DB, tableNames store.TableNames) *CommodityEventRegistryFactory {
	return &CommodityEventRegistryFactory{dbx: dbx, tableNames: tableNames}
}

func (f *CommodityEventRegistryFactory) MustCreateUserRegistry(ctx context.Context) registry.CommodityEventRegistry {
	return must.Must(f.CreateUserRegistry(ctx))
}

func (f *CommodityEventRegistryFactory) CreateUserRegistry(ctx context.Context) (registry.CommodityEventRegistry, error) {
	user, err := appctx.RequireUserFromContext(ctx)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get user from context", err)
	}
	return &CommodityEventRegistry{
		dbx:             f.dbx,
		tableNames:      f.tableNames,
		tenantID:        user.TenantID,
		groupID:         appctx.GroupIDFromContext(ctx),
		createdByUserID: user.ID,
		service:         false,
	}, nil
}

func (f *CommodityEventRegistryFactory) CreateServiceRegistry() registry.CommodityEventRegistry {
	return &CommodityEventRegistry{
		dbx:        f.dbx,
		tableNames: f.tableNames,
		service:    true,
	}
}

func (r *CommodityEventRegistry) newSQLRegistry() *store.RLSGroupRepository[models.CommodityEvent, *models.CommodityEvent] {
	if r.service {
		return store.NewGroupServiceSQLRegistry[models.CommodityEvent](r.dbx, r.tableNames.CommodityEvents())
	}
	return store.NewGroupAwareSQLRegistry[models.CommodityEvent](r.dbx, r.tenantID, r.groupID, r.createdByUserID, r.tableNames.CommodityEvents())
}

func (r *CommodityEventRegistry) Get(ctx context.Context, id string) (*models.CommodityEvent, error) {
	var event models.CommodityEvent
	err := r.newSQLRegistry().ScanOneByField(ctx, store.Pair("id", id), &event)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get commodity event", err)
	}
	return &event, nil
}

func (r *CommodityEventRegistry) Create(ctx context.Context, event models.CommodityEvent) (*models.CommodityEvent, error) {
	created, err := r.newSQLRegistry().CreateWithPrepare(ctx, event, r.stampFromParent(event.CommodityID))
	if err != nil {
		return nil, errxtrace.Wrap("failed to create commodity event", err)
	}
	return &created, nil
}

// List returns every event in the current group, newest first. Mostly used
// by tests / future cross-commodity feeds; the FE always reads through
// ListByCommodity.
func (r *CommodityEventRegistry) List(ctx context.Context) ([]*models.CommodityEvent, error) {
	var events []*models.CommodityEvent
	reg := r.newSQLRegistry()
	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		// id DESC tiebreaker matches ListByCommodity + the memory
		// backend, so callers reading from either path see identical
		// pagination boundaries when occurred_at ties.
		query := fmt.Sprintf("SELECT %s FROM %s ORDER BY occurred_at DESC, id DESC", store.Columns[models.CommodityEvent](), r.tableNames.CommodityEvents())
		rows, err := tx.QueryxContext(ctx, query)
		if err != nil {
			return errxtrace.Wrap("failed to list commodity events", err)
		}
		defer rows.Close()
		for rows.Next() {
			var ev models.CommodityEvent
			if err := rows.StructScan(&ev); err != nil {
				return errxtrace.Wrap("failed to scan commodity event", err)
			}
			events = append(events, &ev)
		}
		return rows.Err()
	})
	if err != nil {
		return nil, errxtrace.Wrap("failed to list commodity events", err)
	}
	return events, nil
}

func (r *CommodityEventRegistry) Count(ctx context.Context) (int, error) {
	cnt, err := r.newSQLRegistry().Count(ctx)
	if err != nil {
		return 0, errxtrace.Wrap("failed to count commodity events", err)
	}
	return cnt, nil
}

// Update is implemented for interface conformance only — events are
// append-only, so callers should never go through this. Returns the input
// untouched without writing to the DB.
func (r *CommodityEventRegistry) Update(_ context.Context, event models.CommodityEvent) (*models.CommodityEvent, error) {
	return &event, nil
}

func (r *CommodityEventRegistry) Delete(ctx context.Context, id string) error {
	return r.newSQLRegistry().Delete(ctx, id, nil)
}

// ListByCommodity backs GET /commodities/{id}/events. Newest-first; the
// composite (group_id, commodity_id, occurred_at) index narrows to the
// per-commodity slice and pre-sorts by occurred_at, so the planner only
// has to break ties on `id` (a small in-memory sort over rows already in
// the right macro order). Pagination is offset/limit; total is the
// filtered post-Kinds count so the FE can render an accurate paginator.
func (r *CommodityEventRegistry) ListByCommodity(ctx context.Context, commodityID string, offset, limit int, opts registry.CommodityEventListOptions) ([]*models.CommodityEvent, int, error) {
	var events []*models.CommodityEvent
	var total int

	where := commodityEventWhere(commodityID, opts)

	reg := r.newSQLRegistry()
	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		countSB := newSelect().Select("COUNT(*)").From(string(r.tableNames.CommodityEvents()))
		countQuery, countArgs := addWhere(countSB, where).Build()
		if err := tx.QueryRowContext(ctx, countQuery, countArgs...).Scan(&total); err != nil {
			return errxtrace.Wrap("failed to count commodity events", err)
		}

		dataSB := newSelect().Select(store.Columns[models.CommodityEvent]()).From(string(r.tableNames.CommodityEvents()))
		addWhere(dataSB, where).OrderByDesc("occurred_at").OrderByDesc("id")
		dataQuery, dataArgs := paginate(dataSB, offset, limit).Build()

		rows, err := tx.QueryxContext(ctx, dataQuery, dataArgs...)
		if err != nil {
			return errxtrace.Wrap("failed to list commodity events", err)
		}
		defer rows.Close()
		for rows.Next() {
			var ev models.CommodityEvent
			if err := rows.StructScan(&ev); err != nil {
				return errxtrace.Wrap("failed to scan commodity event", err)
			}
			events = append(events, &ev)
		}
		return rows.Err()
	})
	if err != nil {
		return nil, 0, errxtrace.Wrap("failed to list commodity events by commodity", err)
	}

	return events, total, nil
}

// commodityEventWhere is the WHERE clause the event page and its count share:
// one commodity's events, narrowed to opts.Kinds when it is set.
func commodityEventWhere(commodityID string, opts registry.CommodityEventListOptions) *sqlb.WhereClause {
	cond := sqlb.NewCond()
	exprs := []string{cond.Equal("commodity_id", commodityID)}
	if len(opts.Kinds) > 0 {
		exprs = append(exprs, cond.In("kind", anyStrings(opts.Kinds)...))
	}
	return andWhere(cond, exprs...)
}

// stampFromParent locks the event's item (see lockParentCommodity) and gives
// the event the item's tenant and group. Under the app role the item is
// visible only in the registry's group, so nothing changes; a service-mode
// writer, such as the reminder worker, gets the group the item is in now,
// even when it moved since the worker read it.
func (r *CommodityEventRegistry) stampFromParent(commodityID string) func(context.Context, *sqlx.Tx, *models.CommodityEvent) error {
	return func(ctx context.Context, tx *sqlx.Tx, event *models.CommodityEvent) error {
		var parent struct {
			TenantID string `db:"tenant_id"`
			GroupID  string `db:"group_id"`
		}
		err := tx.GetContext(ctx, &parent, fmt.Sprintf(
			`SELECT tenant_id, group_id FROM %s WHERE id = $1 FOR SHARE`, r.tableNames.Commodities()), commodityID)
		if errors.Is(err, sql.ErrNoRows) {
			return errxtrace.Classify(registry.ErrNotFound, errx.Attrs("entity_type", "commodity", "entity_id", commodityID))
		}
		if err != nil {
			return errxtrace.Wrap("failed to lock item", err)
		}
		event.SetTenantID(parent.TenantID)
		event.SetGroupID(parent.GroupID)
		return nil
	}
}
