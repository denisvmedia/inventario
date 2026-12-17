import { useLayoutEffect, useRef, useState } from "react"
import { useTranslation } from "react-i18next"
import { ChevronLeft, ChevronRight } from "lucide-react"

import { Button } from "@/components/ui/button"
import type { GalleryImage } from "@/features/files/gallery"
import { cn } from "@/lib/utils"

interface StripProps {
  images: GalleryImage[]
  index: number
  select: (next: number) => void
}

export function ImageStrip({ images, index, select }: StripProps) {
  const { t } = useTranslation()
  const track = useRef<HTMLDivElement>(null)
  const [overflow, setOverflow] = useState(false)
  const [failed, setFailed] = useState<Set<string>>(new Set())
  useLayoutEffect(() => {
    const row = track.current
    if (!row) return
    const reveal = () => {
      const current = row.children[index] as HTMLElement | undefined
      if (!current) return
      setOverflow(row.scrollWidth > row.clientWidth)
      if (row.contains(document.activeElement)) current.focus({ preventScroll: true })
      // Only scroll this rail. scrollIntoView can move the sheet or list.
      const left = current.offsetLeft - 8
      const right = current.offsetLeft + current.offsetWidth + 8
      if (left < row.scrollLeft) row.scrollLeft = left
      else if (right > row.scrollLeft + row.clientWidth) row.scrollLeft = right - row.clientWidth
    }
    reveal()
    if (typeof ResizeObserver === "undefined") return
    const observer = new ResizeObserver(reveal)
    observer.observe(row)
    return () => observer.disconnect()
  }, [index, images.length])

  function scroll(direction: number) {
    const row = track.current
    if (row) row.scrollBy({ left: direction * Math.max(48, row.clientWidth - 48) })
  }

  return (
    <div
      className="flex shrink-0 items-center justify-center gap-1 px-2 pb-[env(safe-area-inset-bottom)]"
      data-testid="image-viewer-strip"
    >
      <Button
        variant="ghost"
        size="icon"
        className="hover:bg-white/10 hover:text-white disabled:invisible"
        disabled={!overflow}
        aria-label={t("files:viewer.scrollBack")}
        onClick={() => scroll(-1)}
      >
        <ChevronLeft aria-hidden="true" />
      </Button>
      <div
        ref={track}
        className="relative flex min-w-0 gap-2 overflow-x-auto overscroll-x-contain px-2 py-3 motion-safe:scroll-smooth"
        data-testid="image-viewer-track"
      >
        {images.map(({ id, alt, thumbnail, url }, i) => (
          <button
            key={id}
            tabIndex={i === index ? 0 : -1}
            type="button"
            aria-label={t("files:viewer.showImage", { number: i + 1, name: alt })}
            aria-current={i === index ? "true" : undefined}
            onClick={() => select(i)}
            className={cn(
              "size-11 shrink-0 overflow-hidden rounded-md bg-white/10 text-xs hover:scale-115 focus-visible:scale-115 focus-visible:outline-2 focus-visible:outline-white motion-safe:transition-transform",
              i === index && "ring-2 ring-white ring-offset-2 ring-offset-black"
            )}
          >
            {(thumbnail || url) && !failed.has(id) ? (
              <img
                src={thumbnail || url}
                alt=""
                draggable={false}
                loading="lazy"
                decoding="async"
                className="size-full object-cover"
                onError={() => setFailed((prev) => new Set(prev).add(id))}
              />
            ) : (
              i + 1
            )}
          </button>
        ))}
      </div>
      <Button
        variant="ghost"
        size="icon"
        className="hover:bg-white/10 hover:text-white disabled:invisible"
        disabled={!overflow}
        aria-label={t("files:viewer.scrollForward")}
        onClick={() => scroll(1)}
      >
        <ChevronRight aria-hidden="true" />
      </Button>
    </div>
  )
}
