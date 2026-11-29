package postgres_test

import (
	"context"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/jmoiron/sqlx"
	_ "github.com/lib/pq"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres"
	"go.5x5.cz/inventario/services"
)

// A miss has to arrive as registry.ErrNotFound: the API layer's error mapping
// keys on the sentinel, so a raw driver error becomes a 500 for a question
// with a legitimate "no" answer.
func TestThumbnailGenerationJobRegistry_GetJobByFileID_NotFound(t *testing.T) {
	c := qt.New(t)

	_, cleanup := setupTestRegistrySet(t)
	defer cleanup()

	db, err := sqlx.Open("postgres", skipIfNoPostgreSQL(t))
	c.Assert(err, qt.IsNil)
	defer db.Close()
	c.Assert(db.Ping(), qt.IsNil)

	// Service registry, because the thumbnail worker runs with no tenant in
	// context.
	jobRegistry := postgres.NewFactorySet(db).ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()

	job, err := jobRegistry.GetJobByFileID(context.Background(), "non-existent-file-id")
	c.Assert(err, qt.ErrorIs, registry.ErrNotFound)
	c.Assert(job, qt.IsNil)
}

// A job left in processing past the bound counts a failed attempt: it goes
// back to pending, or fails when that was its last attempt, and the same
// statement deletes its concurrency slot (#3134). A job that entered
// processing recently, and a job in any other status, keep their row and
// their slot.
func TestThumbnailGenerationJobRegistry_ResetStaleProcessingJobs(t *testing.T) {
	c := qt.New(t)
	fx := newFileLinkPGFixture(t)
	reg := fx.set.ThumbnailGenerationJobRegistry
	svc := fx.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	slots := fx.factorySet.UserConcurrencySlotRegistryFactory.CreateServiceRegistry()

	hourAgo := time.Now().Add(-time.Hour)
	create := func(name string, status models.ThumbnailGenerationStatus, attempts int, updatedAt time.Time) string {
		file := fx.file(c, name, 1)
		job, err := reg.Create(fx.ctx, models.ThumbnailGenerationJob{
			FileID:       file.ID,
			Status:       status,
			AttemptCount: attempts,
			MaxAttempts:  3,
			CreatedAt:    updatedAt,
			UpdatedAt:    updatedAt,
		})
		c.Assert(err, qt.IsNil)
		_, err = fx.set.UserConcurrencySlotRegistry.Create(fx.ctx, models.UserConcurrencySlot{JobID: job.ID, Status: models.SlotStatusActive})
		c.Assert(err, qt.IsNil)
		return job.ID
	}
	stale := create("stale", models.ThumbnailStatusProcessing, 0, hourAgo)
	lastAttempt := create("last-attempt", models.ThumbnailStatusProcessing, 2, hourAgo)
	running := create("running", models.ThumbnailStatusProcessing, 0, time.Now())
	failed := create("failed", models.ThumbnailStatusFailed, 3, hourAgo)

	out, err := svc.ResetStaleProcessingJobs(fx.ctx, 10*time.Minute, "the run stopped")
	c.Assert(err, qt.IsNil)
	c.Assert(out, qt.Equals, registry.StalledJobs{Requeued: 1, Failed: 1})

	held, err := slots.GetUserSlots(fx.ctx, fx.user.ID)
	c.Assert(err, qt.IsNil)
	slotJobs := map[string]bool{}
	for _, slot := range held {
		slotJobs[slot.JobID] = true
	}

	for _, tc := range []struct {
		name     string
		id       string
		status   models.ThumbnailGenerationStatus
		attempts int
		settled  bool
	}{
		{"stale", stale, models.ThumbnailStatusPending, 1, true},
		{"last attempt", lastAttempt, models.ThumbnailStatusFailed, 3, true},
		{"running", running, models.ThumbnailStatusProcessing, 0, false},
		{"failed", failed, models.ThumbnailStatusFailed, 3, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			job, err := svc.Get(fx.ctx, tc.id)
			c.Assert(err, qt.IsNil)
			c.Assert(job.Status, qt.Equals, tc.status)
			c.Assert(job.AttemptCount, qt.Equals, tc.attempts)
			c.Assert(job.ErrorMessage == "the run stopped", qt.Equals, tc.settled)
			c.Assert(job.ProcessingCompletedAt != nil, qt.Equals, tc.settled)
			c.Assert(slotJobs[tc.id], qt.Equals, !tc.settled, qt.Commentf("slot kept"))
		})
	}
}

// ClaimPending moves a pending job to processing and sets its
// processing_started_at and updated_at to the claim time. A job that is not
// pending, the claimed one included, and a job that does not exist are not
// claimed and not changed.
func TestThumbnailGenerationJobRegistry_ClaimPending(t *testing.T) {
	c := qt.New(t)
	fx := newFileLinkPGFixture(t)
	reg := fx.set.ThumbnailGenerationJobRegistry
	svc := fx.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()

	hourAgo := time.Now().Add(-time.Hour)
	create := func(name string, status models.ThumbnailGenerationStatus) string {
		file := fx.file(c, name, 1)
		job, err := reg.Create(fx.ctx, models.ThumbnailGenerationJob{
			FileID:      file.ID,
			Status:      status,
			MaxAttempts: 3,
			CreatedAt:   hourAgo,
			UpdatedAt:   hourAgo,
		})
		c.Assert(err, qt.IsNil)
		return job.ID
	}
	pending := create("claim-pending", models.ThumbnailStatusPending)
	completed := create("claim-completed", models.ThumbnailStatusCompleted)

	at := time.Date(2026, 11, 29, 10, 0, 0, 123456789, time.UTC)
	want := models.DBTime(at)
	claimed, err := svc.ClaimPending(fx.ctx, pending, at)
	c.Assert(err, qt.IsNil)
	c.Assert(claimed, qt.IsTrue)
	assertPGClaimedAt(c, svc, fx.ctx, pending, want)

	for _, tc := range []struct {
		name string
		id   string
	}{
		{"claimed already", pending},
		{"completed", completed},
		{"missing", "no-such-job"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			claimed, err := svc.ClaimPending(fx.ctx, tc.id, at.Add(time.Minute))
			c.Assert(err, qt.IsNil)
			c.Assert(claimed, qt.IsFalse)
		})
	}

	assertPGClaimedAt(c, svc, fx.ctx, pending, want)
	job, err := svc.Get(fx.ctx, completed)
	c.Assert(err, qt.IsNil)
	c.Assert(job.Status, qt.Equals, models.ThumbnailStatusCompleted)
	c.Assert(job.ProcessingStartedAt, qt.IsNil)
}

func assertPGClaimedAt(c *qt.C, svc registry.ThumbnailGenerationJobRegistry, ctx context.Context, id string, want time.Time) {
	c.Helper()
	job, err := svc.Get(ctx, id)
	c.Assert(err, qt.IsNil)
	c.Assert(job.Status, qt.Equals, models.ThumbnailStatusProcessing)
	c.Assert(job.ProcessingStartedAt, qt.IsNotNil)
	c.Assert(job.ProcessingStartedAt.Equal(want), qt.IsTrue, qt.Commentf("processing_started_at %s, want %s", *job.ProcessingStartedAt, want))
	c.Assert(job.UpdatedAt.Equal(want), qt.IsTrue, qt.Commentf("updated_at %s, want %s", job.UpdatedAt, want))
}

// Of several callers that claim the same job at once, one gets it: the
// condition is part of the UPDATE, so the losers match no row.
func TestThumbnailGenerationJobRegistry_ClaimPendingRace(t *testing.T) {
	c := qt.New(t)
	fx := newFileLinkPGFixture(t)
	svc := fx.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	job, err := fx.set.ThumbnailGenerationJobRegistry.Create(fx.ctx, models.ThumbnailGenerationJob{
		FileID:      fx.file(c, "claim-raced", 1).ID,
		Status:      models.ThumbnailStatusPending,
		MaxAttempts: 3,
	})
	c.Assert(err, qt.IsNil)

	const callers = 8
	results := make(chan error, callers)
	var won atomic.Int32
	var wg sync.WaitGroup
	for range callers {
		wg.Go(func() {
			claimed, err := svc.ClaimPending(fx.ctx, job.ID, time.Now())
			if claimed {
				won.Add(1)
			}
			results <- err
		})
	}
	wg.Wait()
	close(results)

	for err := range results {
		c.Assert(err, qt.IsNil)
	}
	c.Assert(won.Load(), qt.Equals, int32(1))
}

// The stale-job reset counts a run from its claim, not from when the job was
// created: a job claimed just now stays processing, one claimed an hour ago
// goes back to pending.
func TestThumbnailGenerationJobRegistry_ResetCountsFromTheClaim(t *testing.T) {
	c := qt.New(t)
	fx := newFileLinkPGFixture(t)
	reg := fx.set.ThumbnailGenerationJobRegistry
	svc := fx.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()

	dayAgo := time.Now().Add(-24 * time.Hour)
	claim := func(name string, at time.Time) string {
		job, err := reg.Create(fx.ctx, models.ThumbnailGenerationJob{
			FileID:      fx.file(c, name, 1).ID,
			Status:      models.ThumbnailStatusPending,
			MaxAttempts: 3,
			CreatedAt:   dayAgo,
			UpdatedAt:   dayAgo,
		})
		c.Assert(err, qt.IsNil)
		claimed, err := svc.ClaimPending(fx.ctx, job.ID, at)
		c.Assert(err, qt.IsNil)
		c.Assert(claimed, qt.IsTrue)
		return job.ID
	}
	running := claim("claim-running", time.Now())
	stale := claim("claim-stale", time.Now().Add(-time.Hour))

	out, err := svc.ResetStaleProcessingJobs(fx.ctx, 10*time.Minute, "the run stopped")
	c.Assert(err, qt.IsNil)
	c.Assert(out, qt.Equals, registry.StalledJobs{Requeued: 1})

	for id, want := range map[string]models.ThumbnailGenerationStatus{
		running: models.ThumbnailStatusProcessing,
		stale:   models.ThumbnailStatusPending,
	} {
		job, err := svc.Get(fx.ctx, id)
		c.Assert(err, qt.IsNil)
		c.Assert(job.Status, qt.Equals, want, qt.Commentf("job of file %s", job.FileID))
	}
}

// pgPausingFileRegistry holds the first file read of a thumbnail run until
// resume is closed, so a test can read the job while the run is under way. A
// run reads its file once, after it claimed the job, so the read count tells
// how many runs got that far.
type pgPausingFileRegistry struct {
	registry.FileRegistry
	reads  atomic.Int32
	paused chan struct{}
	resume chan struct{}
}

func (r *pgPausingFileRegistry) Get(ctx context.Context, id string) (*models.FileEntity, error) {
	if r.reads.Add(1) == 1 {
		close(r.paused)
		<-r.resume
	}
	return r.FileRegistry.Get(ctx, id)
}

type pgPausingFileFactory struct {
	registry.FileRegistryFactory
	files *pgPausingFileRegistry
}

func (f pgPausingFileFactory) CreateServiceRegistry() registry.FileRegistry {
	return f.files
}

// While a run works on a job, the job reads processing and is not among the
// pending ones, so a second run leaves it alone. At the end it reads
// completed (#3129).
func TestThumbnailGenerationService_Postgres_RunningJobReadsProcessing(t *testing.T) {
	c := qt.New(t)
	fx := newFileLinkPGFixture(t)
	jobs := fx.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	// fx.file is a PDF, which thumbnail generation skips, so the run succeeds
	// without a blob.
	job, err := fx.set.ThumbnailGenerationJobRegistry.Create(fx.ctx, models.ThumbnailGenerationJob{
		FileID:      fx.file(c, "run-manual", 1).ID,
		Status:      models.ThumbnailStatusPending,
		MaxAttempts: 3,
	})
	c.Assert(err, qt.IsNil)

	files := &pgPausingFileRegistry{
		FileRegistry: fx.factorySet.FileRegistryFactory.CreateServiceRegistry(),
		paused:       make(chan struct{}),
		resume:       make(chan struct{}),
	}
	var resumeOnce sync.Once
	resume := func() { resumeOnce.Do(func() { close(files.resume) }) }
	c.Cleanup(resume)
	paused := *fx.factorySet
	paused.FileRegistryFactory = pgPausingFileFactory{FileRegistryFactory: fx.factorySet.FileRegistryFactory, files: files}
	svc := services.NewThumbnailGenerationService(&paused, "memory://", services.ThumbnailGenerationConfig{
		MaxConcurrentPerUser: 5,
		RateLimitPerMinute:   50,
		SlotDuration:         5 * time.Minute,
	})
	c.Cleanup(svc.Stop)

	// A test that stops early still lets the run finish before the database
	// goes away.
	done := make(chan error, 1)
	runExited := make(chan struct{})
	go func() {
		defer close(runExited)
		done <- svc.ProcessThumbnailGeneration(context.Background(), job.ID)
	}()
	c.Cleanup(func() {
		resume()
		select {
		case <-runExited:
		case <-time.After(30 * time.Second):
		}
	})
	select {
	case <-files.paused:
	case err := <-done:
		c.Fatalf("the run ended before it read its file: %v", err)
	case <-time.After(30 * time.Second):
		c.Fatal("the run did not read its file within 30s")
	}

	running, err := jobs.Get(context.Background(), job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(running.Status, qt.Equals, models.ThumbnailStatusProcessing)
	c.Assert(running.ProcessingStartedAt, qt.IsNotNil)
	c.Assert(running.UpdatedAt.Equal(*running.ProcessingStartedAt), qt.IsTrue,
		qt.Commentf("updated_at %s, processing_started_at %s", running.UpdatedAt, *running.ProcessingStartedAt))
	pending, err := jobs.GetPendingJobs(context.Background(), 10)
	c.Assert(err, qt.IsNil)
	c.Assert(pending, qt.HasLen, 0)
	c.Assert(svc.ProcessThumbnailGeneration(context.Background(), job.ID), qt.IsNil)
	c.Assert(files.reads.Load(), qt.Equals, int32(1))

	resume()
	select {
	case err := <-done:
		c.Assert(err, qt.IsNil)
	case <-time.After(30 * time.Second):
		c.Fatal("the run did not end within 30s")
	}

	finished, err := jobs.Get(context.Background(), job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(finished.Status, qt.Equals, models.ThumbnailStatusCompleted)
	c.Assert(finished.ProcessingCompletedAt, qt.IsNotNil)
	c.Assert(finished.ProcessingStartedAt.Equal(*running.ProcessingStartedAt), qt.IsTrue)
	c.Assert(files.reads.Load(), qt.Equals, int32(1))
}
