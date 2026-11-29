package services

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"io"
	"log/slog"
	"time"

	errxtrace "github.com/go-extras/errx/stacktrace"
	"gocloud.dev/blob"

	"go.5x5.cz/inventario/registry"
)

// fileChecksumBatchSize bounds how many files the checksum backfill lists per
// round trip.
const fileChecksumBatchSize = 100

// BackfillFileChecksums computes the SHA-256 of every file that has none yet
// (files stored before checksums existed, seeded files) by reading its blob.
// New uploads and restored files get their checksum while their bytes stream,
// so this pass only ever sees the backlog.
//
// A blob that cannot be read is skipped and logged; the pass moves on by id,
// so one missing blob cannot stall the rest. The pass is idempotent: SetChecksum
// writes only an empty checksum, and a second run finds nothing to do.
func BackfillFileChecksums(ctx context.Context, factorySet *registry.FactorySet, uploadLocation string) {
	if factorySet == nil || factorySet.FileRegistryFactory == nil || uploadLocation == "" {
		return
	}
	bucket, err := blob.OpenBucket(ctx, uploadLocation)
	if err != nil {
		slog.WarnContext(ctx, "checksum backfill skipped: bucket unavailable", "error", err.Error())
		return
	}
	defer func() {
		if cerr := bucket.Close(); cerr != nil {
			slog.WarnContext(ctx, "checksum backfill: failed to close bucket", "error", cerr.Error())
		}
	}()

	reg := factorySet.FileRegistryFactory.CreateServiceRegistry()
	start := time.Now()
	updated, failed := 0, 0
	afterID := ""
	for {
		if ctx.Err() != nil {
			return
		}
		batch, err := reg.ListPendingChecksum(ctx, afterID, fileChecksumBatchSize)
		if err != nil {
			slog.WarnContext(ctx, "checksum backfill stopped: failed to list pending files",
				"error", err.Error(), "updated", updated, "failed", failed)
			return
		}
		if len(batch) == 0 {
			break
		}
		for _, file := range batch {
			afterID = file.ID
			sum, err := blobChecksum(ctx, bucket, file.OriginalPath)
			if err == nil {
				err = reg.SetChecksum(ctx, file.ID, sum)
			}
			if err != nil {
				if ctx.Err() != nil {
					return
				}
				failed++
				slog.DebugContext(ctx, "checksum backfill: file skipped", "file_id", file.ID, "error", err.Error())
				continue
			}
			updated++
		}
	}
	if updated > 0 || failed > 0 {
		slog.InfoContext(ctx, "checksum backfill complete",
			"updated", updated, "failed", failed, "duration_ms", time.Since(start).Milliseconds())
	}
}

// blobChecksum returns the hex SHA-256 of the blob stored under key.
func blobChecksum(ctx context.Context, bucket *blob.Bucket, key string) (string, error) {
	r, err := bucket.NewReader(ctx, key, nil)
	if err != nil {
		return "", errxtrace.Wrap("failed to open blob", err)
	}
	defer r.Close()
	h := sha256.New()
	if _, err := io.Copy(h, r); err != nil {
		return "", errxtrace.Wrap("failed to read blob", err)
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

// sleepCtx waits for d and reports false when ctx ended first.
func sleepCtx(ctx context.Context, d time.Duration) bool {
	timer := time.NewTimer(d)
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return false
	case <-timer.C:
		return true
	}
}
