import { useTranslation } from "react-i18next"
import { File as FileIcon, Maximize2 } from "lucide-react"

import { PdfViewer } from "@/components/files/PdfViewer"
import { FadeInImage } from "@/components/ui/fade-in-image"
import { isImageMime, isPdfMime } from "@/features/files/constants"
import type { PdfPromiseRef } from "@/features/files/embedded"
import { cn } from "@/lib/utils"

export interface FilePreviewProps {
  mime?: string
  url?: string
  pdfRef?: PdfPromiseRef
  alt: string
  onExpandImage?: () => void
  onPreviewError?: (url: string) => void
  onExpandPdf?: () => void
  page?: number
  onPageChange?: (page: number) => void
  // "sheet" bleeds an image to the edges of the detail panel, whose body is
  // inset by px-5. "pane" keeps it inside a bordered box, for a column on a
  // page.
  variant?: "sheet" | "pane"
}

// Inline preview of one file: an image (click to expand), a PDF reader, or a
// "cannot preview, download to view" card for every other type and for a
// previewable file whose signed URL is missing. Callers offer Open and
// Download next to it.
export function FilePreview({
  mime,
  url,
  pdfRef,
  alt,
  onExpandImage,
  onPreviewError,
  onExpandPdf,
  page,
  onPageChange,
  variant = "sheet",
}: FilePreviewProps) {
  const { t } = useTranslation()

  if (isImageMime(mime) && url) {
    return (
      <button
        type="button"
        onClick={onExpandImage}
        aria-label={t("files:viewer.fullscreen") + " " + alt}
        className={cn(
          "group relative flex items-center justify-center overflow-hidden bg-muted focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring",
          variant === "sheet"
            ? "-mx-5 min-h-0 w-[calc(100%+2.5rem)] flex-1 focus-visible:ring-inset"
            : "min-h-[12rem] w-full rounded-xl border border-border"
        )}
        data-testid="file-preview-image-trigger"
      >
        <FadeInImage
          src={url}
          onError={() => onPreviewError?.(url)}
          alt={alt}
          className={cn(
            "w-full object-contain",
            variant === "sheet" ? "h-full min-h-0" : "max-h-[75vh]"
          )}
          data-testid="file-preview-image"
        />
        <span className="pointer-events-none absolute right-2 bottom-2 rounded-full border bg-background/90 p-2 text-foreground opacity-0 motion-safe:transition-opacity motion-safe:duration-200 group-hover:opacity-100 group-focus-visible:opacity-100 [@media(hover:none)]:opacity-100">
          <Maximize2 className="size-3.5" aria-hidden="true" />
        </span>
      </button>
    )
  }

  if (isPdfMime(mime) && url) {
    return (
      <PdfViewer
        pdfRef={pdfRef}
        page={page}
        onPageChange={onPageChange}
        fill={variant === "sheet"}
        url={url}
        onRequestFullscreen={onExpandPdf}
      />
    )
  }

  return (
    <div
      className="flex min-h-0 flex-col items-center justify-center gap-3 rounded-xl border border-border bg-muted/40 px-6 py-6 short:flex-row short:py-1 text-center"
      data-testid="file-detail-no-preview"
    >
      <div className="flex size-14 items-center justify-center rounded-xl border border-border bg-background">
        <FileIcon className="size-7 text-muted-foreground" aria-hidden="true" />
      </div>
      <p className="max-w-xs text-xs text-muted-foreground">{t("files:detail.noPreview")}</p>
    </div>
  )
}
