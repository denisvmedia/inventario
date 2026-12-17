package apiserver_test

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"

	qt "github.com/frankban/quicktest"
	"github.com/go-extras/go-kit/must"
	"gocloud.dev/blob"

	"go.5x5.cz/inventario/apiserver"
	"go.5x5.cz/inventario/appctx"
	"go.5x5.cz/inventario/internal/blobkeys"
	"go.5x5.cz/inventario/jsonapi"
	"go.5x5.cz/inventario/models"
)

// TestDownload_ContentDispositionFilename asserts the filename the user actually
// gets — the `Content-Disposition` header on the real download response (#2250).
//
// This is the boundary that decides. `files.path` is nominally the name without
// its extension, but the API accepts one that carries it, and the handler used to
// send `file.Path + file.Ext` — so a row with path="receipt.pdf", ext=".pdf" made
// the browser save `receipt.pdf.pdf`.
//
// A frontend fix could not repair that, and this is the lesson the test encodes:
// per RFC 6266 the header takes PRIORITY over an <a download> attribute, so a
// test that asserted the DOM attribute passed while the saved filename was
// unchanged. Assert where the outcome is decided, not where the value was set.
func TestDownload_ContentDispositionFilename(t *testing.T) {
	tests := []struct {
		name string
		path string
		ext  string
		want string
	}{
		{
			name: "path already carries the extension",
			path: "receipt.pdf",
			ext:  ".pdf",
			want: `attachment; filename=receipt.pdf`,
		},
		{
			name: "path without an extension gets one",
			path: "receipt",
			ext:  ".pdf",
			want: `attachment; filename=receipt.pdf`,
		},
	}

	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			c := qt.New(t)

			params, testUser, testGroup := newParams()
			handler := apiserver.APIServer(params, &mockRestoreWorker{hasRunningRestores: false})

			// Seed a file row plus its blob, exactly as an upload would leave them:
			// the key is UUID-minted, the human name lives on Path.
			ctx := appctx.WithUser(context.Background(), testUser)
			registrySet := must.Must(params.FactorySet.CreateUserRegistrySet(ctx))
			ctx = appctx.WithGroup(ctx, testGroup)

			blobKey := blobkeys.BuildFileBlobKey(testUser.TenantID, "f47ac10b-58cc-4372-a567-0e02b2c3d479", tt.ext)
			bucket := must.Must(blob.OpenBucket(ctx, params.UploadLocation))
			defer bucket.Close()
			c.Assert(bucket.WriteAll(ctx, blobKey, []byte("%PDF-1.4 fake"), nil), qt.IsNil)

			file := must.Must(registrySet.FileRegistry.Create(ctx, models.FileEntity{
				TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{
					TenantID: testUser.TenantID, GroupID: testGroup.ID, CreatedByUserID: testUser.ID,
				},
				Title: "Receipt",
				Type:  models.FileTypeDocument,
				File: &models.File{
					Path: tt.path, OriginalPath: blobKey, Ext: tt.ext, MIMEType: "application/pdf",
				},
			}))

			// Ask the API for a signed URL, then follow it — the same two steps the
			// browser takes.
			req := httptest.NewRequest(http.MethodPost,
				"/api/v1/g/"+testGroup.Slug+"/files/"+file.ID+"/signed-url", bytes.NewReader(nil))
			addTestUserAuthHeader(req, testUser.ID)
			rr := httptest.NewRecorder()
			handler.ServeHTTP(rr, req)
			c.Assert(rr.Code, qt.Equals, http.StatusOK, qt.Commentf("body=%s", rr.Body.String()))

			var signed jsonapi.SignedFileURLResponse
			c.Assert(json.Unmarshal(rr.Body.Bytes(), &signed), qt.IsNil)

			dl := httptest.NewRequest(http.MethodGet, signed.Attributes.URL, nil)
			dlRR := httptest.NewRecorder()
			handler.ServeHTTP(dlRR, dl)
			c.Assert(dlRR.Code, qt.Equals, http.StatusOK, qt.Commentf("body=%s", dlRR.Body.String()))

			c.Assert(dlRR.Header().Get("Content-Disposition"), qt.Equals, tt.want)
		})
	}
}

// Follow the exact three links returned by the file sheet. Both image
// sources must open in a browser tab, while Download saves the original.
func TestDownload_PhotoPreviewAndOriginal(t *testing.T) {
	for _, tt := range []struct {
		mime string
		ext  string
	}{
		{"image/jpeg", ".jpg"},
		{"image/png", ".png"},
	} {
		t.Run(tt.mime, func(t *testing.T) {
			c := qt.New(t)
			params, user, group := newParams()
			handler := apiserver.APIServer(params, &mockRestoreWorker{})
			ctx := appctx.WithGroup(appctx.WithUser(t.Context(), user), group)
			regs := must.Must(params.FactorySet.CreateUserRegistrySet(ctx))
			bucket := must.Must(blob.OpenBucket(ctx, params.UploadLocation))
			defer bucket.Close()
			key := blobkeys.BuildFileBlobKey(user.TenantID, "f47ac10b-58cc-4372-a567-0e02b2c3d479", tt.ext)
			c.Assert(bucket.WriteAll(ctx, key, []byte("original"), nil), qt.IsNil)
			file := must.Must(regs.FileRegistry.Create(ctx, models.FileEntity{
				TenantGroupAwareEntityID: models.TenantGroupAwareEntityID{
					TenantID: user.TenantID, GroupID: group.ID, CreatedByUserID: user.ID,
				},
				Title: "Camera", Type: models.FileTypeImage, Category: models.FileCategoryImages,
				File: &models.File{Path: "camera", OriginalPath: key, Ext: tt.ext, MIMEType: tt.mime},
			}))
			thumb := blobkeys.BuildThumbnailBlobKey(user.TenantID, file.ID, "large")
			c.Assert(bucket.WriteAll(ctx, thumb, []byte("thumbnail"), nil), qt.IsNil)

			req := httptest.NewRequest(http.MethodGet, "/api/v1/g/"+group.Slug+"/files/"+file.ID, nil)
			addTestUserAuthHeader(req, user.ID)
			rr := httptest.NewRecorder()
			handler.ServeHTTP(rr, req)
			c.Assert(rr.Code, qt.Equals, http.StatusOK)
			var detail jsonapi.FileResponse
			c.Assert(json.Unmarshal(rr.Body.Bytes(), &detail), qt.IsNil)
			c.Assert(detail.Meta, qt.IsNotNil)
			links := detail.Meta.SignedUrls[file.ID]
			for _, target := range []struct {
				url, mime, disposition, body string
			}{
				{links.InlineURL, tt.mime, "inline; filename=camera" + tt.ext, "original"},
				{links.Thumbnails["large"], "image/jpeg", "inline; filename=" + file.ID + "_large.jpg", "thumbnail"},
				{links.URL, tt.mime, "attachment; filename=camera" + tt.ext, "original"},
			} {
				c.Assert(target.url, qt.Not(qt.Equals), "")
				response := httptest.NewRecorder()
				handler.ServeHTTP(response, httptest.NewRequest(http.MethodGet, target.url, nil))
				c.Assert(response.Code, qt.Equals, http.StatusOK)
				c.Assert(response.Header().Get("Content-Type"), qt.Equals, target.mime)
				c.Assert(response.Header().Get("Content-Disposition"), qt.Equals, target.disposition)
				c.Assert(response.Body.String(), qt.Equals, target.body)
			}
		})
	}
}
