package services_test

import (
	"context"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// pausingFileRegistry holds the first file read of a thumbnail run until
// Resume is called, so a test can read the job while the run is under way. A
// run reads its file once, after it claimed the job, so the read count tells
// how many runs got that far.
type pausingFileRegistry struct {
	registry.FileRegistry
	reads      atomic.Int32
	paused     chan struct{}
	resume     chan struct{}
	resumeOnce sync.Once
}

func (r *pausingFileRegistry) Get(ctx context.Context, id string) (*models.FileEntity, error) {
	if r.reads.Add(1) == 1 {
		close(r.paused)
		<-r.resume
	}
	return r.FileRegistry.Get(ctx, id)
}

func (r *pausingFileRegistry) Resume() {
	r.resumeOnce.Do(func() { close(r.resume) })
}

type pausingFileFactory struct {
	registry.FileRegistryFactory
	files *pausingFileRegistry
}

func (f pausingFileFactory) CreateServiceRegistry() registry.FileRegistry {
	return f.files
}

// document adds a PDF to the fixture's group. Thumbnail generation skips a
// type it does not render, so a run of the PDF's job succeeds without a blob.
func (f *thumbnailFixture) document(c *qt.C) *models.FileEntity {
	c.Helper()
	return must.Must(f.fs.FileRegistryFactory.CreateServiceRegistry().Create(context.Background(), models.FileEntity{
		TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{
			TenantID:        f.file.TenantID,
			GroupID:         f.file.GroupID,
			CreatedByUserID: f.file.CreatedByUserID,
		},
		File:  &models.File{Path: "manual", OriginalPath: "manual.pdf", Ext: ".pdf", MIMEType: "application/pdf"},
		Title: "Manual",
	}))
}

// pauseFileReads makes the next thumbnail run stop at its file read until
// Resume. It is called after the job is requested, because the request reads
// the file too.
func (f *thumbnailFixture) pauseFileReads(c *qt.C) *pausingFileRegistry {
	c.Helper()
	files := &pausingFileRegistry{
		FileRegistry: f.fs.FileRegistryFactory.CreateServiceRegistry(),
		paused:       make(chan struct{}),
		resume:       make(chan struct{}),
	}
	f.fs.FileRegistryFactory = pausingFileFactory{FileRegistryFactory: f.fs.FileRegistryFactory, files: files}
	c.Cleanup(files.Resume)
	return files
}

// startRun runs the job in the background and returns once the run is paused
// at its file read. The channel delivers the run's result. A test that stops
// early still lets the run finish before the next test starts.
func (f *thumbnailFixture) startRun(c *qt.C, files *pausingFileRegistry, jobID string) <-chan error {
	c.Helper()
	done := make(chan error, 1)
	finished := make(chan struct{})
	go func() {
		defer close(finished)
		done <- f.service.ProcessThumbnailGeneration(context.Background(), jobID)
	}()
	c.Cleanup(func() {
		files.Resume()
		select {
		case <-finished:
		case <-time.After(5 * time.Second):
		}
	})
	select {
	case <-files.paused:
	case err := <-done:
		c.Fatalf("the run ended before it read its file: %v", err)
	case <-time.After(5 * time.Second):
		c.Fatal("the run did not read its file within 5s")
	}
	return done
}

func waitForRun(c *qt.C, done <-chan error) error {
	c.Helper()
	select {
	case err := <-done:
		return err
	case <-time.After(5 * time.Second):
		c.Fatal("the run did not end within 5s")
		return nil
	}
}

// While a run works on a job, the job reads processing, and its updated_at is
// the time the run claimed it, which the stale-job reset counts from. At the
// end the job reads completed, without the error of an earlier attempt
// (#3129).
func TestThumbnailGenerationService_RunningJobReadsProcessing(t *testing.T) {
	c := qt.New(t)
	f := newThumbnailFixture(c)
	job := must.Must(f.service.RequestThumbnailGeneration(f.reqCtx, f.document(c).ID))
	jobs := f.fs.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	job.AttemptCount = 1
	job.ErrorMessage = "failed to generate thumbnails: earlier attempt"
	job = must.Must(jobs.Update(context.Background(), *job))
	files := f.pauseFileReads(c)

	done := f.startRun(c, files, job.ID)

	running, err := jobs.Get(context.Background(), job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(running.Status, qt.Equals, models.ThumbnailStatusProcessing)
	c.Assert(running.ProcessingStartedAt, qt.IsNotNil)
	c.Assert(running.UpdatedAt.Equal(*running.ProcessingStartedAt), qt.IsTrue,
		qt.Commentf("updated_at %s, processing_started_at %s", running.UpdatedAt, *running.ProcessingStartedAt))

	files.Resume()
	c.Assert(waitForRun(c, done), qt.IsNil)

	finished, err := jobs.Get(context.Background(), job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(finished.Status, qt.Equals, models.ThumbnailStatusCompleted)
	c.Assert(finished.ErrorMessage, qt.Equals, "")
	c.Assert(finished.AttemptCount, qt.Equals, 1)
	c.Assert(finished.ProcessingCompletedAt, qt.IsNotNil)
	c.Assert(finished.ProcessingStartedAt.Equal(*running.ProcessingStartedAt), qt.IsTrue)
}

// claimedAfterReadJobs hands out the job as it reads it and then claims it,
// as another run does that claims the job between this run's read and its
// claim.
type claimedAfterReadJobs struct {
	registry.ThumbnailGenerationJobRegistry
}

func (r claimedAfterReadJobs) Get(ctx context.Context, id string) (*models.ThumbnailGenerationJob, error) {
	job, err := r.ThumbnailGenerationJobRegistry.Get(ctx, id)
	if err != nil {
		return nil, err
	}
	if _, err := r.ClaimPending(ctx, id, time.Now()); err != nil {
		return nil, err
	}
	return job, nil
}

type claimedAfterReadFactory struct {
	registry.ThumbnailGenerationJobRegistryFactory
}

func (f claimedAfterReadFactory) CreateServiceRegistry() registry.ThumbnailGenerationJobRegistry {
	return claimedAfterReadJobs{ThumbnailGenerationJobRegistry: f.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()}
}

// A run that read the job as pending, but lost the claim to another run,
// stops: it reads no file, leaves the job to the other run and gives back its
// concurrency slot.
func TestThumbnailGenerationService_RunThatLosesTheClaimStops(t *testing.T) {
	c := qt.New(t)
	f := newThumbnailFixture(c)
	job := must.Must(f.service.RequestThumbnailGeneration(f.reqCtx, f.document(c).ID))
	jobs := f.fs.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	files := f.pauseFileReads(c)
	files.Resume() // nothing pauses; the reads are only counted
	f.fs.ThumbnailGenerationJobRegistryFactory = claimedAfterReadFactory{ThumbnailGenerationJobRegistryFactory: f.fs.ThumbnailGenerationJobRegistryFactory}

	c.Assert(f.service.ProcessThumbnailGeneration(context.Background(), job.ID), qt.IsNil)

	c.Assert(files.reads.Load(), qt.Equals, int32(0))
	got, err := jobs.Get(context.Background(), job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.Status, qt.Equals, models.ThumbnailStatusProcessing)
	c.Assert(got.AttemptCount, qt.Equals, 0)
	slots, err := f.fs.UserConcurrencySlotRegistryFactory.CreateServiceRegistry().GetUserSlots(context.Background(), job.UserID)
	c.Assert(err, qt.IsNil)
	c.Assert(slots, qt.HasLen, 0)
}

// A poll while a job runs does not start it again: the job is not among the
// pending ones, and a second run of it ends before it reads the file (#3129).
func TestThumbnailGenerationService_SecondRunLeavesARunningJobAlone(t *testing.T) {
	c := qt.New(t)
	f := newThumbnailFixture(c)
	job := must.Must(f.service.RequestThumbnailGeneration(f.reqCtx, f.document(c).ID))
	files := f.pauseFileReads(c)

	done := f.startRun(c, files, job.ID)

	pending, err := f.service.GetPendingJobs(context.Background(), 10)
	c.Assert(err, qt.IsNil)
	c.Assert(pending, qt.HasLen, 0)
	c.Assert(f.service.ProcessThumbnailGeneration(context.Background(), job.ID), qt.IsNil)
	c.Assert(files.reads.Load(), qt.Equals, int32(1))

	files.Resume()
	c.Assert(waitForRun(c, done), qt.IsNil)
	c.Assert(files.reads.Load(), qt.Equals, int32(1))
}

// A run that fails on the job's last attempt leaves it failed; until the run
// writes that, the job reads processing.
func TestThumbnailGenerationService_FailedRunReadsFailed(t *testing.T) {
	c := qt.New(t)
	f := newThumbnailFixture(c)
	jobs := f.fs.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	job := must.Must(f.service.RequestThumbnailGeneration(f.reqCtx, f.file.ID))
	job.MaxAttempts = 1
	job = must.Must(jobs.Update(context.Background(), *job))
	files := f.pauseFileReads(c)

	done := f.startRun(c, files, job.ID)

	running, err := jobs.Get(context.Background(), job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(running.Status, qt.Equals, models.ThumbnailStatusProcessing)

	files.Resume()
	c.Assert(waitForRun(c, done), qt.IsNotNil)

	failed, err := jobs.Get(context.Background(), job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(failed.Status, qt.Equals, models.ThumbnailStatusFailed)
	c.Assert(failed.AttemptCount, qt.Equals, 1)
	c.Assert(failed.ErrorMessage, qt.Not(qt.Equals), "")
	c.Assert(failed.ProcessingCompletedAt, qt.IsNotNil)
}
