import { useState } from "react"
import { useTranslation } from "react-i18next"
import { Check, Eye, File as FileIcon, FileImage, FileText } from "lucide-react"

import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import { ordinaryLinks, type ListedFile } from "@/features/files/api"
import { isInlineImage } from "@/features/files/gallery"
import { isPdfMime } from "@/features/files/constants"
import { useLinkName, useLinkSummary } from "@/features/files/labels"
import { appendExt } from "@/lib/filename"
import { formatBytes, formatDate } from "@/lib/intl"
import { cn } from "@/lib/utils"
import type { AttachExistingFileDialogProps } from "./AttachExistingFileDialog"

export function PickerFile({
  item: { file, signedUrl },
  entity,
  grid,
  selected,
  disabled,
  onPreview,
  onAttach,
}: {
  item: ListedFile
  entity: AttachExistingFileDialogProps["entity"]
  grid: boolean
  selected: boolean
  disabled: boolean
  onPreview: (button: HTMLButtonElement) => void
  onAttach: () => void
}) {
  const { t } = useTranslation()
  const linkSummary = useLinkSummary()
  const linkName = useLinkName()
  const links = ordinaryLinks(file)
  const already = links.some((l) => l.entity_type === entity.type && l.entity_id === entity.id)
  const filename = appendExt(file.path ?? "", file.ext)
  const title = file.title || filename || file.id
  const label = filename && filename !== title ? title + " · " + filename : title
  // Match the image types served inline by mimekit.IsInlineSafe. Files such
  // as TIFF scans can have thumbnails even when the browser cannot open them.
  const image = isInlineImage(file.mime_type)
  const canPreview = image || isPdfMime(file.mime_type)
  const thumb =
    signedUrl?.thumbnails?.medium ??
    signedUrl?.thumbnails?.small ??
    signedUrl?.thumbnails?.large ??
    (image ? signedUrl?.inline_url : undefined)
  const [failedThumbnail, setFailedThumbnail] = useState("")
  const Icon =
    file.category === "images" ? FileImage : file.category === "documents" ? FileText : FileIcon
  const attributes = [
    file.mime_type || file.ext,
    typeof file.size_bytes === "number" && formatBytes(file.size_bytes),
    file.created_at && formatDate(file.created_at),
  ]
    .filter(Boolean)
    .join(" · ")
  const thumbnail = (
    <span
      className={cn(
        "flex items-center justify-center overflow-hidden rounded-md bg-muted text-muted-foreground",
        grid ? "aspect-[4/3] w-full" : "size-14"
      )}
    >
      {thumb && failedThumbnail !== thumb ? (
        <img
          loading="lazy"
          src={thumb}
          alt=""
          className="size-full object-contain"
          onError={() => setFailedThumbnail(thumb)}
        />
      ) : (
        <Icon className="size-6" aria-hidden="true" />
      )}
    </span>
  )

  // Muted text on the dark mode accent at 40% is 2.82:1, so a selected file
  // takes a 15% tint in dark mode (4.88:1) and the ring marks it (#3347).
  return (
    <li
      data-testid={`attach-existing-row-${file.id}`}
      aria-current={selected || undefined}
      className={cn(
        "flex min-w-0 gap-3 p-3 text-sm",
        grid ? "flex-col rounded-lg border" : "items-center max-sm:flex-wrap",
        selected && "bg-accent/40 ring-2 ring-primary ring-inset dark:bg-accent/15"
      )}
    >
      {canPreview ? (
        <button
          type="button"
          className="flex shrink-0 flex-col items-center gap-1 rounded-md text-xs font-medium text-primary hover:underline focus-visible:ring-2 focus-visible:ring-ring"
          aria-label={t("files:attachExisting.previewLabel", { title: label })}
          aria-haspopup="dialog"
          onClick={(e) => onPreview(e.currentTarget)}
          data-testid={`attach-existing-preview-${file.id}`}
        >
          {thumbnail}
          <span className="inline-flex items-center gap-1">
            <Eye className="size-3.5" aria-hidden="true" />
            {t("files:attachExisting.preview")}
          </span>
        </button>
      ) : (
        thumbnail
      )}
      <div className="min-w-0 flex-1 space-y-1 text-xs wrap-anywhere text-muted-foreground">
        <p className="text-sm font-medium text-foreground">{title}</p>
        {filename && filename !== title ? <p>{filename}</p> : null}
        {attributes ? <p>{attributes}</p> : null}
        <p>
          {links.length
            ? grid
              ? linkSummary(links)
              : links.map(linkName).join(", ")
            : t("files:links.standalone")}
        </p>
        {!canPreview ? <p>{t("files:attachExisting.unsupported")}</p> : null}
      </div>
      <div
        className={grid ? "flex justify-center" : "max-sm:flex max-sm:w-full max-sm:justify-end"}
      >
        {already ? (
          <Badge variant="secondary" className="gap-1">
            <Check className="size-3" aria-hidden="true" />
            {t("files:attachExisting.alreadyAttached")}
          </Badge>
        ) : (
          <Button
            type="button"
            variant="outline"
            className={grid ? "w-full" : undefined}
            onClick={onAttach}
            disabled={disabled}
            aria-label={t("files:attachExisting.attachLabel", { title: label })}
            data-testid={`attach-existing-attach-${file.id}`}
          >
            {t("files:attachExisting.attach")}
          </Button>
        )}
      </div>
    </li>
  )
}
