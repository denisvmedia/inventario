import { useCallback, useLayoutEffect, useRef, useState } from "react"
import { useTranslation } from "react-i18next"
import { Check, Maximize2, Minimize2 } from "lucide-react"

import { PdfViewer } from "@/components/files/PdfViewer"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog"
import { useToastBottomInset } from "@/components/ui/dialog-phone"
import { isLinkedTo, type ListedFile } from "@/features/files/api"
import { inlinePreviewUrl } from "@/features/files/gallery"
import { isPdfMime } from "@/features/files/constants"
import { appendExt } from "@/lib/filename"
import { cn } from "@/lib/utils"
import type { AttachExistingFileDialogProps } from "./AttachExistingFileDialog"

// Keep the same viewer mounted while expanding so a multi-page receipt keeps
// its page and zoom. The footer offers the card's Attach action, or "Attached"
// when the file is attached here. The focus starts on Fullscreen, so Enter on
// opening never attaches the file.
export function PickerPreview({
  item: { file, signedUrl },
  entity,
  destination,
  onClose,
  restoreFocus,
  retry,
  disabled,
  onAttach,
}: {
  item: ListedFile
  entity: AttachExistingFileDialogProps["entity"]
  destination: string
  onClose: () => void
  restoreFocus: () => void
  retry: () => Promise<unknown>
  disabled: boolean
  onAttach: () => void
}) {
  const { t } = useTranslation()
  const [full, setFull] = useState(false)
  const [failed, setFailed] = useState(false)
  const [loaded, setLoaded] = useState("")
  const [retrying, setRetrying] = useState(false)
  const fail = useCallback(() => setFailed(true), [])
  const pdf = isPdfMime(file.mime_type)
  const url = pdf ? signedUrl?.url : inlinePreviewUrl(file.mime_type, signedUrl)
  const filename = appendExt(file.path ?? "", file.ext)
  const title = filename || file.title || file.id
  const attached = isLinkedTo(file, entity)
  const status = useRef<HTMLSpanElement>(null)
  const wasAttached = useRef(attached)
  const [footer, setFooter] = useState<HTMLDivElement | null>(null)

  // Toasts stay off the footer. In fullscreen they sit above it (16px is the
  // content's bottom padding). Otherwise they keep to the bottom edge, under
  // the preview card, where the picker's own inset would lift them onto it.
  useToastBottomInset(true, full ? footer : null, full ? 16 : 0)

  // Attach turns into "Attached" once the list has the new link. The button
  // loses the focus to <body> when it turns disabled or goes away, so
  // "Attached" takes it from there. A focus the person moved elsewhere in the
  // meantime stays where it is, also on the dialog itself after a click on
  // the file.
  useLayoutEffect(() => {
    const active = document.activeElement
    const lost = !active || active === document.body
    if (attached && !wasAttached.current && lost) status.current?.focus()
    wasAttached.current = attached
  }, [attached])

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
              // An answer from before an attach finished would drop its link.
              disabled={retrying || disabled}
              onClick={async () => {
                setRetrying(true)
                await retry()
                setRetrying(false)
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
            <DialogFooter ref={setFooter} className="min-h-9 shrink-0 justify-center">
              {attached ? (
                <Badge
                  ref={status}
                  tabIndex={-1}
                  variant="secondary"
                  className="gap-1 self-center"
                  data-testid="attach-existing-preview-attached"
                >
                  <Check className="size-3" aria-hidden="true" />
                  {t("files:attachExisting.alreadyAttached")}
                </Badge>
              ) : (
                <Button
                  type="button"
                  onClick={onAttach}
                  disabled={disabled}
                  data-testid="attach-existing-preview-attach"
                >
                  {t("files:attachExisting.attach")}
                </Button>
              )}
            </DialogFooter>
          </>
        )}
      </DialogContent>
    </Dialog>
  )
}
