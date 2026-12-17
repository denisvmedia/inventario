package postgres_test

import (
	"context"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/errx"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// pgBarrierFileRegistry holds every file read until want reads wait at once,
// or until release is closed. A run reads its file after it took its slot and
// claimed its job, so the reads that wait together are runs that hold slots
// together.
type pgBarrierFileRegistry struct {
	registry.FileRegistry
	want        int
	arrived     atomic.Int32
	all         chan struct{}
	release     chan struct{}
	releaseOnce sync.Once
}

func (r *pgBarrierFileRegistry) Get(ctx context.Context, id string) (*models.FileEntity, error) {
	if int(r.arrived.Add(1)) == r.want {
		close(r.all)
	}
	select {
	case <-r.all:
	case <-r.release:
	}
	return r.FileRegistry.Get(ctx, id)
}

func (r *pgBarrierFileRegistry) Release() {
	r.releaseOnce.Do(func() { close(r.release) })
}

// Thumbnail runs of two users, and two runs of one user under the per-user
// cap, hold their concurrency slots at the same time. Every slot has an id of
// its own, so the slots of different runs do not collide (#3143).
func TestThumbnailGenerationService_Postgres_RunsHoldSlotsSideBySide(t *testing.T) {
	c := qt.New(t)
	fx := newFileLinkPGFixture(t)
	ctx := context.Background()
	jobs := fx.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
	other := createPGTenantUser(c, fx.factorySet, fx.user.TenantID, "second-thumbs@example.com")

	// fx.file is a PDF, which thumbnail generation skips, so a run succeeds
	// without a blob.
	otherJob, err := jobs.Create(ctx, models.ThumbnailGenerationJob{
		TenantUserAwareEntityID: models.TenantUserAwareEntityID{TenantID: fx.user.TenantID, UserID: other.ID},
		FileID:                  fx.file(c, "side-by-side-other", 1).ID,
		Status:                  models.ThumbnailStatusPending,
		MaxAttempts:             3,
	})
	c.Assert(err, qt.IsNil)
	runs := []*models.ThumbnailGenerationJob{
		pgPendingJob(c, fx, "side-by-side-1", 3),
		pgPendingJob(c, fx, "side-by-side-2", 3),
		otherJob,
	}

	files := &pgBarrierFileRegistry{
		FileRegistry: fx.factorySet.FileRegistryFactory.CreateServiceRegistry(),
		want:         len(runs),
		all:          make(chan struct{}),
		release:      make(chan struct{}),
	}
	svc := newPGThumbnailService(c, fx, files)

	results := make(chan error, len(runs))
	var wg sync.WaitGroup
	for _, job := range runs {
		wg.Go(func() { results <- svc.ProcessThumbnailGeneration(ctx, job.ID) })
	}
	// A test that stops early still lets the runs finish before the database
	// goes away.
	c.Cleanup(func() {
		files.Release()
		wg.Wait()
	})

	select {
	case <-files.all:
	case <-time.After(30 * time.Second):
		c.Fatalf("%d of %d runs held a slot at the same time", files.arrived.Load(), len(runs))
	}
	wg.Wait()
	close(results)
	for err := range results {
		c.Assert(err, qt.IsNil)
	}
	for _, job := range runs {
		got, err := jobs.Get(ctx, job.ID)
		c.Assert(err, qt.IsNil)
		c.Assert(got.Status, qt.Equals, models.ThumbnailStatusCompleted, qt.Commentf("job of file %s", job.FileID))
	}
	assertNoPGSlots(c, fx)
}

// pgGatedFileRegistry holds the first file read until Resume, then fails it
// with err when err is set, or returns the file.
type pgGatedFileRegistry struct {
	registry.FileRegistry
	err        error
	reading    chan struct{}
	resume     chan struct{}
	readOnce   sync.Once
	resumeOnce sync.Once
}

func (r *pgGatedFileRegistry) Get(ctx context.Context, id string) (*models.FileEntity, error) {
	r.readOnce.Do(func() {
		close(r.reading)
		<-r.resume
	})
	if r.err != nil {
		return nil, r.err
	}
	return r.FileRegistry.Get(ctx, id)
}

func (r *pgGatedFileRegistry) Resume() {
	r.resumeOnce.Do(func() { close(r.resume) })
}

// A run still working when the stale-job reset settles its job, and the job's
// next run claims it, records no outcome over the next run's claim and does
// not release the next run's slot, whether it completes or fails. Its context
// has no deadline, so no timeout stops its writes: the outcome is written only
// under the run's own claim, and the release names the run's own slot (#3143).
func TestThumbnailGenerationService_Postgres_LateRunLeavesTheNextRunAlone(t *testing.T) {
	for _, tc := range []struct {
		name   string
		err    error
		result qt.Checker
	}{
		{"the late run completes", nil, qt.IsNil},
		{"the late run fails", errx.NewSentinel("the file read failed"), qt.IsNotNil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			fx := newFileLinkPGFixture(t)
			ctx := context.Background()
			jobs := fx.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()
			slots := fx.factorySet.UserConcurrencySlotRegistryFactory.CreateServiceRegistry()
			job := pgPendingJob(c, fx, "late-run", 3)
			files := &pgGatedFileRegistry{
				FileRegistry: fx.factorySet.FileRegistryFactory.CreateServiceRegistry(),
				err:          tc.err,
				reading:      make(chan struct{}),
				resume:       make(chan struct{}),
			}
			svc := newPGThumbnailService(c, fx, files)

			done := make(chan error, 1)
			exited := make(chan struct{})
			go func() {
				defer close(exited)
				done <- svc.ProcessThumbnailGeneration(ctx, job.ID)
			}()
			// A test that stops early still lets the run finish before the
			// database goes away.
			c.Cleanup(func() {
				files.Resume()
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

			out, err := svc.ResetStaleProcessingJobs(ctx, -time.Minute)
			c.Assert(err, qt.IsNil)
			c.Assert(out, qt.Equals, registry.StalledJobs{Requeued: 1})
			next, err := slots.AcquireSlot(ctx, job.UserID, job.ID, 5)
			c.Assert(err, qt.IsNil)
			claimed, err := jobs.ClaimPending(ctx, job.ID, time.Now().Add(time.Minute))
			c.Assert(err, qt.IsNil)
			c.Assert(claimed, qt.IsTrue)
			underNextClaim, err := jobs.Get(ctx, job.ID)
			c.Assert(err, qt.IsNil)

			files.Resume()
			select {
			case err := <-done:
				c.Assert(err, tc.result)
			case <-time.After(30 * time.Second):
				c.Fatal("the run did not end within 30s")
			}

			got, err := jobs.Get(ctx, job.ID)
			c.Assert(err, qt.IsNil)
			c.Assert(got, qt.DeepEquals, underNextClaim)
			held, err := slots.GetUserSlots(ctx, job.UserID)
			c.Assert(err, qt.IsNil)
			c.Assert(held, qt.HasLen, 1)
			c.Assert(held[0].ID, qt.Equals, next.ID)
		})
	}
}
