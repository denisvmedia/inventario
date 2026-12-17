import { useState } from "react"
import { Image as ImageIcon } from "lucide-react"
import { useTranslation } from "react-i18next"

import { cn } from "@/lib/utils"

// A single report photo. `url` is the displayable image source (thumbnail
// or full-size); `name` becomes the alt text.
export interface ReportPhoto {
  url: string
  name: string
  highResolution?: string
  fallback?: string[]
}

export type PhotoSize = "thumb" | "full"

interface PhotoSectionProps {
  photos: ReportPhoto[]
  imageSize: PhotoSize
  forPrint?: boolean
}

export function PhotoSection({ photos, imageSize, forPrint = false }: PhotoSectionProps) {
  const { t } = useTranslation()
  if (photos.length === 0) return null
  return (
    <div data-testid="report-photo-section">
      <h3 className="mb-3 flex items-center gap-2 text-xs font-semibold uppercase tracking-widest text-muted-foreground">
        <ImageIcon className="size-3.5" aria-hidden="true" />
        {t("reports:insurance.photos.heading", { count: photos.length })}
        {/* Single non-plural key (count is interpolated) to keep en/cs/ru
            key-sets identical for the i18n parity check. */}
      </h3>
      <div
        className={
          imageSize === "thumb"
            ? "grid grid-cols-[repeat(auto-fill,minmax(min(100%,16rem),1fr))] gap-3 print:grid-cols-2"
            : "space-y-3"
        }
      >
        {photos.map((photo, i) => (
          <ReportImage
            key={imageSize + photo.url + i}
            photo={photo}
            compact={imageSize === "thumb"}
            forPrint={forPrint}
          />
        ))}
      </div>
    </div>
  )
}

function ReportImage({
  photo,
  compact,
  forPrint,
}: {
  photo: ReportPhoto
  compact: boolean
  forPrint: boolean
}) {
  const [failed, setFailed] = useState<Set<string>>(new Set())
  const url = [photo.url, ...(photo.fallback ?? [])].find((src) => !failed.has(src))
  const responsive = !failed.size && photo.highResolution
  return (
    <div
      className={cn(
        "flex items-center justify-center overflow-hidden border border-border bg-muted print:break-inside-avoid",
        compact ? "h-56 w-full max-w-[300px] rounded-lg print:h-[55mm]" : "rounded-xl"
      )}
    >
      {url ? (
        <picture className={cn("block w-full", compact && "h-full")}>
          {responsive ? (
            <source media={forPrint ? "all" : "print"} srcSet={photo.highResolution} />
          ) : null}
          <img
            src={url}
            alt={photo.name}
            srcSet={responsive ? `${photo.url} 1x, ${photo.highResolution} 2x` : undefined}
            onError={(event) => {
              const src = event.currentTarget.currentSrc
              const broken =
                src &&
                photo.highResolution &&
                src === new URL(photo.highResolution, document.baseURI).href
                  ? photo.highResolution
                  : url
              setFailed((prev) => new Set(prev).add(broken))
            }}
            className={cn("w-full object-contain", compact ? "h-full" : "max-h-[480px]")}
          />
        </picture>
      ) : (
        <span className="p-3 text-sm text-muted-foreground">{photo.name}</span>
      )}
    </div>
  )
}
