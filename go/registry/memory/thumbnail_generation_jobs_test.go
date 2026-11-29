package memory_test

import (
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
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
