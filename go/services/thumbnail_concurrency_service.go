package services

import (
	"context"
	"time"

	errxtrace "github.com/go-extras/errx/stacktrace"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// ThumbnailConcurrencyService manages per-user concurrency limits for thumbnail generation
type ThumbnailConcurrencyService struct {
	factorySet      *registry.FactorySet
	maxSlotsPerUser int
}

// NewThumbnailConcurrencyService creates a new thumbnail concurrency service
func NewThumbnailConcurrencyService(factorySet *registry.FactorySet, maxSlotsPerUser int) *ThumbnailConcurrencyService {
	return &ThumbnailConcurrencyService{
		factorySet:      factorySet,
		maxSlotsPerUser: maxSlotsPerUser,
	}
}

// AcquireSlot gives the job a concurrency slot of its user, unless the user
// already holds maxSlotsPerUser slots. The run holds the slot until it
// releases it; a slot whose run died is removed by CleanupExpiredSlots or by
// the stale-job reset.
func (s *ThumbnailConcurrencyService) AcquireSlot(ctx context.Context, userID, jobID string) (*models.UserConcurrencySlot, error) {
	slotRegistry := s.factorySet.UserConcurrencySlotRegistryFactory.CreateServiceRegistry()

	slot, err := slotRegistry.AcquireSlot(ctx, userID, jobID, s.maxSlotsPerUser)
	if err != nil {
		return nil, errxtrace.Wrap("failed to acquire concurrency slot", err)
	}

	return slot, nil
}

// ReleaseSlot removes the slot with the given id.
func (s *ThumbnailConcurrencyService) ReleaseSlot(ctx context.Context, slotID string) error {
	slotRegistry := s.factorySet.UserConcurrencySlotRegistryFactory.CreateServiceRegistry()

	err := slotRegistry.ReleaseSlot(ctx, slotID)
	if err != nil {
		return errxtrace.Wrap("failed to release concurrency slot", err)
	}

	return nil
}

// GetUserSlots returns all active slots for a user
func (s *ThumbnailConcurrencyService) GetUserSlots(ctx context.Context, userID string) ([]*models.UserConcurrencySlot, error) {
	slotRegistry := s.factorySet.UserConcurrencySlotRegistryFactory.CreateServiceRegistry()

	slots, err := slotRegistry.GetUserSlots(ctx, userID)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get user slots", err)
	}

	return slots, nil
}

// CleanupExpiredSlots removes the slots created more than olderThan ago.
func (s *ThumbnailConcurrencyService) CleanupExpiredSlots(ctx context.Context, olderThan time.Duration) error {
	slotRegistry := s.factorySet.UserConcurrencySlotRegistryFactory.CreateServiceRegistry()

	err := slotRegistry.CleanupExpiredSlots(ctx, olderThan)
	if err != nil {
		return errxtrace.Wrap("failed to cleanup expired slots", err)
	}

	return nil
}
