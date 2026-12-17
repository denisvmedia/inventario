package memory

import (
	"context"
	"slices"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

var _ registry.ThumbnailGenerationJobRegistry = (*ThumbnailGenerationJobRegistry)(nil)

type baseThumbnailGenerationJobRegistry = Registry[models.ThumbnailGenerationJob, *models.ThumbnailGenerationJob]

type ThumbnailGenerationJobRegistry struct {
	*baseThumbnailGenerationJobRegistry
	slots *UserConcurrencySlotRegistryFactory
}

// ThumbnailGenerationJobRegistryFactory creates ThumbnailGenerationJobRegistry instances with proper context
type ThumbnailGenerationJobRegistryFactory struct {
	baseThumbnailGenerationJobRegistry *Registry[models.ThumbnailGenerationJob, *models.ThumbnailGenerationJob]
	slots                              *UserConcurrencySlotRegistryFactory
}

func NewThumbnailGenerationJobRegistryFactory() *ThumbnailGenerationJobRegistryFactory {
	return &ThumbnailGenerationJobRegistryFactory{
		baseThumbnailGenerationJobRegistry: NewRegistry[models.ThumbnailGenerationJob, *models.ThumbnailGenerationJob](),
	}
}

// SetConcurrencySlotFactory gives the registries the slot store whose rows
// ResetStaleProcessingJobs deletes, as the postgres statement does. Without
// it the reset leaves the slots alone.
func (f *ThumbnailGenerationJobRegistryFactory) SetConcurrencySlotFactory(slots *UserConcurrencySlotRegistryFactory) {
	f.slots = slots
}

func (f *ThumbnailGenerationJobRegistryFactory) CreateUserRegistry(ctx context.Context) (registry.ThumbnailGenerationJobRegistry, error) {
	user, err := appctx.RequireUserFromContext(ctx)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get user from context", err)
	}

	// Create a new registry with user context already set
	userRegistry := &Registry[models.ThumbnailGenerationJob, *models.ThumbnailGenerationJob]{
		items:  f.baseThumbnailGenerationJobRegistry.items, // Share the data map
		lock:   f.baseThumbnailGenerationJobRegistry.lock,  // Share the mutex pointer
		userID: user.ID,                                    // Set user-specific userID
	}

	return &ThumbnailGenerationJobRegistry{
		baseThumbnailGenerationJobRegistry: userRegistry,
		slots:                              f.slots,
	}, nil
}

func (f *ThumbnailGenerationJobRegistryFactory) MustCreateUserRegistry(ctx context.Context) registry.ThumbnailGenerationJobRegistry {
	reg, err := f.CreateUserRegistry(ctx)
	if err != nil {
		panic(err)
	}
	return reg
}

func (f *ThumbnailGenerationJobRegistryFactory) CreateServiceRegistry() registry.ThumbnailGenerationJobRegistry {
	// Create a new registry with service account context (no user filtering)
	serviceRegistry := &Registry[models.ThumbnailGenerationJob, *models.ThumbnailGenerationJob]{
		items:  f.baseThumbnailGenerationJobRegistry.items, // Share the data map
		lock:   f.baseThumbnailGenerationJobRegistry.lock,  // Share the mutex pointer
		userID: "",                                         // Clear userID to bypass user filtering
	}

	return &ThumbnailGenerationJobRegistry{
		baseThumbnailGenerationJobRegistry: serviceRegistry,
		slots:                              f.slots,
	}
}

// GetPendingJobs returns pending thumbnail generation jobs ordered by creation time
func (r *ThumbnailGenerationJobRegistry) GetPendingJobs(ctx context.Context, limit int) ([]*models.ThumbnailGenerationJob, error) {
	jobs, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	// Filter pending jobs
	var pendingJobs []*models.ThumbnailGenerationJob
	for _, job := range jobs {
		if job.Status == models.ThumbnailStatusPending {
			pendingJobs = append(pendingJobs, job)
		}
	}

	// Sort by creation time (ascending) - first come, first served
	slices.SortFunc(pendingJobs, func(a, b *models.ThumbnailGenerationJob) int {
		if a.CreatedAt.Before(b.CreatedAt) {
			return -1 // Earlier creation time first
		}
		if a.CreatedAt.After(b.CreatedAt) {
			return 1
		}
		return 0
	})

	// Apply limit
	if limit > 0 && len(pendingJobs) > limit {
		pendingJobs = pendingJobs[:limit]
	}

	return pendingJobs, nil
}

// GetJobByFileID returns the most recent thumbnail generation job for a
// specific file, as the postgres registry does: a file may own several jobs
// (a failed or completed job plus a newer one).
func (r *ThumbnailGenerationJobRegistry) GetJobByFileID(ctx context.Context, fileID string) (*models.ThumbnailGenerationJob, error) {
	jobs, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	var latest *models.ThumbnailGenerationJob
	for _, job := range jobs {
		if job.FileID != fileID {
			continue
		}
		if latest == nil || newerThumbnailJob(job, latest) {
			latest = job
		}
	}
	if latest == nil {
		return nil, registry.ErrNotFound
	}
	return latest, nil
}

// newerThumbnailJob reports whether a was created after b, the id breaking a
// tie, as the postgres GetJobByFileID orders them.
func newerThumbnailJob(a, b *models.ThumbnailGenerationJob) bool {
	if !a.CreatedAt.Equal(b.CreatedAt) {
		return a.CreatedAt.After(b.CreatedAt)
	}
	return a.ID > b.ID
}

// ListByFileID returns every thumbnail generation job referencing the given
// file. A file may own more than one job (a failed job plus a retry). Returns
// an empty slice (no ErrNotFound) when no job references the file, mirroring
// the postgres ScanByField query.
func (r *ThumbnailGenerationJobRegistry) ListByFileID(ctx context.Context, fileID string) ([]*models.ThumbnailGenerationJob, error) {
	jobs, err := r.List(ctx)
	if err != nil {
		return nil, err
	}

	var result []*models.ThumbnailGenerationJob
	for _, job := range jobs {
		if job.FileID == fileID {
			result = append(result, job)
		}
	}

	return result, nil
}

// UpdateJobStatus updates the status of a thumbnail generation job
func (r *ThumbnailGenerationJobRegistry) UpdateJobStatus(ctx context.Context, jobID string, status models.ThumbnailGenerationStatus, errorMessage string) error {
	job, err := r.Get(ctx, jobID)
	if err != nil {
		return err
	}

	job.Status = status
	job.ErrorMessage = errorMessage
	job.UpdatedAt = time.Now()

	_, err = r.Update(ctx, *job)
	return err
}

// ClaimPending moves a pending job to processing under the write lock, the
// in-memory equivalent of the conditional UPDATE of the postgres registry;
// see the interface doc.
func (r *ThumbnailGenerationJobRegistry) ClaimPending(_ context.Context, id string, at time.Time) (bool, error) {
	at = models.DBTime(at)

	r.lock.Lock()
	defer r.lock.Unlock()

	job, ok := r.items.Get(id)
	if !ok || !r.isItemVisible(job) || job.Status != models.ThumbnailStatusPending {
		return false, nil
	}
	job.Status = models.ThumbnailStatusProcessing
	job.ProcessingStartedAt = new(at)
	job.UpdatedAt = at

	return true, nil
}

// FinishClaimed records the outcome of the run that holds the job's claim
// under the write lock, the in-memory equivalent of the conditional UPDATE of
// the postgres registry; see the interface doc.
func (r *ThumbnailGenerationJobRegistry) FinishClaimed(_ context.Context, id string, claimedAt time.Time, outcome registry.ThumbnailRunOutcome) (bool, error) {
	claimedAt = models.DBTime(claimedAt)
	completedAt := models.DBTime(outcome.CompletedAt)

	r.lock.Lock()
	defer r.lock.Unlock()

	job, ok := r.items.Get(id)
	if !ok || !r.isItemVisible(job) || job.Status != models.ThumbnailStatusProcessing ||
		job.ProcessingStartedAt == nil || !job.ProcessingStartedAt.Equal(claimedAt) {
		return false, nil
	}
	job.Status = outcome.Status
	job.AttemptCount = outcome.AttemptCount
	job.ErrorMessage = outcome.ErrorMessage
	job.ProcessingCompletedAt = new(completedAt)
	job.UpdatedAt = completedAt

	return true, nil
}

// FailPending records a failed attempt on a job no run has claimed under the
// write lock, the in-memory equivalent of the conditional UPDATE of the
// postgres registry; see the interface doc.
func (r *ThumbnailGenerationJobRegistry) FailPending(_ context.Context, id string, readAttemptCount int, outcome registry.ThumbnailRunOutcome) (bool, error) {
	completedAt := models.DBTime(outcome.CompletedAt)

	r.lock.Lock()
	defer r.lock.Unlock()

	job, ok := r.items.Get(id)
	if !ok || !r.isItemVisible(job) || job.Status != models.ThumbnailStatusPending || job.AttemptCount != readAttemptCount {
		return false, nil
	}
	job.Status = outcome.Status
	job.AttemptCount = outcome.AttemptCount
	job.ErrorMessage = outcome.ErrorMessage
	job.ProcessingCompletedAt = new(completedAt)
	job.UpdatedAt = completedAt

	return true, nil
}

// DeleteByFileID removes every thumbnail generation job referencing the
// given file. Idempotent: when no job references the file it is a no-op
// and returns nil, mirroring the postgres parameterized DELETE.
func (r *ThumbnailGenerationJobRegistry) DeleteByFileID(ctx context.Context, fileID string) error {
	jobs, err := r.List(ctx)
	if err != nil {
		return err
	}

	for _, job := range jobs {
		if job.FileID != fileID {
			continue
		}
		if err := r.Delete(ctx, job.ID); err != nil {
			return errxtrace.Wrap("failed to delete thumbnail generation job by file ID", err, errx.Attrs("file_id", fileID, "job_id", job.ID))
		}
	}

	return nil
}

// ResetStaleProcessingJobs mirrors the postgres method. It holds the slot
// mutex and the job lock for the whole sweep, the in-memory equivalent of
// the single statement.
func (r *ThumbnailGenerationJobRegistry) ResetStaleProcessingJobs(_ context.Context, olderThan time.Duration, errorMessage string) (registry.StalledJobs, error) {
	if r.slots != nil {
		r.slots.slotMutex.Lock()
		defer r.slots.slotMutex.Unlock()
	}
	r.lock.Lock()
	defer r.lock.Unlock()

	now := models.DBTime(time.Now())
	cutoff := now.Add(-olderThan)
	var out registry.StalledJobs
	var settled []string
	for pair := r.items.Oldest(); pair != nil; pair = pair.Next() {
		job := pair.Value
		if !r.isItemVisible(job) || job.Status != models.ThumbnailStatusProcessing || !job.UpdatedAt.Before(cutoff) {
			continue
		}
		job.AttemptCount++
		job.ErrorMessage = errorMessage
		job.ProcessingCompletedAt = new(now)
		job.UpdatedAt = now
		if job.AttemptCount >= job.MaxAttempts {
			job.Status = models.ThumbnailStatusFailed
			out.Failed++
		} else {
			job.Status = models.ThumbnailStatusPending
			out.Requeued++
		}
		settled = append(settled, job.ID)
	}
	if r.slots != nil {
		r.slots.deleteByJobIDsLocked(settled)
	}

	return out, nil
}

// CleanupCompletedJobs removes completed/failed jobs older than the specified duration
func (r *ThumbnailGenerationJobRegistry) CleanupCompletedJobs(ctx context.Context, olderThan time.Duration) error {
	jobs, err := r.List(ctx)
	if err != nil {
		return err
	}

	cutoff := time.Now().Add(-olderThan)
	var toDelete []string

	for _, job := range jobs {
		// Only cleanup completed or failed jobs
		if (job.Status == models.ThumbnailStatusCompleted || job.Status == models.ThumbnailStatusFailed) &&
			job.ProcessingCompletedAt != nil &&
			job.ProcessingCompletedAt.Before(cutoff) {
			toDelete = append(toDelete, job.ID)
		}
	}

	// Delete the jobs
	for _, jobID := range toDelete {
		err := r.Delete(ctx, jobID)
		if err != nil {
			return errxtrace.Wrap("failed to delete completed job", err, errx.Attrs("job_id", jobID))
		}
	}

	return nil
}
