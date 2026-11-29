package services

// White-box: performCleanup and thumbnailStaleAfter are unexported, and the
// order and the age bounds of the cleanup steps cannot be observed through
// the exported API.

import (
	"context"
	"maps"
	"sync"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/registry/memory"
)

// cleanupOrderRecorder records, in call order, which cleanup step ran. It is
// shared by the slot- and job-registry decorators so the test can assert that
// performCleanup deletes expired concurrency slots BEFORE it deletes completed
// jobs (#2122 F5).
type cleanupOrderRecorder struct {
	mu     sync.Mutex
	order  []string
	bounds map[string]time.Duration
}

func (r *cleanupOrderRecorder) record(step string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.order = append(r.order, step)
}

// bound records the age bound a cleanup step got.
func (r *cleanupOrderRecorder) bound(step string, olderThan time.Duration) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.bounds == nil {
		r.bounds = make(map[string]time.Duration)
	}
	r.bounds[step] = olderThan
}

func (r *cleanupOrderRecorder) boundsSnapshot() map[string]time.Duration {
	r.mu.Lock()
	defer r.mu.Unlock()
	return maps.Clone(r.bounds)
}

func (r *cleanupOrderRecorder) snapshot() []string {
	r.mu.Lock()
	defer r.mu.Unlock()
	out := make([]string, len(r.order))
	copy(out, r.order)
	return out
}

// recordingSlotRegistry wraps a real UserConcurrencySlotRegistry and records
// when CleanupExpiredSlots runs, delegating everything else to the embedded
// registry.
type recordingSlotRegistry struct {
	registry.UserConcurrencySlotRegistry
	rec *cleanupOrderRecorder
}

func (r *recordingSlotRegistry) CleanupExpiredSlots(ctx context.Context, olderThan time.Duration) error {
	r.rec.record("slots")
	r.rec.bound("slots", olderThan)
	return r.UserConcurrencySlotRegistry.CleanupExpiredSlots(ctx, olderThan)
}

// recordingSlotFactory decorates a UserConcurrencySlotRegistryFactory so every
// registry it hands out records its cleanup calls.
type recordingSlotFactory struct {
	inner registry.UserConcurrencySlotRegistryFactory
	rec   *cleanupOrderRecorder
}

func (f *recordingSlotFactory) CreateUserRegistry(ctx context.Context) (registry.UserConcurrencySlotRegistry, error) {
	r, err := f.inner.CreateUserRegistry(ctx)
	if err != nil {
		return nil, err
	}
	return &recordingSlotRegistry{UserConcurrencySlotRegistry: r, rec: f.rec}, nil
}

func (f *recordingSlotFactory) MustCreateUserRegistry(ctx context.Context) registry.UserConcurrencySlotRegistry {
	return &recordingSlotRegistry{UserConcurrencySlotRegistry: f.inner.MustCreateUserRegistry(ctx), rec: f.rec}
}

func (f *recordingSlotFactory) CreateServiceRegistry() registry.UserConcurrencySlotRegistry {
	return &recordingSlotRegistry{UserConcurrencySlotRegistry: f.inner.CreateServiceRegistry(), rec: f.rec}
}

// recordingJobRegistry wraps a real ThumbnailGenerationJobRegistry and records
// when CleanupCompletedJobs runs, delegating everything else to the embedded
// registry.
type recordingJobRegistry struct {
	registry.ThumbnailGenerationJobRegistry
	rec *cleanupOrderRecorder
}

func (r *recordingJobRegistry) CleanupCompletedJobs(ctx context.Context, olderThan time.Duration) error {
	r.rec.record("jobs")
	return r.ThumbnailGenerationJobRegistry.CleanupCompletedJobs(ctx, olderThan)
}

func (r *recordingJobRegistry) ResetStaleProcessingJobs(ctx context.Context, olderThan time.Duration, errorMessage string) (registry.StalledJobs, error) {
	r.rec.bound("reset", olderThan)
	return r.ThumbnailGenerationJobRegistry.ResetStaleProcessingJobs(ctx, olderThan, errorMessage)
}

// recordingJobFactory decorates a ThumbnailGenerationJobRegistryFactory so
// every registry it hands out records its cleanup calls.
type recordingJobFactory struct {
	inner registry.ThumbnailGenerationJobRegistryFactory
	rec   *cleanupOrderRecorder
}

func (f *recordingJobFactory) CreateUserRegistry(ctx context.Context) (registry.ThumbnailGenerationJobRegistry, error) {
	r, err := f.inner.CreateUserRegistry(ctx)
	if err != nil {
		return nil, err
	}
	return &recordingJobRegistry{ThumbnailGenerationJobRegistry: r, rec: f.rec}, nil
}

func (f *recordingJobFactory) MustCreateUserRegistry(ctx context.Context) registry.ThumbnailGenerationJobRegistry {
	return &recordingJobRegistry{ThumbnailGenerationJobRegistry: f.inner.MustCreateUserRegistry(ctx), rec: f.rec}
}

func (f *recordingJobFactory) CreateServiceRegistry() registry.ThumbnailGenerationJobRegistry {
	return &recordingJobRegistry{ThumbnailGenerationJobRegistry: f.inner.CreateServiceRegistry(), rec: f.rec}
}

// TestThumbnailWorker_PerformCleanupOrder locks the #2122 F5 invariant:
// performCleanup must delete expired concurrency slots BEFORE it deletes
// completed jobs, so the NO ACTION user_concurrency_slots.job_id ->
// thumbnail_generation_jobs(id) FK is already broken before the job rows are
// removed. The two run in separate transactions, so the wrong order would let
// an orphan slot still reference a completed job and block its deletion.
func TestThumbnailWorker_PerformCleanupOrder(t *testing.T) {
	c := qt.New(t)

	rec := &cleanupOrderRecorder{}

	factorySet := memory.NewFactorySet()
	factorySet.UserConcurrencySlotRegistryFactory = &recordingSlotFactory{
		inner: factorySet.UserConcurrencySlotRegistryFactory,
		rec:   rec,
	}
	factorySet.ThumbnailGenerationJobRegistryFactory = &recordingJobFactory{
		inner: factorySet.ThumbnailGenerationJobRegistryFactory,
		rec:   rec,
	}

	config := ThumbnailGenerationConfig{
		MaxConcurrentPerUser: 5,
		RateLimitPerMinute:   50,
		SlotDuration:         5 * time.Minute,
	}
	worker := NewThumbnailGenerationWorker(factorySet, "memory://", config)

	worker.performCleanup(context.Background())

	c.Assert(rec.snapshot(), qt.DeepEquals, []string{"slots", "jobs"})
}

// performCleanup gives the slot cleanup and the stale-job reset the same
// bound, thumbnailStaleAfter of the run timeout: 4 minutes for the default
// 2-minute timeout (#3134).
func TestThumbnailWorker_PerformCleanupBounds(t *testing.T) {
	c := qt.New(t)
	rec := &cleanupOrderRecorder{}
	factorySet := memory.NewFactorySet()
	factorySet.UserConcurrencySlotRegistryFactory = &recordingSlotFactory{inner: factorySet.UserConcurrencySlotRegistryFactory, rec: rec}
	factorySet.ThumbnailGenerationJobRegistryFactory = &recordingJobFactory{inner: factorySet.ThumbnailGenerationJobRegistryFactory, rec: rec}
	worker := NewThumbnailGenerationWorker(factorySet, "memory://", ThumbnailGenerationConfig{
		MaxConcurrentPerUser: 5,
		RateLimitPerMinute:   50,
		SlotDuration:         5 * time.Minute,
	})

	worker.performCleanup(context.Background())

	c.Assert(rec.boundsSnapshot(), qt.DeepEquals, map[string]time.Duration{
		"slots": 4 * time.Minute,
		"reset": 4 * time.Minute,
	})
}

// thumbnailStaleAfter is twice the run timeout, but never less than a minute
// past the end of the run's closing writes.
func TestThumbnailStaleAfter(t *testing.T) {
	tests := []struct {
		timeout time.Duration
		want    time.Duration
	}{
		{timeout: 2 * time.Minute, want: 4 * time.Minute},
		{timeout: 10 * time.Minute, want: 20 * time.Minute},
		{timeout: 70 * time.Second, want: 140 * time.Second},
		{timeout: 30 * time.Second, want: 100 * time.Second},
		{timeout: 5 * time.Second, want: 75 * time.Second},
	}
	for _, tt := range tests {
		t.Run(tt.timeout.String(), func(t *testing.T) {
			c := qt.New(t)
			c.Assert(thumbnailStaleAfter(tt.timeout), qt.Equals, tt.want)
		})
	}
}

var (
	_ registry.UserConcurrencySlotRegistryFactory    = (*recordingSlotFactory)(nil)
	_ registry.ThumbnailGenerationJobRegistryFactory = (*recordingJobFactory)(nil)
)
