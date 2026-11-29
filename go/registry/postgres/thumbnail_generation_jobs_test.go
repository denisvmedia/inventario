package postgres_test

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/jmoiron/sqlx"
	_ "github.com/lib/pq"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/postgres"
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

// A job left in processing past the bound goes back to pending; a job that
// entered processing recently, and a job in any other status, stay as they are.
func TestThumbnailGenerationJobRegistry_ResetStaleProcessingJobs(t *testing.T) {
	c := qt.New(t)
	fx := newFileLinkPGFixture(t)
	reg := fx.set.ThumbnailGenerationJobRegistry
	svc := fx.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()

	hourAgo := time.Now().Add(-time.Hour)
	create := func(name string, status models.ThumbnailGenerationStatus, updatedAt time.Time) string {
		file := fx.file(c, name, 1)
		job, err := reg.Create(fx.ctx, models.ThumbnailGenerationJob{
			FileID:      file.ID,
			Status:      status,
			MaxAttempts: 3,
			CreatedAt:   updatedAt,
			UpdatedAt:   updatedAt,
		})
		c.Assert(err, qt.IsNil)
		return job.ID
	}
	stale := create("stale", models.ThumbnailStatusProcessing, hourAgo)
	running := create("running", models.ThumbnailStatusProcessing, time.Now())
	failed := create("failed", models.ThumbnailStatusFailed, hourAgo)

	reset, err := svc.ResetStaleProcessingJobs(fx.ctx, 10*time.Minute)
	c.Assert(err, qt.IsNil)
	c.Assert(reset, qt.Equals, 1)

	for id, want := range map[string]models.ThumbnailGenerationStatus{
		stale:   models.ThumbnailStatusPending,
		running: models.ThumbnailStatusProcessing,
		failed:  models.ThumbnailStatusFailed,
	} {
		job, err := svc.Get(fx.ctx, id)
		c.Assert(err, qt.IsNil)
		c.Assert(job.Status, qt.Equals, want, qt.Commentf("job of file %s", job.FileID))
	}
}
