import { useRef, useState } from "react"
import { useTranslation } from "react-i18next"
import { Images } from "lucide-react"

import { ImageViewer } from "@/components/files/ImageViewer"
import type { Commodity } from "@/features/commodities/api"
import { CommodityThumb } from "@/features/commodities/CommodityThumb"
import { galleryImage } from "@/features/files/gallery"
import { useFile } from "@/features/files/hooks"
import { useCommodityGallery } from "@/features/files/useCommodityGallery"
import { useItemTypeLookup } from "@/features/itemTypes/hooks"
import { cn } from "@/lib/utils"

// The width the cover is drawn at: the full width on a phone, the header's
// photo column from `sm` up (see CommodityDetailPage).
const COVER_SIZES = "(min-width: 1024px) 224px, (min-width: 640px) 192px, 100vw"

export interface CommodityCoverPanelProps {
  commodity: Commodity
  className?: string
  compact?: boolean
  size?: number
}

// Key the gallery by subject so switching items cannot carry an open
// viewer, a failed thumbnail or the selection over to another item.
export function CommodityCoverPanel(props: CommodityCoverPanelProps) {
  const { commodity } = props
  return <ItemCover key={commodity.id + "/" + commodity.cover?.fileId} {...props} />
}

function ItemCover({ commodity, className, compact = false, size = 96 }: CommodityCoverPanelProps) {
  const { t } = useTranslation()
  const cover = commodity.cover
  const name = commodity.name ?? ""
  const itemTypes = useItemTypeLookup()
  const trigger = useRef<HTMLButtonElement>(null)
  const [selected, setSelected] = useState<string | null>(null)
  const [failed, setFailed] = useState(false)
  const {
    photos,
    total: photoCount,
    loading,
    retry,
  } = useCommodityGallery(commodity.id ?? "", !!selected, !compact)
  const listed = photos.some((photo) => photo.id === cover?.fileId)
  // Older pinned covers need not wait for all pages. Resolve the original
  // separately until it appears in the list. Never open a thumbnail URL.
  const detail = useFile(cover?.fileId, {
    enabled: !!selected && !listed && (!loading || !!photos.length),
  })
  if (!cover?.fileId || !Object.values(cover.thumbnails ?? {}).some(Boolean) || failed) {
    return (
      <CommodityThumb
        type={commodity.type}
        icon={itemTypes.get(commodity.type)?.Icon}
        name={name}
        size={48}
        testId="commodity-detail-thumb"
      />
    )
  }
  const fallback = detail.data
    ? galleryImage(detail.data)
    : {
        id: cover.fileId,
        alt: name,
        thumbnail: cover.thumbnails.small || cover.thumbnails.medium || cover.thumbnails.large,
        loading: loading || detail.isFetching,
      }
  const gallery = listed ? photos : [fallback, ...photos]
  const viewerIndex = Math.max(
    0,
    gallery.findIndex((photo) => photo.id === selected)
  )
  return (
    <>
      <button
        ref={trigger}
        type="button"
        onErrorCapture={() => setFailed(true)}
        onClick={() => setSelected(cover.fileId)}
        aria-label={
          photoCount > 1
            ? t("commodities:detail.cover.openWithCount", { name, count: photoCount })
            : t("commodities:detail.cover.open", { name })
        }
        className={cn(
          "relative block shrink-0 cursor-zoom-in overflow-hidden bg-muted",
          "focus-visible:border-ring focus-visible:ring-[3px] focus-visible:ring-ring/50 focus-visible:outline-none",
          compact ? "rounded-lg" : "aspect-[4/3] rounded-xl border",
          className
        )}
        data-testid="commodity-detail-cover"
      >
        <CommodityThumb
          fill={!compact}
          size={compact ? size : undefined}
          cover={cover}
          type={commodity.type}
          icon={itemTypes.get(commodity.type)?.Icon}
          name={name}
          sizes={compact ? undefined : COVER_SIZES}
          className="rounded-none"
          iconClassName="size-12"
          testId="commodity-detail-thumb"
        />
        {!compact && photoCount > 1 ? (
          <span
            className="pointer-events-none absolute right-2 bottom-2 inline-flex items-center gap-1 rounded-full bg-background/90 px-2 py-0.5 text-xs font-medium text-foreground backdrop-blur"
            data-testid="commodity-detail-photo-count"
          >
            <Images className="size-3" aria-hidden="true" />
            {t("commodities:detail.cover.photoCount", { count: photoCount })}
          </span>
        ) : null}
      </button>
      <ImageViewer
        open={selected !== null}
        onOpenChange={(open) => {
          if (!open) setSelected(null)
        }}
        siblings={gallery}
        index={viewerIndex}
        onIndexChange={(index) => setSelected(gallery[index].id)}
        returnFocus={trigger}
        retry={retry}
      />
    </>
  )
}
