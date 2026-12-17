package services

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"time"

	errxtrace "github.com/go-extras/errx/stacktrace"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/internal/metrics"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// StalledThumbnailJobError is the error a job gets when the stale-job reset
// finds it left in processing: its worker stopped, or its run overran its
// deadline by more than thumbnailFinishTimeout and could not record its end.
const StalledThumbnailJobError = "the thumbnail run ended without recording its outcome"

// thumbnailFinishTimeout bounds the writes that end a run: its outcome and
// the release of its concurrency slot. They run under a context of their
// own, so a run cut off by its deadline (--detached-thumbnail-job-timeout)
// still records the failed attempt and frees its slot. The window counts
// from the run's deadline, not from the write. Decoding and resizing do not
// watch the context, so a run can overrun its deadline; one that overran it
// by more than the window may find its job settled by the stale-job reset
// and claimed by another run. Its writes then fail, and would change nothing
// if they ran: the outcome is written only under the run's own claim
// (FinishClaimed), and the release names the run's own slot.
const thumbnailFinishTimeout = 10 * time.Second

// finishContext returns the context for the writes that end a run; see
// thumbnailFinishTimeout. It keeps the values of ctx but not its
// cancellation, and ends thumbnailFinishTimeout after the deadline of ctx,
// or after now when ctx has none.
func finishContext(ctx context.Context) (context.Context, context.CancelFunc) {
	base := context.WithoutCancel(ctx)
	if deadline, ok := ctx.Deadline(); ok {
		return context.WithDeadline(base, deadline.Add(thumbnailFinishTimeout))
	}
	return context.WithTimeout(base, thumbnailFinishTimeout)
}

// thumbnailStaleAfter is how long a job may stay in processing, and a
// concurrency slot may exist, before the cleanup takes its run for gone:
// twice the run timeout, and at least a minute past the end of the run's
// closing writes (thumbnailFinishTimeout), so the cleanup never settles a job
// whose run may still record its outcome.
func thumbnailStaleAfter(jobTimeout time.Duration) time.Duration {
	return max(2*jobTimeout, jobTimeout+thumbnailFinishTimeout+time.Minute)
}

// ThumbnailGenerationService manages thumbnail generation jobs and coordination
type ThumbnailGenerationService struct {
	factorySet         *registry.FactorySet
	fileService        *FileService
	concurrencyService *ThumbnailConcurrencyService
	rateLimitService   *ThumbnailRateLimitService
	uploadLocation     string
}

// ThumbnailGenerationConfig contains configuration for thumbnail generation
type ThumbnailGenerationConfig struct {
	// MaxConcurrentPerUser is how many thumbnail runs of one user may hold a
	// concurrency slot at once.
	MaxConcurrentPerUser int
	RateLimitPerMinute   int
}

// NewThumbnailGenerationService creates a new thumbnail generation service
func NewThumbnailGenerationService(factorySet *registry.FactorySet, uploadLocation string, config ThumbnailGenerationConfig) *ThumbnailGenerationService {
	fileService := NewFileService(factorySet, uploadLocation)
	concurrencyService := NewThumbnailConcurrencyService(factorySet, config.MaxConcurrentPerUser)
	rateLimitService := NewThumbnailRateLimitService(config.RateLimitPerMinute)

	return &ThumbnailGenerationService{
		factorySet:         factorySet,
		fileService:        fileService,
		concurrencyService: concurrencyService,
		rateLimitService:   rateLimitService,
		uploadLocation:     uploadLocation,
	}
}

// RequestThumbnailGeneration requests thumbnail generation for a file with resource limiting.
//
// It is called when a thumbnail of the file is missing. A pending or
// processing job already covers that and is returned as it is, and so is a
// failed job nobody has retried or discarded (#1307). A discarded failure,
// or a completed job, gets a new job: a completed job with a missing
// thumbnail rendered fewer sizes than there are now, or its blobs are gone.
func (s *ThumbnailGenerationService) RequestThumbnailGeneration(ctx context.Context, fileID string) (*models.ThumbnailGenerationJob, error) {
	jobRegistry := s.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()

	// Get file to determine tenant for the job row. For rate limiting and
	// job ownership, use the requesting (authenticated) user — NOT the
	// file's creator — otherwise a group member could bypass their own
	// per-user limits by requesting thumbnails for files created by
	// other members of the group, and slots/jobs would be misattributed.
	fileRegistry := s.factorySet.FileRegistryFactory.CreateServiceRegistry()
	file, err := fileRegistry.Get(ctx, fileID)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get file for thumbnail generation", err)
	}

	requestingUser, err := appctx.RequireUserFromContext(ctx)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get requesting user for thumbnail generation", err)
	}

	// Check rate limit first — against the requesting user.
	err = s.rateLimitService.CheckRateLimit(ctx, requestingUser.ID)
	if err != nil {
		if errors.Is(err, ErrRateLimitExceeded) {
			return nil, err // Return rate limit error as-is with stack trace
		}
		return nil, errxtrace.Wrap("failed to check rate limit", err)
	}

	// Check if a job already exists for this file
	existingJob, err := jobRegistry.GetJobByFileID(ctx, fileID)
	if err != nil && !errors.Is(err, registry.ErrNotFound) {
		return nil, errxtrace.Wrap("failed to check for existing thumbnail job", err)
	}

	if existingJob != nil && existingJob.Status.InFlight() {
		slog.DebugContext(ctx, "Thumbnail generation job already exists", "file_id", fileID, "job_id", existingJob.ID, "status", existingJob.Status)
		return existingJob, nil
	}
	// A failure nobody has dealt with yet stays the file's job: another
	// view does not start another one. Once it is discarded, the next view
	// tries again (#1307).
	if existingJob != nil && existingJob.AwaitsOperator() {
		slog.DebugContext(ctx, "Thumbnail generation failed for good; not starting another job", "file_id", fileID, "job_id", existingJob.ID)
		return existingJob, nil
	}

	// Create new job owned by the requesting user.
	now := time.Now()
	job := models.ThumbnailGenerationJob{
		TenantUserAwareEntityID: models.TenantUserAwareEntityID{
			TenantID: file.TenantID,
			UserID:   requestingUser.ID,
		},
		FileID:       fileID,
		Status:       models.ThumbnailStatusPending,
		AttemptCount: 0,
		MaxAttempts:  3,
		CreatedAt:    now,
		UpdatedAt:    now,
	}

	createdJob, err := jobRegistry.Create(ctx, job)
	if err != nil {
		return nil, errxtrace.Wrap("failed to create thumbnail generation job", err)
	}

	slog.DebugContext(ctx, "Requested thumbnail generation",
		"file_id", fileID,
		"job_id", createdJob.ID,
		"requesting_user_id", requestingUser.ID,
		"file_created_by_user_id", file.CreatedByUserID,
	)
	return createdJob, nil
}

// GetRateLimitStatus returns the current rate limit status for a user
func (s *ThumbnailGenerationService) GetRateLimitStatus(ctx context.Context, userID string) int {
	return s.rateLimitService.GetRemainingRequests(ctx, userID)
}

// Stop stops the thumbnail generation service and cleans up resources
func (s *ThumbnailGenerationService) Stop() {
	s.rateLimitService.Stop()
}

// ProcessThumbnailGeneration processes a single thumbnail generation job with resource limiting
func (s *ThumbnailGenerationService) ProcessThumbnailGeneration(ctx context.Context, jobID string) error {
	jobRegistry := s.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()

	// Get the job
	job, err := jobRegistry.Get(ctx, jobID)
	if err != nil {
		slog.ErrorContext(ctx, "Failed to load thumbnail generation job", "job_id", jobID, "error", err)
		return errxtrace.Wrap("failed to get thumbnail generation job", err)
	}

	// Skip if job is not pending
	if job.Status != models.ThumbnailStatusPending {
		slog.DebugContext(ctx, "Skipping non-pending thumbnail job", "job_id", jobID, "status", job.Status)
		return nil
	}

	// Check user's current generation count and enforce limits
	userSlots, err := s.concurrencyService.GetUserSlots(ctx, job.UserID)
	if err != nil {
		slog.ErrorContext(ctx, "Failed to load thumbnail concurrency slots", "job_id", jobID, "user_id", job.UserID, "error", err)
		return errxtrace.Wrap("failed to get user concurrency slots", err)
	}

	// Count active generations for this user
	activeGenerations := len(userSlots)

	// Hard limit: deny if user has too many active generations
	const maxActiveGenerations = 50
	if activeGenerations >= maxActiveGenerations {
		slog.WarnContext(ctx, "User has too many active thumbnail generations, denying request",
			"user_id", job.UserID, "active_count", activeGenerations, "max_allowed", maxActiveGenerations)
		s.markJobFailed(ctx, jobRegistry, job, fmt.Sprintf("too many active generations (%d/%d)", activeGenerations, maxActiveGenerations))
		return nil // Don't return error - this is expected behavior
	}

	// Soft limit: wait for resources if user has many active generations
	const maxConcurrentGenerations = 10
	if activeGenerations >= maxConcurrentGenerations {
		slog.DebugContext(ctx, "User at concurrent generation limit, waiting for resources",
			"user_id", job.UserID, "active_count", activeGenerations, "max_concurrent", maxConcurrentGenerations)
		return nil // Return without error - will be retried later
	}

	// Try to acquire a concurrency slot
	slot, err := s.concurrencyService.AcquireSlot(ctx, job.UserID, job.ID)
	if err != nil {
		slog.DebugContext(ctx, "Could not acquire concurrency slot for thumbnail generation", "job_id", jobID, "user_id", job.UserID, "error", err)
		return nil // Don't treat this as an error - will be retried
	}

	// Release the slot when the run ends, also when its deadline ended it.
	defer s.releaseSlot(ctx, job, slot.ID)

	// Claim the job. One write moves it to processing and records when the
	// run started, and only while the job is still pending, so a run that
	// read the job before another claimed it stops here. The job stays in
	// processing until the run writes its outcome; ResetStaleProcessingJobs
	// counts from the updated_at this write sets.
	startedAt := models.DBTime(time.Now())
	claimed, err := jobRegistry.ClaimPending(ctx, job.ID, startedAt)
	if err != nil {
		slog.ErrorContext(ctx, "Failed to mark thumbnail generation job as processing", "job_id", jobID, "error", err)
		return errxtrace.Wrap("failed to update job status to processing", err)
	}
	if !claimed {
		slog.DebugContext(ctx, "Skipping thumbnail job another run claimed", "job_id", jobID)
		return nil
	}
	// From here on the run writes the job only through recordOutcome, under
	// the claim taken at startedAt.

	slog.DebugContext(ctx, "Starting thumbnail generation", "job_id", jobID, "file_id", job.FileID, "user_id", job.UserID, "slot_id", slot.ID)

	// Get the file
	fileRegistry := s.factorySet.FileRegistryFactory.CreateServiceRegistry()
	file, err := fileRegistry.Get(ctx, job.FileID)
	if err != nil {
		s.failRun(ctx, jobRegistry, job, startedAt, "failed to get file: "+err.Error())
		return errxtrace.Wrap("failed to get file for thumbnail generation", err)
	}

	// Generate thumbnails
	err = s.fileService.GenerateThumbnails(ctx, file)
	if err != nil {
		s.failRun(ctx, jobRegistry, job, startedAt, "failed to generate thumbnails: "+err.Error())
		return errxtrace.Wrap("failed to generate thumbnails", err)
	}

	// Mark the job completed: the status and the completion time in one
	// write. The error of an earlier attempt no longer applies.
	job.Status = models.ThumbnailStatusCompleted
	job.ErrorMessage = ""
	job.ProcessingCompletedAt = new(models.DBTime(time.Now()))
	recorded, err := s.recordOutcome(ctx, jobRegistry, job, startedAt)
	if err != nil {
		slog.ErrorContext(ctx, "Failed to mark job as completed", "job_id", jobID, "error", err)
		return errxtrace.Wrap("failed to mark job as completed", err)
	}
	if !recorded {
		logLostClaim(ctx, job)
		return nil
	}

	slog.InfoContext(ctx, "Completed thumbnail generation", "job_id", jobID, "file_id", job.FileID, "user_id", job.UserID)
	return nil
}

// releaseSlot releases the run's concurrency slot. The deadline of ctx may
// have passed, so the release runs under finishContext. A slot that is already
// gone is not an error of the release: the stale-job reset or the cleanup took
// the run for gone, or the file's deletion removed its job and slots.
func (s *ThumbnailGenerationService) releaseSlot(ctx context.Context, job *models.ThumbnailGenerationJob, slotID string) {
	releaseCtx, cancel := finishContext(ctx)
	defer cancel()

	err := s.concurrencyService.ReleaseSlot(releaseCtx, slotID)
	switch {
	case err == nil:
	case errors.Is(err, registry.ErrNotFound):
		slog.WarnContext(ctx, "Concurrency slot was already removed", "job_id", job.ID, "user_id", job.UserID, "slot_id", slotID)
	default:
		slog.ErrorContext(ctx, "Failed to release concurrency slot", "job_id", job.ID, "user_id", job.UserID, "slot_id", slotID, "error", err)
	}
}

// recordOutcome writes the outcome the run's copy of the job carries, but only
// while the job is still under the run's claim, taken at claimedAt; see
// FinishClaimed. The deadline of ctx may have passed since the run did its
// work, so the write runs under finishContext.
func (s *ThumbnailGenerationService) recordOutcome(ctx context.Context, jobRegistry registry.ThumbnailGenerationJobRegistry, job *models.ThumbnailGenerationJob, claimedAt time.Time) (bool, error) {
	writeCtx, cancel := finishContext(ctx)
	defer cancel()

	return jobRegistry.FinishClaimed(writeCtx, job.ID, claimedAt, runOutcome(job))
}

// runOutcome is the outcome the caller's copy of the job carries.
func runOutcome(job *models.ThumbnailGenerationJob) registry.ThumbnailRunOutcome {
	outcome := registry.ThumbnailRunOutcome{
		Status:       job.Status,
		AttemptCount: job.AttemptCount,
		ErrorMessage: job.ErrorMessage,
		CompletedAt:  time.Now(),
	}
	if job.ProcessingCompletedAt != nil {
		outcome.CompletedAt = *job.ProcessingCompletedAt
	}
	return outcome
}

// logLostClaim logs a run whose outcome was not recorded because the job is
// no longer under its claim: the stale-job reset settled the job, counting
// the run as a failed attempt, and another run may have claimed it since; or
// the job is gone, deleted with its file.
func logLostClaim(ctx context.Context, job *models.ThumbnailGenerationJob) {
	slog.WarnContext(ctx, "Thumbnail job is no longer under this run's claim; its outcome is not recorded",
		"job_id", job.ID, "file_id", job.FileID, "user_id", job.UserID, "outcome", job.Status, "error", job.ErrorMessage)
}

// GetPendingJobs returns pending thumbnail generation jobs
func (s *ThumbnailGenerationService) GetPendingJobs(ctx context.Context, limit int) ([]*models.ThumbnailGenerationJob, error) {
	jobRegistry := s.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()

	jobs, err := jobRegistry.GetPendingJobs(ctx, limit)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get pending thumbnail jobs", err)
	}

	return jobs, nil
}

// GetJobByFileID returns the thumbnail generation job for a specific file
func (s *ThumbnailGenerationService) GetJobByFileID(ctx context.Context, fileID string) (*models.ThumbnailGenerationJob, error) {
	jobRegistry := s.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()

	job, err := jobRegistry.GetJobByFileID(ctx, fileID)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get thumbnail job by file ID", err)
	}

	return job, nil
}

// CleanupCompletedJobs removes completed/failed jobs older than the specified duration
func (s *ThumbnailGenerationService) CleanupCompletedJobs(ctx context.Context, olderThan time.Duration) error {
	jobRegistry := s.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()

	err := jobRegistry.CleanupCompletedJobs(ctx, olderThan)
	if err != nil {
		return errxtrace.Wrap("failed to cleanup completed thumbnail jobs", err)
	}

	return nil
}

// ResetStaleProcessingJobs settles the jobs left in processing for longer
// than olderThan and frees their concurrency slots: each counts a failed
// attempt, gets StalledThumbnailJobError, and goes back to pending or, after
// its last attempt, fails. The jobs that failed count as dead-lettered.
func (s *ThumbnailGenerationService) ResetStaleProcessingJobs(ctx context.Context, olderThan time.Duration) (registry.StalledJobs, error) {
	jobRegistry := s.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()

	out, err := jobRegistry.ResetStaleProcessingJobs(ctx, olderThan, StalledThumbnailJobError)
	if err != nil {
		return registry.StalledJobs{}, errxtrace.Wrap("failed to reset stale thumbnail jobs", err)
	}
	for range out.Failed {
		metrics.RecordJobDeadLettered(string(models.WorkerTypeThumbnail))
	}

	return out, nil
}

// CleanupExpiredSlots removes the concurrency slots created more than
// olderThan ago.
func (s *ThumbnailGenerationService) CleanupExpiredSlots(ctx context.Context, olderThan time.Duration) error {
	return s.concurrencyService.CleanupExpiredSlots(ctx, olderThan)
}

// countFailedAttempt counts a failed attempt on job, the caller's copy of the
// row, and sets the status that follows: pending while attempts are left,
// failed after the last one.
func countFailedAttempt(job *models.ThumbnailGenerationJob, errorMessage string) {
	job.AttemptCount++
	job.ErrorMessage = errorMessage
	job.Status = models.ThumbnailStatusFailed
	if job.AttemptCount < job.MaxAttempts {
		job.Status = models.ThumbnailStatusPending // Allow retry
	}
	job.ProcessingCompletedAt = new(models.DBTime(time.Now()))
}

// markJobFailed counts a failed attempt of a job no run has claimed and
// writes it with the status that follows in one write. job is the copy of the
// row the caller read as pending. The write lands only while the job is still
// pending with the attempts of that copy (FailPending): a run that claimed the
// job in between keeps its claim and records its own outcome.
func (s *ThumbnailGenerationService) markJobFailed(ctx context.Context, jobRegistry registry.ThumbnailGenerationJobRegistry, job *models.ThumbnailGenerationJob, errorMessage string) {
	writeCtx, cancel := finishContext(ctx)
	defer cancel()

	readAttemptCount := job.AttemptCount
	countFailedAttempt(job, errorMessage)
	recorded, err := jobRegistry.FailPending(writeCtx, job.ID, readAttemptCount, runOutcome(job))
	switch {
	case err != nil:
		slog.ErrorContext(ctx, "Failed to update job after failure", "job_id", job.ID, "error", err)
	case !recorded:
		slog.WarnContext(ctx, "Thumbnail job changed since it was read; its failed attempt is not recorded",
			"job_id", job.ID, "file_id", job.FileID, "user_id", job.UserID, "error", errorMessage)
		return
	default:
		countDeadLetter(job)
	}
	logJobFailure(ctx, job)
}

// failRun counts a failed attempt of the run that claimed the job at
// claimedAt and records it with the status that follows, under the run's
// claim (recordOutcome). job is the run's copy of the row, current with the
// run's writes.
func (s *ThumbnailGenerationService) failRun(ctx context.Context, jobRegistry registry.ThumbnailGenerationJobRegistry, job *models.ThumbnailGenerationJob, claimedAt time.Time, errorMessage string) {
	countFailedAttempt(job, errorMessage)
	recorded, err := s.recordOutcome(ctx, jobRegistry, job, claimedAt)
	switch {
	case err != nil:
		slog.ErrorContext(ctx, "Failed to update job after failure", "job_id", job.ID, "error", err)
	case !recorded:
		logLostClaim(ctx, job)
		return
	default:
		countDeadLetter(job)
	}
	logJobFailure(ctx, job)
}

// countDeadLetter counts job as dead-lettered when the failed attempt just
// written was its last.
func countDeadLetter(job *models.ThumbnailGenerationJob) {
	if job.Status == models.ThumbnailStatusFailed {
		metrics.RecordJobDeadLettered(string(models.WorkerTypeThumbnail))
	}
}

// logJobFailure logs a failed attempt of job.
func logJobFailure(ctx context.Context, job *models.ThumbnailGenerationJob) {
	// A job that will run again is a retry, so a warning; one that has used
	// its last attempt failed for good (devdocs/logging.md, Levels).
	level := slog.LevelError
	if job.Status == models.ThumbnailStatusPending {
		level = slog.LevelWarn
	}
	slog.Log(ctx, level, "Thumbnail generation job failed", "job_id", job.ID, "file_id", job.FileID, "attempt", job.AttemptCount, "max_attempts", job.MaxAttempts, "error", job.ErrorMessage)
}
