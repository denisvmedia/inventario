package services_test

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"
	"github.com/prometheus/client_golang/prometheus/testutil"

	"go.5x5.cz/inventario/internal/metrics"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// ctxBoundJobs and ctxBoundSlots refuse the writes that end a run once the
// context they get has ended, as the postgres registries do. The memory
// registries ignore the context, so without them a write under the run's
// ended context would pass as well as one under its own.
type ctxBoundJobs struct {
	registry.ThumbnailGenerationJobRegistry
}

func (r ctxBoundJobs) Update(ctx context.Context, job models.ThumbnailGenerationJob) (*models.ThumbnailGenerationJob, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	return r.ThumbnailGenerationJobRegistry.Update(ctx, job)
}

func (r ctxBoundJobs) FinishClaimed(ctx context.Context, id string, claimedAt time.Time, outcome registry.ThumbnailRunOutcome) (bool, error) {
	if err := ctx.Err(); err != nil {
		return false, err
	}
	return r.ThumbnailGenerationJobRegistry.FinishClaimed(ctx, id, claimedAt, outcome)
}

func (r ctxBoundJobs) FailPending(ctx context.Context, id string, readAttemptCount int, outcome registry.ThumbnailRunOutcome) (bool, error) {
	if err := ctx.Err(); err != nil {
		return false, err
	}
	return r.ThumbnailGenerationJobRegistry.FailPending(ctx, id, readAttemptCount, outcome)
}

type ctxBoundJobFactory struct {
	registry.ThumbnailGenerationJobRegistryFactory
}

func (f ctxBoundJobFactory) CreateServiceRegistry() registry.ThumbnailGenerationJobRegistry {
	return ctxBoundJobs{ThumbnailGenerationJobRegistry: f.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()}
}

type ctxBoundSlots struct {
	registry.UserConcurrencySlotRegistry
}

func (r ctxBoundSlots) ReleaseSlot(ctx context.Context, slotID string) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	return r.UserConcurrencySlotRegistry.ReleaseSlot(ctx, slotID)
}

type ctxBoundSlotFactory struct {
	registry.UserConcurrencySlotRegistryFactory
}

func (f ctxBoundSlotFactory) CreateServiceRegistry() registry.UserConcurrencySlotRegistry {
	return ctxBoundSlots{UserConcurrencySlotRegistry: f.UserConcurrencySlotRegistryFactory.CreateServiceRegistry()}
}

// slowFileRegistry holds every file read until the reader's context ends, as
// in a run that outlasts its deadline. With fail set the read then fails with
// the context's error; without it the read returns the file, as one that
// finished just as the deadline passed.
type slowFileRegistry struct {
	registry.FileRegistry
	fail bool
}

func (r slowFileRegistry) Get(ctx context.Context, id string) (*models.FileEntity, error) {
	<-ctx.Done()
	if r.fail {
		return nil, ctx.Err()
	}
	return r.FileRegistry.Get(context.WithoutCancel(ctx), id)
}

// gatedFileRegistry holds the file read until release is closed, then fails
// it with the reader's context error: a run that ends when the test says so.
type gatedFileRegistry struct {
	registry.FileRegistry
	reading chan struct{}
	release chan struct{}
}

func (r gatedFileRegistry) Get(ctx context.Context, _ string) (*models.FileEntity, error) {
	close(r.reading)
	<-r.release
	return nil, ctx.Err()
}

type slowFileFactory struct {
	registry.FileRegistryFactory
	files registry.FileRegistry
}

func (f slowFileFactory) CreateServiceRegistry() registry.FileRegistry {
	return f.files
}

// slowRuns makes the fixture's runs outlast their deadline at the file read,
// and its job and slot registries refuse writes on an ended context. It is
// called after the job is requested, because the request reads the file too.
func (f *thumbnailFixture) slowRuns(fail bool) {
	f.fs.FileRegistryFactory = slowFileFactory{
		FileRegistryFactory: f.fs.FileRegistryFactory,
		files:               slowFileRegistry{FileRegistry: f.fs.FileRegistryFactory.CreateServiceRegistry(), fail: fail},
	}
	f.fs.ThumbnailGenerationJobRegistryFactory = ctxBoundJobFactory{ThumbnailGenerationJobRegistryFactory: f.fs.ThumbnailGenerationJobRegistryFactory}
	f.fs.UserConcurrencySlotRegistryFactory = ctxBoundSlotFactory{UserConcurrencySlotRegistryFactory: f.fs.UserConcurrencySlotRegistryFactory}
}

// gatedRuns is slowRuns with a file read that ends when the test closes the
// returned registry's release channel. It serves one read.
func (f *thumbnailFixture) gatedRuns() gatedFileRegistry {
	files := f.fs.FileRegistryFactory
	f.slowRuns(true)
	gate := gatedFileRegistry{
		FileRegistry: files.CreateServiceRegistry(),
		reading:      make(chan struct{}),
		release:      make(chan struct{}),
	}
	f.fs.FileRegistryFactory = slowFileFactory{FileRegistryFactory: files, files: gate}
	return gate
}

// runPastDeadline runs the job under a deadline that the slow file read
// outlasts. The memory registries the run uses before the read ignore the
// context, so the run claims the job however late it gets there.
func (f *thumbnailFixture) runPastDeadline(jobID string) error {
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Millisecond)
	defer cancel()
	return f.service.ProcessThumbnailGeneration(ctx, jobID)
}

func (f *thumbnailFixture) assertNoSlots(c *qt.C, userID string) {
	c.Helper()
	slots, err := f.fs.UserConcurrencySlotRegistryFactory.CreateServiceRegistry().GetUserSlots(context.Background(), userID)
	c.Assert(err, qt.IsNil)
	c.Assert(slots, qt.HasLen, 0)
}

// A run that its deadline cuts off records the failed attempt and gives back
// its concurrency slot, although its own context has ended. On the job's last
// attempt the job fails (#3134).
func TestThumbnailGenerationService_RunCutOffByItsDeadlineFails(t *testing.T) {
	c := qt.New(t)
	f := newThumbnailFixture(c)
	jobs := f.fs.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	job := must.Must(f.service.RequestThumbnailGeneration(f.reqCtx, f.document(c).ID))
	job.MaxAttempts = 1
	job = must.Must(jobs.Update(context.Background(), *job))
	f.slowRuns(true)

	c.Assert(f.runPastDeadline(job.ID), qt.ErrorIs, context.DeadlineExceeded)

	got, err := jobs.Get(context.Background(), job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.Status, qt.Equals, models.ThumbnailStatusFailed)
	c.Assert(got.AttemptCount, qt.Equals, 1)
	c.Assert(got.ErrorMessage, qt.Contains, context.DeadlineExceeded.Error())
	c.Assert(got.ProcessingCompletedAt, qt.IsNotNil)
	f.assertNoSlots(c, job.UserID)
}

// A run whose deadline passes after it wrote the thumbnails still records the
// job completed and gives back its slot (#3134).
func TestThumbnailGenerationService_RunPastItsDeadlineCompletes(t *testing.T) {
	c := qt.New(t)
	f := newThumbnailFixture(c)
	jobs := f.fs.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	job := must.Must(f.service.RequestThumbnailGeneration(f.reqCtx, f.document(c).ID))
	f.slowRuns(false)

	c.Assert(f.runPastDeadline(job.ID), qt.IsNil)

	got, err := jobs.Get(context.Background(), job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.Status, qt.Equals, models.ThumbnailStatusCompleted)
	c.Assert(got.AttemptCount, qt.Equals, 0)
	c.Assert(got.ProcessingCompletedAt, qt.IsNotNil)
	f.assertNoSlots(c, job.UserID)
}

// A job whose every run its deadline cuts off fails after its last attempt,
// instead of going back to the queue forever. Each run gives back its slot,
// so the next one starts at once (#3134).
func TestThumbnailGenerationService_JobThatAlwaysTimesOutFails(t *testing.T) {
	c := qt.New(t)
	f := newThumbnailFixture(c)
	jobs := f.fs.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	job := must.Must(f.service.RequestThumbnailGeneration(f.reqCtx, f.document(c).ID))
	f.slowRuns(true)

	wants := []models.ThumbnailGenerationStatus{
		models.ThumbnailStatusPending,
		models.ThumbnailStatusPending,
		models.ThumbnailStatusFailed,
	}
	c.Assert(job.MaxAttempts, qt.Equals, len(wants))
	for i, want := range wants {
		c.Assert(f.runPastDeadline(job.ID), qt.ErrorIs, context.DeadlineExceeded)
		got, err := jobs.Get(context.Background(), job.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(got.AttemptCount, qt.Equals, i+1)
		c.Assert(got.Status, qt.Equals, want, qt.Commentf("attempt %d", i+1))
		f.assertNoSlots(c, job.UserID)
	}
}

// deadRun leaves the job as a run does that took its slot and claimed the job
// at claimedAt, then died without recording an outcome or releasing the slot.
// It returns the slot.
func (f *thumbnailFixture) deadRun(c *qt.C, job *models.ThumbnailGenerationJob, claimedAt time.Time) *models.UserConcurrencySlot {
	c.Helper()
	ctx := context.Background()
	slot, err := f.fs.UserConcurrencySlotRegistryFactory.CreateServiceRegistry().AcquireSlot(ctx, job.UserID, job.ID, 5)
	c.Assert(err, qt.IsNil)
	claimed, err := f.fs.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry().ClaimPending(ctx, job.ID, claimedAt)
	c.Assert(err, qt.IsNil)
	c.Assert(claimed, qt.IsTrue)
	return slot
}

// The stale-job reset counts the dead run as an attempt and gives back its
// slot, so the job it puts back in the queue runs on the next poll (#3134).
func TestThumbnailGenerationService_ResetFreesTheDeadRunsSlot(t *testing.T) {
	c := qt.New(t)
	f := newThumbnailFixture(c)
	ctx := context.Background()
	jobs := f.fs.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	job := must.Must(f.service.RequestThumbnailGeneration(f.reqCtx, f.document(c).ID))
	f.deadRun(c, job, time.Now().Add(-time.Hour))

	out, err := f.service.ResetStaleProcessingJobs(ctx, 10*time.Minute)
	c.Assert(err, qt.IsNil)
	c.Assert(out, qt.Equals, registry.StalledJobs{Requeued: 1})
	f.assertNoSlots(c, job.UserID)

	c.Assert(f.service.ProcessThumbnailGeneration(ctx, job.ID), qt.IsNil)
	got, err := jobs.Get(ctx, job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.Status, qt.Equals, models.ThumbnailStatusCompleted)
	c.Assert(got.AttemptCount, qt.Equals, 1)
}

// A run that ends long after its deadline, by when the stale-job reset may
// have settled its job and another run claimed it, writes nothing: the job
// keeps the newer run's claim and the newer run keeps its slot (#3134).
func TestThumbnailGenerationService_RunLongPastItsDeadlineLeavesTheNextRunAlone(t *testing.T) {
	c := qt.New(t)
	f := newThumbnailFixture(c)
	ctx := context.Background()
	jobs := f.fs.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	job := must.Must(f.service.RequestThumbnailGeneration(f.reqCtx, f.document(c).ID))
	gate := f.gatedRuns()

	// The run's deadline passed a minute ago, longer than its closing writes
	// may take. The memory registries it uses before the file read ignore
	// the context, so it still takes a slot and claims the job.
	runCtx, cancel := context.WithDeadline(ctx, time.Now().Add(-time.Minute))
	defer cancel()
	done := make(chan error, 1)
	go func() { done <- f.service.ProcessThumbnailGeneration(runCtx, job.ID) }()
	<-gate.reading

	// The cleanup settles the job and frees its slot; the next run takes a
	// slot and claims the job.
	out, err := f.service.ResetStaleProcessingJobs(ctx, -time.Minute)
	c.Assert(err, qt.IsNil)
	c.Assert(out, qt.Equals, registry.StalledJobs{Requeued: 1})
	f.deadRun(c, job, time.Now())
	claimed := must.Must(jobs.Get(ctx, job.ID))

	close(gate.release)
	c.Assert(<-done, qt.ErrorIs, context.DeadlineExceeded)

	got, err := jobs.Get(ctx, job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got, qt.DeepEquals, claimed)
	slots, err := f.fs.UserConcurrencySlotRegistryFactory.CreateServiceRegistry().GetUserSlots(ctx, job.UserID)
	c.Assert(err, qt.IsNil)
	c.Assert(slots, qt.HasLen, 1)
}

// A run still working when the stale-job reset settles its job, and the job's
// next run claims it, records no outcome over the next run's claim and does
// not release the next run's slot, whether it completes or fails. Its context
// has no deadline, so no timeout stops its writes: the outcome is written only
// under the run's own claim, and the release names the run's own slot (#3143).
func TestThumbnailGenerationService_LateRunLeavesTheNextRunAlone(t *testing.T) {
	for _, tc := range []struct {
		name   string
		file   func(f *thumbnailFixture, c *qt.C) *models.FileEntity
		result qt.Checker
	}{
		{"the late run completes", (*thumbnailFixture).document, qt.IsNil},
		{"the late run fails", func(f *thumbnailFixture, _ *qt.C) *models.FileEntity { return f.file }, qt.IsNotNil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			f := newThumbnailFixture(c)
			ctx := context.Background()
			jobs := f.fs.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
			job := must.Must(f.service.RequestThumbnailGeneration(f.reqCtx, tc.file(f, c).ID))
			files := f.pauseFileReads(c)
			done := f.startRun(c, files, job.ID)

			out, err := f.service.ResetStaleProcessingJobs(ctx, -time.Minute)
			c.Assert(err, qt.IsNil)
			c.Assert(out, qt.Equals, registry.StalledJobs{Requeued: 1})
			next := f.deadRun(c, job, time.Now().Add(time.Minute))
			claimed := must.Must(jobs.Get(ctx, job.ID))

			files.Resume()
			c.Assert(waitForRun(c, done), tc.result)

			got, err := jobs.Get(ctx, job.ID)
			c.Assert(err, qt.IsNil)
			c.Assert(got, qt.DeepEquals, claimed)
			slots, err := f.fs.UserConcurrencySlotRegistryFactory.CreateServiceRegistry().GetUserSlots(ctx, job.UserID)
			c.Assert(err, qt.IsNil)
			c.Assert(slots, qt.HasLen, 1)
			c.Assert(slots[0].ID, qt.Equals, next.ID)
		})
	}
}

// A late run on the job's last attempt fails after the stale-job reset failed
// the job for good. The reset counted the dead letter; the late run records
// nothing and counts none, so the job counts once (#3143).
func TestThumbnailGenerationService_LateRunOnTheLastAttemptCountsNoDeadLetter(t *testing.T) {
	c := qt.New(t)
	f := newThumbnailFixture(c)
	ctx := context.Background()
	jobs := f.fs.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	job := must.Must(f.service.RequestThumbnailGeneration(f.reqCtx, f.file.ID))
	job.AttemptCount = job.MaxAttempts - 1
	job = must.Must(jobs.Update(ctx, *job))
	counter := metrics.JobsDeadLetteredFor(string(models.WorkerTypeThumbnail))
	before := testutil.ToFloat64(counter)
	files := f.pauseFileReads(c)
	done := f.startRun(c, files, job.ID)

	out, err := f.service.ResetStaleProcessingJobs(ctx, -time.Minute)
	c.Assert(err, qt.IsNil)
	c.Assert(out, qt.Equals, registry.StalledJobs{Failed: 1})
	settled := must.Must(jobs.Get(ctx, job.ID))

	files.Resume()
	c.Assert(waitForRun(c, done), qt.IsNotNil)

	c.Assert(testutil.ToFloat64(counter)-before, qt.Equals, float64(1))
	got, err := jobs.Get(ctx, job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got, qt.DeepEquals, settled)
}

// A dead run on the job's last attempt fails the job for good, and the
// dead-letter counter goes up for it (#3134).
func TestThumbnailGenerationService_ResetFailsTheLastAttempt(t *testing.T) {
	c := qt.New(t)
	f := newThumbnailFixture(c)
	ctx := context.Background()
	jobs := f.fs.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	job := must.Must(f.service.RequestThumbnailGeneration(f.reqCtx, f.document(c).ID))
	job.AttemptCount = job.MaxAttempts - 1
	job = must.Must(jobs.Update(ctx, *job))
	f.deadRun(c, job, time.Now().Add(-time.Hour))
	counter := metrics.JobsDeadLetteredFor(string(models.WorkerTypeThumbnail))
	before := testutil.ToFloat64(counter)

	out, err := f.service.ResetStaleProcessingJobs(ctx, 10*time.Minute)
	c.Assert(err, qt.IsNil)
	c.Assert(out, qt.Equals, registry.StalledJobs{Failed: 1})
	c.Assert(testutil.ToFloat64(counter)-before, qt.Equals, float64(1))
	f.assertNoSlots(c, job.UserID)

	got, err := jobs.Get(ctx, job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.AwaitsOperator(), qt.IsTrue)
	c.Assert(got.AttemptCount, qt.Equals, job.MaxAttempts)
	c.Assert(got.ErrorMessage, qt.Equals, services.StalledThumbnailJobError)
}
