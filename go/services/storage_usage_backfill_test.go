package services

import (
	"context"
	"testing"

	qt "github.com/frankban/quicktest"
	"gocloud.dev/blob"
	_ "gocloud.dev/blob/memblob" // register memblob driver

	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/models"
	"go.5x5.cz/inventario/registry/memory"
)

type stubBackfillRegistry struct {
	updates int
}

func (s *stubBackfillRegistry) SetSize(context.Context, string, int64) error {
	s.updates++
	return nil
}

func fileAt(path string) *models.FileEntity {
	return &models.FileEntity{File: &models.File{OriginalPath: path}}
}

// TestBackfillBatch_EmptyBlobDoesNotCountAsProgress is the regression test for
// the hot loop in #2129. ListPendingSizeBackfill selects size_bytes = 0, so a
// genuinely empty blob is rewritten to the same 0 and stays selected. Counting
// that write as progress kept the caller's loop alive for the life of the
// process, with no sleep between rounds.
func TestBackfillBatch_EmptyBlobDoesNotCountAsProgress(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()

	bucket, err := blob.OpenBucket(ctx, "mem://")
	c.Assert(err, qt.IsNil)
	defer bucket.Close()

	c.Assert(bucket.WriteAll(ctx, "empty", []byte{}, nil), qt.IsNil)
	c.Assert(bucket.WriteAll(ctx, "sized", []byte("0123456789"), nil), qt.IsNil)

	reg := &stubBackfillRegistry{}
	res := backfillBatch(ctx, reg, bucket,
		[]*models.FileEntity{fileAt("empty"), fileAt("sized")})

	c.Assert(res.cancelled, qt.IsFalse)
	c.Assert(res.failed, qt.Equals, 0)
	c.Assert(res.updated, qt.Equals, 2, qt.Commentf("both rows were written"))
	c.Assert(res.advanced, qt.Equals, 1,
		qt.Commentf("only the sized blob leaves the pending set; the empty one stays selected"))
}

func TestBackfillBatch_AllEmptyReportsNoProgress(t *testing.T) {
	c := qt.New(t)
	ctx := context.Background()

	bucket, err := blob.OpenBucket(ctx, "mem://")
	c.Assert(err, qt.IsNil)
	defer bucket.Close()
	c.Assert(bucket.WriteAll(ctx, "a", []byte{}, nil), qt.IsNil)
	c.Assert(bucket.WriteAll(ctx, "b", []byte{}, nil), qt.IsNil)

	res := backfillBatch(ctx, &stubBackfillRegistry{}, bucket,
		[]*models.FileEntity{fileAt("a"), fileAt("b")})

	// The caller breaks on this, which is what stops the spin.
	c.Assert(res.advanced, qt.Equals, 0)
}

func TestBackfillBatch_RespectsCancellation(t *testing.T) {
	c := qt.New(t)
	ctx, cancel := context.WithCancel(context.Background())
	cancel()

	bucket, err := blob.OpenBucket(context.Background(), "mem://")
	c.Assert(err, qt.IsNil)
	defer bucket.Close()

	res := backfillBatch(ctx, &stubBackfillRegistry{}, bucket,
		[]*models.FileEntity{fileAt("a")})

	c.Assert(res.cancelled, qt.IsTrue)
}

// A title edited after the batch was listed survives the size write: the
// backfill writes only size_bytes, never the row it listed.
func TestBackfillBatch_KeepsAnEditMadeAfterTheList(t *testing.T) {
	c := qt.New(t)
	ctx := appctx.WithGroup(appctx.WithUser(context.Background(), &models.User{
		TenantAwareEntityID: models.TenantAwareEntityID{EntityID: models.EntityID{ID: "user-1"}, TenantID: "tenant-1"},
	}), &models.LocationGroup{
		TenantAwareEntityID: models.TenantAwareEntityID{EntityID: models.EntityID{ID: "group-1"}, TenantID: "tenant-1"},
	})
	factory := memory.NewFileRegistryFactory()
	reg := factory.MustCreateUserRegistry(ctx)
	svc := factory.CreateServiceRegistry()

	bucket, err := blob.OpenBucket(ctx, "mem://")
	c.Assert(err, qt.IsNil)
	defer bucket.Close()
	c.Assert(bucket.WriteAll(ctx, "sized", []byte("0123456789"), nil), qt.IsNil)

	created, err := reg.Create(ctx, models.FileEntity{
		Title:    "Before",
		Type:     models.FileTypeDocument,
		Category: models.FileCategoryDocuments,
		File:     &models.File{Path: "sized", OriginalPath: "sized", Ext: ".pdf", MIMEType: "application/pdf"},
	})
	c.Assert(err, qt.IsNil)
	batch, err := svc.ListPendingSizeBackfill(ctx, 10)
	c.Assert(err, qt.IsNil)
	c.Assert(batch, qt.HasLen, 1)

	edit := *created
	edit.Title = "After"
	_, err = reg.Update(ctx, edit)
	c.Assert(err, qt.IsNil)

	res := backfillBatch(ctx, svc, bucket, batch)
	c.Assert(res.updated, qt.Equals, 1)

	got, err := reg.Get(ctx, created.ID)
	c.Assert(err, qt.IsNil)
	c.Assert(got.Title, qt.Equals, "After")
	c.Assert(got.SizeBytes, qt.Equals, int64(10))
}
