package postgres

import (
	"context"

	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/go-extras/go-kit/must"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres/store"
)

// RestoreStepRegistryFactory creates RestoreStepRegistry instances with proper context
type RestoreStepRegistryFactory struct {
	dbx        *sqlx.DB
	tableNames store.TableNames
}

// RestoreStepRegistry is a context-aware registry that can only be created through the factory
type RestoreStepRegistry struct {
	dbx             *sqlx.DB
	tableNames      store.TableNames
	tenantID        string
	groupID         string
	createdByUserID string
	service         bool
}

var _ registry.RestoreStepRegistry = (*RestoreStepRegistry)(nil)
var _ registry.RestoreStepRegistryFactory = (*RestoreStepRegistryFactory)(nil)

func NewRestoreStepRegistry(dbx *sqlx.DB) *RestoreStepRegistryFactory {
	return NewRestoreStepRegistryWithTableNames(dbx, store.DefaultTableNames)
}

func NewRestoreStepRegistryWithTableNames(dbx *sqlx.DB, tableNames store.TableNames) *RestoreStepRegistryFactory {
	return &RestoreStepRegistryFactory{
		dbx:        dbx,
		tableNames: tableNames,
	}
}

// Factory methods implementing registry.RestoreStepRegistryFactory

func (f *RestoreStepRegistryFactory) MustCreateUserRegistry(ctx context.Context) registry.RestoreStepRegistry {
	return must.Must(f.CreateUserRegistry(ctx))
}

func (f *RestoreStepRegistryFactory) CreateUserRegistry(ctx context.Context) (registry.RestoreStepRegistry, error) {
	user, err := appctx.RequireUserFromContext(ctx)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get user ID from context", err)
	}

	return &RestoreStepRegistry{
		dbx:             f.dbx,
		tableNames:      f.tableNames,
		tenantID:        user.TenantID,
		groupID:         appctx.GroupIDFromContext(ctx),
		createdByUserID: user.ID,
		service:         false,
	}, nil
}

func (f *RestoreStepRegistryFactory) CreateServiceRegistry() registry.RestoreStepRegistry {
	return &RestoreStepRegistry{
		dbx:        f.dbx,
		tableNames: f.tableNames,
		service:    true,
	}
}

func (r *RestoreStepRegistry) Get(ctx context.Context, id string) (*models.RestoreStep, error) {
	return r.get(ctx, id)
}

func (r *RestoreStepRegistry) List(ctx context.Context) ([]*models.RestoreStep, error) {
	var steps []*models.RestoreStep

	reg := r.newSQLRegistry()

	// Query the database for all restore steps (atomic operation)
	for step, err := range reg.Scan(ctx) {
		if err != nil {
			return nil, errxtrace.Wrap("failed to list restore steps", err)
		}
		steps = append(steps, &step)
	}

	return steps, nil
}

func (r *RestoreStepRegistry) Count(ctx context.Context) (int, error) {
	reg := r.newSQLRegistry()

	cnt, err := reg.Count(ctx)
	if err != nil {
		return 0, errxtrace.Wrap("failed to count restore steps", err)
	}

	return cnt, nil
}

func (r *RestoreStepRegistry) Create(ctx context.Context, step models.RestoreStep) (*models.RestoreStep, error) {
	if err := step.ValidateWithContext(ctx); err != nil {
		return nil, errxtrace.Wrap("validation failed", err)
	}

	// Set timestamps
	step.CreatedDate = models.PNow()
	step.UpdatedDate = models.PNow()

	// ID, TenantID, and UserID are now set automatically by RLSRepository.Create

	reg := r.newSQLRegistry()

	createdStep, err := reg.Create(ctx, step, nil)
	if err != nil {
		return nil, errxtrace.Wrap("failed to create restore step", err)
	}

	return &createdStep, nil
}

func (r *RestoreStepRegistry) Update(ctx context.Context, step models.RestoreStep) (*models.RestoreStep, error) {
	if err := step.ValidateWithContext(ctx); err != nil {
		return nil, errxtrace.Wrap("validation failed", err)
	}

	// Update timestamp
	step.UpdatedDate = models.PNow()

	reg := r.newSQLRegistry()

	err := reg.Update(ctx, &step, nil)
	if err != nil {
		return nil, errxtrace.Wrap("failed to update restore step", err)
	}

	return &step, nil
}

func (r *RestoreStepRegistry) Delete(ctx context.Context, id string) error {
	reg := r.newSQLRegistry()
	err := reg.Delete(ctx, id, nil)
	return err
}

func (r *RestoreStepRegistry) newSQLRegistry() *store.RLSGroupRepository[models.RestoreStep, *models.RestoreStep] {
	if r.service {
		return store.NewGroupServiceSQLRegistry[models.RestoreStep](r.dbx, r.tableNames.RestoreSteps())
	}
	return store.NewGroupAwareSQLRegistry[models.RestoreStep](r.dbx, r.tenantID, r.groupID, r.createdByUserID, r.tableNames.RestoreSteps())
}

func (r *RestoreStepRegistry) get(ctx context.Context, id string) (*models.RestoreStep, error) {
	var step models.RestoreStep
	reg := r.newSQLRegistry()

	err := reg.ScanOneByField(ctx, store.Pair("id", id), &step)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get restore step", err)
	}

	return &step, nil
}

func (r *RestoreStepRegistry) ListByRestoreOperation(ctx context.Context, restoreOperationID string) ([]*models.RestoreStep, error) {
	var steps []*models.RestoreStep

	reg := r.newSQLRegistry()
	for step, err := range reg.ScanByField(ctx, store.Pair("restore_operation_id", restoreOperationID)) {
		if err != nil {
			return nil, errxtrace.Wrap("failed to list restore steps by operation", err)
		}
		steps = append(steps, &step)
	}

	return steps, nil
}

// ListByRestoreOperations groups the steps of several operations in one
// query. Calling ListByRestoreOperation per operation while iterating those
// operations nests a transaction inside an open cursor, which holds two
// connections for the whole walk (#2469).
func (r *RestoreStepRegistry) ListByRestoreOperations(ctx context.Context, operationIDs []string) (map[string][]models.RestoreStep, error) {
	byOperation := make(map[string][]models.RestoreStep, len(operationIDs))

	reg := r.newSQLRegistry()
	for step, err := range reg.ScanByFieldIn(ctx, "restore_operation_id", operationIDs) {
		if err != nil {
			return nil, errxtrace.Wrap("failed to list restore steps by operations", err)
		}
		byOperation[step.RestoreOperationID] = append(byOperation[step.RestoreOperationID], step)
	}

	return byOperation, nil
}

func (r *RestoreStepRegistry) DeleteByRestoreOperation(ctx context.Context, restoreOperationID string) error {
	reg := r.newSQLRegistry()
	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		txReg := store.NewTxRegistry[models.RestoreStep](tx, r.tableNames.RestoreSteps())
		err := txReg.DeleteByField(ctx, store.Pair("restore_operation_id", restoreOperationID))
		if err != nil {
			return errxtrace.Wrap("failed to delete restore steps by operation", err)
		}
		return nil
	})
	return err
}
