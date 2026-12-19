import { useCallback, useLayoutEffect, useRef, useState, type ReactNode } from "react"
import { useTranslation } from "react-i18next"
import { ChevronLeft, ChevronRight, ImageOff } from "lucide-react"

import { ImageViewer } from "@/components/files/ImageViewer"
import { Button } from "@/components/ui/button"
import { FadeInImage } from "@/components/ui/fade-in-image"
import type { Commodity } from "@/features/commodities/api"
import { CommodityThumb } from "@/features/commodities/CommodityThumb"
import type { GalleryImage } from "@/features/files/gallery"
import { useCoverGallery } from "@/features/files/useCommodityGallery"
import { useItemTypeLookup } from "@/features/itemTypes/hooks"
import { cn } from "@/lib/utils"

// The photo spans the sheet (`sm:max-w-lg`) inside its 20px padding, and the
// screen's width below `sm`. The browser picks the thumbnail size from this.
const HERO_SIZES = "(min-width: 640px) 472px, calc(100vw - 40px)"

// The strip shows at most this many of the other photos; a last tile counts
// the rest and opens the gallery at the first of them. It stays below the
// gallery's first page (48), so that photo is always loaded.
const STRIP_LIMIT = 24

const focusRing =
  "focus-visible:border-ring focus-visible:ring-[3px] focus-visible:ring-ring focus-visible:outline-none"

export interface CommodityPreviewPhotosProps {
  commodity: Commodity
  // The cover failed to load. Quick view then shows the type tile instead.
  onCoverError: () => void
  className?: string
}

// Quick view's photos: the cover across the panel, uncropped, and the
// other photos as thumbnails under it. Each opens the item's gallery at
// that photo, with the cover first, and Escape returns to what opened it.
//
// Keyed by item and cover, so switching items cannot carry an open viewer
// over to another item.
export function CommodityPreviewPhotos(props: CommodityPreviewPhotosProps) {
  const { commodity } = props
  return <PreviewPhotos key={commodity.id + "/" + commodity.cover?.fileId} {...props} />
}

function PreviewPhotos({ commodity, onCoverError, className }: CommodityPreviewPhotosProps) {
  const { t } = useTranslation()
  const itemTypes = useItemTypeLookup()
  const cover = commodity.cover
  const name = commodity.name ?? ""
  const opener = useRef<HTMLElement | null>(null)
  const [selected, setSelected] = useState<string | null>(null)
  const { gallery, total, retry } = useCoverGallery(commodity.id ?? "", cover, name, {
    open: selected !== null,
    coverFirst: true,
  })
  if (!cover) return null

  const count = Math.max(total, gallery.length)
  const others = gallery.slice(1, STRIP_LIMIT + 1)
  const hidden = count - 1 - others.length
  const viewerIndex = Math.max(
    0,
    gallery.findIndex((photo) => photo.id === selected)
  )
  function show(photo: GalleryImage | undefined, from: HTMLElement) {
    if (!photo) return
    opener.current = from
    setSelected(photo.id)
  }

  return (
    <div className={cn("space-y-2", className)} data-testid="commodity-preview-photos">
      <button
        type="button"
        onErrorCapture={onCoverError}
        onClick={(event) => show(gallery[0], event.currentTarget)}
        aria-label={
          count > 1
            ? t("commodities:detail.cover.openWithCount", { name, count })
            : t("commodities:detail.cover.open", { name })
        }
        className={cn(
          "relative block aspect-[4/3] max-h-[40dvh] w-full cursor-zoom-in overflow-hidden rounded-xl border bg-muted",
          focusRing
        )}
        data-testid="commodity-detail-cover"
      >
        <CommodityThumb
          fill
          cover={cover}
          type={commodity.type}
          icon={itemTypes.get(commodity.type)?.Icon}
          name={name}
          sizes={HERO_SIZES}
          className="rounded-none"
          imgClassName="object-contain"
          iconClassName="size-12"
          testId="commodity-detail-thumb"
        />
      </button>
      {others.length ? (
        <PhotoStrip
          label={t("commodities:detail.cover.otherPhotos", { name })}
          size={others.length + (hidden > 0 ? 1 : 0)}
        >
          {others.map((photo, i) => (
            <li key={photo.id} className="shrink-0">
              <button
                type="button"
                onClick={(event) => show(photo, event.currentTarget)}
                aria-label={t("commodities:detail.cover.openPhoto", {
                  number: i + 2,
                  total: count,
                })}
                className={cn(
                  "relative flex size-16 cursor-zoom-in items-center justify-center overflow-hidden rounded-lg border bg-muted transition-opacity hover:opacity-80",
                  focusRing
                )}
                data-testid="commodity-preview-photo"
              >
                <StripImage photo={photo} />
              </button>
            </li>
          ))}
          {hidden > 0 ? (
            <li className="shrink-0">
              <button
                type="button"
                onClick={(event) => show(gallery[others.length + 1], event.currentTarget)}
                aria-label={t("commodities:detail.cover.morePhotos", { count: hidden })}
                className={cn(
                  "flex size-16 cursor-zoom-in items-center justify-center rounded-lg border bg-muted text-sm font-medium text-muted-foreground transition-colors hover:text-foreground",
                  focusRing
                )}
                data-testid="commodity-preview-photo-more"
              >
                {t("commodities:detail.cover.morePhotosShort", { number: hidden })}
              </button>
            </li>
          ) : null}
        </PhotoStrip>
      ) : retry && !total ? (
        <p
          className="flex flex-wrap items-center gap-x-2 text-sm text-muted-foreground"
          data-testid="commodity-preview-photos-error"
        >
          {t("commodities:detail.cover.loadError")}
          <Button type="button" variant="link" size="sm" className="h-auto p-0" onClick={retry}>
            {t("common:serverError.retry")}
          </Button>
        </p>
      ) : null}
      <ImageViewer
        open={selected !== null}
        onOpenChange={(open) => {
          if (!open) setSelected(null)
        }}
        siblings={gallery}
        index={viewerIndex}
        onIndexChange={(index) => setSelected(gallery[index].id)}
        returnFocus={opener}
        retry={retry}
      />
    </div>
  )
}

// A thumbnail of the strip. The server answers with an animated placeholder
// while it makes the thumbnail; a photo without one shows an icon.
function StripImage({ photo }: { photo: GalleryImage }) {
  const [failed, setFailed] = useState(false)
  const src = photo.thumbnail || photo.url
  if (!src || failed) {
    return <ImageOff className="size-5 text-muted-foreground" aria-hidden="true" />
  }
  return (
    <FadeInImage
      src={src}
      alt=""
      draggable={false}
      loading="lazy"
      className="size-full object-cover"
      onError={() => setFailed(true)}
    />
  )
}

// One row of thumbnails that scrolls sideways on its own. As with the item
// tabs (ScrollableTabs), a button over each end that has more pages the row
// for a mouse; the keyboard reaches every thumbnail through the row itself,
// and the browser scrolls the focused one into view.
function PhotoStrip({
  label,
  size,
  children,
}: {
  label: string
  // The number of tiles, to measure again when it changes.
  size: number
  children: ReactNode
}) {
  const track = useRef<HTMLUListElement>(null)
  const [more, setMore] = useState({ back: false, forward: false })
  const measure = useCallback(() => {
    const el = track.current
    if (!el) return
    const back = el.scrollLeft > 1
    const forward = el.scrollLeft + el.clientWidth < el.scrollWidth - 1
    setMore((prev) => (prev.back === back && prev.forward === forward ? prev : { back, forward }))
  }, [])
  useLayoutEffect(() => {
    measure()
    const el = track.current
    if (!el || typeof ResizeObserver === "undefined") return
    const observer = new ResizeObserver(measure)
    observer.observe(el)
    return () => observer.disconnect()
  }, [measure, size])

  function page(direction: -1 | 1) {
    const el = track.current
    if (!el) return
    const reduced = window.matchMedia?.("(prefers-reduced-motion: reduce)").matches
    el.scrollBy({
      left: direction * Math.max(64, el.clientWidth - 64),
      behavior: reduced ? "auto" : "smooth",
    })
  }

  const edge =
    "absolute inset-y-0 flex w-8 items-center justify-center bg-background/90 text-muted-foreground hover:text-foreground"
  return (
    // The padding leaves room for a focused thumbnail's ring; the negative
    // margin lines the thumbnails up with the photo above.
    <div className="relative -m-1">
      <ul
        ref={track}
        onScroll={measure}
        aria-label={label}
        className="flex gap-2 overflow-x-auto overscroll-x-contain p-1 [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
        data-testid="commodity-preview-photo-strip"
      >
        {children}
      </ul>
      {/* Pointer shortcuts only, hidden from the keyboard and screen readers
          as in ScrollableTabs: a button that took focus would drop it on the
          page when it goes. */}
      {more.back ? (
        <button
          type="button"
          tabIndex={-1}
          aria-hidden="true"
          onMouseDown={(event) => event.preventDefault()}
          onClick={() => page(-1)}
          className={cn(edge, "left-0")}
          data-testid="commodity-preview-photo-strip-back"
        >
          <ChevronLeft className="size-4" />
        </button>
      ) : null}
      {more.forward ? (
        <button
          type="button"
          tabIndex={-1}
          aria-hidden="true"
          onMouseDown={(event) => event.preventDefault()}
          onClick={() => page(1)}
          className={cn(edge, "right-0")}
          data-testid="commodity-preview-photo-strip-forward"
        >
          <ChevronRight className="size-4" />
        </button>
      ) : null}
    </div>
  )
}
