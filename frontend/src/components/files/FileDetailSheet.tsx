import { useEffect, useRef, useState } from "react"
import { useTranslation } from "react-i18next"
import { Link } from "react-router-dom"
import { Download, ExternalLink, Pencil, Trash2 } from "lucide-react"

import { FileLinksList, useDeleteFileDescription } from "@/components/files/FileLinksList"
import { FilePreview } from "@/components/files/FilePreview"
import { ImageViewer } from "@/components/files/ImageViewer"
import { OriginalMetadata } from "@/components/files/OriginalMetadata"
import { PdfFullViewer } from "@/components/files/PdfFullViewer"
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog"
import { useCurrentGroup } from "@/features/group/GroupContext"
import {
  Sheet,
  SheetContent,
  SheetDescription,
  SheetFooter,
  SheetHeader,
  SheetTitle,
} from "@/components/ui/sheet"
import { Skeleton } from "@/components/ui/skeleton"
import { galleryImage, inlinePreviewUrl, type GalleryImage } from "@/features/files/gallery"
import { useCommodityGallery } from "@/features/files/useCommodityGallery"
import { ordinaryLinks } from "@/features/files/api"
import { useDeleteFile, useFile } from "@/features/files/hooks"
import { useTagLabel } from "@/features/tags/hooks"
import type { PdfPromiseRef } from "@/features/files/embedded"
import { isImageMime, isPdfMime } from "@/features/files/constants"
import { useAppToast } from "@/hooks/useAppToast"
import { useConfirm } from "@/hooks/useConfirm"
import { appendExt } from "@/lib/filename"
import { cn } from "@/lib/utils"
import { formatDateTime } from "@/lib/intl"

// Entry point for the file detail surface. EVERY file — image, PDF, and
// any other MIME — opens the same right-side Sheet (#1962): image + PDF
// render an inline preview, everything else shows a "cannot preview,
// download to view" card in the same body. The metadata block + Open /
// Download / Edit / Delete action row are identical regardless of type.
// The fullscreen ImageViewer (gallery + zoom) portals above the Sheet so
// it's never trapped behind the panel.
export interface FileDetailSheetProps {
  fileId: string | null
  open: boolean
  onOpenChange: (open: boolean) => void
  onEdit: (id: string) => void
  // May the caller change and delete files (features/group/roles.ts)?
  // Edit, Delete and removing an attachment are shown only when true;
  // Open and Download always.
  canEdit: boolean
  // Optional sibling list for the fullscreen image viewer's gallery
  // navigation. The list page populates this with the image rows in
  // the current filter view; deep-linked detail (where there's no
  // surrounding list) leaves it undefined and the viewer falls back
  // to single-image mode.
  commodityId?: string
  imageSiblings?: GalleryImage[]
  onSelectSibling?: (id: string) => void
}

export function FileDetailSheet({
  fileId,
  open,
  onOpenChange,
  onEdit,
  canEdit,
  imageSiblings,
  commodityId,
  onSelectSibling,
}: FileDetailSheetProps) {
  const { t } = useTranslation()
  const toast = useAppToast()
  const confirm = useConfirm()
  const deleteDescription = useDeleteFileDescription()
  // Callers clear `fileId` as they close the panel. The panel keeps showing
  // that file while it slides out, instead of going blank.
  const [lastFileId, setLastFileId] = useState(fileId)
  if (fileId && fileId !== lastFileId) setLastFileId(fileId)
  const shownId = fileId ?? lastFileId
  const query = useFile(shownId ?? undefined, { enabled: open && !!shownId })
  const deleteMutation = useDeleteFile()
  const tagLabel = useTagLabel("file")
  // Group slug for tag-chip filter links — clicking a tag in the
  // detail sheet routes to `/g/<slug>/files?tags=<tag>`, mirroring
  // the toolbar tag pills on FilesListPage. Falls back to a relative
  // link if the group context isn't available (e.g. the sheet
  // rendering inside a feature panel that doesn't hydrate it).
  const { currentGroup } = useCurrentGroup()
  const filesBase = currentGroup?.slug
    ? `/g/${encodeURIComponent(currentGroup.slug)}/files`
    : "/files"
  const [selectedImage, setSelectedImage] = useState<string | null>(null)
  const gallery = useCommodityGallery(commodityId ?? "", !!selectedImage)
  const pdfRef: PdfPromiseRef = useRef(null)
  const [pdfPage, setPdfPage] = useState(1)
  // PDF gets the same expand-to-fullscreen affordance as images (#1963):
  // the inline viewer's toolbar button flips this, and a fullscreen Dialog
  // (a stacked layer, so it doesn't dismiss this Sheet) hosts a second viewer.
  const [pdfViewerOpen, setPdfViewerOpen] = useState(false)
  const [detachLinkId, setDetachLinkId] = useState<string>()
  // The Sheet is always mounted by its callers (FilesListPage, EntityFilesPanel,
  // CommodityFilesTab) and just swaps `fileId`, so a fullscreen viewer left open
  // on one file would otherwise carry over to the next. Reset on file change,
  // but not on closing, while the panel still shows the file.
  useEffect(() => {
    if (!fileId) return
    // eslint-disable-next-line react-hooks/set-state-in-effect
    setSelectedImage(null)
    setPdfPage(1)
    setPdfViewerOpen(false)
    setDetachLinkId(undefined)
  }, [fileId])

  const file = query.data?.file
  const detachLink =
    canEdit && file && detachLinkId
      ? ordinaryLinks(file).find((link) => link.id === detachLinkId)
      : undefined
  const signedUrl = query.data?.signedUrl?.url
  const [failedPreview, setFailedPreview] = useState<string>()
  const preview = inlinePreviewUrl(file?.mime_type, query.data?.signedUrl)
  const inlineUrl = failedPreview === preview ? undefined : preview
  const siblings = commodityId ? gallery.photos : imageSiblings
  const current = query.data && isImageMime(file?.mime_type) ? galleryImage(query.data) : undefined
  const images =
    current && siblings?.some((image) => image.id === current.id)
      ? siblings.map((image) => (image.id === current.id ? current : image))
      : current
        ? [current, ...(commodityId ? gallery.photos : [])]
        : []
  const title = file?.title?.trim() || file?.path?.trim() || file?.id || ""
  // Backend may return path="" for files attached via the unified upload+linkage
  // flow (#1448), so gate on path being truthy — an empty path means we have no
  // displayable filename even if `ext` is set (otherwise we'd render a stray ".pdf").
  const filename = file?.path ? appendExt(file.path, file.ext) : ""
  const fileLabel =
    !filename || filename === title
      ? title
      : file?.path === title
        ? filename
        : `${title} (${filename})`

  async function onDelete() {
    if (!file) return
    const ok = await confirm({
      title: t("files:detail.deleteConfirm.title"),
      description: deleteDescription(file, title),
      confirmLabel: t("files:detail.deleteConfirm.confirm"),
      destructive: true,
    })
    if (!ok) return
    try {
      await deleteMutation.mutateAsync(file.id)
      toast.success(t("files:detail.deleteSuccess", { defaultValue: "File moved to the trash" }))
      onOpenChange(false)
    } catch (err) {
      toast.error(err instanceof Error ? err.message : String(err))
    }
  }

  return (
    <>
      <Sheet open={open} onOpenChange={onOpenChange}>
        {/* p-0 on the content: the header / body / footer each supply
            their own px-5 inset so the metadata isn't flush to the edges
            (#1962), while the image preview deliberately breaks back out
            to full-bleed. */}
        <SheetContent
          side="right"
          className="flex h-dvh w-full max-w-xl flex-col gap-3 overflow-hidden p-0 sm:max-w-2xl short:gap-1"
          data-testid="file-detail-sheet"
          onEscapeKeyDown={(event) => {
            // Focus can reach Cancel before the nested dialog takes over
            // Escape. Dismiss only the confirmation during that handoff.
            if (detachLink) {
              event.preventDefault()
              setDetachLinkId(undefined)
            }
          }}
        >
          <SheetHeader className="shrink-0 pr-12 pl-5 pt-4 pb-0 short:flex-row short:items-center short:pt-3">
            <SheetTitle className="shrink-0">{t("files:detail.metadataTitle")}</SheetTitle>
            <SheetDescription className="line-clamp-2 break-all short:line-clamp-1">
              {title || "—"}
            </SheetDescription>
          </SheetHeader>

          <div className="flex min-h-0 flex-1 flex-col gap-3 px-5 short:gap-1">
            {query.isLoading ? (
              <div className="flex flex-col gap-3">
                <Skeleton className="aspect-[4/3] w-full" />
                <Skeleton className="h-6 w-2/3" />
                <Skeleton className="h-4 w-1/2" />
              </div>
            ) : query.error ? (
              <Alert variant="destructive">
                <AlertTitle>
                  {t("common:errors.generic", { defaultValue: "Something went wrong" })}
                </AlertTitle>
                <AlertDescription>{(query.error as Error).message}</AlertDescription>
              </Alert>
            ) : file ? (
              <>
                <FilePreview
                  mime={file.mime_type}
                  key={file.id}
                  url={isPdfMime(file.mime_type) ? signedUrl : inlineUrl}
                  pdfRef={pdfRef}
                  page={pdfPage}
                  onPageChange={setPdfPage}
                  alt={title}
                  onPreviewError={setFailedPreview}
                  onExpandImage={() => setSelectedImage(file.id)}
                  onExpandPdf={() => setPdfViewerOpen(true)}
                />
                <dl
                  data-testid="file-detail-metadata"
                  className={cn(
                    "grid min-h-0 grid-cols-1 content-start gap-x-4 gap-y-2 overflow-y-auto overscroll-contain text-sm sm:grid-cols-[120px_minmax(0,1fr)]",
                    ((isPdfMime(file.mime_type) && signedUrl) || (current && inlineUrl)) &&
                      "max-h-[30%]"
                  )}
                >
                  <dt className="sr-only">{t("files:original.source")}</dt>
                  <dd className="col-span-full">
                    <OriginalMetadata
                      key={signedUrl ?? file.id}
                      mime={file.mime_type}
                      size={file.size_bytes}
                      url={signedUrl}
                      pdfRef={pdfRef}
                    />
                  </dd>
                  <dt className="text-muted-foreground">{t("files:detail.filename")}</dt>
                  <dd className="break-all" data-testid="file-detail-filename">
                    {filename || "—"}
                  </dd>

                  <dt className="text-muted-foreground">{t("files:detail.category")}</dt>
                  <dd>
                    <Badge variant="secondary" data-testid="file-detail-category">
                      {file.category ?? "—"}
                    </Badge>
                  </dd>

                  <dt className="text-muted-foreground">{t("files:detail.type")}</dt>
                  <dd>{file.type ?? "—"}</dd>

                  <dt className="text-muted-foreground">{t("files:detail.mimeType")}</dt>
                  <dd className="break-all">{file.mime_type ?? "—"}</dd>

                  <dt className="text-muted-foreground">{t("files:detail.linkedEntity")}</dt>
                  <dd className="min-w-0">
                    <FileLinksList
                      key={file.id}
                      file={file}
                      fileLabel={fileLabel}
                      canEdit={canEdit}
                      selected={detachLink}
                      setSelectedId={setDetachLinkId}
                    />
                  </dd>

                  {file.created_at ? (
                    <>
                      <dt className="text-muted-foreground">{t("files:detail.uploadedAt")}</dt>
                      <dd>{formatDateTime(file.created_at)}</dd>
                    </>
                  ) : null}

                  {file.tags && file.tags.length > 0 ? (
                    <>
                      <dt className="text-muted-foreground">{t("files:detail.tags")}</dt>
                      <dd className="flex flex-wrap gap-1">
                        {file.tags.map((tag) => (
                          // Tag chip routes back to the files list with the
                          // tag pre-applied — issue #1622 acceptance:
                          // "clicking a chip filters the list". Uses the
                          // toolbar's `?tags=` shape (FilesListPage reads
                          // splitTags) for back-compat.
                          <Badge key={tag} variant="outline" className="px-0 text-xs" asChild>
                            <Link
                              to={{
                                pathname: filesBase,
                                search: `?tags=${encodeURIComponent(tag)}`,
                              }}
                              onClick={() => onOpenChange(false)}
                              data-testid={`file-detail-tag-chip-${tag.toLowerCase()}`}
                              className="px-2 py-0.5"
                            >
                              {tagLabel(tag)}
                            </Link>
                          </Badge>
                        ))}
                      </dd>
                    </>
                  ) : null}

                  {file.description ? (
                    <>
                      <dt className="text-muted-foreground">
                        {t("files:edit.fields.description")}
                      </dt>
                      <dd className="whitespace-pre-line">{file.description}</dd>
                    </>
                  ) : null}
                </dl>
              </>
            ) : null}
          </div>

          <SheetFooter className="mt-auto shrink-0 flex-row flex-wrap gap-2 px-5 pt-0 pb-4 sm:justify-end short:pb-2 max-sm:justify-between max-sm:[&_svg]:mr-0">
            {signedUrl ? (
              <>
                {inlineUrl ? (
                  <Button asChild variant="outline" size="sm">
                    <a
                      href={inlineUrl}
                      target="_blank"
                      rel="noreferrer"
                      data-testid="file-detail-open"
                    >
                      <ExternalLink className="mr-2 size-4" aria-hidden="true" />
                      <span className="max-sm:sr-only">{t("files:detail.openInNewTab")}</span>
                    </a>
                  </Button>
                ) : null}
                <Button asChild variant="outline" size="sm">
                  <a href={signedUrl} download data-testid="file-detail-download">
                    <Download className="mr-2 size-4" aria-hidden="true" />
                    <span className="max-sm:sr-only">{t("files:detail.download")}</span>
                  </a>
                </Button>
              </>
            ) : null}
            {file && canEdit ? (
              <Button
                variant="outline"
                size="sm"
                onClick={() => onEdit(file.id)}
                data-testid="file-detail-edit"
              >
                <Pencil className="mr-2 size-4" aria-hidden="true" />
                <span className="max-sm:sr-only">{t("files:detail.edit")}</span>
              </Button>
            ) : null}
            {file && canEdit ? (
              <Button
                variant="outline"
                size="sm"
                className="text-destructive hover:bg-destructive/10 hover:text-destructive dark:hover:text-destructive"
                onClick={onDelete}
                disabled={deleteMutation.isPending}
                data-testid="file-detail-delete"
              >
                <Trash2 className="mr-2 size-4" aria-hidden="true" />
                <span className="max-sm:sr-only">{t("files:detail.delete")}</span>
              </Button>
            ) : null}
          </SheetFooter>
        </SheetContent>
      </Sheet>

      {/* Viewer lives OUTSIDE the Sheet and portals to document.body so it
          paints above the open panel (#1962) rather than behind it. */}
      {images.length > 0 ? (
        <ImageViewer
          open={selectedImage !== null}
          siblings={images}
          index={Math.max(
            0,
            images.findIndex((image) => image.id === selectedImage)
          )}
          onIndexChange={(index) => setSelectedImage(images[index].id)}
          retry={gallery.retry}
          onOpenChange={(next) => {
            if (next) return
            // Keep the gallery mounted while browsing. When dismissed the
            // sheet follows the last file once, without an entry per step.
            if (selectedImage && selectedImage !== fileId) onSelectSibling?.(selectedImage)
            setSelectedImage(null)
          }}
        />
      ) : null}
      {file && signedUrl && isPdfMime(file.mime_type) ? (
        // Fullscreen PDF reader — a stacked Dialog (peer of the Sheet) so
        // closing it returns to the panel instead of dismissing the Sheet.
        // PdfFullViewer brings its own toolbar (incl. close), so the Dialog is
        // just a bare fullscreen host.
        <Dialog open={pdfViewerOpen} onOpenChange={setPdfViewerOpen}>
          <DialogContent
            className="flex h-dvh max-h-none w-screen max-w-none flex-col gap-0 overflow-visible rounded-none border-0 p-0 [&>button]:hidden sm:max-w-none"
            data-testid="file-detail-pdf-fullscreen"
          >
            <DialogHeader className="sr-only">
              <DialogTitle>{title}</DialogTitle>
              <DialogDescription>{t("files:detail.metadataTitle")}</DialogDescription>
            </DialogHeader>
            <PdfFullViewer
              page={pdfPage}
              onPageChange={setPdfPage}
              url={signedUrl}
              title={title}
              onClose={() => setPdfViewerOpen(false)}
            />
          </DialogContent>
        </Dialog>
      ) : null}
    </>
  )
}
