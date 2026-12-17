import { useCallback, useState } from "react"
import { useTranslation } from "react-i18next"
import { Maximize2, Minimize2 } from "lucide-react"

import { PdfViewer } from "@/components/files/PdfViewer"
import { Button } from "@/components/ui/button"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog"
import type { ListedFile } from "@/features/files/api"
import { inlinePreviewUrl } from "@/features/files/gallery"
import { isPdfMime } from "@/features/files/constants"
import { appendExt } from "@/lib/filename"
import { cn } from "@/lib/utils"

// Keep the same viewer mounted while expanding so a multi-page receipt keeps
// its page and zoom. This dialog has no write actions, even on Enter.
export function PickerPreview({
  item: { file, signedUrl },
  destination,
  onClose,
  restoreFocus,
  retry,
  refreshing,
}: {
  item: ListedFile
  destination: string
  onClose: () => void
  restoreFocus: () => void
  retry: () => Promise<unknown>
  refreshing: boolean
}) {
  const { t } = useTranslation()
  const [full, setFull] = useState(false)
  const [failed, setFailed] = useState(false)
  const [loaded, setLoaded] = useState("")
  const fail = useCallback(() => setFailed(true), [])
  const pdf = isPdfMime(file.mime_type)
  const url = pdf ? signedUrl?.url : inlinePreviewUrl(file.mime_type, signedUrl)
  const filename = appendExt(file.path ?? "", file.ext)
  const title = filename || file.title || file.id

  return (
    <Dialog
      open
      onOpenChange={(next) => {
        if (!next) onClose()
      }}
    >
      <DialogContent
        data-testid="attach-existing-preview"
        className={cn(
          "flex min-w-0 flex-col gap-3 p-4",
          full
            ? "h-dvh max-h-none w-screen max-w-none rounded-none border-0 sm:max-w-none"
            : "h-[76dvh] sm:max-w-2xl"
        )}
        onEscapeKeyDown={(event) => {
          if (full) {
            event.preventDefault()
            setFull(false)
          }
        }}
        onCloseAutoFocus={(event) => {
          event.preventDefault()
          restoreFocus()
        }}
      >
        <DialogHeader className="shrink-0 pr-10 text-left wrap-anywhere">
          <DialogTitle>{title}</DialogTitle>
          <DialogDescription>{destination}</DialogDescription>
        </DialogHeader>
        {failed || !url ? (
          <div className="flex flex-1 flex-col items-center justify-center gap-3">
            <p role="alert" className="text-sm text-muted-foreground">
              {t("files:detail.previewLoadError")}
            </p>
            <Button
              type="button"
              variant="outline"
              disabled={refreshing}
              onClick={async () => {
                await retry()
                setLoaded("")
                setFailed(false)
              }}
            >
              {t("common:serverError.retry")}
            </Button>
          </div>
        ) : (
          <>
            <Button
              type="button"
              variant="outline"
              className="shrink-0 self-end"
              onClick={() => setFull(!full)}
              data-testid="attach-existing-expand"
            >
              {full ? <Minimize2 aria-hidden="true" /> : <Maximize2 aria-hidden="true" />}
              {full ? t("files:attachExisting.exitFullscreen") : t("files:viewer.fullscreen")}
            </Button>
            {pdf ? (
              <div className="flex min-h-0 flex-1 flex-col overflow-auto">
                <PdfViewer fill url={url} onError={fail} />
              </div>
            ) : (
              <div className="relative min-h-0 flex-1 rounded-md bg-muted/40">
                {loaded !== url ? (
                  <p
                    role="status"
                    className="absolute inset-0 grid place-items-center text-sm text-muted-foreground"
                  >
                    {t("common:loading")}
                  </p>
                ) : null}
                <img
                  src={url}
                  alt={title}
                  className="size-full object-contain"
                  onLoad={() => setLoaded(url)}
                  onError={fail}
                />
              </div>
            )}
          </>
        )}
      </DialogContent>
    </Dialog>
  )
}
