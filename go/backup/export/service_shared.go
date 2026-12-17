package export

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"
	"unicode/utf8"

	errxtrace "github.com/go-extras/errx/stacktrace"
	"github.com/google/uuid"
	"gocloud.dev/blob"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/backup/stall"
	"go.5x5.cz/inventario/internal/backupsign"
	"go.5x5.cz/inventario/internal/metrics"
	"go.5x5.cz/inventario/internal/textutils"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// ExtractTenantUserFromContext extracts tenant and user IDs from context.
// Returns an error if context is missing required tenant/user information.
func ExtractTenantUserFromContext(ctx context.Context) (tenantID, userID string, err error) {
	// Try to extract user from context using proper typed keys
	user := appctx.UserFromContext(ctx)
	if user == nil {
		return "", "", errors.New("user context is required but not found")
	}

	// Extract user ID
	userID = user.ID
	if userID == "" {
		return "", "", errors.New("user ID is empty in context")
	}

	// Extract tenant ID from user
	tenantID = user.TenantID
	if tenantID == "" {
		return "", "", errors.New("tenant ID is empty in user context")
	}

	return tenantID, userID, nil
}

// ExportArgs contains arguments for export operations
type ExportArgs struct {
	IncludeFileData bool
}

// ExportService handles the background processing of export requests.
//
// The signer field is used by the default `.inb` exporter (#534) to sign the
// generated archive. Under the legacy_xml_backup build the signer is accepted
// by the constructor but ignored — keeping the constructor signature identical
// across builds so the untagged worker/bootstrap wiring never branches.
type ExportService struct {
	factorySet     *registry.FactorySet
	uploadLocation string
	signer         *backupsign.Signer
}

// exportArchiveID returns the value that makes an archive's blob key unique.
//
// The export row's id is the natural choice: one row, one archive, and a
// retry of that row reuses the key rather than orphaning the partial object
// the failed attempt left behind. A row reaching here without an id means a
// caller drove generateExport directly (tests do), and a random id is still
// better than the colliding timestamp this replaced (#2252) — it just gives
// up the retry-overwrite property, which those callers do not exercise.
func exportArchiveID(export models.Export) string {
	if export.ID != "" {
		return export.ID
	}
	return uuid.New().String()
}

// NewExportService creates a new export service. The signer is consumed by the
// default `.inb` exporter and ignored by the legacy XML exporter; the signature
// is identical across both builds on purpose.
func NewExportService(factorySet *registry.FactorySet, uploadLocation string, signer *backupsign.Signer) *ExportService {
	return &ExportService{
		factorySet:     factorySet,
		uploadLocation: uploadLocation,
		signer:         signer,
	}
}

// markExportFailed stores the export as failed for good with the cause and
// the time it failed. The worker does not pick a failed export again; an
// operator or a group admin retries it from the failed jobs (#1307).
func (s *ExportService) markExportFailed(ctx context.Context, export *models.Export, cause error) error {
	export.Status = models.ExportStatusFailed
	export.ErrorMessage = cause.Error()
	export.CompletedDate = models.PNow()
	if _, err := s.factorySet.ExportRegistryFactory.CreateServiceRegistry().Update(ctx, *export); err != nil {
		return err
	}
	metrics.RecordJobDeadLettered(string(models.WorkerTypeExport))
	return nil
}

// StalledExportError is stored on an export whose worker stopped during its
// last allowed run.
const StalledExportError = "the worker stopped before the export finished"

// RecoverStalled handles the exports whose worker stopped in the middle of a
// run, which stays in_progress otherwise: an export that has runs left goes
// back to the queue, and one that has used them fails for good and counts as
// dead-lettered. See package stall for when a run counts as stopped.
func (s *ExportService) RecoverStalled(ctx context.Context, now time.Time) (registry.StalledJobs, error) {
	reg := s.factorySet.ExportRegistryFactory.CreateServiceRegistry()
	out, err := reg.RecoverStalled(ctx, models.WorkerTypeExport, stall.NewSweep(now, StalledExportError))
	if err != nil {
		return registry.StalledJobs{}, errxtrace.Wrap("failed to recover stalled exports", err)
	}
	for range out.Failed {
		metrics.RecordJobDeadLettered(string(models.WorkerTypeExport))
	}
	return out, nil
}

// ProcessExport processes an export request in the background. It is
// format-agnostic: the per-build generateExport produces either a signed `.inb`
// archive (default) or a legacy XML bundle, and createExportFileEntity stamps
// the matching Ext/MIME/LinkedEntityMeta via the per-build exportFileMeta.
func (s *ExportService) ProcessExport(ctx context.Context, exportID string) error {
	// Get the export request
	export, err := s.factorySet.ExportRegistryFactory.CreateServiceRegistry().Get(ctx, exportID)
	if err != nil {
		return errxtrace.Wrap("failed to get export", err)
	}

	// Skip processing for imported exports - they are already completed
	if export.Type == models.ExportTypeImported {
		return nil
	}

	user, err := s.factorySet.UserRegistry.Get(ctx, export.CreatedByUserID)
	if err != nil {
		return errxtrace.Wrap("failed to get user", err)
	}

	// The export worker drives ProcessExport from a background context, so
	// no request-time middleware has populated user/group context. Resolve
	// the export's group now and inject both into ctx — the downstream
	// registry factories and createExportFileEntity read them from there.
	group, err := s.factorySet.LocationGroupRegistry.Get(ctx, export.GroupID)
	if err != nil {
		return errxtrace.Wrap("failed to get export group", err)
	}

	ctx = appctx.WithUser(ctx, user)
	ctx = appctx.WithGroup(ctx, group)

	// The claim moved the row to in_progress and counted the run.
	export.Status = models.ExportStatusInProgress
	expReg, err := s.factorySet.ExportRegistryFactory.CreateUserRegistry(ctx)
	if err != nil {
		return errxtrace.Wrap("failed to get export registry", err)
	}
	_, err = expReg.Update(ctx, *export)
	if err != nil {
		return errxtrace.Wrap("failed to update export status", err)
	}

	// Generate the export and collect statistics using user context
	filePath, stats, err := s.generateExport(ctx, *export)
	if err != nil {
		return errxtrace.Wrap("failed to generate export", errors.Join(err, s.markExportFailed(ctx, export, err)))
	}

	// Probe size before creating the FileEntity — both rows need it: the
	// export keeps a denormalized FileSize and the file row needs SizeBytes
	// for the per-group storage-usage aggregation (#1388).
	var artifactSize int64
	if size, sizeErr := s.getFileSize(ctx, filePath); sizeErr == nil {
		artifactSize = size
	}

	// Create file entity for the export using user context
	fileEntity, err := s.createExportFileEntity(ctx, export, filePath, artifactSize)
	if err != nil {
		return errxtrace.Wrap("failed to create export file entity", errors.Join(err, s.markExportFailed(ctx, export, err)))
	}

	// Store statistics in export record
	export.LocationCount = stats.LocationCount
	export.AreaCount = stats.AreaCount
	export.CommodityCount = stats.CommodityCount
	export.ImageCount = stats.ImageCount
	export.InvoiceCount = stats.InvoiceCount
	export.ManualCount = stats.ManualCount
	export.FileCount = stats.FileCount
	export.BinaryDataSize = stats.BinaryDataSize
	export.FileSize = artifactSize

	// Update status to completed using user context
	export.Status = models.ExportStatusCompleted
	export.FileID = &fileEntity.ID
	export.FilePath = filePath // Keep for backward compatibility during migration
	export.CompletedDate = models.PNow()
	export.ErrorMessage = ""

	userReg, err := s.factorySet.ExportRegistryFactory.CreateUserRegistry(ctx)
	if err != nil {
		return errxtrace.Wrap("failed to get export registry", err)
	}

	_, err = userReg.Update(ctx, *export)
	if err != nil {
		return errxtrace.Wrap("failed to update export completion", err)
	}

	return nil
}

// createExportFileEntity creates a file entity for an export artifact. The
// format-specific fields (Ext / MIMEType / LinkedEntityMeta / Tags) come from
// the per-build exportFileMeta so the same row-construction logic serves both
// the `.inb` and legacy XML builds.
//
// The file's name, which the browser saves the download under, names the
// group, the scope and the creation time (exportDownloadName); the blob key
// keeps its own form.
func (s *ExportService) createExportFileEntity(ctx context.Context, export *models.Export, filePath string, sizeBytes int64) (*models.FileEntity, error) {
	exportID := export.ID
	description := export.Description
	filename := exportDownloadName(contextGroupName(ctx), export)

	// Extract tenant and user from context
	tenantID, userID, err := ExtractTenantUserFromContext(ctx)
	if err != nil {
		return nil, errxtrace.Wrap("failed to extract tenant/user context", err)
	}

	// FileEntity is group-scoped (group_id NOT NULL + FK on PostgreSQL),
	// so the export's group must be on the context — exports themselves
	// are always created inside a group-scoped request.
	groupID := appctx.GroupIDFromContext(ctx)
	if groupID == "" {
		return nil, errors.New("group context is required but not found")
	}

	meta := exportFileMeta()

	// Create file entity
	now := time.Now()
	fileEntity := models.FileEntity{
		TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{
			TenantID:        tenantID,
			GroupID:         groupID,
			CreatedByUserID: userID,
		},
		Title:       fmt.Sprintf("Export: %s", description),
		Description: fmt.Sprintf("Export file generated on %s", now.Format("2006-01-02 15:04:05")),
		Type:        models.FileTypeDocument,
		Category:    models.FileCategoryOther, // Export bundles aren't user-facing files; they live outside the four UI tiles
		Tags:        meta.Tags,
		CreatedAt:   now,
		UpdatedAt:   now,
		Links:       []models.FileLink{{EntityType: models.FileLinkExport, EntityID: exportID, Meta: meta.LinkedEntityMeta}},
		File: &models.File{
			Path:         filename,
			OriginalPath: filePath,
			Ext:          meta.Ext,
			MIMEType:     meta.MIMEType,
			SizeBytes:    sizeBytes,
		},
	}

	fileReg, err := s.factorySet.FileRegistryFactory.CreateUserRegistry(ctx)
	if err != nil {
		return nil, errxtrace.Wrap("failed to get file registry", err)
	}

	created, err := fileReg.Create(ctx, fileEntity)
	if err != nil {
		return nil, errxtrace.Wrap("failed to create file entity", err)
	}

	return created, nil
}

// downloadNameGroupBytes caps the cleaned group name in a download name, so a
// long name, or one whose emoji CleanFilename spells out, keeps the whole file
// name far below the usual 255-byte limit of a file system and does not push
// the scope and the date out of a file manager's column.
const downloadNameGroupBytes = 80

// exportDownloadName is the name, without its extension, that an export's
// archive downloads under: "inventario-{group}-{scope}-backup-{YYYY-MM-DD-HHMM}"
// in UTC, lowercased and cleaned for a file system by textutils.CleanFilename,
// for example "inventario-family-full-group-backup-2026-12-17-0807". Several
// groups' backups saved in one folder then sort and read apart. The group is
// left out when the context carries no group name or nothing of it survives
// the cleaning.
func exportDownloadName(groupName string, e *models.Export) string {
	created := time.Now()
	if e.CreatedDate != nil {
		created = e.CreatedDate.ToTime()
	}
	parts := []string{"inventario"}
	if group := truncateUTF8(textutils.CleanFilename(groupName), downloadNameGroupBytes); group != "" {
		parts = append(parts, group)
	}
	scope := "full group"
	if e.Type != models.ExportTypeFullDatabase {
		scope = exportTypeLabel(e.Type)
	}
	parts = append(parts, scope, "backup", created.UTC().Format("2006-01-02 1504"))
	return textutils.CleanFilename(strings.Join(parts, " "))
}

// truncateUTF8 cuts s to at most maxBytes bytes without splitting a character,
// and drops the separators the cut leaves at the end.
func truncateUTF8(s string, maxBytes int) string {
	if len(s) > maxBytes {
		// The last character boundary at or before maxBytes.
		cut := maxBytes
		for cut > 0 && !utf8.RuneStart(s[cut]) {
			cut--
		}
		s = s[:cut]
	}
	return strings.TrimRight(s, "-_ ")
}

// exportFileMetaFields carries the format-specific FileEntity stamping for an
// export artifact. Populated by the per-build exportFileMeta.
type exportFileMetaFields struct {
	Ext              string
	MIMEType         string
	LinkedEntityMeta string
	Tags             models.StringSlice
}

// DeleteExportFile was REMOVED (#2250). It was a raw, unguarded blob delete by
// key — "deprecated, kept for backward compatibility" — with no callers anywhere
// in the tree. A blob key is not row-unique for rows written before #2241, so an
// unguarded key delete is a loaded gun: it destroys the bytes of every other row
// pointing at that key, irreversibly. Export blobs are deleted through the file
// entity system, which asks who else owns the key first.

// getFileSize gets the size of a file in blob storage.
func (s *ExportService) getFileSize(ctx context.Context, filePath string) (int64, error) {
	b, err := blob.OpenBucket(ctx, s.uploadLocation)
	if err != nil {
		return 0, errxtrace.Wrap("failed to open bucket", err)
	}
	defer b.Close()

	attrs, err := b.Attributes(ctx, filePath)
	if err != nil {
		return 0, errxtrace.Wrap("failed to get file attributes", err)
	}

	return attrs.Size, nil
}
