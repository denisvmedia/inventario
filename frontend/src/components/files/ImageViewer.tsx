import { useCallback, useEffect, useLayoutEffect, useRef, useState, type RefObject } from "react"
import { useTranslation } from "react-i18next"
import {
  ChevronLeft,
  ChevronRight,
  Download,
  ExternalLink,
  Loader2,
  Maximize2,
  Minus,
  Plus,
  Trash2,
  X,
} from "lucide-react"

import { Button } from "@/components/ui/button"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog"
import { useImageFadeIn } from "@/components/ui/fade-in-image"
import type { GalleryImage } from "@/features/files/gallery"
import { cn } from "@/lib/utils"
import { ImageStrip } from "./ImageStrip"
import { usePreviewSize } from "./usePreviewSize"

const MIN_SCALE = 0.1
const MAX_SCALE = 3

interface ViewerProps {
  open: boolean
  onOpenChange: (open: boolean) => void
  onDelete?: () => void
  returnFocus?: RefObject<HTMLElement | null>
  retry?: () => void
}

export type ImageViewerProps = ViewerProps &
  (
    | {
        url: string
        alt: string
        downloadUrl?: string
        siblings?: never
        index?: never
        onIndexChange?: never
      }
    | { siblings: GalleryImage[]; index: number; onIndexChange?: (next: number) => void }
  )

const control = "size-9 shrink-0 hover:bg-white/10 hover:text-white dark:hover:bg-white/10"

export function ImageViewer(props: ImageViewerProps) {
  const { t } = useTranslation()
  const dialog = useRef<HTMLDivElement>(null)
  const count = props.siblings?.length ?? 0
  const index = Math.max(0, Math.min(props.index ?? 0, count - 1))
  const current: GalleryImage | undefined = props.siblings
    ? props.siblings[index]
    : { id: props.url, alt: props.alt, url: props.url, downloadUrl: props.downloadUrl }
  if (!current) return null
  const select = (i: number) => props.onIndexChange?.((i + count) % count)
  return (
    <Dialog open={props.open} onOpenChange={props.onOpenChange}>
      {/* Radix owns Escape and the focus trap, including above an open sheet. */}
      <DialogContent
        ref={dialog}
        showCloseButton={false}
        onCloseAutoFocus={(event) => {
          if (props.returnFocus?.current) {
            event.preventDefault()
            props.returnFocus.current.focus({ preventScroll: true })
          }
        }}
        data-testid="file-image-viewer"
        className="flex h-dvh max-h-none w-screen max-w-none flex-col gap-0 overflow-hidden rounded-none border-0 bg-black p-0 text-white sm:max-w-none"
      >
        <DialogHeader className="sr-only">
          <DialogTitle>{current.alt || t("files:detail.metadataTitle")}</DialogTitle>
          <DialogDescription>{t("files:viewer.shortcuts")}</DialogDescription>
        </DialogHeader>
        <ImageStage
          image={current}
          index={index}
          count={count}
          select={select}
          close={() => props.onOpenChange(false)}
          onDelete={props.onDelete}
          retry={props.retry}
          fullscreen={() => {
            if (document.fullscreenElement === dialog.current) void document.exitFullscreen()
            else void dialog.current?.requestFullscreen?.()
          }}
        />
        {props.siblings && count > 1 ? (
          <ImageStrip images={props.siblings} index={index} select={select} />
        ) : null}
      </DialogContent>
    </Dialog>
  )
}

interface StageProps {
  image: GalleryImage
  index: number
  count: number
  select: (index: number) => void
  close: () => void
  fullscreen: () => void
  onDelete?: () => void
  retry?: () => void
}

function clamp(value: number, bound: number) {
  return Math.max(-bound, Math.min(bound, value))
}

// Keep the toolbar mounted across photo changes so its controls retain focus.
// Fit uses intrinsic pixels and never stretches a small photo.
function ImageStage({
  image,
  index,
  count,
  select,
  close,
  fullscreen,
  onDelete,
  retry,
}: StageProps) {
  const { t } = useTranslation()
  const { ref: imgRef, status, onLoad, onError } = useImageFadeIn(image.url)
  const { ref, node, width, height } = usePreviewSize()
  const [natural, setNatural] = useState({ width: 0, height: 0 })
  const [manual, setManual] = useState<number | null>(null)
  const [offset, setOffset] = useState({ x: 0, y: 0 })
  const [tracked, setTracked] = useState(image.id)
  if (tracked !== image.id) {
    setTracked(image.id)
    setNatural({ width: 0, height: 0 })
    setManual(null)
    setOffset({ x: 0, y: 0 })
  }
  const drag = useRef<{ x: number; y: number } | null>(null)
  useLayoutEffect(() => {
    const img = imgRef.current
    if (status === "loaded" && img) {
      setNatural({ width: img.naturalWidth, height: img.naturalHeight })
    }
  }, [imgRef, status, image.id])
  const fit =
    natural.width && natural.height && width && height
      ? Math.min(1, width / natural.width, height / natural.height)
      : 1
  const scale = manual ?? fit
  const boundX = Math.max(0, (natural.width * scale - width) / 2)
  const boundY = Math.max(0, (natural.height * scale - height) / 2)
  const x = clamp(offset.x, boundX)
  const y = clamp(offset.y, boundY)
  const zoom = useCallback((value: number | null) => {
    setManual(value === null ? null : Math.max(MIN_SCALE, Math.min(MAX_SCALE, value)))
    setOffset({ x: 0, y: 0 })
  }, [])
  const step = useCallback(
    (direction: number) => zoom((Math.round(scale * 10) + direction) / 10),
    [zoom, scale]
  )
  useEffect(() => {
    function shortcut(e: KeyboardEvent) {
      if (e.metaKey || e.ctrlKey || e.altKey || e.defaultPrevented) return
      if (e.key === "+" || e.key === "=") step(1)
      else if (e.key === "-" && scale > MIN_SCALE) step(-1)
      else if (e.key === "0") zoom(1)
      else if (e.key.toLowerCase() === "f") zoom(null)
      else if (count > 1 && e.key === "ArrowLeft") select(index - 1)
      else if (count > 1 && e.key === "ArrowRight") select(index + 1)
      else return
      e.preventDefault()
    }
    window.addEventListener("keydown", shortcut)
    return () => window.removeEventListener("keydown", shortcut)
  }, [count, index, scale, select, zoom, step])

  useEffect(() => {
    if (!node) return
    const wheel = (event: WheelEvent) => {
      event.preventDefault()
      if (!event.deltaY || (event.deltaY > 0 && scale <= MIN_SCALE)) return
      zoom(scale * Math.exp(-event.deltaY * (event.deltaMode ? 0.05 : 0.002)))
    }
    node.addEventListener("wheel", wheel, { passive: false })
    return () => node.removeEventListener("wheel", wheel)
  }, [node, scale, zoom])

  const failed = !image.loading && (!image.url || status === "error")
  const loading = image.loading || (image.url && status === "loading")
  return (
    <>
      <div className="flex shrink-0 flex-wrap items-center justify-center gap-1 p-2">
        <div className="flex min-w-0 flex-1 items-center gap-1 max-md:basis-full md:contents">
          <p className="min-w-0 flex-1 truncate px-1 text-sm">{image.alt}</p>
          {count > 1 ? (
            <>
              <span
                className="text-xs text-white/80 tabular-nums"
                aria-live="polite"
                data-testid="image-viewer-position"
              >
                {index + 1} / {count}
              </span>
              <Button
                variant="ghost"
                size="icon"
                className={control}
                onClick={() => select(index - 1)}
                aria-label={t("files:viewer.prevImage")}
                data-testid="image-viewer-prev"
              >
                <ChevronLeft aria-hidden="true" />
              </Button>
              <Button
                variant="ghost"
                size="icon"
                className={control}
                onClick={() => select(index + 1)}
                aria-label={t("files:viewer.nextImage")}
                data-testid="image-viewer-next"
              >
                <ChevronRight aria-hidden="true" />
              </Button>
            </>
          ) : null}
          {image.url && !failed ? (
            <Button asChild variant="ghost" size="icon" className={control}>
              <a
                href={image.url}
                target="_blank"
                rel="noreferrer"
                aria-label={t("files:detail.openInNewTab")}
                title={t("files:detail.openInNewTab")}
                data-testid="image-viewer-open"
              >
                <ExternalLink aria-hidden="true" />
              </a>
            </Button>
          ) : null}
          {image.downloadUrl ? (
            <Button asChild variant="ghost" size="icon" className={control}>
              <a
                href={image.downloadUrl}
                download
                aria-label={t("files:detail.download")}
                title={t("files:detail.download")}
                data-testid="image-viewer-download"
              >
                <Download aria-hidden="true" />
              </a>
            </Button>
          ) : null}
          {onDelete ? (
            <Button
              variant="ghost"
              size="icon"
              className={control}
              onClick={onDelete}
              aria-label={t("files:detail.delete")}
              data-testid="image-viewer-delete"
            >
              <Trash2 aria-hidden="true" />
            </Button>
          ) : null}
          <Button
            variant="ghost"
            size="icon"
            className={cn(control, "md:order-last")}
            onClick={close}
            aria-label={t("files:viewer.close")}
            data-testid="image-viewer-close"
          >
            <X aria-hidden="true" />
          </Button>
        </div>
        {!failed ? (
          <>
            <Button
              variant="ghost"
              size="icon"
              className={control}
              onClick={() => step(-1)}
              disabled={scale <= MIN_SCALE}
              aria-label={t("files:viewer.zoomOut")}
              data-testid="image-viewer-zoom-out"
            >
              <Minus aria-hidden="true" />
            </Button>
            <span
              className="min-w-12 text-center text-xs tabular-nums"
              data-testid="image-viewer-zoom-level"
            >
              {scale < 0.005 ? "<1" : Math.round(scale * 100)}%
            </span>
            <Button
              variant="ghost"
              size="icon"
              className={control}
              onClick={() => step(1)}
              disabled={scale >= MAX_SCALE}
              aria-label={t("files:viewer.zoomIn")}
              data-testid="image-viewer-zoom-in"
            >
              <Plus aria-hidden="true" />
            </Button>
            <Button
              variant="ghost"
              size="sm"
              className="hover:bg-white/10 hover:text-white aria-pressed:bg-white/20"
              aria-pressed={manual === null}
              onClick={() => zoom(null)}
              data-testid="image-viewer-fit"
            >
              {t("files:viewer.fit")}
            </Button>
            <Button
              variant="ghost"
              size="sm"
              className="hover:bg-white/10 hover:text-white aria-pressed:bg-white/20"
              title={t("files:viewer.reset")}
              aria-pressed={manual === 1}
              onClick={() => zoom(1)}
              data-testid="image-viewer-reset"
            >
              100%
            </Button>
            <Button
              variant="ghost"
              size="icon"
              className={control}
              onClick={fullscreen}
              aria-label={t("files:viewer.fullscreen")}
              data-testid="image-viewer-fullscreen"
            >
              <Maximize2 aria-hidden="true" />
            </Button>
          </>
        ) : null}
      </div>
      {retry ? (
        <Button className="self-center" variant="secondary" onClick={retry}>
          {t("files:viewer.retry")}
        </Button>
      ) : null}
      <div
        ref={ref}
        data-testid="image-viewer-viewport"
        className={cn(
          "relative flex min-h-0 flex-1 touch-none items-center justify-center overflow-hidden",
          (boundX > 0 || boundY > 0) && "cursor-grab active:cursor-grabbing"
        )}
        onPointerDown={(e) => {
          if (e.button !== 0 || (!boundX && !boundY)) return
          e.currentTarget.setPointerCapture(e.pointerId)
          drag.current = { x: e.clientX - x, y: e.clientY - y }
        }}
        onPointerMove={(e) => {
          if (!drag.current) return
          setOffset({
            x: clamp(e.clientX - drag.current.x, boundX),
            y: clamp(e.clientY - drag.current.y, boundY),
          })
        }}
        onPointerUp={(event) => {
          if (
            event.button === 0 &&
            event.target === event.currentTarget &&
            !drag.current &&
            !boundX &&
            !boundY
          )
            close()
        }}
        onLostPointerCapture={() => {
          drag.current = null
        }}
      >
        {loading ? (
          <Loader2
            className="absolute size-8 motion-safe:animate-spin"
            aria-hidden="true"
            data-testid="image-viewer-loading"
          />
        ) : null}
        {failed ? (
          <p role="status" className="px-4 text-sm">
            {t(image.downloadUrl ? "files:detail.noPreview" : "files:detail.previewLoadError")}
          </p>
        ) : image.url ? (
          <img
            ref={imgRef}
            src={image.url}
            alt={image.alt}
            draggable={false}
            decoding="async"
            onLoad={onLoad}
            onError={onError}
            data-testid="image-viewer-img"
            className="max-h-none max-w-none shrink-0 select-none motion-safe:transition-opacity"
            style={{
              transform: `translate(${x}px, ${y}px) scale(${scale})`,
              opacity: loading ? 0 : 1,
            }}
          />
        ) : null}
      </div>
    </>
  )
}
