# File & Media Handling

The four-category file model and the visual rules for thumbnails,
viewers, drop zones, and uploads. **Committed.** The four categories
are mirrored on the backend (`models.FileCategory`) and on the
canonical mock.

## The four categories

| Category (API value) | What it is | Default icon | Thumbnail |
| --- | --- | --- | --- |
| `photos` | Photos, scans, screenshots — anything renderable as an `<img>`. | `Image` | Render the image at 1:1, contained in the tile. |
| `invoices` | Receipts, purchase invoices, warranty cards as PDFs. | `Receipt` | First-page PDF preview if available; otherwise the icon. |
| `documents` | Manuals, certificates, anything PDF-shaped that isn't an invoice. (CSV / JSON / DOCX also land here per `models.FileCategoryFromMIME`.) | `FileText` | First-page PDF preview if available; otherwise the icon. |
| `other` | Everything else — `.zip`, video / audio files, octet-stream. | `Paperclip` | Always the icon. |

Plural names match the BE enum (`models.FileCategoryPhotos` → `"photos"`,
etc.); the FE `FileCategory` type at `src/features/files/api.ts` is the
generated mirror. Use the plural string verbatim in URL params, payloads,
and i18n keys (`files:category.photos` etc.).

Closed enum. Don't add a fifth — the backend won't accept it. If a
genuinely new bucket emerges (e.g. "video" as its own category), it's
a coordinated FE+BE issue.

## File card

The standard tile, used in galleries, item-detail file rows, and the
file picker:

```tsx
<button
  onClick={() => onOpen(file.id)}
  className="group relative aspect-square w-full rounded-lg border border-border bg-card overflow-hidden hover:border-foreground/15 transition-colors"
>
  {file.thumbnail ? (
    <img
      src={file.thumbnail}
      alt={file.title}
      className="h-full w-full object-cover"
    />
  ) : (
    <div className="flex h-full w-full items-center justify-center bg-muted">
      <Icon className="size-8 text-muted-foreground" />
    </div>
  )}
  <div className="absolute inset-x-0 bottom-0 bg-gradient-to-t from-foreground/60 to-transparent p-2 opacity-0 group-hover:opacity-100 transition-opacity">
    <p className="text-xs text-background truncate">{file.title}</p>
  </div>
</button>
```

The gradient overlay is one of the **few** places we depart from
"borders, not shadows" ([04-elevation-and-effects.md](04-elevation-and-effects.md)) — it's a
linear gradient, not a shadow, but the visual effect is similar. The
exception exists because thumbnails need readable captions on top of
arbitrary user content; a border can't carry that.

## File row (list view)

For the file detail panel inside a commodity, or the standalone Files
page:

```tsx
<button
  onClick={…}
  className="flex w-full items-center gap-3 px-4 py-3 hover:bg-muted/40 transition-colors"
>
  <div className="flex size-8 items-center justify-center rounded-lg bg-muted shrink-0">
    <CategoryIcon className="size-4 text-muted-foreground" />
  </div>
  <div className="flex-1 min-w-0">
    <p className="text-sm font-medium truncate">{file.title}</p>
    <p className="text-xs text-muted-foreground">
      {formatBytes(file.size)} · {formatDate(file.uploaded_at)}
    </p>
  </div>
  <CategoryBadge category={file.category} />
  <ChevronRight className="size-4 text-muted-foreground" />
</button>
```

`tabular-nums` on the size column when shown in a column-aligned
layout. See [02-typography.md](02-typography.md).

## Viewer

Two viewer routes (and matching components):

- `/g/:slug/files/:id` for full-page edit (rename, change category,
  attach to commodities).
- A `Sheet`-based preview for in-context viewing (tap a thumbnail in
  the commodity detail).

Both use the same internal viewer component (`ImageViewer`,
`PdfViewer`). Image viewer:

- Pinch-zoom on touch.
- `Cmd+0` resets zoom.
- Arrow keys navigate sibling files in the same commodity.
- Escape closes (Sheet) or returns to commodity detail (full page).

PDF viewer uses `pdfjs-dist` lazy-loaded — see
`frontend/src/lib/pdfjs.ts` for the worker shimming. PDF viewer:

- Page selector.
- Search within document.
- Download (always available).
- Print (browser print, no custom).

## Upload

The drop zone is the one place dashed borders are allowed:

```tsx
<div
  onDrop={…}
  onDragOver={…}
  className={cn(
    "rounded-xl border-2 border-dashed border-border p-10 text-center transition-colors",
    isDragOver && "border-primary bg-primary/5",
    isError && "border-destructive bg-destructive/5"
  )}
>
  <Upload className="mx-auto size-8 text-muted-foreground" />
  <p className="mt-3 text-sm font-medium">{t("files:upload.title")}</p>
  <p className="mt-1 text-xs text-muted-foreground">
    {t("files:upload.hint")}
  </p>
  <Button size="sm" variant="outline" className="mt-4">
    {t("files:upload.browse")}
  </Button>
</div>
```

Upload behavior:

- Multi-file drop allowed.
- Per-file progress indicator (a thin progress bar inside the file row).
- On success, the file appears in the list with a brief
  `bg-status-active/10` flash; the toast is a single grouped success
  ("3 files added"), not one per file.
- On failure, the file row stays with a destructive-tinted background
  and a retry button. No toast spam.

## Format and size limits

The backend enforces:

- Max single-file size: set by the operator with `--max-upload-bytes`
  (`INVENTARIO_RUN_MAX_UPLOAD_BYTES`), 1 GiB by default; 0 means the default
  and a negative value turns the limit off. A larger file is refused with `413`.
- Allowed content types, sniffed from the bytes rather than taken from
  the file name (`go/internal/mimekit`): JPEG, PNG, GIF and WebP images,
  PDF, plain text, CSV, JSON, ZIP, Word, Excel and PowerPoint documents,
  MP4, AVI and QuickTime video, and MP3 and WAV audio. HEIC is not
  accepted.
- A per-group storage quota of 150 MiB. The storage card shows it and the
  storage quota reminder emails warn as a group nears it; an upload is not
  refused when the group is over it.

The frontend is not told the size limit, so the upload zone does not name
it. Don't hard-code the size in the component: it is an operator setting.

## Image processing

The backend renders three JPEG thumbnails of every JPEG and PNG upload,
`small`, `medium` and `large`, 150, 300 and 600 px on the longest side
(`go/services/thumbnail_sizes.go`). They are made during the upload; one
that is missing later is served as a placeholder while a background job
renders it. GIF and WebP uploads get no thumbnails. Each signed file URL
carries a `thumbnails` map from size name to URL next to `url` and
`inline_url`.

The frontend picks a size for the slot (`CommodityThumb` builds a
`srcset` from the map; `FileCard` prefers `medium`), falls back to the
full-size URL for an image without thumbnails, and to the category or type
icon when nothing loads. Don't compose thumbnails on the client: the
original might be several megabytes.

Thumbnails are stored apart from the file and have no file row, so storage
usage and the quota count each file at its uploaded size only. The storage
card says so.

## EXIF / orientation

Item photos are stored as uploaded, EXIF included, with the GPS position a
phone camera may have written. Only profile photos are re-encoded, which
drops their EXIF block and applies the orientation tag to the pixels
(`go/services/avatar_service.go`). Browsers apply the EXIF orientation when
they draw a full-size photo, so the frontend has no rotation logic. The
server applies the tag when it renders item thumbnails
(`GenerateThumbnails` in `go/services/file_service.go`) and marks the file
`thumbnails_oriented`. At startup, `BackfillThumbnailOrientation`
(`go/services/thumbnail_orientation_backfill.go`) reads the tag of every
unmarked JPEG: an upright photo is marked, and a turned one with thumbnails
gets them made again. A turned photo without thumbnails stays unmarked until
its thumbnails are made, so thumbnails an older server writes unturned
during a rolling deploy are fixed on the next start.

### Original file metadata

**Original file metadata** in the shared file detail sheet opens a read-only
dialog (#3275). A server extractor could avoid downloading an image again,
but would require server-side parsers and handling sensitive fields in API
responses. Reading on demand in the browser reuses the existing signed file
access and keeps the extracted fields out of persistent storage.

The JPEG and PNG reader uses a short-lived worker with a size cap (16 MiB)
on both the reported size and streamed data. It reads stored dimensions
and selected EXIF tags from the original. The PDF reader shares the inline
viewer's loading promise and asks PDF.js for the document information
dictionary, with XMP fallback. The dialog stops waiting after 15 seconds
without closing or canceling the preview. It drops the result and GPS
reveal state on close. Showing GPS is a local privacy control. Anyone with
the original can still read the coordinates.

## Empty / loading / error

| State | UI |
| --- | --- |
| No files yet | Empty-state pattern with the `Image` icon and "Drop files here, or click Browse." |
| Loading first page | Skeleton grid of 6 `aspect-square` `bg-muted` tiles |
| Page query failed | Inline retry banner inside the gallery container |
| Upload in flight (per-file) | The file row shows a thin progress bar; the count appears in the upload zone |
| Upload failed (per-file) | The file row gets a destructive tint + a retry button |
| File deleted (in another tab / by another user) | Quietly remove from the list; no error |

## Multi-select

Long-press on a thumbnail (or a click on the row checkbox) enters
selection mode. Bulk actions toolbar slides in below the page header
("3 files selected" + "Delete", "Move to commodity"). Same pattern
as commodities multi-select — see [08-interaction-states.md](08-interaction-states.md).

## Hard rules

1. **Four categories, no more.** `photos | invoices | documents | other`.
2. **Thumbnails from the backend.** No client-side resizing.
3. **Keep the original intact.** Display the stored EXIF orientation and
   let the browser orient the original image. The server orients thumbnails.
4. **Drop zone is the only dashed border in the app.** The dashed
   `border-2` is a visual cue specifically for "drop targets here";
   don't reach for it elsewhere.
5. **Upload toast is grouped.** "3 files added", not three separate
   toasts.
6. **Multi-file errors are inline.** No toast spam on partial-failure.

## Anti-patterns

- A "video" category. Files that are videos go in `other`.
- A toast per uploaded file. Group by batch.
- A custom "modern thumbnail" with rounded corners *and* a shadow.
  Use the canonical thumbnail style.
- Reading `file.thumbnail_data` (base64) — the backend doesn't return
  base64 thumbnails. URL only.
- A "download all" zip-button generated client-side. Use the
  backup/restore export path instead.

## Cross-refs

- File-related routes: [routing.md](routing.md) (parent folder).
- Backend file model: `go/models/file.go` (`models.FileCategory`).

  dedicated section; the four-category model is encoded in the
  design's data shape).
- Backup / restore (the related-but-distinct domain): the exports
  feature slice.
