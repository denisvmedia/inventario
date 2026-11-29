package postgres

import (
	"context"
	"fmt"
	"strings"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/go-extras/go-kit/must"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres/store"
)

// LocationRegistryFactory creates LocationRegistry instances with proper context
type LocationRegistryFactory struct {
	dbx        *sqlx.DB
	tableNames store.TableNames
}

// LocationRegistry is a context-aware registry that can only be created through the factory
type LocationRegistry struct {
	dbx             *sqlx.DB
	tableNames      store.TableNames
	tenantID        string
	groupID         string
	createdByUserID string
	service         bool
}

var _ registry.LocationRegistry = (*LocationRegistry)(nil)
var _ registry.LocationRegistryFactory = (*LocationRegistryFactory)(nil)

func NewLocationRegistry(dbx *sqlx.DB) *LocationRegistryFactory {
	return NewLocationRegistryWithTableNames(dbx, store.DefaultTableNames)
}

func NewLocationRegistryWithTableNames(dbx *sqlx.DB, tableNames store.TableNames) *LocationRegistryFactory {
	return &LocationRegistryFactory{
		dbx:        dbx,
		tableNames: tableNames,
	}
}

// Factory methods implementing registry.LocationRegistryFactory

func (f *LocationRegistryFactory) MustCreateUserRegistry(ctx context.Context) registry.LocationRegistry {
	return must.Must(f.CreateUserRegistry(ctx))
}

func (f *LocationRegistryFactory) CreateUserRegistry(ctx context.Context) (registry.LocationRegistry, error) {
	user, err := appctx.RequireUserFromContext(ctx)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get user ID from context", err)
	}

	return &LocationRegistry{
		dbx:             f.dbx,
		tableNames:      f.tableNames,
		tenantID:        user.TenantID,
		groupID:         appctx.GroupIDFromContext(ctx),
		createdByUserID: user.ID,
		service:         false,
	}, nil
}

func (f *LocationRegistryFactory) CreateServiceRegistry() registry.LocationRegistry {
	return &LocationRegistry{
		dbx:        f.dbx,
		tableNames: f.tableNames,
		service:    true,
	}
}

func (r *LocationRegistry) Get(ctx context.Context, id string) (*models.Location, error) {
	return r.get(ctx, id)
}

func (r *LocationRegistry) List(ctx context.Context) ([]*models.Location, error) {
	var locations []*models.Location

	reg := r.newSQLRegistry()

	// Query the database for all locations (atomic operation)
	for location, err := range reg.Scan(ctx) {
		if err != nil {
			return nil, errxtrace.Wrap("failed to list locations", err)
		}
		locations = append(locations, &location)
	}

	return locations, nil
}

func (r *LocationRegistry) Count(ctx context.Context) (int, error) {
	reg := r.newSQLRegistry()

	cnt, err := reg.Count(ctx)
	if err != nil {
		return 0, errxtrace.Wrap("failed to count locations", err)
	}

	return cnt, nil
}

// ListPaginated returns a paginated list of locations along with the total count.
func (r *LocationRegistry) ListPaginated(ctx context.Context, offset, limit int) ([]*models.Location, int, error) {
	// Normalize pagination parameters to prevent negative SQL OFFSET/LIMIT errors.
	if offset < 0 {
		offset = 0
	}
	if limit < 0 {
		limit = 0
	}

	var locations []*models.Location
	var total int

	reg := r.newSQLRegistry()
	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		dataQuery := fmt.Sprintf(`
			SELECT %s, %s FROM %s
			ORDER BY name, id
			LIMIT $1 OFFSET $2`, store.Columns[models.Location](), totalCountColumn, r.tableNames.Locations())

		rows, err := tx.QueryxContext(ctx, dataQuery, limit, offset)
		if err != nil {
			return errxtrace.Wrap("failed to list paginated locations", err)
		}
		defer rows.Close()

		total = totalUnknown
		for rows.Next() {
			var row locationPage
			if err := rows.StructScan(&row); err != nil {
				return errxtrace.Wrap("failed to scan location", err)
			}
			locations = append(locations, &row.Location)
			total = row.TotalCount
		}
		if err := rows.Err(); err != nil {
			return err
		}

		if total == totalUnknown {
			countQuery := fmt.Sprintf(`SELECT COUNT(*) FROM %s`, r.tableNames.Locations())
			total, err = countRows(ctx, tx, countQuery)
			if err != nil {
				return errxtrace.Wrap("failed to count locations", err)
			}
		}

		return nil
	})
	if err != nil {
		return nil, 0, errxtrace.Wrap("failed to list paginated locations", err)
	}

	return locations, total, nil
}

func (r *LocationRegistry) Create(ctx context.Context, location models.Location) (*models.Location, error) {
	if location.Name == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Name"))
	}

	// ID, TenantID, and UserID are now set automatically by RLSRepository.Create

	reg := r.newSQLRegistry()

	createdLocation, err := reg.Create(ctx, location, nil)
	if err != nil {
		return nil, errxtrace.Wrap("failed to create location", err)
	}

	return &createdLocation, nil
}

func (r *LocationRegistry) Update(ctx context.Context, location models.Location) (*models.Location, error) {
	if location.Name == "" {
		return nil, errxtrace.Classify(registry.ErrFieldRequired, errx.Attrs("field_name", "Name"))
	}

	reg := r.newSQLRegistry()

	err := reg.Update(ctx, &location, nil)
	if err != nil {
		return nil, errxtrace.Wrap("failed to update location", err)
	}

	return &location, nil
}

// Delete removes ONLY the location row (after the in-tx empty-check below
// rejects a location that still holds areas with ErrCannotDelete). The files
// LINKED to the location (file_links with entity_type 'location') are NOT
// cascaded — the link is polymorphic, there is no FK — and their physical
// blobs are not touched here.
//
// INVARIANT (#2119, mirroring the #2121 commodity note): user-initiated
// location deletes MUST go through services.EntityService (DeleteLocation /
// DeleteLocationRecursive / UnlinkAndDeleteLocation), which drop this row and
// then remove each linked file (row + best-effort blob) via
// FileService.DetachEntityFiles. Calling this bare row delete directly leaves
// every location-linked file row and blob orphaned. The only legitimate direct
// callers are tests; the group/tenant purgers never call this method — they
// bypass it entirely with raw `DELETE FROM <table>` sweeps that also wipe the
// (tenant, group)'s files table.
func (r *LocationRegistry) Delete(ctx context.Context, id string) error {
	reg := r.newSQLRegistry()
	err := reg.Delete(ctx, id, func(ctx context.Context, tx *sqlx.Tx) error {
		// Check if the location has areas
		areas, err := r.getAreas(ctx, tx, id)
		if err != nil {
			return err
		}
		if len(areas) > 0 {
			return errxtrace.Wrap("location has areas", registry.ErrCannotDelete)
		}
		return nil
	})

	return err
}

func (r *LocationRegistry) GetAreas(ctx context.Context, locationID string) ([]string, error) {
	var areas []string

	reg := r.newSQLRegistry()
	err := reg.DoWithEntityID(ctx, locationID, func(ctx context.Context, tx *sqlx.Tx, _ models.Location) error {
		var err error
		areas, err = r.getAreas(ctx, tx, locationID)
		return err
	})
	if err != nil {
		return nil, errxtrace.Wrap("failed to list areas", err)
	}

	return areas, nil
}

func (r *LocationRegistry) newSQLRegistry() *store.RLSGroupRepository[models.Location, *models.Location] {
	if r.service {
		return store.NewGroupServiceSQLRegistry[models.Location](r.dbx, r.tableNames.Locations())
	}
	return store.NewGroupAwareSQLRegistry[models.Location](r.dbx, r.tenantID, r.groupID, r.createdByUserID, r.tableNames.Locations())
}

func (r *LocationRegistry) get(ctx context.Context, id string) (*models.Location, error) {
	var location models.Location
	reg := r.newSQLRegistry()

	err := reg.ScanOneByField(ctx, store.Pair("id", id), &location)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get location", err)
	}

	return &location, nil
}

func (r *LocationRegistry) getAreas(ctx context.Context, tx *sqlx.Tx, locationID string) ([]string, error) {
	var areas []string

	areaReg := store.NewTxRegistry[models.Area](tx, r.tableNames.Areas())
	for area, err := range areaReg.ScanByField(ctx, store.Pair("location_id", locationID)) {
		if err != nil {
			return nil, errxtrace.Wrap("failed to list areas", err)
		}
		areas = append(areas, area.GetID())
	}

	return areas, nil
}

// GetAreaCount returns the number of areas in a location
func (r *LocationRegistry) GetAreaCount(ctx context.Context, locationID string) (int, error) {
	areas, err := r.GetAreas(ctx, locationID)
	if err != nil {
		return 0, err
	}
	return len(areas), nil
}

// GetTotalCommodityCount returns the total number of commodities across all areas in a location
func (r *LocationRegistry) GetTotalCommodityCount(ctx context.Context, locationID string) (int, error) {
	var totalCount int

	reg := r.newSQLRegistry()
	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		sql := fmt.Sprintf(`
			SELECT COUNT(c.id)
			FROM %s c
			JOIN %s a ON c.area_id = a.id
			WHERE a.location_id = $1
			AND c.draft = false
			AND c.deleted_at IS NULL
		`, r.tableNames.Commodities(), r.tableNames.Areas())

		err := tx.GetContext(ctx, &totalCount, sql, locationID)
		if err != nil {
			return errxtrace.Wrap("failed to count commodities in location", err)
		}
		return nil
	})
	if err != nil {
		return 0, errxtrace.Wrap("failed to count commodities", err)
	}

	return totalCount, nil
}

// SearchByName searches locations by name using PostgreSQL text search
func (r *LocationRegistry) SearchByName(ctx context.Context, query string) ([]*models.Location, error) {
	var locations []*models.Location

	reg := r.newSQLRegistry()
	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query = strings.ToLower(query)
		sql := fmt.Sprintf(`
			SELECT %s FROM %s
			WHERE LOWER(name) LIKE $1
			ORDER BY name
		`, store.Columns[models.Location](), r.tableNames.Locations())
		err := tx.SelectContext(ctx, &locations, sql, "%"+query+"%")
		if err != nil {
			return errxtrace.Wrap("failed to search locations by name", err)
		}
		return nil
	})
	if err != nil {
		return nil, errxtrace.Wrap("failed to search locations", err)
	}

	return locations, nil
}

// locationPage carries the window function's total alongside the row. Go has
// no way to embed a type parameter, so each paginated registry needs its own.
type locationPage struct {
	models.Location
	TotalCount int `db:"total_count"`
}
