package services

import (
	"context"
	"errors"
	"log/slog"
	"time"

	"gocloud.dev/blob"

	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry"
)

// storageBackfillBatchSize bounds how many rows the backfill pulls per
// chunk. Picked low enough that even a multi-million-row install
// doesn't materialize the whole catalogue in memory at boot, high
// enough that each round-trip carries useful work.
const storageBackfillBatchSize = 200

// BackfillFileSizes walks every file row whose size_bytes is still 0 and
// updates it with the byte size reported by the upload bucket. Such rows
// pre-date the column added in #1388, or belong to an export whose size
// probe failed after the archive was written. The function
// is idempotent: a second invocation is a no-op once every row has
// been measured.
//
// Pulls rows in chunks via FileRegistry.ListPendingSizeBackfill so the
// query is bounded by SQL — the previous implementation called List()
// and filtered in memory, which scaled with the entire catalogue at
// every boot.
//
// Errors against individual blobs are logged and swallowed — a missing
// or unreadable object must not block the rest of the catalogue from
// being measured. The function is safe to call from a goroutine at
// boot; it stops early if ctx is cancelled.
func BackfillFileSizes(ctx context.Context, factorySet *registry.FactorySet, uploadLocation string) {
	if factorySet == nil || uploadLocation == "" {
		return
	}

	bucket, err := blob.OpenBucket(ctx, uploadLocation)
	if err != nil {
		slog.WarnContext(ctx, "storage backfill skipped: bucket unavailable", "error", err.Error())
		return
	}
	defer func() {
		if cerr := bucket.Close(); cerr != nil {
			slog.WarnContext(ctx, "storage backfill: failed to close bucket", "error", cerr.Error())
		}
	}()

	fileReg := factorySet.FileRegistryFactory.CreateServiceRegistry()

	start := time.Now()
	updated, failed := 0, 0
	for {
		if ctx.Err() != nil {
			slog.InfoContext(ctx, "storage backfill cancelled",
				"updated", updated, "failed", failed)
			return
		}

		batch, listErr := fileReg.ListPendingSizeBackfill(ctx, storageBackfillBatchSize)
		if listErr != nil {
			slog.WarnContext(ctx, "storage backfill skipped: failed to list pending files",
				"error", listErr.Error(), "updated", updated, "failed", failed)
			return
		}
		if len(batch) == 0 {
			break
		}

		// Track how many rows actually advanced this round so we don't
		// loop forever on rows that legitimately can't be re-stat'd
		// (missing blobs leave size_bytes at 0). When every row in a
		// batch failed, the next ListPending call would return the
		// same set — bail out instead.
		result := backfillBatch(ctx, fileReg, bucket, batch)
		updated += result.updated
		failed += result.failed
		if result.cancelled {
			slog.InfoContext(ctx, "storage backfill cancelled",
				"updated", updated, "failed", failed)
			return
		}

		// Nothing left the pending set: either every row failed, or every
		// row was a genuinely empty blob rewritten to the same 0. Both mean
		// the next batch is this batch, so stop rather than spin.
		if result.advanced == 0 {
			break
		}
	}

	slog.InfoContext(ctx, "storage backfill complete",
		"updated", updated, "failed", failed,
		"duration_ms", time.Since(start).Milliseconds())
}

// backfillBatch processes one chunk of pending rows. Split out of the
// outer loop so the per-batch error handling doesn't pile cyclomatic
// complexity on BackfillFileSizes itself. Returns (updated, failed,
// cancelled) where `cancelled` signals the outer loop to bail out.
// backfillResult separates "wrote a row" from "the row left the pending set".
// ListPendingSizeBackfill selects size_bytes = 0, so a genuinely empty blob is
// rewritten to the same 0 and stays selected: counting that as progress spun
// the caller's loop for the life of the process (#2129).
type backfillResult struct {
	updated   int
	advanced  int
	failed    int
	cancelled bool
}

func backfillBatch(ctx context.Context, fileReg backfillFileRegistry, bucket *blob.Bucket, batch []*models.FileEntity) backfillResult {
	var res backfillResult
	for _, file := range batch {
		if ctx.Err() != nil {
			res.cancelled = true
			return res
		}
		if file == nil || file.File == nil {
			continue
		}

		attrs, attrErr := bucket.Attributes(ctx, file.OriginalPath)
		if attrErr != nil {
			// File may have been moved or deleted from the bucket;
			// leave the row at 0 and continue. Don't fail the whole
			// pass.
			if !errors.Is(attrErr, context.Canceled) {
				slog.DebugContext(ctx, "storage backfill: missing blob",
					"file_id", file.ID, "blob_key", file.OriginalPath, "error", attrErr.Error())
			}
			res.failed++
			continue
		}

		// Only size_bytes is written, so a title or link edit made since the
		// batch was listed is kept.
		if updErr := fileReg.SetSize(ctx, file.ID, attrs.Size); updErr != nil {
			slog.DebugContext(ctx, "storage backfill: update failed",
				"file_id", file.ID, "error", updErr.Error())
			res.failed++
			continue
		}
		res.updated++
		if attrs.Size > 0 {
			res.advanced++
		}
	}
	return res
}

// backfillFileRegistry narrows the registry surface backfillBatch
// touches — only SetSize on a service-mode FileRegistry. Stated as a
// local interface so the helper is trivially mockable in tests
// without dragging in the whole registry.FileRegistry contract.
type backfillFileRegistry interface {
	SetSize(ctx context.Context, id string, sizeBytes int64) error
}
