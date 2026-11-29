package memory_test

import (
	"context"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
)

// A job left in processing past the bound counts a failed attempt: it goes
// back to pending, or fails when that was its last attempt, and its
// concurrency slot is deleted (#3134). A job that entered processing
// recently, and a job in any other status, keep their row and their slot.
func TestThumbnailGenerationJobRegistry_ResetStaleProcessingJobs(t *testing.T) {
	c := qt.New(t)
	ctx := fileLinkTestContext(c, "group-thumbnails")
	factory := memory.NewThumbnailGenerationJobRegistryFactory()
	slotFactory := memory.NewUserConcurrencySlotRegistryFactory()
	factory.SetConcurrencySlotFactory(slotFactory)
	reg := factory.MustCreateUserRegistry(ctx)
	svc := factory.CreateServiceRegistry()
	slots := slotFactory.CreateServiceRegistry()

	hourAgo := time.Now().Add(-time.Hour)
	create := func(fileID string, status models.ThumbnailGenerationStatus, attempts int, updatedAt time.Time) string {
		job, err := reg.Create(ctx, models.ThumbnailGenerationJob{
			FileID:       fileID,
			Status:       status,
			AttemptCount: attempts,
			MaxAttempts:  3,
			CreatedAt:    updatedAt,
			UpdatedAt:    updatedAt,
		})
		c.Assert(err, qt.IsNil)
		_, err = slots.AcquireSlot(ctx, "user-1", job.ID, 10, time.Hour)
		c.Assert(err, qt.IsNil)
		return job.ID
	}
	stale := create("file-stale", models.ThumbnailStatusProcessing, 0, hourAgo)
	lastAttempt := create("file-last-attempt", models.ThumbnailStatusProcessing, 2, hourAgo)
	running := create("file-running", models.ThumbnailStatusProcessing, 0, time.Now())
	failed := create("file-failed", models.ThumbnailStatusFailed, 3, hourAgo)

	out, err := svc.ResetStaleProcessingJobs(ctx, 10*time.Minute, "the run stopped")
	c.Assert(err, qt.IsNil)
	c.Assert(out, qt.Equals, registry.StalledJobs{Requeued: 1, Failed: 1})

	held, err := slots.GetUserSlots(ctx, "user-1")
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
			job, err := svc.Get(ctx, tc.id)
			c.Assert(err, qt.IsNil)
			c.Assert(job.Status, qt.Equals, tc.status)
			c.Assert(job.AttemptCount, qt.Equals, tc.attempts)
			c.Assert(job.ErrorMessage == "the run stopped", qt.Equals, tc.settled)
			c.Assert(job.ProcessingCompletedAt != nil, qt.Equals, tc.settled)
			c.Assert(slotJobs[tc.id], qt.Equals, !tc.settled, qt.Commentf("slot kept"))
		})
	}
	pending, err := svc.GetPendingJobs(ctx, 10)
	c.Assert(err, qt.IsNil)
	c.Assert(pending, qt.HasLen, 1)
	c.Assert(pending[0].ID, qt.Equals, stale)
}

// ClaimPending moves a pending job to processing and sets its
// processing_started_at and updated_at to the claim time. A job that is not
// pending, the claimed one included, and a job that does not exist are not
// claimed and not changed.
func TestThumbnailGenerationJobRegistry_ClaimPending(t *testing.T) {
	c := qt.New(t)
	ctx := fileLinkTestContext(c, "group-thumbnails")
	factory := memory.NewThumbnailGenerationJobRegistryFactory()
	reg := factory.MustCreateUserRegistry(ctx)
	svc := factory.CreateServiceRegistry()

	hourAgo := time.Now().Add(-time.Hour)
	create := func(fileID string, status models.ThumbnailGenerationStatus) string {
		job, err := reg.Create(ctx, models.ThumbnailGenerationJob{
			FileID:      fileID,
			Status:      status,
			MaxAttempts: 3,
			CreatedAt:   hourAgo,
			UpdatedAt:   hourAgo,
		})
		c.Assert(err, qt.IsNil)
		return job.ID
	}
	pending := create("file-pending", models.ThumbnailStatusPending)
	completed := create("file-completed", models.ThumbnailStatusCompleted)

	at := time.Date(2026, 11, 29, 10, 0, 0, 123456789, time.UTC)
	want := models.DBTime(at)
	claimed, err := svc.ClaimPending(ctx, pending, at)
	c.Assert(err, qt.IsNil)
	c.Assert(claimed, qt.IsTrue)
	assertClaimedAt(c, svc, ctx, pending, want)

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
			claimed, err := svc.ClaimPending(ctx, tc.id, at.Add(time.Minute))
			c.Assert(err, qt.IsNil)
			c.Assert(claimed, qt.IsFalse)
		})
	}

	assertClaimedAt(c, svc, ctx, pending, want)
	job, err := svc.Get(ctx, completed)
	c.Assert(err, qt.IsNil)
	c.Assert(job.Status, qt.Equals, models.ThumbnailStatusCompleted)
	c.Assert(job.ProcessingStartedAt, qt.IsNil)
}

func assertClaimedAt(c *qt.C, svc registry.ThumbnailGenerationJobRegistry, ctx context.Context, id string, want time.Time) {
	c.Helper()
	job, err := svc.Get(ctx, id)
	c.Assert(err, qt.IsNil)
	c.Assert(job.Status, qt.Equals, models.ThumbnailStatusProcessing)
	c.Assert(job.ProcessingStartedAt, qt.IsNotNil)
	c.Assert(job.ProcessingStartedAt.Equal(want), qt.IsTrue, qt.Commentf("processing_started_at %s, want %s", *job.ProcessingStartedAt, want))
	c.Assert(job.UpdatedAt.Equal(want), qt.IsTrue, qt.Commentf("updated_at %s, want %s", job.UpdatedAt, want))
}

// Of several callers that claim the same job at once, one gets it.
func TestThumbnailGenerationJobRegistry_ClaimPendingRace(t *testing.T) {
	c := qt.New(t)
	ctx := fileLinkTestContext(c, "group-thumbnails")
	factory := memory.NewThumbnailGenerationJobRegistryFactory()
	svc := factory.CreateServiceRegistry()
	job, err := factory.MustCreateUserRegistry(ctx).Create(ctx, models.ThumbnailGenerationJob{
		FileID:      "file-raced",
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
			claimed, err := svc.ClaimPending(ctx, job.ID, time.Now())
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
	ctx := fileLinkTestContext(c, "group-thumbnails")
	factory := memory.NewThumbnailGenerationJobRegistryFactory()
	reg := factory.MustCreateUserRegistry(ctx)
	svc := factory.CreateServiceRegistry()

	dayAgo := time.Now().Add(-24 * time.Hour)
	claim := func(fileID string, at time.Time) string {
		job, err := reg.Create(ctx, models.ThumbnailGenerationJob{
			FileID:      fileID,
			Status:      models.ThumbnailStatusPending,
			MaxAttempts: 3,
			CreatedAt:   dayAgo,
			UpdatedAt:   dayAgo,
		})
		c.Assert(err, qt.IsNil)
		claimed, err := svc.ClaimPending(ctx, job.ID, at)
		c.Assert(err, qt.IsNil)
		c.Assert(claimed, qt.IsTrue)
		return job.ID
	}
	running := claim("file-running", time.Now())
	stale := claim("file-stale", time.Now().Add(-time.Hour))

	out, err := svc.ResetStaleProcessingJobs(ctx, 10*time.Minute, "the run stopped")
	c.Assert(err, qt.IsNil)
	c.Assert(out, qt.Equals, registry.StalledJobs{Requeued: 1})

	for id, want := range map[string]models.ThumbnailGenerationStatus{
		running: models.ThumbnailStatusProcessing,
		stale:   models.ThumbnailStatusPending,
	} {
		job, err := svc.Get(ctx, id)
		c.Assert(err, qt.IsNil)
		c.Assert(job.Status, qt.Equals, want, qt.Commentf("job of %s", job.FileID))
	}
}
