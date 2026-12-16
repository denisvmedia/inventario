package services_test

import (
	"context"
	"errors"
	"testing"
	"time"

	qt "github.com/frankban/quicktest"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services"
)

// stubFileRegistry implements the bits of registry.FileRegistry that
// StorageUsageService actually exercises. Every other method is left
// as a panicking shim — calling one means the service grew a new
// dependency that the tests need to reflect.
type stubFileRegistry struct {
	breakdown registry.StorageBreakdown
	err       error
}

func (s *stubFileRegistry) SumSizeBreakdown(_ context.Context) (registry.StorageBreakdown, error) {
	return s.breakdown, s.err
}

// --- unused interface methods, panicking on purpose ---

func (s *stubFileRegistry) Create(context.Context, models.FileEntity) (*models.FileEntity, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) Get(context.Context, string) (*models.FileEntity, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) List(context.Context) ([]*models.FileEntity, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) Update(context.Context, models.FileEntity) (*models.FileEntity, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) Delete(context.Context, string) error {
	panic("not implemented")
}
func (s *stubFileRegistry) Count(context.Context) (int, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) ListCreatedBy(context.Context, string) ([]*models.FileEntity, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) ListTrashedCreatedBy(context.Context, string) ([]*models.FileEntity, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) ListByType(context.Context, models.FileType) ([]*models.FileEntity, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) ListByLinkedEntity(context.Context, string, string) ([]*models.FileEntity, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) ListByLinkedEntityAndMeta(context.Context, string, string, string) ([]*models.FileEntity, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) GetMany(context.Context, []string) ([]*models.FileEntity, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) FirstPhotos(context.Context, []string) (map[string]*models.FileEntity, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) CommodityIDsWithPhotos(context.Context) ([]string, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) ListByGroup(context.Context, string, string) ([]*models.FileEntity, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) Search(context.Context, string, *models.FileType, *models.FileCategory, []string, *string, *string) ([]*models.FileEntity, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) ListPaginated(context.Context, int, int, *models.FileType, *models.FileCategory, *string, *string) ([]*models.FileEntity, int, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) ListForAttachment(context.Context, registry.AttachmentQuery, int, int) ([]*models.FileEntity, int, error) {
	panic("not implemented")
}
func (s *stubFileRegistry) CountByCategory(context.Context, string, *models.FileType, []string, *string, *string) (map[models.FileCategory]int, map[models.FileCategory]int64, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) ListPendingSizeBackfill(context.Context, int) ([]*models.FileEntity, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) SetSize(context.Context, string, int64) error {
	panic("not implemented")
}

func (s *stubFileRegistry) ListOrphanCandidates(context.Context, time.Time, registry.OrphanCandidateCursor, int) ([]*models.FileEntity, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) ExistingIDs(context.Context, []string) ([]string, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) ListIDsByOriginalPath(context.Context, string) ([]string, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) SumSizeBreakdownByGroup(context.Context, string, string) (registry.StorageBreakdown, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) AddLink(context.Context, models.FileLink) (*models.FileLink, bool, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) AddLinkIncludingTrashed(context.Context, models.FileLink) (*models.FileLink, bool, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) RemoveLink(context.Context, string, string) (*models.FileLink, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) RemoveLinksToEntity(context.Context, string, string) ([]string, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) DeleteIfUnlinked(context.Context, string, string, string) (bool, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) TrashUnlessHeld(context.Context, string, string, string, string, time.Time) (bool, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) ListByChecksum(context.Context, string) ([]*models.FileEntity, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) ListPendingChecksum(context.Context, string, int) ([]*models.FileEntity, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) SetChecksum(context.Context, string, string) error {
	panic("not implemented")
}

func (s *stubFileRegistry) ListPendingThumbnailOrientation(context.Context, string, int) ([]*models.FileEntity, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) SetThumbnailsOriented(context.Context, string) error {
	panic("not implemented")
}

func (s *stubFileRegistry) ListByTenant(context.Context, string) ([]*models.FileEntity, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) GetTrashed(context.Context, string) (*models.FileEntity, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) ListTrashed(context.Context, int, int) ([]*models.FileEntity, int, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) ListTrashedLinkedTo(context.Context, string, string) ([]*models.FileEntity, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) CountTrashedWith(context.Context, []string) (map[string]registry.TrashedFilesStats, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) CountLinkedTo(context.Context, string, []string) (map[string]int, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) ListStrandedTrashed(context.Context, int) ([]*models.FileEntity, error) {
	return nil, nil
}

func (s *stubFileRegistry) ListTrashedBefore(context.Context, time.Time, int) ([]*models.FileEntity, error) {
	panic("not implemented")
}

func (s *stubFileRegistry) PatchTags(context.Context, string, []string, func(models.FileEntity) (models.FileEntity, bool, error)) (before, after *models.FileEntity, err error) {
	panic("not implemented")
}

func (s *stubFileRegistry) Trash(context.Context, string, string, string, time.Time) error {
	panic("not implemented")
}

func (s *stubFileRegistry) Restore(context.Context, string) error {
	panic("not implemented")
}

func (s *stubFileRegistry) SetTrashedWith(context.Context, string, string) error {
	panic("not implemented")
}

func (s *stubFileRegistry) PurgeTrashed(context.Context, string) (bool, error) {
	panic("not implemented")
}

var _ registry.FileRegistry = (*stubFileRegistry)(nil)

func TestStorageUsageService_TotalsAndQuota(t *testing.T) {
	c := qt.New(t)

	stub := &stubFileRegistry{
		breakdown: registry.StorageBreakdown{
			Images:    1 * 1024 * 1024,
			Documents: 5 * 1024 * 1024,
			Other:     0,
			Exports:   4 * 1024 * 1024,
		},
	}

	svc := services.NewStorageUsageService(stub)
	usage, err := svc.GetUsage(context.Background())
	c.Assert(err, qt.IsNil)
	// 10 MiB across the three remaining buckets (Images + Documents + Exports).
	c.Assert(usage.UsedBytes, qt.Equals, int64(10*1024*1024))
	c.Assert(usage.QuotaBytes, qt.IsNotNil)
	c.Assert(*usage.QuotaBytes, qt.Equals, services.DefaultGroupStorageQuotaBytes)
	c.Assert(usage.Breakdown.Images, qt.Equals, int64(1024*1024))
	c.Assert(usage.Breakdown.Exports, qt.Equals, int64(4*1024*1024))
}

func TestStorageUsageService_EmptyGroup(t *testing.T) {
	c := qt.New(t)

	svc := services.NewStorageUsageService(&stubFileRegistry{})
	usage, err := svc.GetUsage(context.Background())
	c.Assert(err, qt.IsNil)
	c.Assert(usage.UsedBytes, qt.Equals, int64(0))
	c.Assert(usage.QuotaBytes, qt.IsNotNil)
	c.Assert(*usage.QuotaBytes, qt.Equals, services.DefaultGroupStorageQuotaBytes)
}

func TestStorageUsageService_RegistryError(t *testing.T) {
	c := qt.New(t)

	want := errors.New("boom")
	svc := services.NewStorageUsageService(&stubFileRegistry{err: want})
	_, err := svc.GetUsage(context.Background())
	c.Assert(err, qt.IsNotNil)
	c.Assert(err, qt.ErrorIs, want,
		qt.Commentf("expected wrap of %v, got %v", want, err))
}
