package postgres

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/go-extras/go-kit/must"
	"github.com/jmoiron/sqlx"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres/store"
)

// ThumbnailGenerationJobRegistryFactory creates ThumbnailGenerationJobRegistry instances with proper context
type ThumbnailGenerationJobRegistryFactory struct {
	dbx        *sqlx.DB
	tableNames store.TableNames
}

// ThumbnailGenerationJobRegistry is a context-aware registry that can only be created through the factory
type ThumbnailGenerationJobRegistry struct {
	dbx        *sqlx.DB
	tableNames store.TableNames
	userID     string
	tenantID   string
	service    bool
}

var _ registry.ThumbnailGenerationJobRegistry = (*ThumbnailGenerationJobRegistry)(nil)
var _ registry.ThumbnailGenerationJobRegistryFactory = (*ThumbnailGenerationJobRegistryFactory)(nil)

func NewThumbnailGenerationJobRegistry(dbx *sqlx.DB) *ThumbnailGenerationJobRegistryFactory {
	return NewThumbnailGenerationJobRegistryWithTableNames(dbx, store.DefaultTableNames)
}

func NewThumbnailGenerationJobRegistryWithTableNames(dbx *sqlx.DB, tableNames store.TableNames) *ThumbnailGenerationJobRegistryFactory {
	return &ThumbnailGenerationJobRegistryFactory{
		dbx:        dbx,
		tableNames: tableNames,
	}
}

// Factory methods implementing registry.ThumbnailGenerationJobRegistryFactory

func (f *ThumbnailGenerationJobRegistryFactory) MustCreateUserRegistry(ctx context.Context) registry.ThumbnailGenerationJobRegistry {
	return must.Must(f.CreateUserRegistry(ctx))
}

func (f *ThumbnailGenerationJobRegistryFactory) CreateUserRegistry(ctx context.Context) (registry.ThumbnailGenerationJobRegistry, error) {
	user, err := appctx.RequireUserFromContext(ctx)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get user ID from context", err)
	}

	return &ThumbnailGenerationJobRegistry{
		dbx:        f.dbx,
		tableNames: f.tableNames,
		userID:     user.ID,
		tenantID:   user.TenantID,
		service:    false,
	}, nil
}

func (f *ThumbnailGenerationJobRegistryFactory) CreateServiceRegistry() registry.ThumbnailGenerationJobRegistry {
	return &ThumbnailGenerationJobRegistry{
		dbx:        f.dbx,
		tableNames: f.tableNames,
		userID:     "",
		tenantID:   "",
		service:    true,
	}
}

// Get returns a thumbnail generation job by ID
func (r *ThumbnailGenerationJobRegistry) Get(ctx context.Context, id string) (*models.ThumbnailGenerationJob, error) {
	var job models.ThumbnailGenerationJob
	reg := r.newSQLRegistry()

	err := reg.ScanOneByField(ctx, store.Pair("id", id), &job)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get thumbnail generation job", err)
	}

	return &job, nil
}

// List returns all thumbnail generation jobs
func (r *ThumbnailGenerationJobRegistry) List(ctx context.Context) ([]*models.ThumbnailGenerationJob, error) {
	var jobs []*models.ThumbnailGenerationJob
	reg := r.newSQLRegistry()

	for job, err := range reg.Scan(ctx) {
		if err != nil {
			return nil, errxtrace.Wrap("failed to list thumbnail generation jobs", err)
		}
		jobs = append(jobs, &job)
	}

	return jobs, nil
}

// Count returns the number of thumbnail generation jobs
func (r *ThumbnailGenerationJobRegistry) Count(ctx context.Context) (int, error) {
	reg := r.newSQLRegistry()

	cnt, err := reg.Count(ctx)
	if err != nil {
		return 0, errxtrace.Wrap("failed to count thumbnail generation jobs", err)
	}

	return cnt, nil
}

// Create creates a new thumbnail generation job
func (r *ThumbnailGenerationJobRegistry) Create(ctx context.Context, job models.ThumbnailGenerationJob) (*models.ThumbnailGenerationJob, error) {
	reg := r.newSQLRegistry()

	result, err := reg.Create(ctx, job, nil)
	if err != nil {
		return nil, errxtrace.Wrap("failed to create thumbnail generation job", err)
	}

	return &result, nil
}

// Update updates a thumbnail generation job
func (r *ThumbnailGenerationJobRegistry) Update(ctx context.Context, job models.ThumbnailGenerationJob) (*models.ThumbnailGenerationJob, error) {
	reg := r.newSQLRegistry()

	err := reg.Update(ctx, &job, nil)
	if err != nil {
		return nil, errxtrace.Wrap("failed to update thumbnail generation job", err)
	}

	return &job, nil
}

// Delete deletes a thumbnail generation job
func (r *ThumbnailGenerationJobRegistry) Delete(ctx context.Context, id string) error {
	reg := r.newSQLRegistry()

	err := reg.Delete(ctx, id, nil)
	if err != nil {
		return errxtrace.Wrap("failed to delete thumbnail generation job", err)
	}

	return nil
}

// GetJobByFileID retrieves a thumbnail generation job by file ID
func (r *ThumbnailGenerationJobRegistry) GetJobByFileID(ctx context.Context, fileID string) (*models.ThumbnailGenerationJob, error) {
	var job models.ThumbnailGenerationJob
	reg := r.newSQLRegistry()

	// Get the most recent job for this file
	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`
			SELECT %s FROM %s
			WHERE file_id = $1
			ORDER BY created_at DESC, id DESC
			LIMIT 1`, store.Columns[models.ThumbnailGenerationJob](), r.tableNames.ThumbnailGenerationJobs())

		err := tx.GetContext(ctx, &job, query, fileID)
		if err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				return errxtrace.Wrap("no thumbnail generation job found for file", registry.ErrNotFound, errx.Attrs("file_id", fileID))
			}
			return errxtrace.Wrap("failed to get thumbnail generation job by file ID", err)
		}
		return nil
	})

	if err != nil {
		return nil, err
	}

	return &job, nil
}

// ListByFileID returns every thumbnail generation job referencing the given
// file. A file may own more than one job (a failed job plus a retry), so the
// file-cleanup path uses this to clear every job's concurrency slots before the
// jobs themselves are removed. Returns an empty slice (no ErrNotFound) when no
// job references the file.
func (r *ThumbnailGenerationJobRegistry) ListByFileID(ctx context.Context, fileID string) ([]*models.ThumbnailGenerationJob, error) {
	var jobs []*models.ThumbnailGenerationJob
	reg := r.newSQLRegistry()

	for job, err := range reg.ScanByField(ctx, store.Pair("file_id", fileID)) {
		if err != nil {
			return nil, errxtrace.Wrap("failed to list thumbnail generation jobs by file ID", err, errx.Attrs("file_id", fileID))
		}
		jobs = append(jobs, &job)
	}

	return jobs, nil
}

// ListPending retrieves all pending thumbnail generation jobs
func (r *ThumbnailGenerationJobRegistry) ListPending(ctx context.Context) ([]*models.ThumbnailGenerationJob, error) {
	var jobs []*models.ThumbnailGenerationJob
	reg := r.newSQLRegistry()

	for job, err := range reg.ScanByField(ctx, store.Pair("status", models.ThumbnailStatusPending)) {
		if err != nil {
			return nil, errxtrace.Wrap("failed to list pending thumbnail generation jobs", err)
		}
		jobs = append(jobs, &job)
	}

	return jobs, nil
}

// GetPendingJobs returns pending thumbnail generation jobs ordered by priority and creation time
func (r *ThumbnailGenerationJobRegistry) GetPendingJobs(ctx context.Context, limit int) ([]*models.ThumbnailGenerationJob, error) {
	var jobs []models.ThumbnailGenerationJob
	reg := r.newSQLRegistry()

	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`
			SELECT %s FROM %s
			WHERE status = $1
			ORDER BY created_at ASC
			LIMIT $2`, store.Columns[models.ThumbnailGenerationJob](), r.tableNames.ThumbnailGenerationJobs())

		err := tx.SelectContext(ctx, &jobs, query, models.ThumbnailStatusPending, limit)
		if err != nil {
			return errxtrace.Wrap("failed to get pending thumbnail generation jobs", err)
		}
		return nil
	})

	if err != nil {
		return nil, err
	}

	// Convert to pointer slice
	var result []*models.ThumbnailGenerationJob
	for i := range jobs {
		result = append(result, &jobs[i])
	}

	return result, nil
}

// UpdateJobStatus updates the status of a thumbnail generation job
func (r *ThumbnailGenerationJobRegistry) UpdateJobStatus(ctx context.Context, jobID string, status models.ThumbnailGenerationStatus, errorMessage string) error {
	reg := r.newSQLRegistry()

	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`
			UPDATE %s
			SET status = $2, error_message = $3, updated_at = $4
			WHERE id = $1`, r.tableNames.ThumbnailGenerationJobs())

		_, err := tx.ExecContext(ctx, query, jobID, status, errorMessage, time.Now())
		if err != nil {
			return errxtrace.Wrap("failed to update thumbnail generation job status", err)
		}
		return nil
	})

	return err
}

// ClaimPending moves a pending job to processing; see the interface doc.
func (r *ThumbnailGenerationJobRegistry) ClaimPending(ctx context.Context, id string, at time.Time) (bool, error) {
	at = models.DBTime(at)

	var claimed bool
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`
			UPDATE %s
			SET status = $1, processing_started_at = $2, updated_at = $2
			WHERE id = $3 AND status = $4`, r.tableNames.ThumbnailGenerationJobs())

		res, err := tx.ExecContext(ctx, query, models.ThumbnailStatusProcessing, at, id, models.ThumbnailStatusPending)
		if err != nil {
			return err
		}
		n, err := res.RowsAffected()
		claimed = n == 1
		return err
	})
	if err != nil {
		return false, errxtrace.Wrap("failed to claim pending thumbnail generation job", err, errx.Attrs("job_id", id))
	}

	return claimed, nil
}

// FinishClaimed records the outcome of the run that holds the job's claim;
// see the interface doc.
func (r *ThumbnailGenerationJobRegistry) FinishClaimed(ctx context.Context, id string, claimedAt time.Time, outcome registry.ThumbnailRunOutcome) (bool, error) {
	claimedAt = models.DBTime(claimedAt)
	completedAt := models.DBTime(outcome.CompletedAt)

	var recorded bool
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`
			UPDATE %s
			SET status = $1, attempt_count = $2, error_message = $3, processing_completed_at = $4, updated_at = $4
			WHERE id = $5 AND status = $6 AND processing_started_at = $7`, r.tableNames.ThumbnailGenerationJobs())

		res, err := tx.ExecContext(ctx, query,
			outcome.Status, outcome.AttemptCount, outcome.ErrorMessage, completedAt,
			id, models.ThumbnailStatusProcessing, claimedAt,
		)
		if err != nil {
			return err
		}
		n, err := res.RowsAffected()
		recorded = n == 1
		return err
	})
	if err != nil {
		return false, errxtrace.Wrap("failed to record thumbnail run outcome", err, errx.Attrs("job_id", id))
	}

	return recorded, nil
}

// FailPending records a failed attempt on a job no run has claimed; see the
// interface doc.
func (r *ThumbnailGenerationJobRegistry) FailPending(ctx context.Context, id string, readAttemptCount int, outcome registry.ThumbnailRunOutcome) (bool, error) {
	completedAt := models.DBTime(outcome.CompletedAt)

	var recorded bool
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`
			UPDATE %s
			SET status = $1, attempt_count = $2, error_message = $3, processing_completed_at = $4, updated_at = $4
			WHERE id = $5 AND status = $6 AND attempt_count = $7`, r.tableNames.ThumbnailGenerationJobs())

		res, err := tx.ExecContext(ctx, query,
			outcome.Status, outcome.AttemptCount, outcome.ErrorMessage, completedAt,
			id, models.ThumbnailStatusPending, readAttemptCount,
		)
		if err != nil {
			return err
		}
		n, err := res.RowsAffected()
		recorded = n == 1
		return err
	})
	if err != nil {
		return false, errxtrace.Wrap("failed to record failed thumbnail attempt", err, errx.Attrs("job_id", id))
	}

	return recorded, nil
}

// CleanupCompletedJobs removes completed/failed jobs older than the specified duration
func (r *ThumbnailGenerationJobRegistry) CleanupCompletedJobs(ctx context.Context, olderThan time.Duration) error {
	reg := r.newSQLRegistry()
	cutoffTime := time.Now().Add(-olderThan)

	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`
			DELETE FROM %s
			WHERE (status = $1 OR status = $2) AND updated_at < $3`, r.tableNames.ThumbnailGenerationJobs())

		_, err := tx.ExecContext(ctx, query, models.ThumbnailStatusCompleted, models.ThumbnailStatusFailed, cutoffTime)
		if err != nil {
			return errxtrace.Wrap("failed to cleanup completed thumbnail generation jobs", err)
		}
		return nil
	})

	return err
}

// ResetStaleProcessingJobs settles the jobs left in processing; see the
// interface doc. One statement counts the attempt, picks the status and
// deletes the jobs' concurrency slots, so a job is never back in the queue
// with the slot of its dead run still in place. In SET, attempt_count is the
// stored value.
func (r *ThumbnailGenerationJobRegistry) ResetStaleProcessingJobs(ctx context.Context, olderThan time.Duration, errorMessage string) (registry.StalledJobs, error) {
	now := models.DBTime(time.Now())

	var out registry.StalledJobs
	err := r.newSQLRegistry().Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`
			WITH settled AS (
				UPDATE %s
				SET attempt_count = attempt_count + 1,
					status = CASE WHEN attempt_count + 1 >= max_attempts THEN $1 ELSE $2 END,
					error_message = $3,
					processing_completed_at = $4,
					updated_at = $4
				WHERE status = $5 AND updated_at < $6
				RETURNING id, status
			), released AS (
				DELETE FROM %s WHERE job_id IN (SELECT id FROM settled)
			)
			SELECT
				COUNT(*) FILTER (WHERE status = $2) AS requeued,
				COUNT(*) FILTER (WHERE status = $1) AS failed
			FROM settled`, r.tableNames.ThumbnailGenerationJobs(), r.tableNames.UserConcurrencySlots())

		return tx.QueryRowContext(ctx, query,
			models.ThumbnailStatusFailed, models.ThumbnailStatusPending, errorMessage, now,
			models.ThumbnailStatusProcessing, now.Add(-olderThan),
		).Scan(&out.Requeued, &out.Failed)
	})
	if err != nil {
		return registry.StalledJobs{}, errxtrace.Wrap("failed to reset stale thumbnail generation jobs", err)
	}

	return out, nil
}

// DeleteByFileID removes every thumbnail generation job referencing the
// given file. Idempotent: a parameterized DELETE that matches zero rows
// is a no-op (no ErrNotFound), so the file-cleanup path can call it
// unconditionally before dropping the file row.
func (r *ThumbnailGenerationJobRegistry) DeleteByFileID(ctx context.Context, fileID string) error {
	reg := r.newSQLRegistry()

	err := reg.Do(ctx, func(ctx context.Context, tx *sqlx.Tx) error {
		query := fmt.Sprintf(`DELETE FROM %s WHERE file_id = $1`, r.tableNames.ThumbnailGenerationJobs())
		if _, err := tx.ExecContext(ctx, query, fileID); err != nil {
			return errxtrace.Wrap("failed to delete thumbnail generation jobs by file ID", err, errx.Attrs("file_id", fileID))
		}
		return nil
	})

	return err
}

func (r *ThumbnailGenerationJobRegistry) newSQLRegistry() *store.RLSRepository[models.ThumbnailGenerationJob, *models.ThumbnailGenerationJob] {
	if r.service {
		return store.NewServiceSQLRegistry[models.ThumbnailGenerationJob](r.dbx, r.tableNames.ThumbnailGenerationJobs())
	}
	return store.NewUserAwareSQLRegistry[models.ThumbnailGenerationJob](r.dbx, r.userID, r.tenantID, r.tableNames.ThumbnailGenerationJobs())
}
