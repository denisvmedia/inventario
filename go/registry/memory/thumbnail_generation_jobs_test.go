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

// A job left in processing past the bound goes back to pending; a job that
// entered processing recently, and a job in any other status, stay as they are.
func TestThumbnailGenerationJobRegistry_ResetStaleProcessingJobs(t *testing.T) {
	c := qt.New(t)
	ctx := fileLinkTestContext(c, "group-thumbnails")
	factory := memory.NewThumbnailGenerationJobRegistryFactory()
	reg := factory.MustCreateUserRegistry(ctx)
	svc := factory.CreateServiceRegistry()

	hourAgo := time.Now().Add(-time.Hour)
	create := func(fileID string, status models.ThumbnailGenerationStatus, updatedAt time.Time) string {
		job, err := reg.Create(ctx, models.ThumbnailGenerationJob{
			FileID:      fileID,
			Status:      status,
			MaxAttempts: 3,
			CreatedAt:   updatedAt,
			UpdatedAt:   updatedAt,
		})
		c.Assert(err, qt.IsNil)
		return job.ID
	}
	stale := create("file-stale", models.ThumbnailStatusProcessing, hourAgo)
	running := create("file-running", models.ThumbnailStatusProcessing, time.Now())
	failed := create("file-failed", models.ThumbnailStatusFailed, hourAgo)

	reset, err := svc.ResetStaleProcessingJobs(ctx, 10*time.Minute)
	c.Assert(err, qt.IsNil)
	c.Assert(reset, qt.Equals, 1)

	for id, want := range map[string]models.ThumbnailGenerationStatus{
		stale:   models.ThumbnailStatusPending,
		running: models.ThumbnailStatusProcessing,
		failed:  models.ThumbnailStatusFailed,
	} {
		job, err := svc.Get(ctx, id)
		c.Assert(err, qt.IsNil)
		c.Assert(job.Status, qt.Equals, want, qt.Commentf("job of %s", job.FileID))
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

	reset, err := svc.ResetStaleProcessingJobs(ctx, 10*time.Minute)
	c.Assert(err, qt.IsNil)
	c.Assert(reset, qt.Equals, 1)

	for id, want := range map[string]models.ThumbnailGenerationStatus{
		running: models.ThumbnailStatusProcessing,
		stale:   models.ThumbnailStatusPending,
	} {
		job, err := svc.Get(ctx, id)
		c.Assert(err, qt.IsNil)
		c.Assert(job.Status, qt.Equals, want, qt.Commentf("job of %s", job.FileID))
	}
}
