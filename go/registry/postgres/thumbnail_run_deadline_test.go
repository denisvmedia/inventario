package postgres_test

import (
	"context"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// pgSlowFileRegistry holds a run's file read until the run's context ends.
// With fail set the read then fails with the context's error; without it the
// read returns the file, as one that finished just as the context ended.
// reading is closed when the first read starts.
type pgSlowFileRegistry struct {
	registry.FileRegistry
	fail    bool
	reading chan struct{}
	once    sync.Once
}

func (r *pgSlowFileRegistry) Get(ctx context.Context, id string) (*models.FileEntity, error) {
	r.once.Do(func() { close(r.reading) })
	<-ctx.Done()
	if r.fail {
		return nil, ctx.Err()
	}
	return r.FileRegistry.Get(context.WithoutCancel(ctx), id)
}

type pgFileFactory struct {
	registry.FileRegistryFactory
	files registry.FileRegistry
}

func (f pgFileFactory) CreateServiceRegistry() registry.FileRegistry {
	return f.files
}

func newPGThumbnailService(c *qt.C, fx fileLinkPGFixture, files registry.FileRegistry) *services.ThumbnailGenerationService {
	c.Helper()
	fs := *fx.factorySet
	fs.FileRegistryFactory = pgFileFactory{FileRegistryFactory: fx.factorySet.FileRegistryFactory, files: files}
	svc := services.NewThumbnailGenerationService(&fs, "memory://", services.ThumbnailGenerationConfig{
		MaxConcurrentPerUser: 5,
		RateLimitPerMinute:   50,
		SlotDuration:         5 * time.Minute,
	})
	c.Cleanup(svc.Stop)
	return svc
}

// pgPendingJob creates a pending job for a new PDF of the fixture. Thumbnail
// generation skips a PDF, so a run of it succeeds without a blob.
func pgPendingJob(c *qt.C, fx fileLinkPGFixture, name string, maxAttempts int) *models.ThumbnailGenerationJob {
	c.Helper()
	job, err := fx.set.ThumbnailGenerationJobRegistry.Create(fx.ctx, models.ThumbnailGenerationJob{
		FileID:      fx.file(c, name, 1).ID,
		Status:      models.ThumbnailStatusPending,
		MaxAttempts: maxAttempts,
	})
	c.Assert(err, qt.IsNil)
	return job
}

// runEndedMidway runs the job and ends the run's context while the run reads
// its file, after it took its slot and claimed the job. Canceling ends the
// context as the deadline does, at a point the test controls. It returns the
// run's result.
func runEndedMidway(c *qt.C, svc *services.ThumbnailGenerationService, files *pgSlowFileRegistry, jobID string) error {
	c.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	exited := make(chan struct{})
	go func() {
		defer close(exited)
		done <- svc.ProcessThumbnailGeneration(ctx, jobID)
	}()
	// A test that stops early still lets the run finish before the database
	// goes away.
	c.Cleanup(func() {
		cancel()
		select {
		case <-exited:
		case <-time.After(30 * time.Second):
		}
	})

	select {
	case <-files.reading:
	case err := <-done:
		c.Fatalf("the run ended before it read its file: %v", err)
	case <-time.After(30 * time.Second):
		c.Fatal("the run did not read its file within 30s")
	}
	cancel()
	select {
	case err := <-done:
		return err
	case <-time.After(30 * time.Second):
		c.Fatal("the run did not end within 30s")
		return nil
	}
}

func assertNoPGSlots(c *qt.C, fx fileLinkPGFixture) {
	c.Helper()
	slots, err := fx.factorySet.UserConcurrencySlotRegistryFactory.CreateServiceRegistry().GetUserSlots(context.Background(), fx.user.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(slots, qt.HasLen, 0)
}

// A run whose context ends in the middle records the failed attempt and gives
// back its concurrency slot: both writes use a context of their own. On the
// job's last attempt the job fails (#3134).
func TestThumbnailGenerationService_Postgres_RunEndedMidwayFails(t *testing.T) {
	c := qt.New(t)
	fx := newFileLinkPGFixture(t)
	jobs := fx.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	job := pgPendingJob(c, fx, "ended-midway", 1)
	files := &pgSlowFileRegistry{FileRegistry: fx.factorySet.FileRegistryFactory.CreateServiceRegistry(), fail: true, reading: make(chan struct{})}
	svc := newPGThumbnailService(c, fx, files)

	c.Assert(runEndedMidway(c, svc, files, job.ID), qt.ErrorIs, context.Canceled)

	got, err := jobs.Get(context.Background(), job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.Status, qt.Equals, models.ThumbnailStatusFailed)
	c.Assert(got.AttemptCount, qt.Equals, 1)
	c.Assert(got.ErrorMessage, qt.Contains, context.Canceled.Error())
	c.Assert(got.ProcessingCompletedAt, qt.IsNotNil)
	assertNoPGSlots(c, fx)
}

// A run whose context ends after it wrote the thumbnails still records the
// job completed and gives back its slot (#3134).
func TestThumbnailGenerationService_Postgres_RunEndedAfterTheWorkCompletes(t *testing.T) {
	c := qt.New(t)
	fx := newFileLinkPGFixture(t)
	jobs := fx.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	job := pgPendingJob(c, fx, "ended-after-work", 3)
	files := &pgSlowFileRegistry{FileRegistry: fx.factorySet.FileRegistryFactory.CreateServiceRegistry(), reading: make(chan struct{})}
	svc := newPGThumbnailService(c, fx, files)

	c.Assert(runEndedMidway(c, svc, files, job.ID), qt.IsNil)

	got, err := jobs.Get(context.Background(), job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.Status, qt.Equals, models.ThumbnailStatusCompleted)
	c.Assert(got.ProcessingCompletedAt, qt.IsNotNil)
	assertNoPGSlots(c, fx)
}

// The stale-job reset gives back the slot of a run that died with its job in
// processing. Without that, the slot's unique job_id keeps the next run from
// taking a slot, and the job stays pending (#3134).
func TestThumbnailGenerationService_Postgres_ResetFreesTheDeadRunsSlot(t *testing.T) {
	c := qt.New(t)
	fx := newFileLinkPGFixture(t)
	ctx := context.Background()
	jobs := fx.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	job := pgPendingJob(c, fx, "dead-run", 3)
	svc := newPGThumbnailService(c, fx, fx.factorySet.FileRegistryFactory.CreateServiceRegistry())

	// A run that took the slot and claimed the job an hour ago, then died.
	_, err := fx.factorySet.UserConcurrencySlotRegistryFactory.CreateServiceRegistry().AcquireSlot(ctx, job.UserID, job.ID, 5, time.Hour)
	c.Assert(err, qt.IsNil)
	claimed, err := jobs.ClaimPending(ctx, job.ID, time.Now().Add(-time.Hour))
	c.Assert(err, qt.IsNil)
	c.Assert(claimed, qt.IsTrue)

	out, err := svc.ResetStaleProcessingJobs(ctx, 10*time.Minute)
	c.Assert(err, qt.IsNil)
	c.Assert(out, qt.Equals, registry.StalledJobs{Requeued: 1})
	assertNoPGSlots(c, fx)

	c.Assert(svc.ProcessThumbnailGeneration(ctx, job.ID), qt.IsNil)
	got, err := jobs.Get(ctx, job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.Status, qt.Equals, models.ThumbnailStatusCompleted)
	c.Assert(got.AttemptCount, qt.Equals, 1)
	assertNoPGSlots(c, fx)
}
