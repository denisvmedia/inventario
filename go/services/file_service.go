package services

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"image"
	"image/jpeg"
	"image/png"
	"log/slog"
	"maps"
	"strings"
	"time"

	"github.com/go-extras/errx"
	errxtrace "github.com/go-extras/errx/stacktrace"
	"gocloud.dev/blob"

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/internal/blobkeys"
	"go.5x5.cz/inventario/internal/mimekit"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
	"go.5x5.cz/inventario/services/imageprocessor"
)

// FileService provides business logic for file operations
type FileService struct {
	factorySet     *registry.FactorySet
	uploadLocation string
	imageProcessor *imageprocessor.ImageProcessor
	thumbnailSizes map[string]int // map of size name to pixel size
}

// NewFileService creates a new file service
func NewFileService(factorySet *registry.FactorySet, uploadLocation string) *FileService {
	return &FileService{
		factorySet:     factorySet,
		uploadLocation: uploadLocation,
		imageProcessor: imageprocessor.NewDefault(),
		thumbnailSizes: maps.Clone(thumbnailSizes),
	}
}

// exifHeadBytes is how much of a JPEG GenerateThumbnails reads ahead for its
// EXIF block. The block is at most 64 KiB and comes before the image data,
// usually right after the start of the file.
const exifHeadBytes = 256 << 10

// GenerateThumbnails writes the thumbnails of a JPEG or PNG file and marks
// the file ThumbnailsOriented. A JPEG is turned the way its EXIF orientation
// says first, as a browser turns the full photo, because a thumbnail is
// re-encoded without the tag. Other types are skipped.
func (s *FileService) GenerateThumbnails(ctx context.Context, file *models.FileEntity) error {
	// Only generate thumbnails for supported image types
	if !mimekit.IsImage(file.MIMEType) {
		return nil // Not an error, just skip thumbnail generation
	}

	// Only support JPEG and PNG for thumbnail generation
	if !strings.HasPrefix(file.MIMEType, "image/jpeg") && !strings.HasPrefix(file.MIMEType, "image/png") {
		return nil // Skip unsupported image formats
	}

	b, err := blob.OpenBucket(ctx, s.uploadLocation)
	if err != nil {
		return errxtrace.Wrap("failed to open bucket", err)
	}
	defer b.Close()

	// Read the original image
	reader, err := b.NewReader(ctx, file.OriginalPath, nil)
	if err != nil {
		return errxtrace.Wrap("failed to open original image", err)
	}
	defer reader.Close()

	// Decode the image
	var img image.Image
	orientation := imageprocessor.OrientationNormal
	switch file.MIMEType {
	case "image/jpeg":
		buffered := bufio.NewReaderSize(reader, exifHeadBytes)
		// A file shorter than the buffer returns all of it with io.EOF.
		head, _ := buffered.Peek(exifHeadBytes)
		orientation = imageprocessor.JPEGOrientation(head)
		img, err = jpeg.Decode(buffered)
	case "image/png":
		img, err = png.Decode(reader)
	default:
		return nil // Skip unsupported formats
	}
	if err != nil {
		return errxtrace.Wrap("failed to decode image", err)
	}

	// Generate thumbnails for each size. Scaling fits the longer side, so
	// turning the small result gives the same picture as turning the photo.
	for sizeName, maxSize := range s.thumbnailSizes {
		// Decoding and resizing do not watch ctx, so a run past its deadline
		// stops here instead of resizing for nothing.
		if err := ctx.Err(); err != nil {
			return errxtrace.Wrap("thumbnail generation stopped", err)
		}
		thumbnailPath := s.getThumbnailPath(file.TenantID, file.ID, sizeName)
		thumbnail := imageprocessor.Orient(s.imageProcessor.CreateThumbnail(img, maxSize), orientation)
		if err := writeThumbnail(ctx, b, thumbnailPath, thumbnail); err != nil {
			return err
		}
	}

	// The thumbnail worker has no user, so the mark goes through the service
	// registry; the row is the one the caller read.
	if err := s.factorySet.FileRegistryFactory.CreateServiceRegistry().SetThumbnailsOriented(ctx, file.ID); err != nil {
		return errxtrace.Wrap("failed to mark thumbnails oriented", err)
	}
	return nil
}

// writeThumbnail stores one thumbnail as JPEG, for consistency and smaller
// files. The blob exists only when the write returns nil: a failed encode
// cancels the write, and a failed commit is an error, so the job that asked
// for the thumbnail fails rather than completing without it.
func writeThumbnail(ctx context.Context, b *blob.Bucket, key string, img image.Image) error {
	// Canceling the writer's context before Close discards the write.
	writeCtx, cancel := context.WithCancel(ctx)
	defer cancel()

	writer, err := b.NewWriter(writeCtx, key, nil)
	if err != nil {
		return errxtrace.Wrap("failed to create thumbnail writer", err)
	}
	if err := jpeg.Encode(writer, img, &jpeg.Options{Quality: 90}); err != nil {
		cancel()
		_ = writer.Close()
		return errxtrace.Wrap("failed to encode thumbnail", err)
	}
	if err := writer.Close(); err != nil {
		return errxtrace.Wrap("failed to save thumbnail", err)
	}
	return nil
}

// getThumbnailPath generates the canonical tenant-prefixed thumbnail
// blob key for the given file. All thumbnails are saved as JPEG
// regardless of the original format. The blob key shape is owned by
// blobkeys.BuildThumbnailBlobKey; the helper is preserved here only as
// the FileService's single call site so the service is the single
// derivation point for the rest of the codebase.
func (s *FileService) getThumbnailPath(tenantID, fileID, sizeName string) string {
	return blobkeys.BuildThumbnailBlobKey(tenantID, fileID, sizeName)
}

// GetThumbnailPaths returns the canonical blob keys for every
// thumbnail derived from the given file. Post-#1793 the keys are
// tenant-prefixed; `tenantID` is read off the FileEntity by the
// caller (the file row is the source of truth for which tenant owns
// the blob).
func (s *FileService) GetThumbnailPaths(tenantID, fileID string) map[string]string {
	thumbnails := make(map[string]string)
	for sizeName := range s.thumbnailSizes {
		thumbnails[sizeName] = s.getThumbnailPath(tenantID, fileID, sizeName)
	}
	return thumbnails
}

// DeleteFileWithPhysical deletes a file entity and its associated physical
// file. The ordering is row-first, blob-best-effort (#2117):
//
//  1. Resolve the file row.
//  2. Break the thumbnail_generation_jobs.file_id -> files(id) FK (NO ACTION)
//     by first deleting the user_concurrency_slots that reference each job
//     (slots.job_id -> thumbnail_generation_jobs(id), NO ACTION) and then the
//     jobs themselves.
//  3. Delete the file row.
//  4. Only after the row delete commits, best-effort delete the physical blob
//     and its thumbnails. Blob failures are swallowed/logged and never surface
//     as an error, so a missing or unreachable blob can never leave the row
//     undeleted (the previous blob-first ordering aborted before the row was
//     removed, which is what broke the restore path in processor_shared.go).
func (s *FileService) DeleteFileWithPhysical(ctx context.Context, fileID string) error {
	fileReg, err := s.factorySet.FileRegistryFactory.CreateUserRegistry(ctx)
	if err != nil {
		return errxtrace.Wrap("failed to create file registry", err)
	}

	// Get the file entity first
	file, err := fileReg.Get(ctx, fileID)
	if err != nil {
		return errxtrace.Wrap("failed to get file entity", err)
	}

	// Break the thumbnail-generation chain before the file row is removed so
	// the NO ACTION FKs (slots -> jobs -> files) don't block the delete.
	if err := s.deleteThumbnailGenerationChain(ctx, fileID); err != nil {
		return errxtrace.Wrap("failed to delete thumbnail generation chain", err)
	}

	// Delete the file entity from database
	if err := fileReg.Delete(ctx, fileID); err != nil {
		return errxtrace.Wrap("failed to delete file entity", err)
	}

	// The row delete has committed. From here on, blob cleanup is best-effort:
	// a failure to remove the physical blob or its thumbnails must never undo
	// the row delete or surface as an error to the caller.
	if file.File != nil && file.File.OriginalPath != "" {
		// The row is already gone (#2120 is row-first), so the batch is empty:
		// any row still referencing this key is somebody else's, and its bytes
		// must survive.
		if err := s.deletePhysicalFileAndThumbnails(ctx, file.TenantID, fileID, file.File.OriginalPath, file.File.MIMEType, nil); err != nil {
			slog.WarnContext(ctx, "failed to delete physical blob after file row delete (best-effort)",
				"file_id", fileID, "tenant_id", file.TenantID, "error", err.Error())
		}
	}

	return nil
}

// deleteThumbnailGenerationChain removes the thumbnail-generation jobs that
// reference the given file along with the concurrency slots that reference
// those jobs, in FK-safe order (slots -> jobs). A file can own more than one
// job (a failed job plus a retry), so every job's slots must be cleared — not
// just one — or the leftover jobs' slots dangle and FK-fail the file delete on
// postgres. All registry deletes here are idempotent: a second call (or a file
// that never had a job) matches zero rows and returns nil. Each job's slots are
// cleared first because the slots.job_id -> jobs(id) FK is NO ACTION and must
// be gone before the job row can be removed.
//
// The teardown runs through SERVICE (RLS-bypassing) registries, and that is
// load-bearing: a thumbnail job is owned by the user who REQUESTED generation,
// not by the file's creator (ThumbnailGenerationService.RequestThumbnailGeneration
// stamps UserID = the requesting user on purpose, so one member cannot spend
// another's rate limit), and merely VIEWING a not-yet-generated thumbnail
// enqueues one (servePlaceholderThumbnail). The jobs table's RLS policy is
// `tenant_id = ... AND user_id = get_current_user_id()`, so a user-scoped
// teardown cannot SEE — let alone delete — a job another group member created
// for the same file. The job row then survives and the file delete trips
// fk_thumbnail_job_file (NO ACTION; PostgreSQL's RI check bypasses row
// security, so an invisible child still blocks the parent).
//
// Caller-side authorization is unaffected: DeleteFileWithPhysical has already
// resolved the file through a USER registry, so by the time the chain is torn
// down the caller has been proven to own it. Widening only the job/slot
// teardown deletes strictly the rows that reference THIS file id.
func (s *FileService) deleteThumbnailGenerationChain(ctx context.Context, fileID string) error {
	jobReg := s.factorySet.ThumbnailGenerationJobRegistryFactory.CreateServiceRegistry()

	// Resolve every job for this file so each job's slots can be cleared before
	// the job rows are deleted. No job is not an error — the file may never
	// have had thumbnails generated.
	jobs, err := jobReg.ListByFileID(ctx, fileID)
	if err != nil {
		return errxtrace.Wrap("failed to list thumbnail jobs for file", err, errx.Attrs("file_id", fileID))
	}

	if len(jobs) > 0 {
		slotReg := s.factorySet.UserConcurrencySlotRegistryFactory.CreateServiceRegistry()
		for _, job := range jobs {
			if slotErr := slotReg.DeleteByJobID(ctx, job.ID); slotErr != nil {
				return errxtrace.Wrap("failed to delete concurrency slots for thumbnail job", slotErr, errx.Attrs("file_id", fileID, "job_id", job.ID))
			}
		}
	}

	// Delete every job referencing the file (idempotent; no-op on zero rows).
	if err := jobReg.DeleteByFileID(ctx, fileID); err != nil {
		return errxtrace.Wrap("failed to delete thumbnail generation jobs for file", err, errx.Attrs("file_id", fileID))
	}

	return nil
}

// DeletePhysicalFile deletes only the physical file from storage
func (s *FileService) DeletePhysicalFile(ctx context.Context, filePath string) error {
	return s.deletePhysicalFile(ctx, filePath)
}

// DeletePhysicalFilesForGroup deletes every physical blob (and its thumbnails)
// that belongs to the given (tenant, group) pair. It is intended for the
// group-purge background worker and therefore uses a service-mode file
// registry to bypass tenant/group RLS. Database rows are NOT touched here —
// that is the responsibility of the GroupPurger. Callers must ensure the
// group is in pending_deletion state before invoking this method.
//
// The method is fail-fast: the first blob that fails to delete aborts the
// entire sweep so the orchestration layer can leave the group in
// pending_deletion and retry on the next tick.
func (s *FileService) DeletePhysicalFilesForGroup(ctx context.Context, tenantID, groupID string) error {
	if tenantID == "" || groupID == "" {
		return errxtrace.Wrap("tenantID and groupID are required", registry.ErrFieldRequired)
	}

	fileReg := s.factorySet.FileRegistryFactory.CreateServiceRegistry()
	files, err := fileReg.ListByGroup(ctx, tenantID, groupID)
	if err != nil {
		return errxtrace.Wrap("failed to list files by group", err)
	}

	// The rows are still in the table while this sweep runs (the GroupPurger
	// removes them afterwards), so the shared-key guard has to be told which
	// rows are ours — otherwise every blob would look shared with itself and
	// nothing would ever be cleaned up. A row in ANOTHER group that shares a
	// pre-#2241 key is NOT in this set, and its bytes survive.
	batch := blobDeleteBatch(files)

	for _, file := range files {
		if file == nil {
			continue
		}
		if file.File == nil || file.File.OriginalPath == "" {
			continue
		}
		if err := s.deletePhysicalFileAndThumbnails(ctx, file.TenantID, file.ID, file.File.OriginalPath, file.File.MIMEType, batch); err != nil {
			return errxtrace.Wrap(fmt.Sprintf("failed to delete physical blobs for file %s", file.ID), err)
		}
	}
	return nil
}

// blobDeleteBatch is the set of row IDs a blob sweep is removing, for the
// #2241 shared-key guard.
func blobDeleteBatch(files []*models.FileEntity) map[string]bool {
	batch := make(map[string]bool, len(files))
	for _, file := range files {
		if file != nil {
			batch[file.ID] = true
		}
	}
	return batch
}

// DeletePhysicalFilesForTenant deletes every physical blob (and its
// thumbnails) that belongs to the given tenant. It is the tenant-level
// analogue of DeletePhysicalFilesForGroup, intended for the admin tenant
// hard-delete flow (#2115), and likewise uses a service-mode file registry to
// bypass tenant/group RLS. Database rows are NOT touched here — that is the
// responsibility of the TenantPurger. Trashed files are included: their
// blobs are still in the bucket.
//
// The method is fail-fast: the first blob that fails to delete aborts the
// entire sweep so the orchestration layer can leave the tenant intact and the
// operator can retry once object storage is healthy.
func (s *FileService) DeletePhysicalFilesForTenant(ctx context.Context, tenantID string) error {
	if tenantID == "" {
		return errxtrace.Wrap("tenantID is required", registry.ErrFieldRequired)
	}

	fileReg := s.factorySet.FileRegistryFactory.CreateServiceRegistry()
	files, err := fileReg.ListByTenant(ctx, tenantID)
	if err != nil {
		return errxtrace.Wrap("failed to list files for tenant", err)
	}

	// Keep only the rows this hard-delete actually removes BEFORE building the
	// guard's batch: a batch that held another tenant's row would tell the
	// guard that row is "ours" and hand it that tenant's bytes to delete.
	// Cross-tenant sharing is not hypothetical — legacy flat keys predate the
	// #1793 tenant prefix. ListByTenant already narrows; the check stays as a
	// second line of defense.
	owned := make([]*models.FileEntity, 0, len(files))
	for _, file := range files {
		if file == nil || file.TenantID != tenantID {
			continue
		}
		owned = append(owned, file)
	}
	batch := blobDeleteBatch(owned)

	for _, file := range owned {
		if file.File == nil || file.File.OriginalPath == "" {
			continue
		}
		if err := s.deletePhysicalFileAndThumbnails(ctx, file.TenantID, file.ID, file.File.OriginalPath, file.File.MIMEType, batch); err != nil {
			return errxtrace.Wrap(fmt.Sprintf("failed to delete physical blobs for file %s", file.ID), err)
		}
	}
	return nil
}

// deletePhysicalFileAndThumbnails deletes the physical file and all its
// thumbnails. `tenantID` is the tenant that owns the row — used to
// derive the canonical thumbnail blob keys (#1793). For legacy rows
// whose blob lives under a flat key, the original-file delete uses the
// stored OriginalPath verbatim (treated as opaque) so an unbackfilled
// row still cleans up cleanly. The thumbnail-key derivation only knows
// the new layout; an unbackfilled row's legacy thumbnails are deleted
// best-effort by the backfill itself.
//
// `batch` is the set of file-row IDs this caller is removing. It exists for the
// SHARED-KEY guard below and nothing else; nil is correct for a caller whose
// row is already gone from the table.
func (s *FileService) deletePhysicalFileAndThumbnails(ctx context.Context, tenantID, fileID, filePath, mimeType string, batch map[string]bool) error {
	// SHARED-KEY GUARD (#2241). A blob key is NOT row-unique: uploads minted
	// before #2241 are keyed `<sanitized-name>-<unix SECONDS><ext>` with no
	// group segment, no row segment and no randomness, so two rows — two
	// members of different groups, one user multi-selecting two same-named
	// files — can legitimately share one key. Deleting the blob by key would
	// destroy the bytes of every OTHER row pointing at it, and `files` has no
	// soft-delete and no trash: that loss is irreversible.
	//
	// New uploads carry a UUID and cannot collide, but the rows already sitting
	// in deployed databases can, forever. So the delete asks the question
	// directly, every time: does a row OUTSIDE this caller's batch still
	// reference this blob? If so the bytes stay, and the blob is simply left
	// behind, and reclaimed by the LAST owner's delete (which finds no other
	// row on the key and sweeps it). Note the orphan-file GC does NOT collect
	// rowless ORIGINAL blobs — it sweeps file rows and thumbnails only — so the
	// last owner is the reclaim path, not a backstop. Leaking a blob is
	// recoverable; destroying a live file's bytes is not, so the guard fails in
	// that direction on purpose.
	shared, err := s.blobSharedOutsideBatch(ctx, filePath, batch)
	if err != nil {
		// FAIL CLOSED: if we cannot prove the key unshared, we do not delete
		// the bytes. The row is already (or about to be) gone either way.
		return errxtrace.Wrap("failed to check whether the blob is shared by other file rows", err)
	}
	if shared {
		slog.WarnContext(ctx, "keeping a blob shared by another file row (#2241)",
			"file_id", fileID, "tenant_id", tenantID, "blob_key", filePath)
	} else if err := s.deletePhysicalFile(ctx, filePath); err != nil {
		return errxtrace.Wrap("failed to delete original file", err)
	}

	// Delete thumbnails if it's an image file
	if mimekit.IsImage(mimeType) {
		// Walk both the canonical (tenant-prefixed) and legacy
		// (flat) thumbnail keys so a row whose original blob has
		// been backfilled to a new key still has its legacy
		// thumbnails cleaned up if they happen to linger.
		thumbnailPaths := s.GetThumbnailPaths(tenantID, fileID)
		for sizeName, thumbnailPath := range thumbnailPaths {
			// Don't fail if thumbnail doesn't exist - it might not have been generated
			_ = s.deletePhysicalFile(ctx, thumbnailPath)
			// Legacy-key cleanup. No-op for already-prefixed rows
			// because the bucket-Exists check inside
			// deletePhysicalFile short-circuits on missing.
			_ = s.deletePhysicalFile(ctx, fmt.Sprintf("thumbnails/%s_%s.jpg", fileID, sizeName))
		}
	}

	return nil
}

// blobSharedOutsideBatch reports whether any file row OTHER than the ones in
// `batch` still references blobKey (#2241).
//
// IDs, not a count: the callers are deleting a BATCH (a group purge, a tenant
// hard-delete) and the rows in that batch are still in the table when the blobs
// are swept, so "how many rows reference this key" cannot answer the question
// without arithmetic over the batch — and arithmetic that is subtly wrong here
// destroys user data. Asking for the ids and subtracting the batch cannot be
// wrong by an off-by-one.
//
// A caller whose row is already deleted passes a nil batch: then ANY id that
// comes back is somebody else's.
//
// The lookup is service-mode (RLS-bypassing) and deliberately NOT tenant-scoped
// — legacy flat keys predate the #1793 tenant prefix, so the row sharing a key
// can live in another tenant entirely, and a tenant-scoped check would not see
// the very row whose bytes are at stake.
func (s *FileService) blobSharedOutsideBatch(ctx context.Context, blobKey string, batch map[string]bool) (bool, error) {
	if blobKey == "" {
		return false, nil
	}
	ids, err := s.factorySet.FileRegistryFactory.CreateServiceRegistry().ListIDsByOriginalPath(ctx, blobKey)
	if err != nil {
		return false, err
	}

	// FAIL CLOSED when the answer is empty but the caller is holding rows
	// (#2250). A non-empty batch means those rows are STILL in the table — the
	// group and tenant purges sweep blobs before their rows are dropped — so a
	// lookup that returns nothing has failed to see rows we have in our hand. A
	// lookup that cannot see our own rows is equally blind to the cross-tenant
	// sharer this guard exists to protect, and its silence is not evidence that
	// the bytes are free.
	//
	// (An empty answer with an EMPTY batch is the opposite: that is
	// DeleteFileWithPhysical, whose row is already gone, so "no ids" is exactly
	// the sole-owner case. Same emptiness, opposite meaning — which is why the
	// batch, not the count, decides.)
	if len(batch) > 0 && len(ids) == 0 {
		return true, nil
	}

	for _, id := range ids {
		if !batch[id] {
			return true, nil
		}
	}
	return false, nil
}

// BlobSharedByOtherRows reports whether any file row OTHER than excludeFileID
// references blobKey (#2250). It is the guard for blob deletes that happen
// OUTSIDE FileService — the restore importer superseding a re-pointed row's old
// blob, the blob backfill dropping a legacy key — which is to say: outside
// deletePhysicalFileAndThumbnails, where the #2241 guard lives.
//
// Those paths exist and they delete by key, so the invariant "no blob delete
// destroys a live row's bytes" is only true if they ask this too. Pass "" for
// excludeFileID when no row is exempt.
//
// Errors are the caller's to fail closed on: a caller that cannot prove the key
// unshared must KEEP the bytes. Leaking a blob is recoverable; destroying a live
// file's bytes is not.
func (s *FileService) BlobSharedByOtherRows(ctx context.Context, blobKey, excludeFileID string) (bool, error) {
	batch := map[string]bool{}
	if excludeFileID != "" {
		batch[excludeFileID] = true
	}
	return s.blobSharedOutsideBatch(ctx, blobKey, batch)
}

// deletePhysicalFile is the unified implementation for deleting physical files
func (s *FileService) deletePhysicalFile(ctx context.Context, filePath string) error {
	b, err := blob.OpenBucket(ctx, s.uploadLocation)
	if err != nil {
		return errxtrace.Wrap("failed to open bucket", err)
	}
	defer b.Close()

	// Check if file exists before trying to delete it
	exists, err := b.Exists(ctx, filePath)
	if err != nil {
		return errxtrace.Wrap("failed to check if file exists", err)
	}

	if !exists {
		// File doesn't exist, nothing to delete - this is not an error
		return nil
	}

	err = b.Delete(ctx, filePath)
	if err != nil {
		return errxtrace.Wrap("failed to delete file", err)
	}

	return nil
}

// DetachEntityFiles removes an entity's attachments when the entity is
// deleted. A file attached to another entity as well loses only this link; a
// file that was attached to this entity alone is deleted, row and blob. The
// entity-deletion paths call it after the entity row is gone: the links carry
// no foreign key to the entity, so they are still there to be found, and a
// retry after a crash finds the files it has not handled yet.
func (s *FileService) DetachEntityFiles(ctx context.Context, entityType, entityID string) error {
	fileReg, err := s.factorySet.FileRegistryFactory.CreateUserRegistry(ctx)
	if err != nil {
		return errxtrace.Wrap("failed to create file registry", err)
	}

	files, err := fileReg.ListByLinkedEntity(ctx, entityType, entityID)
	if err != nil {
		return errxtrace.Wrap("failed to get linked files", err)
	}

	for _, file := range files {
		deleted, err := s.DeleteFileIfUnlinked(ctx, file.ID, entityType, entityID)
		if errors.Is(err, registry.ErrNotFound) {
			continue
		}
		if err != nil {
			return errxtrace.Wrap("failed to delete linked file", err, errx.Attrs("file_id", file.ID))
		}
		if deleted {
			continue
		}
		// The file is attached elsewhere too: drop only this entity's link.
		link := file.LinkTo(entityType, entityID)
		if link == nil {
			continue
		}
		if _, err := fileReg.RemoveLink(ctx, file.ID, link.ID); err != nil && !errors.Is(err, registry.ErrNotFound) {
			return errxtrace.Wrap("failed to remove file link", err, errx.Attrs("file_id", file.ID))
		}
		if err := s.followTrashedHolder(ctx, fileReg, file, link.ID); err != nil {
			return err
		}
	}

	// Trashed files keep their links while they wait in Trash. Their link to
	// this entity goes too, so a restored file does not point at it.
	if _, err := fileReg.RemoveLinksToEntity(ctx, entityType, entityID); err != nil {
		return errxtrace.Wrap("failed to remove links of trashed files", err, errx.Attrs("entity_type", entityType, "entity_id", entityID))
	}

	return nil
}

// followTrashedHolder moves a live file to Trash when, after losing the link
// removedLinkID, every link it has left points at an item in Trash. The file
// then belongs to that item: restoring the item brings it back, purging the
// item deletes it. A file with no links left stays live as a standalone file.
func (s *FileService) followTrashedHolder(ctx context.Context, fileReg registry.FileRegistry, file *models.FileEntity, removedLinkID string) error {
	comReg, err := s.factorySet.CommodityRegistryFactory.CreateUserRegistry(ctx)
	if err != nil {
		return errxtrace.Wrap("failed to create commodity registry", err)
	}
	holder := ""
	for _, l := range file.Links {
		if l.ID == removedLinkID {
			continue
		}
		if l.EntityType != models.FileLinkCommodity {
			return nil // an area, location or export keeps the file live
		}
		if _, err := comReg.Get(ctx, l.EntityID); err == nil {
			return nil
		} else if !errors.Is(err, registry.ErrNotFound) {
			return errxtrace.Wrap("failed to look up linked item", err, errx.Attrs("commodity_id", l.EntityID))
		}
		if holder == "" {
			if _, err := comReg.GetTrashed(ctx, l.EntityID); err == nil {
				holder = l.EntityID
			}
		}
	}
	if holder == "" {
		return nil
	}
	deletedBy := ""
	if user := appctx.UserFromContext(ctx); user != nil {
		deletedBy = user.ID
	}
	if err := fileReg.Trash(ctx, file.ID, deletedBy, holder, time.Now()); err != nil && !errors.Is(err, registry.ErrNotFound) {
		return errxtrace.Wrap("failed to move file to Trash with its item", err, errx.Attrs("file_id", file.ID))
	}
	return nil
}

// PurgeTrashedFile permanently deletes a trashed file: its thumbnail jobs, its
// row and links, then, best effort, its blob and thumbnails. The blob stays
// when another row, live or trashed, still references the key. Reports false
// when the file was no longer in Trash (restored or purged concurrently).
// fileReg decides the scope: a user registry for a request, a service
// registry for the purge worker.
func (s *FileService) PurgeTrashedFile(ctx context.Context, fileReg registry.FileRegistry, file *models.FileEntity) (bool, error) {
	if err := s.deleteThumbnailGenerationChain(ctx, file.ID); err != nil {
		return false, errxtrace.Wrap("failed to delete thumbnail generation chain", err)
	}
	deleted, err := fileReg.PurgeTrashed(ctx, file.ID)
	if err != nil || !deleted {
		return false, err
	}
	if file.File != nil && file.File.OriginalPath != "" {
		if err := s.deletePhysicalFileAndThumbnails(ctx, file.TenantID, file.ID, file.File.OriginalPath, file.File.MIMEType, nil); err != nil {
			slog.WarnContext(ctx, "failed to delete physical blob after purging a trashed file (best-effort)",
				"file_id", file.ID, "tenant_id", file.TenantID, "error", err.Error())
		}
	}
	return true, nil
}

// DeleteFileIfUnlinked deletes a file, row and blob, when no link other than
// those to (ignoreEntityType, ignoreEntityID) points at it, and reports whether
// it did. A file that is attached elsewhere, also by a link added while this
// runs, is kept. The blob cleanup follows the same row-first, best-effort
// contract as DeleteFileWithPhysical.
func (s *FileService) DeleteFileIfUnlinked(ctx context.Context, fileID, ignoreEntityType, ignoreEntityID string) (bool, error) {
	fileReg, err := s.factorySet.FileRegistryFactory.CreateUserRegistry(ctx)
	if err != nil {
		return false, errxtrace.Wrap("failed to create file registry", err)
	}

	file, err := fileReg.Get(ctx, fileID)
	if err != nil {
		return false, errxtrace.Wrap("failed to get file entity", err)
	}
	for _, l := range file.Links {
		if l.EntityType != ignoreEntityType || l.EntityID != ignoreEntityID {
			return false, nil
		}
	}

	if err := s.deleteThumbnailGenerationChain(ctx, fileID); err != nil {
		return false, errxtrace.Wrap("failed to delete thumbnail generation chain", err)
	}

	deleted, err := fileReg.DeleteIfUnlinked(ctx, fileID, ignoreEntityType, ignoreEntityID)
	if err != nil || !deleted {
		return false, err
	}

	if file.File != nil && file.File.OriginalPath != "" {
		if err := s.deletePhysicalFileAndThumbnails(ctx, file.TenantID, fileID, file.File.OriginalPath, file.File.MIMEType, nil); err != nil {
			slog.WarnContext(ctx, "failed to delete physical blob after file row delete (best-effort)",
				"file_id", fileID, "tenant_id", file.TenantID, "error", err.Error())
		}
	}
	return true, nil
}

// ResolveThumbnail resolves the bucket-relative key from which a
// thumbnail should be read for the given file, and whether it actually
// exists in the bucket. Canonical tenant-prefixed key (#1793) is tried
// first; legacy flat-key fallback (`thumbnails/<id>_<size>.jpg`) lets
// rows that pre-date the backfill keep rendering. When neither key
// exists, the canonical key is returned with `exists=false` so callers
// can render a placeholder against the post-migration layout.
//
// One bucket open per call — combines what `ThumbnailExists` and
// `ThumbnailReadPath` did in separate passes.
func (s *FileService) ResolveThumbnail(ctx context.Context, tenantID, fileID, size string) (path string, exists bool, err error) {
	if !IsThumbnailSize(size) {
		return "", false, errxtrace.Classify(ErrInvalidThumbnailSize, errx.Attrs("size", size))
	}

	b, err := blob.OpenBucket(ctx, s.uploadLocation)
	if err != nil {
		return "", false, errxtrace.Wrap("failed to open bucket", err)
	}
	defer b.Close()

	canonical := s.getThumbnailPath(tenantID, fileID, size)
	canonicalExists, err := b.Exists(ctx, canonical)
	if err != nil {
		return "", false, errxtrace.Wrap("failed to check thumbnail existence", err, errx.Attrs("thumbnail_path", canonical))
	}
	if canonicalExists {
		return canonical, true, nil
	}

	legacy := fmt.Sprintf("thumbnails/%s_%s.jpg", fileID, size)
	legacyExists, err := b.Exists(ctx, legacy)
	if err != nil {
		return "", false, errxtrace.Wrap("failed to check legacy thumbnail existence", err, errx.Attrs("thumbnail_path", legacy))
	}
	if legacyExists {
		return legacy, true, nil
	}
	return canonical, false, nil
}
