// AI vision scan step for the Add Item dialog (#1720). Replaces the
// inert offer-only stub with a four-phase state machine:
//
//   offer    → user drops/picks 1..5 photos or PDFs, clicks "Scan files"
//   scanning → mutation in flight; user can Cancel via AbortController
//   review   → per-field checkboxes + confidence chips + warnings;
//              "Use these values" prefills the wizard and advances
//   error    → ServerErrorBanner over the offer phase with the BE's
//              typed `commodity_scan.*` code rendered as detail
//
// Anatomy mirrors `design-mocks/src/components/AddItemDialog.tsx`
// L789-L856 for the offer phase, L744-L758 for scanning, and
// L761-L786 for review. The mock's "AI extracted the following"
// header + grid pattern is preserved; the design deviation tracker
// note line is removed (the feature ships now).
import { useCallback, useEffect, useMemo, useRef, useState } from "react"
import { useQuery } from "@tanstack/react-query"
import { useTranslation } from "react-i18next"
import {
  AlertCircle,
  Camera,
  CheckCircle2,
  FileText,
  Layers,
  Plus,
  ScanText,
  Sparkles,
  X,
} from "lucide-react"

import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import { Checkbox } from "@/components/ui/checkbox"
import { ServerErrorBanner } from "@/components/ServerErrorBanner"
import { currencyMeta, KNOWN_CURRENCY_CODES } from "@/lib/currency-meta"
import {
  classifyServerError,
  getServerErrorCode,
  type ClassifiedServerError,
} from "@/lib/server-error"
import { http } from "@/lib/http"
import { capCodePoints } from "@/lib/text-length"
import { cn } from "@/lib/utils"
import { useItemTypeLookup } from "@/features/itemTypes/hooks"
import { BRAND_MAX_LEN, MODEL_MAX_LEN } from "@/features/commodities/schemas"
import { SELLER_NAME_MAX } from "@/features/sellers/api"
import { useScanCommodityPhotos } from "@/features/commodities/scanHooks"
import { fileSuggestionsFor, type FileSuggestion } from "@/features/commodities/fileSuggestions"
import type {
  ScanCustomFieldGuesses,
  ScanFieldGuess,
  ScanFieldName,
  ScanItem,
  ScanResult,
  ScanResultFields,
  ScanWarning,
} from "@/features/commodities/scanApi"
import type { CustomField } from "@/features/customFields/api"
import { useCustomFields } from "@/features/customFields/hooks"
import {
  toFormValue,
  customFieldGuessText,
  type CustomFieldFormValue,
  type CustomFieldFormValues,
} from "@/features/customFields/values"

// Mirrors `services.AllowedMIMETypes` on the BE. The `<input accept>`
// attribute is a hint the browser may honour loosely (HEIC files on
// Android Chrome come back with empty MIME types), so we re-check at
// staging time and reject anything unrecognised inline. `application/pdf`
// (#1983) lets the user prefill from a receipt / invoice / manual, not
// just a product photo.
const ACCEPTED_MIME = new Set([
  "image/jpeg",
  "image/jpg",
  "image/png",
  "image/webp",
  "image/heic",
  "image/heif",
  "application/pdf",
])
const ACCEPTED_EXT = /\.(jpe?g|png|webp|heic|heif|pdf)$/i
// Hard cap (mirrors BE) — additional rejections fire from the BE side.
const MAX_PHOTOS = 5

// Mirrors the commodity form's short_name limit (schemas.ts + the Go model's
// validation.Length(1, 40)). An AI-guessed short_name longer than this is
// truncated on accept so it never trips the Basics-step validator.
const SHORT_NAME_MAX_LEN = 40

// isPdfFile reports whether a staged file is a PDF document rather than an
// image. PDFs can't be rendered as an <img> thumbnail, so the staged tile
// shows a document icon + filename instead. The MIME check is primary; the
// extension fallback covers browsers that hand back an empty `type`.
function isPdfFile(file: File): boolean {
  return file.type.toLowerCase() === "application/pdf" || /\.pdf$/i.test(file.name)
}

interface StagedPhoto {
  id: string
  file: File
  // Object-URL preview for image thumbnails. Empty for PDFs — they render
  // as a document tile, so no bitmap URL is created (and nothing to revoke).
  preview: string
}

export type ScanAcceptedField = ScanFieldName

// ScanAcceptMeta carries follow-up notes the caller can surface on
// the next step. Today the only signal is a currency ISO the model
// guessed but that isn't in the known-currencies list — the caller
// can render a one-line banner so the user knows why their currency
// picker reset to its default.
export interface ScanAcceptMeta {
  droppedCurrency?: string | null
}

export interface ScanAcceptedValues {
  // Subset of the form schema. Values are already coerced to the
  // shape the form expects — strings for date/currency, string for
  // price (the schema stores numerics as strings), and string[] for
  // urls. The parent caller spreads these into `setValue` calls.
  name?: string
  short_name?: string
  brand?: string
  model?: string
  // The seller's name. The dialog picks the group's seller of that name, or
  // offers to create one.
  seller?: string
  // The slug of one of the group's item types.
  type?: string
  original_price?: string
  original_price_currency?: string
  serial_number?: string
  urls?: string[]
  purchase_date?: string
  warranty_expires_at?: string
  comments?: string
  tags?: string[]
  // The accepted custom field values (#2803) by field id, in the form's
  // shape.
  custom_fields?: CustomFieldFormValues
}

// The values the form already holds that the user entered (#1626), keyed by
// the scan's field names, as the text the review shows beside the scan's
// value. A field listed here is unticked in the review by default, so the
// scan never replaces it unless the user ticks it. Custom field values are
// by field id, in the form's shape.
export interface ScanEnteredValues {
  fields: Partial<Record<ScanFieldName, string>>
  customFields: CustomFieldFormValues
}

const NOTHING_ENTERED: ScanEnteredValues = { fields: {}, customFields: {} }

interface AiScanStepProps {
  // Active group slug. Required by `useScanCommodityPhotos` (read-only
  // dependency today; threaded through for symmetry with other
  // group-scoped mutations).
  slug: string
  // Tenant's preferred currency ISO. Used as the fallback if the
  // currencies list hasn't loaded by the time the user clicks "Use
  // these values" — keeps the wizard usable when the BE is reachable
  // for the scan endpoint but the (separate) /currencies endpoint is
  // slow or unmocked in a test.
  defaultCurrency: string
  // Called when the user clicks "Use these values" — receives only
  // the checked fields, already coerced into form-shape, plus a meta
  // object the caller can use to surface follow-up notes on the next
  // step (e.g. a dropped unknown-currency code), plus the source files
  // the user scanned. Caller is responsible for `setValue`-ing each
  // value into RHF, queuing the files for attach, and advancing the
  // wizard to Basics.
  //
  // `sourceFiles` (#1983 Part A): the photos / PDFs the user fed to the
  // scan are no longer discarded — they're handed back so the dialog can
  // attach them to the created commodity (images → the `images` bucket,
  // PDFs → `documents`). Only the accept path retains them; "Fill
  // manually" / retake abandon the scan and keep nothing.
  //
  // `fileSuggestions` (#1626) are the tag and title the scan suggests for
  // each of those files, paired with the file by its position in the scan
  // request.
  onAccept: (
    values: ScanAcceptedValues,
    meta: ScanAcceptMeta,
    sourceFiles: File[],
    fileSuggestions: FileSuggestion[]
  ) => void
  // Reads the values the form holds that the user entered (#1626), when a
  // scan comes back. Without it every field counts as empty.
  readEntered?: () => ScanEnteredValues
  // Called when the user clicks "Fill manually" (offer/review/error)
  // — caller advances to Basics without any prefill.
  onSkip: () => void
  // Anonymous landing-page flow (#1988). When true the scan POSTs to the
  // public, unauthenticated /public/commodities/scan endpoint (group
  // rewrite skipped) instead of the group-scoped one. Same response
  // shape; the review/accept UI is unchanged.
  anonymous?: boolean
  // Leaves the warranty date out of what the scan offers, for a group
  // that hides warranties (#1607).
  omitWarranty?: boolean
  // Called the first time the user adds a file, so the dialog knows the
  // scanner is in use and keeps it even if AI scanning is reported off
  // later (#3169).
  onActivity?: () => void
}

// AiScanStep ports the full mock AI phase, with the dropzone wired
// to a real file input + the scanning/review/error states backed by
// the `useScanCommodityPhotos` mutation. The state machine lives
// here, not in CommodityFormDialog, so a future redesign that moves
// the AI surface to a separate route can lift this component as-is.
export function AiScanStep({
  slug,
  defaultCurrency,
  onAccept,
  onSkip,
  anonymous = false,
  omitWarranty = false,
  readEntered,
  onActivity,
}: AiScanStepProps) {
  const { t } = useTranslation()
  const itemTypes = useItemTypeLookup()
  const [photos, setPhotos] = useState<StagedPhoto[]>([])
  const [stagingError, setStagingError] = useState<string | null>(null)
  const [result, setResult] = useState<ScanResult | null>(null)
  // The files the scan was sent, in the order of the request: a file
  // suggestion's index names the file at that position (#1626).
  const [scannedFiles, setScannedFiles] = useState<File[]>([])
  // What the form held, entered by the user, when the scan came back.
  const [entered, setEntered] = useState<ScanEnteredValues>(NOTHING_ENTERED)
  // When the scan returns more than one candidate product, the user picks
  // one in the "choose" phase; its fields land here and drive the review.
  // Null = single-item scan (review reads result.fields) or not yet chosen.
  const [selectedItemFields, setSelectedItemFields] = useState<ScanResultFields | null>(null)
  const [acceptedFields, setAcceptedFields] = useState<Set<ScanFieldName>>(new Set())
  // The same for the custom field values (#2803): the chosen candidate's,
  // and the ids of the accepted ones.
  const [selectedItemCustom, setSelectedItemCustom] = useState<ScanCustomFieldGuesses | null>(null)
  const [acceptedCustom, setAcceptedCustom] = useState<Set<string>>(new Set())
  // The group's fields, to name the values read; none in the anonymous flow.
  const customFieldDefs = useCustomFields({ slug: anonymous ? "" : slug }).data
  const [serverError, setServerError] = useState<ClassifiedServerError | null>(null)
  const [errorCode, setErrorCode] = useState<string | null>(null)
  const abortRef = useRef<AbortController | null>(null)

  const scan = useScanCommodityPhotos(slug, anonymous)

  // /currencies is a PUBLIC, group-agnostic endpoint returning the full ISO
  // list; the lazy query extends the accepted set to long-tail codes once it
  // loads (and works in the anonymous flow too — no auth/group needed).
  // `enabled` gates it on a staged file so it never fires on the AI-step mount
  // path (no MSW unhandled-request churn on the "Fill manually" walk-through).
  const currenciesQuery = useQuery<string[]>({
    queryKey: ["currencies"],
    queryFn: ({ signal }) => http.get<string[]>("/currencies", { signal }),
    enabled: photos.length > 0,
    staleTime: 5 * 60 * 1000,
  })

  // Revoke object-URLs on unmount. We stash the live list of previews
  // in a ref so the cleanup only fires once at unmount — a `[photos]`
  // dep would revoke still-staged previews on every list change, and
  // the next render's `<img src=…>` would read an already-revoked URL
  // (Safari + iOS Chrome surface this as a broken image silently).
  // Individual previews are also revoked at the call site in
  // `removePhoto` so a removed thumbnail's bitmap is freed eagerly.
  const photosRef = useRef<StagedPhoto[]>(photos)
  useEffect(() => {
    photosRef.current = photos
  }, [photos])
  useEffect(() => {
    return () => {
      for (const p of photosRef.current) URL.revokeObjectURL(p.preview)
    }
  }, [])

  // The set of currency codes an AI guess may pre-fill (uppercased for O(1)
  // case-insensitive match): the FE's curated KNOWN_CURRENCY_CODES (covers
  // CZK + every common code, checked SYNCHRONOUSLY so a valid guess is never
  // dropped while waiting on — or if we never get — the network) ∪ the tenant
  // default ∪ the full ISO list from /currencies once it resolves.
  const currencySet = useMemo(() => {
    const set = new Set<string>(KNOWN_CURRENCY_CODES)
    if (defaultCurrency.trim() !== "") set.add(defaultCurrency.trim().toUpperCase())
    for (const c of currenciesQuery.data ?? []) {
      if (typeof c === "string" && c.trim() !== "") set.add(c.trim().toUpperCase())
    }
    return set
  }, [currenciesQuery.data, defaultCurrency])

  const handleFiles = useCallback(
    (files: File[]) => {
      if (files.length === 0) return
      setStagingError(null)
      const rejectFile = (file: File): string | null => {
        const mime = file.type.toLowerCase()
        if (ACCEPTED_MIME.has(mime)) return null
        if (mime === "" && ACCEPTED_EXT.test(file.name)) return null
        return t("commodities:form.step.ai.errors.unsupportedMime")
      }
      const additions: StagedPhoto[] = []
      for (const file of files) {
        const reject = rejectFile(file)
        if (reject) {
          setStagingError(reject)
          continue
        }
        additions.push({
          id:
            typeof crypto !== "undefined" && crypto.randomUUID
              ? crypto.randomUUID()
              : `${file.name}-${file.size}-${file.lastModified}-${Math.random()}`,
          file,
          // No object URL for PDFs — they render as a document tile, not
          // an <img>, so there's no bitmap to create or revoke.
          preview: isPdfFile(file) ? "" : URL.createObjectURL(file),
        })
      }
      if (additions.length > 0) onActivity?.()
      setPhotos((prev) => {
        const next = [...prev, ...additions]
        if (next.length > MAX_PHOTOS) {
          // Drop overflow; the BE rejects > 5 anyway, and trimming on
          // the FE keeps the dropzone visibly honest. Surface a hint
          // so the user knows why the picker swallowed some files.
          setStagingError(t("commodities:form.step.ai.errors.tooManyPhotos"))
          // Revoke previews that won't make it into state.
          for (const overflow of next.slice(MAX_PHOTOS)) URL.revokeObjectURL(overflow.preview)
          return next.slice(0, MAX_PHOTOS)
        }
        return next
      })
    },
    [t, onActivity]
  )

  function removePhoto(id: string) {
    setPhotos((prev) => {
      const drop = prev.find((p) => p.id === id)
      if (drop) URL.revokeObjectURL(drop.preview)
      return prev.filter((p) => p.id !== id)
    })
    setStagingError(null)
  }

  function clearPhotos() {
    for (const p of photos) URL.revokeObjectURL(p.preview)
    setPhotos([])
    setStagingError(null)
  }

  async function runScan() {
    if (photos.length === 0 || scan.isPending) return
    setServerError(null)
    setErrorCode(null)
    const ac = new AbortController()
    abortRef.current = ac
    // Snapshot the request's files: the scan's file suggestions name them by
    // their position here.
    const sent = photos.map((p) => p.file)
    try {
      const scanned = await scan.mutateAsync({
        photos: sent,
        signal: ac.signal,
      })
      // Sellers belong to a group, and the anonymous flow has none to put
      // the seller in, so the seller goes into the comments there.
      const folded = anonymous
        ? sellerIntoComments(scanned, (name) =>
            t("commodities:form.step.ai.sellerComment", { name })
          )
        : scanned
      const r = omitWarranty ? withoutWarranty(folded) : folded
      // Nothing usable came back (an unreadable document, or a model
      // truncation). Don't drop the user into a green-but-empty "review" —
      // keep them on the offer with a retry hint.
      // A type and a title for a file are worth a review too, with no field
      // read: they go on the files.
      if (
        Object.keys(r.fields).length === 0 &&
        Object.keys(r.customFields).length === 0 &&
        r.items.length === 0 &&
        fileSuggestionsFor(r.files, sent).length === 0
      ) {
        setStagingError(t("commodities:form.step.ai.errors.noDetails"))
        return
      }
      // What the form holds now is the user's: the review shows it beside
      // the scan's value and leaves the field unticked.
      const now = readEntered?.() ?? NOTHING_ENTERED
      setEntered(now)
      setScannedFiles(sent)
      setResult(r)
      setSelectedItemFields(null)
      setSelectedItemCustom(null)
      // More than one distinct product → the user chooses which to fill
      // first (no default-accept until they pick). A single product →
      // straight to review with confident fields pre-checked.
      if (r.items.length > 1) {
        setAcceptedFields(new Set())
        setAcceptedCustom(new Set())
      } else {
        setAcceptedFields(defaultAcceptedFor(r.fields, now))
        setAcceptedCustom(defaultAcceptedCustom(r.customFields, now))
      }
    } catch (err) {
      // AbortError fires when the user clicks Cancel — silently roll
      // back to the offer phase instead of rendering a scary banner.
      if (ac.signal.aborted) return
      setServerError(
        classifyServerError(err, t("commodities:form.step.ai.errors.providerError.title"))
      )
      setErrorCode(getServerErrorCode(err))
    } finally {
      abortRef.current = null
    }
  }

  function cancelScan() {
    abortRef.current?.abort()
    abortRef.current = null
    scan.reset()
  }

  // chooseItem promotes one candidate (from a multi-product scan) into the
  // review phase: its fields become the active set and the confident ones
  // are pre-checked.
  function chooseItem(index: number) {
    if (!result) return
    const item = result.items[index]
    if (!item) return
    setSelectedItemFields(item.fields)
    setAcceptedFields(defaultAcceptedFor(item.fields, entered))
    setSelectedItemCustom(item.customFields)
    setAcceptedCustom(defaultAcceptedCustom(item.customFields, entered))
  }

  function applyAccepted() {
    if (!result) return
    // The active item: the user's pick from a multi-product scan, or the
    // single primary result otherwise.
    const fields = selectedItemFields ?? result.fields
    const out: ScanAcceptedValues = {}
    let droppedCurrency: string | null = null
    for (const key of Object.keys(fields) as ScanFieldName[]) {
      if (!acceptedFields.has(key)) continue
      const guess = fields[key]
      if (!guess) continue
      const value = guess.value
      switch (key) {
        case "name":
        case "serial_number":
        case "comments":
        case "purchase_date":
        case "warranty_expires_at":
          if (typeof value === "string" && value.trim() !== "") out[key] = value
          break
        case "short_name":
          if (typeof value === "string" && value.trim() !== "") {
            // Cap at the form's 40-character limit (SHORT_NAME_MAX_LEN) so
            // an over-long AI guess pre-fills truncated instead of failing
            // validation on the Basics step. The prompt already steers the
            // model to ≤40; this is the defensive backstop. The cap counts
            // code points, as the server does, and never splits an emoji.
            out.short_name = capCodePoints(value.trim(), SHORT_NAME_MAX_LEN)
          }
          break
        case "brand":
          // Capped like short_name, at the form's limits.
          if (typeof value === "string" && value.trim() !== "") {
            out.brand = capCodePoints(value.trim(), BRAND_MAX_LEN)
          }
          break
        case "model":
          if (typeof value === "string" && value.trim() !== "") {
            out.model = capCodePoints(value.trim(), MODEL_MAX_LEN)
          }
          break
        case "seller":
          if (typeof value === "string" && value.trim() !== "") {
            out.seller = capCodePoints(value.trim().replace(/\s+/g, " "), SELLER_NAME_MAX)
          }
          break
        case "type":
          if (typeof value === "string" && itemTypes.has(value)) {
            out.type = value
          }
          break
        case "original_price":
          if (typeof value === "number" && Number.isFinite(value)) {
            // Schema stores numeric inputs as strings.
            out.original_price = String(value)
          }
          break
        case "original_price_currency":
          if (typeof value === "string") {
            const upper = value.trim().toUpperCase()
            if (currencySet.has(upper)) {
              out.original_price_currency = upper
            } else {
              // Captured so we can surface a one-line note in the
              // review banner before navigating to Basics — without
              // this the unknown ISO would silently disappear and the
              // user would wonder where their currency picker reset
              // to default.
              droppedCurrency = upper
            }
          }
          break
        case "urls":
          if (Array.isArray(value)) {
            const cleaned = value.filter((u) => typeof u === "string" && u.trim() !== "")
            if (cleaned.length > 0) out.urls = cleaned
          }
          break
        case "tags":
          if (Array.isArray(value)) {
            // Trim + drop empties + de-dupe case-insensitively so the form's
            // tag chips stay clean.
            const seen = new Set<string>()
            const cleaned: string[] = []
            for (const raw of value) {
              if (typeof raw !== "string") continue
              const tag = raw.trim()
              if (tag === "" || seen.has(tag.toLowerCase())) continue
              seen.add(tag.toLowerCase())
              cleaned.push(tag)
            }
            if (cleaned.length > 0) out.tags = cleaned
          }
          break
      }
    }
    // Hand the source files back so the dialog can attach them to the
    // created commodity (#1983 Part A). Snapshot the File objects BEFORE
    // clearPhotos() — revoking the object-URLs only invalidates the
    // preview blob: URLs, not the underlying File bytes, so the upload
    // path still reads them fine.
    const customGuesses = selectedItemCustom ?? result.customFields
    const custom: CustomFieldFormValues = {}
    for (const def of customFieldDefs ?? []) {
      const guess = customGuesses[def.id]
      if (guess && acceptedCustom.has(def.id)) custom[def.id] = toFormValue(guess.value)
    }
    if (Object.keys(custom).length > 0) out.custom_fields = custom
    const sourceFiles = scannedFiles
    // Pass-through if no checked fields produced a value — the
    // wizard still advances to Basics so the user isn't stuck.
    onAccept(
      out,
      {
        droppedCurrency,
      },
      sourceFiles,
      fileSuggestionsFor(result.files, scannedFiles)
    )
    // Side-effect: clear staged photos so a re-take starts clean
    // (also relevant for the implicit revocation cleanup).
    clearPhotos()
    setResult(null)
    setScannedFiles([])
    setEntered(NOTHING_ENTERED)
    setSelectedItemFields(null)
    setAcceptedFields(new Set())
    setSelectedItemCustom(null)
    setAcceptedCustom(new Set())
  }

  function retakePhotos() {
    clearPhotos()
    setResult(null)
    setScannedFiles([])
    setEntered(NOTHING_ENTERED)
    setSelectedItemFields(null)
    setAcceptedFields(new Set())
    setSelectedItemCustom(null)
    setAcceptedCustom(new Set())
    setServerError(null)
    setErrorCode(null)
  }

  function toggleCustom(id: string, next: boolean) {
    setAcceptedCustom((prev) => {
      const out = new Set(prev)
      if (next) out.add(id)
      else out.delete(id)
      return out
    })
  }

  function toggleField(key: ScanFieldName, next: boolean) {
    setAcceptedFields((prev) => {
      const out = new Set(prev)
      if (next) out.add(key)
      else out.delete(key)
      return out
    })
  }

  // A multi-product scan inserts a "choose" phase between scanning and
  // review; a single-product scan (or once an item is chosen) goes straight
  // to review, per the design.
  const needsChoice = !!result && result.items.length > 1 && selectedItemFields === null
  const phase: "offer" | "scanning" | "choose" | "review" | "error" = (() => {
    if (scan.isPending) return "scanning"
    if (serverError) return "error"
    if (needsChoice) return "choose"
    if (result) return "review"
    return "offer"
  })()

  return (
    <div
      className="flex flex-col gap-4 py-2"
      data-testid="commodity-form-ai-step"
      data-ai-phase={phase}
    >
      {phase === "scanning" ? (
        <ScanningPanel onCancel={cancelScan} />
      ) : phase === "choose" && result ? (
        <ChoosePanel items={result.items} onChoose={chooseItem} onSkip={onSkip} />
      ) : phase === "review" && result ? (
        <ReviewPanel
          fields={selectedItemFields ?? result.fields}
          warnings={result.warnings}
          acceptedFields={acceptedFields}
          onToggleField={toggleField}
          onAccept={applyAccepted}
          onRetake={retakePhotos}
          onSkip={onSkip}
          knownCurrencies={currencySet}
          attachCount={photos.length}
          fileSuggestionCount={fileSuggestionsFor(result.files, scannedFiles).length}
          entered={entered}
          customGuesses={selectedItemCustom ?? result.customFields}
          customFieldDefs={customFieldDefs ?? []}
          acceptedCustom={acceptedCustom}
          onToggleCustom={toggleCustom}
        />
      ) : (
        <OfferPanel
          photos={photos}
          stagingError={stagingError}
          onAdd={handleFiles}
          onRemove={removePhoto}
          onScan={runScan}
          onSkip={onSkip}
          serverError={serverError}
          errorCode={errorCode}
          onRetry={runScan}
          isRetrying={scan.isPending}
        />
      )}
    </div>
  )
}

// ---- Offer phase ----------------------------------------------------

interface OfferPanelProps {
  photos: StagedPhoto[]
  stagingError: string | null
  onAdd: (files: File[]) => void
  onRemove: (id: string) => void
  onScan: () => void
  onSkip: () => void
  serverError: ClassifiedServerError | null
  errorCode: string | null
  onRetry: () => void
  isRetrying: boolean
}

function OfferPanel({
  photos,
  stagingError,
  onAdd,
  onRemove,
  onScan,
  onSkip,
  serverError,
  errorCode,
  onRetry,
  isRetrying,
}: OfferPanelProps) {
  const { t } = useTranslation()
  const [dragActive, setDragActive] = useState(false)

  function pick() {
    document.getElementById("ai-photo-input")?.click()
  }

  // Override the banner title for the typed `commodity_scan.*` error
  // codes so the user sees the rate-limited / provider-disabled
  // headline instead of the generic "Something went wrong".
  const titleOverride = errorCodeTitle(errorCode, t)

  return (
    <>
      {serverError ? (
        <ServerErrorBanner
          error={serverError}
          onRetry={photos.length > 0 ? onRetry : undefined}
          isRetrying={isRetrying}
          testId="commodity-form-ai-error"
          titleOverride={titleOverride ?? undefined}
        />
      ) : null}

      <div className="grid grid-cols-2 gap-3">
        <div className="flex flex-col gap-2 rounded-xl border border-border bg-muted/20 p-3">
          <div className="flex size-8 items-center justify-center rounded-lg bg-primary/10">
            <Camera aria-hidden="true" className="size-4 text-primary" />
          </div>
          <p className="text-xs font-semibold">{t("commodities:form.step.ai.fullItem.title")}</p>
          <p className="text-[11px] leading-relaxed text-muted-foreground">
            {t("commodities:form.step.ai.fullItem.description")}
          </p>
        </div>
        <div className="flex flex-col gap-2 rounded-xl border border-border bg-muted/20 p-3">
          <div className="flex size-8 items-center justify-center rounded-lg bg-primary/10">
            <ScanText aria-hidden="true" className="size-4 text-primary" />
          </div>
          <p className="text-xs font-semibold">{t("commodities:form.step.ai.label.title")}</p>
          <p className="text-[11px] leading-relaxed text-muted-foreground">
            {t("commodities:form.step.ai.label.description")}
          </p>
        </div>
      </div>

      <div>
        {/* The empty dropzone is one button, named by the text it shows.
            Once files are staged it holds its own buttons (remove, add
            more), so it stops being a button itself: a button must not
            contain other controls. A click anywhere still opens the
            picker. */}
        <div
          role={photos.length > 0 ? undefined : "button"}
          tabIndex={photos.length > 0 ? undefined : 0}
          data-testid="commodity-form-ai-dropzone"
          className={cn(
            "flex flex-col items-center justify-center gap-2 rounded-xl border-2 border-dashed py-6 transition-colors cursor-pointer focus-visible:outline-none focus-visible:ring-[3px] focus-visible:ring-ring/50",
            dragActive || photos.length > 0
              ? "border-primary/40 bg-primary/5"
              : "border-border hover:border-primary/40 hover:bg-muted/30"
          )}
          onClick={pick}
          onKeyDown={(e) => {
            // Keys pressed on the staged files' own buttons bubble up here;
            // they belong to those buttons.
            if (e.target !== e.currentTarget) return
            if (e.key === "Enter" || e.key === " ") {
              e.preventDefault()
              pick()
            }
          }}
          onDragOver={(e) => {
            e.preventDefault()
            setDragActive(true)
          }}
          onDragLeave={() => setDragActive(false)}
          onDrop={(e) => {
            e.preventDefault()
            setDragActive(false)
            onAdd(Array.from(e.dataTransfer.files))
          }}
        >
          {photos.length > 0 ? (
            <div className="flex flex-wrap justify-center gap-2 px-3">
              {photos.map((p) => (
                <div key={p.id} className="group relative" data-testid="commodity-form-ai-thumb">
                  {isPdfFile(p.file) ? (
                    <div
                      className="flex size-14 flex-col items-center justify-center gap-0.5 rounded-lg border border-border bg-muted/40 px-1"
                      title={p.file.name}
                      data-testid="commodity-form-ai-thumb-pdf"
                    >
                      <FileText aria-hidden="true" className="size-5 text-muted-foreground" />
                      <span className="w-full truncate text-center text-[8px] leading-tight text-muted-foreground">
                        {p.file.name}
                      </span>
                    </div>
                  ) : (
                    <img
                      src={p.preview}
                      alt={p.file.name}
                      className="size-14 rounded-lg border border-border object-cover"
                    />
                  )}
                  <button
                    type="button"
                    aria-label={t("commodities:form.step.ai.offer.staged.remove")}
                    className="absolute -top-1.5 -right-1.5 flex size-4 items-center justify-center rounded-full border border-border bg-background text-muted-foreground shadow-sm hover:text-foreground"
                    onClick={(e) => {
                      e.stopPropagation()
                      onRemove(p.id)
                    }}
                  >
                    <X aria-hidden="true" className="size-2.5" />
                  </button>
                </div>
              ))}
              {photos.length < MAX_PHOTOS ? (
                <button
                  type="button"
                  aria-label={t("commodities:form.step.ai.dropzone.primary")}
                  className="flex size-14 items-center justify-center rounded-lg border-2 border-dashed border-border bg-muted/30 text-muted-foreground transition-colors hover:border-primary/40 hover:text-foreground"
                  onClick={(e) => {
                    e.stopPropagation()
                    pick()
                  }}
                >
                  <Plus aria-hidden="true" className="size-4" />
                </button>
              ) : null}
            </div>
          ) : (
            <>
              <div className="flex size-10 items-center justify-center rounded-xl bg-amber-500/10">
                <Sparkles aria-hidden="true" className="size-5 text-amber-500" />
              </div>
              <p className="text-sm text-muted-foreground">
                {dragActive
                  ? t("commodities:form.step.ai.offer.dropzone.activeHint")
                  : t("commodities:form.step.ai.dropzone.primary")}
              </p>
              <p className="text-xs text-muted-foreground">
                {t("commodities:form.step.ai.dropzone.hint")}
              </p>
            </>
          )}
        </div>
        {/* Opened by the dropzone and the add button, which are the controls
            people use; the input is kept out of the tab order and the
            accessibility tree. */}
        <input
          id="ai-photo-input"
          type="file"
          multiple
          accept="image/jpeg,image/jpg,image/png,image/webp,image/heic,image/heif,application/pdf,.pdf"
          className="sr-only"
          tabIndex={-1}
          aria-hidden="true"
          data-testid="commodity-form-ai-file-input"
          onChange={(e) => {
            const files = Array.from(e.target.files ?? [])
            e.target.value = ""
            onAdd(files)
          }}
        />
        {stagingError ? (
          <p
            className="mt-2 text-center text-xs text-destructive"
            data-testid="commodity-form-ai-staging-error"
            role="alert"
          >
            {stagingError}
          </p>
        ) : null}
      </div>

      {photos.length > 0 ? (
        <p className="text-center text-xs text-muted-foreground">
          {t("commodities:form.step.ai.offer.staged.title", { count: photos.length })}
        </p>
      ) : null}

      <div className="flex items-center justify-between gap-2">
        <Button
          type="button"
          variant="ghost"
          size="sm"
          onClick={onSkip}
          data-testid="commodity-form-ai-fill-manually"
        >
          {t("commodities:form.fillManually")}
        </Button>
        <Button
          type="button"
          onClick={onScan}
          disabled={photos.length === 0 || isRetrying}
          className="gap-1.5"
          data-testid="commodity-form-ai-scan"
        >
          <Sparkles aria-hidden="true" className="size-3.5" />
          {t("commodities:form.step.ai.scanPhotos")}
        </Button>
      </div>
    </>
  )
}

// ---- Scanning phase -------------------------------------------------

function ScanningPanel({ onCancel }: { onCancel: () => void }) {
  const { t } = useTranslation()
  return (
    <div
      className="flex flex-col items-center justify-center gap-4 py-10 text-center"
      data-testid="commodity-form-ai-scanning"
    >
      <div className="relative flex size-14 items-center justify-center rounded-2xl bg-amber-500/10">
        <Sparkles aria-hidden="true" className="size-7 animate-pulse text-amber-500" />
      </div>
      <div>
        <p className="text-sm font-medium">{t("commodities:form.step.ai.scanning.title")}</p>
        <p className="mt-1 text-xs text-muted-foreground">
          {t("commodities:form.step.ai.scanning.subtitle")}
        </p>
      </div>
      <div
        className="h-1.5 w-full max-w-48 overflow-hidden rounded-full bg-muted"
        role="progressbar"
        aria-label={t("commodities:form.step.ai.scanning.title")}
        data-testid="commodity-form-ai-scanning-bar"
      >
        {/* Indeterminate: a partial bar slides across the track (the scan
            duration is unknown), so the user sees work is ongoing rather
            than a static fill stuck partway. */}
        <div className="ai-scan-bar h-full w-2/5 rounded-full bg-amber-500" />
      </div>
      <Button
        type="button"
        variant="outline"
        size="sm"
        onClick={onCancel}
        data-testid="commodity-form-ai-cancel"
      >
        {t("commodities:form.step.ai.scanning.cancel")}
      </Button>
    </div>
  )
}

// ---- Choose phase (multi-item) --------------------------------------

interface ChoosePanelProps {
  items: ScanItem[]
  onChoose: (index: number) => void
  onSkip: () => void
}

// ChoosePanel lists every candidate product the scan found so the user
// picks which one to pre-fill (shown only when there's more than one — a
// single item goes straight to review).
function ChoosePanel({ items, onChoose, onSkip }: ChoosePanelProps) {
  const { t } = useTranslation()
  const itemTypes = useItemTypeLookup()
  const typeLabel = (slug: string) => itemTypes.get(slug)?.label ?? slug
  return (
    <div className="flex flex-col gap-3" data-testid="commodity-form-ai-choose">
      <div className="flex items-center gap-2 rounded-lg border border-primary/20 bg-primary/5 px-3 py-2.5">
        <Layers aria-hidden="true" className="size-4 shrink-0 text-primary" />
        <p className="text-sm font-medium">{t("commodities:form.step.ai.choose.title")}</p>
      </div>
      <p className="text-xs text-muted-foreground">
        {t("commodities:form.step.ai.choose.subtitle")}
      </p>
      <div className="flex flex-col gap-2">
        {items.map((item, i) => {
          const summary = chooseItemSummary(item, typeLabel)
          return (
            <button
              key={i}
              type="button"
              onClick={() => onChoose(i)}
              data-testid={`commodity-form-ai-choose-item-${i}`}
              className="flex flex-col items-start gap-0.5 rounded-lg border border-border bg-muted/20 px-3 py-2.5 text-left transition-colors hover:border-primary/40 hover:bg-primary/5 focus-visible:outline-none focus-visible:ring-[3px] focus-visible:ring-ring/50"
            >
              <p className="text-sm font-medium">
                {chooseItemTitle(item) ??
                  t("commodities:form.step.ai.choose.itemFallback", { index: i + 1 })}
              </p>
              {summary ? <p className="text-xs text-muted-foreground">{summary}</p> : null}
            </button>
          )
        })}
      </div>
      <div className="flex">
        <Button
          type="button"
          variant="ghost"
          size="sm"
          onClick={onSkip}
          data-testid="commodity-form-ai-fill-manually"
        >
          {t("commodities:form.fillManually")}
        </Button>
      </div>
    </div>
  )
}

// chooseItemTitle prefers the model's name, then short_name; null when
// neither is present (the caller renders a numbered fallback).
function chooseItemTitle(item: ScanItem): string | null {
  const name = item.fields.name?.value
  if (typeof name === "string" && name.trim() !== "") return name
  const short = item.fields.short_name?.value
  if (typeof short === "string" && short.trim() !== "") return short
  return null
}

// chooseItemSummary builds a one-line "type · price · serial" summary so
// the user can tell similar candidates apart. Empty when nothing useful.
function chooseItemSummary(item: ScanItem, typeLabel: (slug: string) => string): string {
  const parts: string[] = []
  const type = item.fields.type?.value
  if (typeof type === "string" && type.trim() !== "") parts.push(typeLabel(type))
  const price = item.fields.original_price?.value
  if (typeof price === "number" && Number.isFinite(price)) {
    const currency = item.fields.original_price_currency?.value
    parts.push(typeof currency === "string" && currency ? `${price} ${currency}` : String(price))
  }
  const serial = item.fields.serial_number?.value
  if (typeof serial === "string" && serial.trim() !== "") parts.push(serial)
  return parts.join(" · ")
}

// ---- Review phase ---------------------------------------------------

interface ReviewPanelProps {
  // Active item's fields (the chosen candidate, or the single primary).
  fields: ScanResultFields
  warnings: ScanWarning[]
  acceptedFields: Set<ScanFieldName>
  onToggleField: (key: ScanFieldName, next: boolean) => void
  onAccept: () => void
  onRetake: () => void
  onSkip: () => void
  knownCurrencies: Set<string>
  // Number of source files the user scanned. Drives the "these files will
  // be attached" reassurance (#1983 Part A); 0 hides it.
  attachCount: number
  // How many of those files the scan suggests a type or a title for (#1626).
  fileSuggestionCount: number
  // What the form held, entered by the user (#1626): such a row shows both
  // values.
  entered: ScanEnteredValues
  // Custom field values read (#2803), shown for the group's fields only.
  customGuesses: ScanCustomFieldGuesses
  customFieldDefs: readonly CustomField[]
  acceptedCustom: Set<string>
  onToggleCustom: (id: string, next: boolean) => void
}

function ReviewPanel({
  fields,
  warnings,
  acceptedFields,
  onToggleField,
  onAccept,
  onRetake,
  onSkip,
  knownCurrencies,
  attachCount,
  fileSuggestionCount,
  entered,
  customGuesses,
  customFieldDefs,
  acceptedCustom,
  onToggleCustom,
}: ReviewPanelProps) {
  const { t } = useTranslation()
  // Group warnings by field so each row can render its own inline
  // notes. Field-less warnings (the BE may emit `field: undefined`
  // for global issues) fall through to the top of the review block.
  const warningsByField = useMemo(() => {
    const map = new Map<string, ScanWarning[]>()
    const global: ScanWarning[] = []
    for (const w of warnings) {
      if (w.field) {
        const list = map.get(w.field) ?? []
        list.push(w)
        map.set(w.field, list)
      } else {
        global.push(w)
      }
    }
    return { map, global }
  }, [warnings])

  const fieldOrder: ScanFieldName[] = [
    "name",
    "short_name",
    "brand",
    "model",
    "type",
    "serial_number",
    "purchase_date",
    "seller",
    "warranty_expires_at",
    "original_price",
    "original_price_currency",
    "urls",
    "tags",
    "comments",
  ]

  return (
    <>
      <div
        className="flex items-center gap-2 rounded-lg border border-status-active/20 bg-status-active/10 px-3 py-2.5"
        data-testid="commodity-form-ai-review"
      >
        <CheckCircle2 aria-hidden="true" className="size-4 shrink-0 text-status-active" />
        <p className="text-sm font-medium text-status-active">
          {t("commodities:form.step.ai.review.title")}
        </p>
      </div>
      <p className="text-xs text-muted-foreground">
        {t("commodities:form.step.ai.review.subtitle")}
      </p>

      {attachCount > 0 ? (
        <p
          className="flex items-center gap-1.5 text-xs text-muted-foreground"
          data-testid="commodity-form-ai-attach-note"
        >
          <FileText aria-hidden="true" className="size-3.5 shrink-0 text-primary" />
          {t("commodities:form.step.ai.review.filesAttached", { count: attachCount })}
        </p>
      ) : null}

      {fileSuggestionCount > 0 ? (
        <p
          className="flex items-center gap-1.5 text-xs text-muted-foreground"
          data-testid="commodity-form-ai-file-suggestions-note"
        >
          <Sparkles aria-hidden="true" className="size-3.5 shrink-0 text-amber-500" />
          {t("commodities:form.step.ai.review.fileSuggestions", { count: fileSuggestionCount })}
        </p>
      ) : null}

      {warningsByField.global.length > 0 ? (
        <Alert>
          <AlertCircle aria-hidden="true" className="size-4" />
          <AlertDescription>
            {warningsByField.global.map((w, i) => (
              <p key={i} className="text-xs">
                {warningMessage(w, t)}
              </p>
            ))}
          </AlertDescription>
        </Alert>
      ) : null}

      <div className="flex flex-col gap-2">
        {fieldOrder.map((key) => {
          const guess = fields[key]
          if (!guess) return null
          const rowWarnings = warningsByField.map.get(key) ?? []
          const currencyUnknown =
            key === "original_price_currency" &&
            typeof guess.value === "string" &&
            !knownCurrencies.has(guess.value.toUpperCase())
          return (
            <ReviewRow
              key={key}
              fieldKey={key}
              guess={guess}
              yours={entered.fields[key]}
              mergesTags={key === "tags"}
              checked={acceptedFields.has(key)}
              onToggle={(next) => onToggleField(key, next)}
              warnings={rowWarnings}
              currencyUnknown={currencyUnknown}
            />
          )
        })}
        {customFieldDefs.map((def) => {
          const guess = customGuesses[def.id]
          if (!guess) return null
          const yours = entered.customFields[def.id]
          return (
            <ReviewRow
              key={def.id}
              fieldKey={`custom-${def.id}`}
              label={def.name}
              display={customFieldGuessText(def, guess.value, t)}
              yours={yours ? customFormText(def, yours, t) : undefined}
              guess={guess as ScanFieldGuess}
              checked={acceptedCustom.has(def.id)}
              onToggle={(next) => onToggleCustom(def.id, next)}
              warnings={[]}
              currencyUnknown={false}
            />
          )
        })}
      </div>

      <div className="flex flex-wrap items-center justify-end gap-2 pt-1">
        <Button
          type="button"
          variant="ghost"
          size="sm"
          onClick={onSkip}
          className="mr-auto"
          data-testid="commodity-form-ai-fill-manually"
        >
          {t("commodities:form.fillManually")}
        </Button>
        <Button
          type="button"
          variant="outline"
          size="sm"
          onClick={onRetake}
          data-testid="commodity-form-ai-retake"
        >
          {t("commodities:form.step.ai.review.retake")}
        </Button>
        <Button
          type="button"
          size="sm"
          onClick={onAccept}
          className="gap-1.5"
          data-testid="commodity-form-ai-use-values"
        >
          <CheckCircle2 aria-hidden="true" className="size-3.5" />
          {t("commodities:form.step.ai.review.useValues")}
        </Button>
      </div>
    </>
  )
}

interface ReviewRowProps {
  // A field of the form, or `custom-<id>` for a custom field, which then
  // passes its label and display text.
  fieldKey: ScanFieldName | `custom-${string}`
  label?: string
  display?: string
  // The value the form holds that the user entered (#1626). Set, the row
  // shows it as "Yours" above the scan's value.
  yours?: string
  // The tags row: the scan's tags join the form's instead of replacing them.
  mergesTags?: boolean
  guess: ScanFieldGuess
  checked: boolean
  onToggle: (next: boolean) => void
  warnings: ScanWarning[]
  currencyUnknown: boolean
}

function ReviewRow({
  fieldKey,
  label,
  display,
  yours,
  mergesTags = false,
  guess,
  checked,
  onToggle,
  warnings,
  currencyUnknown,
}: ReviewRowProps) {
  const { t } = useTranslation()
  const itemTypes = useItemTypeLookup()
  const confidence = guess.confidence
  const confidenceBand: "high" | "medium" | "low" =
    confidence >= 0.75 ? "high" : confidence >= 0.5 ? "medium" : "low"
  const isLow = confidenceBand === "low"
  const fieldLabel = label ?? t(`commodities:fields.${fieldLabelKey(fieldKey as ScanFieldName)}`)
  const scanned =
    display ??
    formatGuessValue(
      fieldKey as ScanFieldName,
      guess.value,
      (slug) => itemTypes.get(slug)?.label ?? slug
    )
  return (
    <div
      className="rounded-lg border border-border bg-muted/20 px-3 py-2.5"
      data-testid={`commodity-form-ai-row-${fieldKey}`}
      data-confidence={confidenceBand}
      data-entered={yours !== undefined ? "true" : undefined}
    >
      <label className="flex items-start gap-3">
        <Checkbox
          checked={checked}
          onCheckedChange={(next) => onToggle(next === true)}
          className="mt-0.5"
          data-testid={`commodity-form-ai-row-${fieldKey}-check`}
          aria-label={fieldLabel}
        />
        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-baseline justify-between gap-2">
            <p className="text-[10px] font-medium uppercase tracking-wide text-muted-foreground">
              {fieldLabel}
            </p>
            <Badge
              variant="secondary"
              className={cn(
                "text-[10px] font-medium",
                isLow ? "bg-destructive/10 text-destructive" : undefined
              )}
            >
              {t(`commodities:form.step.ai.review.confidence.${confidenceBand}`, {
                percent: Math.round(confidence * 100),
              })}
            </Badge>
          </div>
          {yours !== undefined ? (
            // The form already holds a value: both are shown, the user's
            // first, and the row starts unticked (#1626).
            <div className="mt-1 grid grid-cols-[auto_minmax(0,1fr)] items-baseline gap-x-2 gap-y-0.5">
              <span className="text-[11px] text-muted-foreground">
                {t("commodities:form.step.ai.review.yours")}
              </span>
              <span
                className="truncate text-sm"
                data-testid={`commodity-form-ai-row-${fieldKey}-yours`}
              >
                {yours}
              </span>
              <span className="text-[11px] text-muted-foreground">
                {t("commodities:form.step.ai.review.scanned")}
              </span>
              <span
                className="truncate text-sm font-medium"
                data-testid={`commodity-form-ai-row-${fieldKey}-value`}
              >
                {scanned}
              </span>
            </div>
          ) : (
            <p
              className="mt-1 truncate text-sm font-medium"
              data-testid={`commodity-form-ai-row-${fieldKey}-value`}
            >
              {scanned}
            </p>
          )}
          {mergesTags && yours !== undefined ? (
            <p className="mt-1 text-[11px] text-muted-foreground">
              {t("commodities:form.step.ai.review.tagsMerge")}
            </p>
          ) : null}
          {currencyUnknown ? (
            <p className="mt-1 text-[11px] text-muted-foreground">
              {t("commodities:form.step.ai.review.currencyInferred")}
            </p>
          ) : null}
          {warnings.length > 0 ? (
            <Alert className="mt-2 border-border bg-muted/30">
              <AlertCircle aria-hidden="true" className="size-4" />
              <AlertTitle className="text-xs font-semibold">
                {warningTitle(warnings[0].code, t)}
              </AlertTitle>
              <AlertDescription>
                {warnings.map((w, i) => (
                  <p key={i} className="text-[11px]">
                    {w.detail ?? w.code}
                  </p>
                ))}
              </AlertDescription>
            </Alert>
          ) : null}
        </div>
      </label>
    </div>
  )
}

// fieldLabelKey maps a scan-field name onto the existing
// `commodities:fields.*` translation tree. Keys differ in casing
// (`short_name` → `shortName`, `original_price_currency` →
// `originalPriceCurrencyHelp`-adjacent), so the label namespace gets
// its own lookup table.
function fieldLabelKey(field: ScanFieldName): string {
  switch (field) {
    case "name":
      return "name"
    case "short_name":
      return "shortName"
    case "brand":
      return "brand"
    case "model":
      return "model"
    case "seller":
      return "seller"
    case "type":
      return "type"
    case "serial_number":
      return "serialNumber"
    case "purchase_date":
      return "purchaseDate"
    case "original_price":
      return "originalPrice"
    case "original_price_currency":
      return "originalPriceHelp"
    case "urls":
      return "urls"
    case "warranty_expires_at":
      return "warrantyExpiresAt"
    case "comments":
      return "comments"
    case "tags":
      return "tags"
  }
}

function formatGuessValue(
  field: ScanFieldName,
  value: unknown,
  typeLabel: (slug: string) => string
): string {
  if (value === null || value === undefined) return "—"
  if (Array.isArray(value)) return value.join(", ")
  if (field === "type" && typeof value === "string") return typeLabel(value)
  if (field === "original_price_currency" && typeof value === "string") {
    const meta = currencyMeta(value)
    return `${meta.code} — ${meta.name}`
  }
  if (field === "original_price" && typeof value === "number") {
    // Locale-agnostic two-decimal render — the BE rounds to two
    // decimals already; we just want to avoid trailing-zero noise.
    return value.toLocaleString(undefined, {
      minimumFractionDigits: 0,
      maximumFractionDigits: 2,
    })
  }
  return String(value)
}

function warningTitle(code: string, t: (k: string) => string): string {
  switch (code) {
    case "low_confidence":
      return t("commodities:form.step.ai.review.warning.lowConfidence")
    case "unreadable_serial":
      return t("commodities:form.step.ai.review.warning.unreadableSerial")
    case "ambiguous_price":
      return t("commodities:form.step.ai.review.warning.ambiguousPrice")
    case "currency_inferred":
      return t("commodities:form.step.ai.review.warning.currencyInferred")
    case "multiple_items":
      return t("commodities:form.step.ai.review.warning.multipleItems")
    default:
      return code
  }
}

// warningMessage renders a global (field-less) warning. Known codes get a
// localized message; everything else falls back to the provider's English
// detail (or the bare code). `multiple_items` (#1983) is the one the user
// most needs to read — the document had several products and only the most
// prominent one was pre-filled.
function warningMessage(w: ScanWarning, t: (k: string) => string): string {
  if (w.code === "multiple_items") {
    return t("commodities:form.step.ai.review.warning.multipleItems")
  }
  return w.detail ?? w.code
}

function errorCodeTitle(code: string | null, t: (k: string) => string): string | null {
  switch (code) {
    case "commodity_scan.rate_limited":
      return t("commodities:form.step.ai.errors.rateLimited.title")
    case "commodity_scan.too_many_photos":
      return t("commodities:form.step.ai.errors.tooManyPhotos")
    case "commodity_scan.photo_too_large":
      return t("commodities:form.step.ai.errors.photoTooLarge")
    case "commodity_scan.unsupported_mime":
      return t("commodities:form.step.ai.errors.unsupportedMime")
    case "commodity_scan.provider_disabled":
      return t("commodities:form.step.ai.errors.providerDisabled.title")
    case "commodity_scan.provider_timeout":
      return t("commodities:form.step.ai.errors.providerTimeout.title")
    case "commodity_scan.provider_error":
      return t("commodities:form.step.ai.errors.providerError.title")
    default:
      return null
  }
}

// withoutWarranty drops the warranty date from every candidate of a scan.
function withoutWarranty(result: ScanResult): ScanResult {
  const drop = (fields: ScanResultFields): ScanResultFields => {
    const rest = { ...fields }
    delete rest.warranty_expires_at
    return rest
  }
  return {
    ...result,
    fields: drop(result.fields),
    items: result.items.map((item) => ({ ...item, fields: drop(item.fields) })),
  }
}

// sellerIntoComments moves the scanned seller into the comments, as a line of
// its own after any comment the scan read. The merged comment keeps the more
// confident of the two guesses, so a confident seller is not left unchecked
// behind a weak comment, or the other way round.
function sellerIntoComments(result: ScanResult, sellerLine: (name: string) => string): ScanResult {
  const fold = (fields: ScanResultFields): ScanResultFields => {
    const { seller, ...rest } = fields
    const name = seller?.value.trim() ?? ""
    if (!seller || !name) return rest
    const line = sellerLine(name)
    const comments = rest.comments
    const text = comments?.value.trim() ?? ""
    return {
      ...rest,
      comments:
        comments && text
          ? {
              value: `${text}\n${line}`,
              confidence: Math.max(comments.confidence, seller.confidence),
            }
          : { value: line, confidence: seller.confidence },
    }
  }
  return {
    ...result,
    fields: fold(result.fields),
    items: result.items.map((item) => ({ ...item, fields: fold(item.fields) })),
  }
}

// defaultAcceptedFor pre-checks every field the model is reasonably sure
// about (confidence ≥ 0.3 — below that it's essentially guessing). Used
// both for a single-item scan and after the user picks a candidate.
// customFormText shows a custom field value the form holds, in the form's
// shape (a select field's option id, "true"/"false", an amount and its
// currency).
function customFormText(
  def: CustomField,
  value: CustomFieldFormValue,
  t: (key: string) => string
): string {
  if (def.type === "select") {
    return def.options.find((o) => o.id === value.value)?.label ?? value.value
  }
  if (def.type === "boolean") {
    return value.value === "true" ? t("customFields:detail.yes") : t("customFields:detail.no")
  }
  return [value.value, value.currency].filter((part) => part !== "").join(" ")
}

// defaultAcceptedCustom pre-checks the custom field values read with the
// same confidence floor as the other fields, except for a field the form
// already holds a value the user entered for (#1626).
function defaultAcceptedCustom(
  guesses: ScanCustomFieldGuesses,
  entered: ScanEnteredValues
): Set<string> {
  return new Set(
    Object.entries(guesses)
      .filter(([id, g]) => g.confidence >= 0.3 && !(id in entered.customFields))
      .map(([id]) => id)
  )
}

function defaultAcceptedFor(
  fields: ScanResultFields,
  entered: ScanEnteredValues
): Set<ScanFieldName> {
  const defaults = new Set<ScanFieldName>()
  for (const key of Object.keys(fields) as ScanFieldName[]) {
    const guess = fields[key]
    if (guess && guess.confidence >= 0.3 && entered.fields[key] === undefined) defaults.add(key)
  }
  return defaults
}
