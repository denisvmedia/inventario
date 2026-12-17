package services_test

import (
	"context"
	"fmt"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// claimAfterReadJobs claims every job it reads, at claimedAt, right after the
// read: another run takes the job between the caller's read and its write.
type claimAfterReadJobs struct {
	registry.ThumbnailGenerationJobRegistry
	claimedAt time.Time
}

func (r claimAfterReadJobs) Get(ctx context.Context, id string) (*models.ThumbnailGenerationJob, error) {
	job, err := r.ThumbnailGenerationJobRegistry.Get(ctx, id)
	if err != nil {
		return nil, err
	}
	if _, err := r.ThumbnailGenerationJobRegistry.ClaimPending(ctx, id, r.claimedAt); err != nil {
		return nil, err
	}
	return job, nil
}

type claimAfterReadJobFactory struct {
	registry.ThumbnailGenerationJobRegistryFactory
	claimedAt time.Time
}

func (f claimAfterReadJobFactory) CreateServiceRegistry() registry.ThumbnailGenerationJobRegistry {
	return claimAfterReadJobs{ThumbnailGenerationJobRegistry: f.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry(), claimedAt: f.claimedAt}
}

// fillSlots gives the user n concurrency slots of other jobs, enough to reach
// the hard limit of active generations.
func (f *thumbnailFixture) fillSlots(c *qt.C, userID string, n int) {
	c.Helper()
	slots := f.fs.UserConcurrencySlotRegistryFactory.CreateServiceRegistry()
	for i := range n {
		_, err := slots.Create(context.Background(), models.UserConcurrencySlot{
			TenantUserAwareEntityID: models.TenantUserAwareEntityID{UserID: userID},
			JobID:                   fmt.Sprintf("other-job-%d", i),
			Status:                  models.SlotStatusActive,
		})
		c.Assert(err, qt.IsNil)
	}
}

// A user at the hard limit of active generations gets a failed attempt on the
// pending job, and the job goes back to the queue while attempts are left.
func TestThumbnailGenerationService_HardLimitFailsAnAttempt(t *testing.T) {
	c := qt.New(t)
	f := newThumbnailFixture(c)
	ctx := context.Background()
	job := must.Must(f.service.RequestThumbnailGeneration(f.reqCtx, f.file.ID))
	f.fillSlots(c, job.UserID, 50)

	c.Assert(f.service.ProcessThumbnailGeneration(ctx, job.ID), qt.IsNil)

	got, err := f.fs.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry().Get(ctx, job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.Status, qt.Equals, models.ThumbnailStatusPending)
	c.Assert(got.AttemptCount, qt.Equals, 1)
	c.Assert(got.ErrorMessage, qt.Equals, "too many active generations (50/50)")
}

// Another run claims the job after this one read it as pending. The hard
// limit's failed attempt is not written over that claim, so the other run
// keeps the job and records its own outcome (#3143).
func TestThumbnailGenerationService_HardLimitLeavesAClaimedJobAlone(t *testing.T) {
	c := qt.New(t)
	f := newThumbnailFixture(c)
	ctx := context.Background()
	job := must.Must(f.service.RequestThumbnailGeneration(f.reqCtx, f.file.ID))
	f.fillSlots(c, job.UserID, 50)
	claimedAt := models.DBTime(time.Now())
	fs := *f.fs
	fs.ThumbnailGenerationJobRegistryFactory = claimAfterReadJobFactory{ThumbnailGenerationJobRegistryFactory: f.fs.ThumbnailGenerationJobRegistryFactory, claimedAt: claimedAt}
	svc := services.NewThumbnailGenerationService(&fs, "memory://", services.ThumbnailGenerationConfig{MaxConcurrentPerUser: 5, RateLimitPerMinute: 50})
	c.Cleanup(svc.Stop)

	c.Assert(svc.ProcessThumbnailGeneration(ctx, job.ID), qt.IsNil)

	got, err := f.fs.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry().Get(ctx, job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.Status, qt.Equals, models.ThumbnailStatusProcessing)
	c.Assert(got.AttemptCount, qt.Equals, 0)
	c.Assert(got.ErrorMessage, qt.Equals, "")
	c.Assert(got.ProcessingStartedAt, qt.IsNotNil)
	c.Assert(got.ProcessingStartedAt.Equal(claimedAt), qt.IsTrue)
}
