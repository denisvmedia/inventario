package registrytest

import (
	"context"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// ThumbnailSlotEnv is what RunThumbnailSlotContract needs from a backend: the
// service registries the thumbnail worker uses, two users of one tenant, and
// a way to store a pending thumbnail job of either user.
type ThumbnailSlotEnv struct {
	Ctx   context.Context
	Jobs  registry.ThumbnailGenerationJobRegistry
	Slots registry.UserConcurrencySlotRegistry
	// Users are the IDs of two users of one tenant.
	Users [2]string
	// NewJob stores a pending thumbnail job of the user, with three attempts,
	// and returns it.
	NewJob func(c *qt.C, userID string) *models.ThumbnailGenerationJob
}

// RunThumbnailSlotContract checks how a backend keeps the concurrency slots
// and the outcomes of thumbnail runs (#3143): every slot has an id of its
// own, so users and jobs hold slots side by side up to the per-user cap; a
// slot stays until something removes it; a release removes the slot it names
// and no other; a run's outcome is written only while the job is under that
// run's claim; and a failed attempt on a job no run claimed is written only
// while the job is still as the caller read it. newEnv is called once per
// subtest.
func RunThumbnailSlotContract(t *testing.T, newEnv func(t *testing.T) ThumbnailSlotEnv) {
	tests := []struct {
		name string
		run  func(t *testing.T, env ThumbnailSlotEnv)
	}{
		{"two users hold slots at once", thumbnailSlotContractTwoUsers},
		{"one user holds slots up to the cap", thumbnailSlotContractCap},
		{"acquiring a slot removes none, however old", thumbnailSlotContractNoLease},
		{"a release removes the slot it names", thumbnailSlotContractRelease},
		{"a late run cannot release the next run's slot", thumbnailSlotContractLateRelease},
		{"a run's outcome is written only under its claim", thumbnailSlotContractFinishClaimed},
		{"a failed attempt is written only on the pending job the caller read", thumbnailSlotContractFailPending},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			tc.run(t, newEnv(t))
		})
	}
}

// heldSlotIDs returns the ids of the slots the user holds.
func heldSlotIDs(c *qt.C, env ThumbnailSlotEnv, userID string) []string {
	c.Helper()
	held, err := env.Slots.GetUserSlots(env.Ctx, userID)
	c.Assert(err, qt.IsNil)
	ids := make([]string, 0, len(held))
	for _, slot := range held {
		ids = append(ids, slot.ID)
	}
	return ids
}

func acquireSlot(c *qt.C, env ThumbnailSlotEnv, userID, jobID string, maxSlots int) *models.UserConcurrencySlot {
	c.Helper()
	slot, err := env.Slots.AcquireSlot(env.Ctx, userID, jobID, maxSlots)
	c.Assert(err, qt.IsNil)
	c.Assert(slot.ID, qt.Not(qt.Equals), "")
	return slot
}

func thumbnailSlotContractTwoUsers(t *testing.T, env ThumbnailSlotEnv) {
	c := qt.New(t)
	first := acquireSlot(c, env, env.Users[0], env.NewJob(c, env.Users[0]).ID, 1)
	second := acquireSlot(c, env, env.Users[1], env.NewJob(c, env.Users[1]).ID, 1)

	c.Assert(second.ID, qt.Not(qt.Equals), first.ID)
	c.Assert(heldSlotIDs(c, env, env.Users[0]), qt.DeepEquals, []string{first.ID})
	c.Assert(heldSlotIDs(c, env, env.Users[1]), qt.DeepEquals, []string{second.ID})
}

func thumbnailSlotContractCap(t *testing.T, env ThumbnailSlotEnv) {
	c := qt.New(t)
	const limit = 3
	user := env.Users[0]

	ids := map[string]bool{}
	for range limit {
		ids[acquireSlot(c, env, user, env.NewJob(c, user).ID, limit).ID] = true
	}
	c.Assert(ids, qt.HasLen, limit)

	_, err := env.Slots.AcquireSlot(env.Ctx, user, env.NewJob(c, user).ID, limit)
	c.Assert(err, qt.ErrorIs, registry.ErrResourceLimitExceeded)
	c.Assert(heldSlotIDs(c, env, user), qt.HasLen, limit)
}

// A slot is not a lease: AcquireSlot frees no slot, however old, so a run that
// is still working keeps its slot and the user stays at the cap. Only the
// run's release, the cleanup and the stale-job reset remove a slot.
func thumbnailSlotContractNoLease(t *testing.T, env ThumbnailSlotEnv) {
	c := qt.New(t)
	user := env.Users[0]
	job := env.NewJob(c, user)
	old, err := env.Slots.Create(env.Ctx, models.UserConcurrencySlot{
		TenantUserAwareEntityID: models.TenantUserAwareEntityID{TenantID: job.TenantID, UserID: user},
		JobID:                   job.ID,
		Status:                  models.SlotStatusActive,
		CreatedAt:               models.DBTime(time.Now().Add(-24 * time.Hour)),
	})
	c.Assert(err, qt.IsNil)

	_, err = env.Slots.AcquireSlot(env.Ctx, user, env.NewJob(c, user).ID, 1)
	c.Assert(err, qt.ErrorIs, registry.ErrResourceLimitExceeded)
	c.Assert(heldSlotIDs(c, env, user), qt.DeepEquals, []string{old.ID})
}

func thumbnailSlotContractRelease(t *testing.T, env ThumbnailSlotEnv) {
	c := qt.New(t)
	user := env.Users[0]
	released := acquireSlot(c, env, user, env.NewJob(c, user).ID, 5)
	kept := acquireSlot(c, env, user, env.NewJob(c, user).ID, 5)

	c.Assert(env.Slots.ReleaseSlot(env.Ctx, released.ID), qt.IsNil)
	c.Assert(heldSlotIDs(c, env, user), qt.DeepEquals, []string{kept.ID})
	c.Assert(env.Slots.ReleaseSlot(env.Ctx, released.ID), qt.ErrorIs, registry.ErrNotFound)
}

// A run that overran its deadline lost its slot to the cleanup, and the job's
// next run took a slot of its own. When the late run ends, its release names
// its own slot, which is gone, and leaves the next run's slot alone.
func thumbnailSlotContractLateRelease(t *testing.T, env ThumbnailSlotEnv) {
	c := qt.New(t)
	user := env.Users[0]
	job := env.NewJob(c, user)
	late := acquireSlot(c, env, user, job.ID, 5)
	c.Assert(env.Slots.DeleteByJobID(env.Ctx, job.ID), qt.IsNil)
	next := acquireSlot(c, env, user, job.ID, 5)

	c.Assert(env.Slots.ReleaseSlot(env.Ctx, late.ID), qt.ErrorIs, registry.ErrNotFound)
	c.Assert(heldSlotIDs(c, env, user), qt.DeepEquals, []string{next.ID})
}

// The first run claimed the job, the stale-job reset took it for gone, and a
// second run claimed the job again. The first run's outcome is not written;
// the second run's is, once.
func thumbnailSlotContractFinishClaimed(t *testing.T, env ThumbnailSlotEnv) {
	c := qt.New(t)
	job := env.NewJob(c, env.Users[0])
	pending := env.NewJob(c, env.Users[0])
	firstClaim := time.Date(2026, 11, 1, 10, 0, 0, 123456789, time.UTC)
	secondClaim := firstClaim.Add(time.Hour)

	claimed, err := env.Jobs.ClaimPending(env.Ctx, job.ID, firstClaim)
	c.Assert(err, qt.IsNil)
	c.Assert(claimed, qt.IsTrue)
	out, err := env.Jobs.ResetStaleProcessingJobs(env.Ctx, 10*time.Minute, "the run stopped")
	c.Assert(err, qt.IsNil)
	c.Assert(out, qt.Equals, registry.StalledJobs{Requeued: 1})
	claimed, err = env.Jobs.ClaimPending(env.Ctx, job.ID, secondClaim)
	c.Assert(err, qt.IsNil)
	c.Assert(claimed, qt.IsTrue)
	underSecondClaim, err := env.Jobs.Get(env.Ctx, job.ID)
	c.Assert(err, qt.IsNil)

	outcome := registry.ThumbnailRunOutcome{
		Status:       models.ThumbnailStatusCompleted,
		AttemptCount: underSecondClaim.AttemptCount,
		CompletedAt:  secondClaim.Add(time.Minute),
	}
	for _, tc := range []struct {
		name      string
		id        string
		claimedAt time.Time
	}{
		{"the first run", job.ID, firstClaim},
		{"a job no run claimed", pending.ID, firstClaim},
		{"a job that does not exist", "no-such-job", secondClaim},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			recorded, err := env.Jobs.FinishClaimed(env.Ctx, tc.id, tc.claimedAt, outcome)
			c.Assert(err, qt.IsNil)
			c.Assert(recorded, qt.IsFalse)
		})
	}
	got, err := env.Jobs.Get(env.Ctx, job.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got, qt.DeepEquals, underSecondClaim)

	recorded, err := env.Jobs.FinishClaimed(env.Ctx, job.ID, secondClaim, outcome)
	c.Assert(err, qt.IsNil)
	c.Assert(recorded, qt.IsTrue)
	got, err = env.Jobs.Get(env.Ctx, job.ID)
	c.Assert(err, qt.IsNil)
	completedAt := models.DBTime(outcome.CompletedAt)
	c.Assert(got.Status, qt.Equals, models.ThumbnailStatusCompleted)
	c.Assert(got.AttemptCount, qt.Equals, 1)
	c.Assert(got.ErrorMessage, qt.Equals, "")
	c.Assert(got.ProcessingStartedAt, qt.IsNotNil)
	c.Assert(got.ProcessingStartedAt.Equal(models.DBTime(secondClaim)), qt.IsTrue, qt.Commentf("processing_started_at %s", *got.ProcessingStartedAt))
	c.Assert(got.ProcessingCompletedAt, qt.IsNotNil)
	c.Assert(got.ProcessingCompletedAt.Equal(completedAt), qt.IsTrue, qt.Commentf("processing_completed_at %s, want %s", *got.ProcessingCompletedAt, completedAt))
	c.Assert(got.UpdatedAt.Equal(completedAt), qt.IsTrue, qt.Commentf("updated_at %s, want %s", got.UpdatedAt, completedAt))

	// The write moved the job out of processing, so the same claim writes no
	// second outcome.
	recorded, err = env.Jobs.FinishClaimed(env.Ctx, job.ID, secondClaim, outcome)
	c.Assert(err, qt.IsNil)
	c.Assert(recorded, qt.IsFalse)
}

// A failed attempt on a job no run claimed, such as the hard limit of active
// generations writes, lands only while the job is still pending with the
// attempts the caller read. A job a run claimed in between, or one whose
// attempts changed, is left as it is.
func thumbnailSlotContractFailPending(t *testing.T, env ThumbnailSlotEnv) {
	c := qt.New(t)
	claimedJob := env.NewJob(c, env.Users[0])
	retriedJob := env.NewJob(c, env.Users[0])
	pending := env.NewJob(c, env.Users[0])
	claim := time.Date(2026, 11, 1, 10, 0, 0, 123456789, time.UTC)

	claimed, err := env.Jobs.ClaimPending(env.Ctx, claimedJob.ID, claim)
	c.Assert(err, qt.IsNil)
	c.Assert(claimed, qt.IsTrue)
	claimed, err = env.Jobs.ClaimPending(env.Ctx, retriedJob.ID, claim)
	c.Assert(err, qt.IsNil)
	c.Assert(claimed, qt.IsTrue)
	out, err := env.Jobs.ResetStaleProcessingJobs(env.Ctx, 10*time.Minute, "the run stopped")
	c.Assert(err, qt.IsNil)
	c.Assert(out, qt.Equals, registry.StalledJobs{Requeued: 2})
	claimed, err = env.Jobs.ClaimPending(env.Ctx, claimedJob.ID, claim.Add(time.Hour))
	c.Assert(err, qt.IsNil)
	c.Assert(claimed, qt.IsTrue)

	outcome := registry.ThumbnailRunOutcome{
		Status:       models.ThumbnailStatusPending,
		AttemptCount: 1,
		ErrorMessage: "too many active generations",
		CompletedAt:  claim.Add(2 * time.Hour),
	}
	for _, tc := range []struct {
		name string
		id   string
	}{
		{"a job a run claimed since", claimedJob.ID},
		{"a pending job whose attempts changed", retriedJob.ID},
	} {
		t.Run(tc.name, func(t *testing.T) {
			c := qt.New(t)
			before, err := env.Jobs.Get(env.Ctx, tc.id)
			c.Assert(err, qt.IsNil)

			recorded, err := env.Jobs.FailPending(env.Ctx, tc.id, 0, outcome)
			c.Assert(err, qt.IsNil)
			c.Assert(recorded, qt.IsFalse)

			after, err := env.Jobs.Get(env.Ctx, tc.id)
			c.Assert(err, qt.IsNil)
			c.Assert(after, qt.DeepEquals, before)
		})
	}
	recorded, err := env.Jobs.FailPending(env.Ctx, "no-such-job", 0, outcome)
	c.Assert(err, qt.IsNil)
	c.Assert(recorded, qt.IsFalse)

	recorded, err = env.Jobs.FailPending(env.Ctx, pending.ID, 0, outcome)
	c.Assert(err, qt.IsNil)
	c.Assert(recorded, qt.IsTrue)
	got, err := env.Jobs.Get(env.Ctx, pending.ID)
	c.Assert(err, qt.IsNil)
	completedAt := models.DBTime(outcome.CompletedAt)
	c.Assert(got.Status, qt.Equals, models.ThumbnailStatusPending)
	c.Assert(got.AttemptCount, qt.Equals, 1)
	c.Assert(got.ErrorMessage, qt.Equals, "too many active generations")
	c.Assert(got.ProcessingCompletedAt, qt.IsNotNil)
	c.Assert(got.ProcessingCompletedAt.Equal(completedAt), qt.IsTrue, qt.Commentf("processing_completed_at %s, want %s", *got.ProcessingCompletedAt, completedAt))
	c.Assert(got.UpdatedAt.Equal(completedAt), qt.IsTrue, qt.Commentf("updated_at %s, want %s", got.UpdatedAt, completedAt))

	// The write counted the attempt, so the same read writes no second one.
	recorded, err = env.Jobs.FailPending(env.Ctx, pending.ID, 0, outcome)
	c.Assert(err, qt.IsNil)
	c.Assert(recorded, qt.IsFalse)
}
