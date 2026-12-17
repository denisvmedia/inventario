import { useEffect, useState, type ReactNode } from "react"
import { useTranslation } from "react-i18next"
import { Info } from "lucide-react"

import { Button } from "@/components/ui/button"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog"
import { isPdfMime } from "@/features/files/constants"
import {
  type Inspection,
  type PdfPromiseRef,
  inspectPdf,
  METADATA_LIMIT,
  METADATA_LIMIT_MIB,
} from "@/features/files/embedded"

interface Props {
  url?: string
  mime?: string
  size?: number
  pdfRef: PdfPromiseRef
}

export function OriginalMetadata(props: Props) {
  const { t } = useTranslation()
  const [open, setOpen] = useState(false)
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <Button
          type="button"
          variant="outline"
          size="sm"
          className="gap-1.5"
          data-testid="original-metadata"
        >
          <Info className="size-3.5" aria-hidden="true" />
          {t("files:original.title")}
        </Button>
      </DialogTrigger>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>{t("files:original.title")}</DialogTitle>
          <DialogDescription>{t("files:original.description")}</DialogDescription>
        </DialogHeader>
        {open && <InspectionResult {...props} />}
      </DialogContent>
    </Dialog>
  )
}

// Only mounted while this file's dialog is open. No metadata or location
// visibility is carried to the next file or saved in the query cache.
function InspectionResult({ mime, size, url, pdfRef }: Props) {
  const { t } = useTranslation()
  const [result, setResult] = useState<Inspection>()
  const [revealed, setRevealed] = useState(false)

  useEffect(() => {
    let worker: Worker | undefined
    let done = false
    const timeout = setTimeout(() => finish("unreadable"), 15000)
    function stop() {
      done = true
      worker?.terminate()
      clearTimeout(timeout)
    }
    function finish(value: Inspection) {
      if (done) return
      stop()
      setResult(value)
    }
    async function read() {
      const pdf = isPdfMime(mime)
      if (!pdf && mime !== "image/jpeg" && mime !== "image/png") return finish("unsupported")
      if (!url) return finish("unreadable")
      if (size && size > METADATA_LIMIT) return finish("large")
      if (pdf) {
        const document = await pdfRef.current
        if (!document || done) return finish("unreadable")
        return finish(await inspectPdf(document))
      }
      worker = new Worker(
        new URL("../../features/files/imageMetadata.worker.ts", import.meta.url),
        { type: "module" }
      )
      worker.onmessage = ({ data }: MessageEvent<Inspection>) => finish(data)
      worker.onerror = () => finish("unreadable")
      worker.postMessage(url)
    }
    void read().catch(() => finish("unreadable"))
    return stop
  }, [mime, pdfRef, size, url])

  function field(label: string, value: ReactNode) {
    return (
      <>
        <dt className="text-muted-foreground">{label}</dt>
        <dd className="break-all whitespace-pre-wrap" dir="auto">
          {value ?? t("files:original.missing")}
        </dd>
      </>
    )
  }
  function orientation(code?: number) {
    if (code === undefined) return undefined
    const names = [
      t("files:original.placement.upright"),
      t("files:original.placement.mirror"),
      t("files:original.placement.inverted"),
      t("files:original.placement.flip"),
      t("files:original.placement.transpose"),
      t("files:original.placement.clockwise"),
      t("files:original.placement.transverse"),
      t("files:original.placement.counterclockwise"),
    ]
    const label = names[code - 1]
    return label ? `${code} · ${label}` : code
  }

  function date(value?: string) {
    if (
      !value ||
      (/(?:Z|[+-]\d\d(?:[':]?\d\d'?)?)$/i.test(value) && !/^\d{4}-\d{2}(-\d{2})?$/.test(value))
    )
      return value
    return (
      <>
        {value} <span className="text-muted-foreground">{t("files:original.noZone")}</span>
      </>
    )
  }

  if (!result || typeof result === "string") {
    return (
      <p role="status" className="text-sm">
        {!result
          ? t("files:original.reading")
          : result === "large"
            ? t("files:original.large", { limit: METADATA_LIMIT_MIB })
            : result === "unsupported"
              ? t("files:original.unsupported")
              : t("files:original.unreadable")}
      </p>
    )
  }
  return (
    <dl
      className="grid min-w-0 grid-cols-1 gap-x-4 gap-y-2 text-sm sm:grid-cols-[120px_minmax(0,1fr)]"
      aria-live="polite"
    >
      {result.kind === "pdf" ? (
        <>
          {field(t("files:original.pages"), result.pages)}
          {field(t("files:original.pdfTitle"), result.title)}
          {field(t("files:original.author"), result.author)}
          {field(t("files:original.created"), date(result.created))}
          {field(t("files:original.modified"), date(result.modified))}
        </>
      ) : (
        <>
          {field(
            t("files:original.dimensions"),
            t("files:original.pixels", { width: result.width, height: result.height })
          )}
          {field(t("files:original.orientation"), orientation(result.orientation))}
          {field(t("files:original.captured"), date(result.captured))}
          {field(t("files:original.make"), result.make)}
          {field(t("files:original.model"), result.model)}
          {field(
            t("files:original.location"),
            result.gps && (
              <>
                {revealed && <div dir="ltr">{result.gps}</div>}
                <Button
                  type="button"
                  variant="outline"
                  size="sm"
                  aria-expanded={revealed}
                  onClick={() => setRevealed(!revealed)}
                >
                  {revealed ? t("files:original.hide") : t("files:original.reveal")}
                </Button>
              </>
            )
          )}
        </>
      )}
    </dl>
  )
}
