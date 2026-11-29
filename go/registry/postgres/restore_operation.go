package postgres

import (
	"context"
	"fmt"
	"time"

	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/go-extras/go-kit/must"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres/store"
)

// RestoreOperationRegistryFactory creates RestoreOperationRegistry instances with proper context
type RestoreOperationRegistryFactory struct {
	dbx                 *sqlx.DB
	tableNames          store.TableNames
	restoreStepRegistry *RestoreStepRegistryFactory
}

// RestoreOperationRegistry is a context-aware registry that can only be created through the factory
type RestoreOperationRegistry struct {
	dbx                 *sqlx.DB
	tableNames          store.TableNames
	tenantID            string
	groupID             string
	createdByUserID     string
	service             bool
	restoreStepRegistry registry.RestoreStepRegistry
}

var _ registry.RestoreOperationRegistry = (*RestoreOperationRegistry)(nil)
var _ registry.RestoreOperationRegistryFactory = (*RestoreOperationRegistryFactory)(nil)

func NewRestoreOperationRegistry(dbx *sqlx.DB, restoreStepRegistry *RestoreStepRegistryFactory) *RestoreOperationRegistryFactory {
	return NewRestoreOperationRegistryWithTableNames(dbx, store.DefaultTableNames, restoreStepRegistry)
}

func NewRestoreOperationRegistryWithTableNames(dbx *sqlx.DB, tableNames store.TableNames, restoreStepRegistry *RestoreStepRegistryFactory) *RestoreOperationRegistryFactory {
	return &RestoreOperationRegistryFactory{
		dbx:                 dbx,
		tableNames:          tableNames,
		restoreStepRegistry: restoreStepRegistry,
	}
}

// Factory methods implementing registry.RestoreOperationRegistryFactory

func (f *RestoreOperationRegistryFactory) MustCreateUserRegistry(ctx context.Context) registry.RestoreOperationRegistry {
	return must.Must(f.CreateUserRegistry(ctx))
}

func (f *RestoreOperationRegistryFactory) CreateUserRegistry(ctx context.Context) (registry.RestoreOperationRegistry, error) {
	user, err := appctx.RequireUserFromContext(ctx)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get user ID from context", err)
	}

	// Create user-aware restore step registry
	userAwareStepRegistry, err := f.restoreStepRegistry.CreateUserRegistry(ctx)
	if err != nil {
		return nil, errxtrace.Wrap("failed to set user context on restore step registry", err)
	}

	return &RestoreOperationRegistry{
		dbx:                 f.dbx,
		tableNames:          f.tableNames,
		restoreStepRegistry: userAwareStepRegistry,
		tenantID:            user.TenantID,
		groupID:             appctx.GroupIDFromContext(ctx),
		createdByUserID:     user.ID,
		service:             false,
	}, nil
}

func (f *RestoreOperationRegistryFactory) CreateServiceRegistry() registry.RestoreOperationRegistry {
	// Create service-aware restore step registry
	serviceStepRegistry := f.restoreStepRegistry.CreateServiceRegistry()

	return &RestoreOperationRegistry{
		dbx:                 f.dbx,
		tableNames:          f.tableNames,
		restoreStepRegistry: serviceStepRegistry,
		service:             true,
	}
}

func (r *RestoreOperationRegistry) Get(ctx context.Context, id string) (*models.RestoreOperation, error) {
	return r.get(ctx, id)
}

func (r *RestoreOperationRegistry) List(ctx context.Context) ([]*models.RestoreOperation, error) {
	var operations []*models.RestoreOperation

	reg := r.newSQLRegistry()

	// Drain the cursor before touching the steps. Loading them inside this
	// loop opens a second transaction per row while this one is still open,
	// so one List holds two connections for its whole duration (#2469).
	for operation, err := range reg.Scan(ctx) {
		if err != nil {
			return nil, errxtrace.Wrap("failed to list restore operations", err)
		}
		operations = append(operations, &operation)
	}

	if err := r.attachSteps(ctx, operations); err != nil {
		return nil, err
	}

	return operations, nil
}

// HasActive answers with one query that stops at the first match. The caller
// wants a single bit, and List would read every operation and its steps to
// produce it (#1314).
func (r *RestoreOperationRegistry) HasActive(ctx context.Context) (bool, error) {
	exists, err := r.newSQLRegistry().ExistsByFieldIn(ctx, "status", []string{
		string(models.RestoreStatusPending),
		string(models.RestoreStatusRunning),
	})
	if err != nil {
		return false, errxtrace.Wrap("failed to check for active restore operations", err)
	}
	return exists, nil
}

// ClaimPending flips an operation from pending to running, letting the
// database pick the winner when two workers race for the same row (#2472).
func (r *RestoreOperationRegistry) ClaimPending(ctx context.Context, id string, at time.Time) (bool, error) {
	var claimed bool
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`UPDATE %s SET status = $1, heartbeat_at = $2 WHERE id = $3 AND status = $4`,
			r.tableNames.RestoreOperations())
		res, err := tx.ExecContext(ctx, query, string(models.RestoreStatusRunning), at.UTC(), id,
			string(models.RestoreStatusPending))
		if err != nil {
			return err
		}
		n, err := res.RowsAffected()
		claimed = n == 1
		return err
	})
	if err != nil {
		return false, errxtrace.Wrap("failed to claim pending restore operation", err)
	}
	return claimed, nil
}

func (r *RestoreOperationRegistry) Heartbeat(ctx context.Context, id string, at time.Time) error {
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`UPDATE %s SET heartbeat_at = $1 WHERE id = $2 AND status = $3`, r.tableNames.RestoreOperations())
		_, err := tx.ExecContext(ctx, query, at.UTC(), id, string(models.RestoreStatusRunning))
		return err
	})
	if err != nil {
		return errxtrace.Wrap("failed to record restore heartbeat", err)
	}
	return nil
}

func (r *RestoreOperationRegistry) FailStalled(ctx context.Context, sweep registry.StalledJobSweep) (int, error) {
	var failed int64
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`UPDATE %s SET status = $1, error_message = $2, completed_date = $3, heartbeat_at = NULL
			WHERE status = $4 AND (heartbeat_at < $5 OR (heartbeat_at IS NULL AND created_date < $6))`,
			r.tableNames.RestoreOperations())
		res, err := tx.ExecContext(ctx, query, string(models.RestoreStatusFailed), sweep.ErrorMessage, sweep.Now.UTC(),
			string(models.RestoreStatusRunning), sweep.HeartbeatBefore.UTC(), sweep.CreatedBefore.UTC())
		if err != nil {
			return err
		}
		failed, err = res.RowsAffected()
		return err
	})
	if err != nil {
		return 0, errxtrace.Wrap("failed to fail stalled restore operations", err)
	}
	return int(failed), nil
}

func (r *RestoreOperationRegistry) Count(ctx context.Context) (int, error) {
	reg := r.newSQLRegistry()

	cnt, err := reg.Count(ctx)
	if err != nil {
		return 0, errxtrace.Wrap("failed to count restore operations", err)
	}

	return cnt, nil
}

func (r *RestoreOperationRegistry) Create(ctx context.Context, operation models.RestoreOperation) (*models.RestoreOperation, error) {
	if err := operation.ValidateWithContext(ctx); err != nil {
		return nil, errxtrace.Wrap("validation failed", err)
	}

	// Set timestamps
	operation.CreatedDate = models.PNow()

	// ID, TenantID, and UserID are now set automatically by RLSRepository.Create

	// Set default status if not set
	if operation.Status == "" {
		operation.Status = models.RestoreStatusPending
	}
	operation.SetTenantID(r.tenantID)
	operation.SetGroupID(r.groupID)
	operation.SetCreatedByUserID(r.createdByUserID)

	reg := r.newSQLRegistry()

	createdOperation, err := reg.Create(ctx, operation, nil)
	if err != nil {
		return nil, errxtrace.Wrap("failed to create restore operation", err)
	}

	return &createdOperation, nil
}

func (r *RestoreOperationRegistry) Update(ctx context.Context, operation models.RestoreOperation) (*models.RestoreOperation, error) {
	if err := operation.ValidateWithContext(ctx); err != nil {
		return nil, errxtrace.Wrap("validation failed", err)
	}

	reg := r.newSQLRegistry()

	err := reg.Update(ctx, &operation, nil)
	if err != nil {
		return nil, errxtrace.Wrap("failed to update restore operation", err)
	}

	return &operation, nil
}

func (r *RestoreOperationRegistry) Delete(ctx context.Context, id string) error {
	reg := r.newSQLRegistry()
	err := reg.Delete(ctx, id, func(ctx context.Context, tx *sqlx.Tx) error {
		// Delete associated steps first (due to foreign key constraint)
		if err := r.restoreStepRegistry.DeleteByRestoreOperation(ctx, id); err != nil {
			return errxtrace.Wrap("failed to delete restore steps", err)
		}
		return nil
	})
	return err
}

func (r *RestoreOperationRegistry) newSQLRegistry() *store.RLSGroupRepository[models.RestoreOperation, *models.RestoreOperation] {
	if r.service {
		return store.NewGroupServiceSQLRegistry[models.RestoreOperation](r.dbx, r.tableNames.RestoreOperations())
	}
	return store.NewGroupAwareSQLRegistry[models.RestoreOperation](r.dbx, r.tenantID, r.groupID, r.createdByUserID, r.tableNames.RestoreOperations())
}

func (r *RestoreOperationRegistry) get(ctx context.Context, id string) (*models.RestoreOperation, error) {
	var operation models.RestoreOperation
	reg := r.newSQLRegistry()

	err := reg.ScanOneByField(ctx, store.Pair("id", id), &operation)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get restore operation", err)
	}

	// Load associated steps
	err = r.loadSteps(ctx, &operation)
	if err != nil {
		return nil, errxtrace.Wrap("failed to load steps", err)
	}

	return &operation, nil
}

func (r *RestoreOperationRegistry) loadSteps(ctx context.Context, operation *models.RestoreOperation) error {
	// Load associated steps
	steps, err := r.restoreStepRegistry.ListByRestoreOperation(ctx, operation.ID)
	if err != nil {
		return errxtrace.Wrap("failed to load restore steps", err)
	}

	// Convert to slice of values instead of pointers for JSON serialization
	operation.Steps = make([]models.RestoreStep, len(steps))
	for i, step := range steps {
		operation.Steps[i] = *step
	}

	return nil
}

func (r *RestoreOperationRegistry) ListByExport(ctx context.Context, exportID string) ([]*models.RestoreOperation, error) {
	var operations []*models.RestoreOperation

	reg := r.newSQLRegistry()
	for operation, err := range reg.ScanByField(ctx, store.Pair("export_id", exportID)) {
		if err != nil {
			return nil, errxtrace.Wrap("failed to list restore operations by export", err)
		}
		operations = append(operations, &operation)
	}

	if err := r.attachSteps(ctx, operations); err != nil {
		return nil, err
	}

	return operations, nil
}

// attachSteps fills in Steps for a drained set of operations with one query,
// so the cost is a single round trip rather than one per operation.
func (r *RestoreOperationRegistry) attachSteps(ctx context.Context, operations []*models.RestoreOperation) error {
	if len(operations) == 0 {
		return nil
	}

	ids := make([]string, 0, len(operations))
	for _, operation := range operations {
		ids = append(ids, operation.ID)
	}

	byOperation, err := r.restoreStepRegistry.ListByRestoreOperations(ctx, ids)
	if err != nil {
		return errxtrace.Wrap("failed to load steps for operations", err)
	}

	for _, operation := range operations {
		// Never nil, so a caller ranging over Steps of an operation without
		// any does not have to tell "none" from "not loaded".
		steps := byOperation[operation.ID]
		if steps == nil {
			steps = []models.RestoreStep{}
		}
		operation.Steps = steps
	}

	return nil
}
