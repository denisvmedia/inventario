import { useEffect, useMemo, useRef, useState } from "react"
import { Link, useSearchParams } from "react-router-dom"
import { useTranslation } from "react-i18next"
import { ArrowLeft, Building2, LayoutGrid, MapPin, Package, Printer, Rows3 } from "lucide-react"

import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Button } from "@/components/ui/button"
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select"
import { Separator } from "@/components/ui/separator"
import { Skeleton } from "@/components/ui/skeleton"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { useAreas } from "@/features/areas/hooks"
import { brandedName } from "@/features/commodities/brand"
import { useAllCommodities, useCommodity } from "@/features/commodities/hooks"
import { useFiles } from "@/features/files/hooks"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useLocations } from "@/features/locations/hooks"
import { useSellers } from "@/features/sellers/hooks"
import { ItemReport } from "@/features/reports/components/ItemReport"
import { LocationReport } from "@/features/reports/components/LocationReport"
import type { PhotoSize } from "@/features/reports/components/PhotoSection"
import { formatDateTime } from "@/lib/intl"
import { cn } from "@/lib/utils"
import { withId } from "@/lib/with-id"

type ReportMode = "item" | "location"

function parseMode(raw: string | null): ReportMode {
  return raw === "item" ? "item" : "location"
}

function parsePhotoSize(raw: string | null): PhotoSize {
  return raw === "full" ? "full" : "thumb"
}

// InsuranceReportPage (#1370) — a print-capable report at
// `/g/:slug/reports/insurance`. Two modes (item / location) toggled in a
// toolbar, with a selector + thumb/full photo toggle + Print. Mounted
// inside the protected <Shell> like CommodityPrintPage; the toolbar is
// `print:hidden` so only the report sheet lands on paper. Selection is
// driven by the query string: `?mode=item&item=<id>` /
// `?mode=location&location=<id>`. Default mode is `location` with the
// first location preselected.
export function InsuranceReportPage() {
  const { t } = useTranslation()
  const { currentGroup } = useCurrentGroup()
  const enabled = !!currentGroup
  const slug = currentGroup?.slug
  const groupCurrency = currentGroup?.group_currency ?? "USD"
  const groupName = currentGroup?.name ?? ""

  const [searchParams, setSearchParams] = useSearchParams()
  const mode = parseMode(searchParams.get("mode"))
  const photoSize = parsePhotoSize(searchParams.get("photos"))
  const itemParam = searchParams.get("item") ?? ""
  const locationParam = searchParams.get("location") ?? ""

  const areas = useAreas({ enabled })
  const sellers = useSellers()
  const locations = useLocations({ enabled })
  // Both modes read the group's commodity list — item mode to populate the
  // selector, location mode to render and total the location's items. A
  // single query serves both: the options are identical, so the query key
  // is too, and `covers` is read once here rather than in the location
  // branch (Copilot review). `useAllCommodities` pages the list endpoint
  // (capped at per_page=100) so a location/group with >100 items still
  // renders a complete list + correct totals — a plain
  // `useCommodities({ perPage: 1000 })` would silently truncate at 100.
  const commoditiesQuery = useAllCommodities({ includeInactive: false }, { enabled })
  const allCommodities = useMemo(
    () => commoditiesQuery.data?.commodities ?? [],
    [commoditiesQuery.data]
  )
  const covers = commoditiesQuery.data?.covers ?? {}

  // Resolve the effective selection: fall back to the first option when
  // the URL carries no (or a stale) id. Drives both the Select value and
  // the report body.
  const locationList = useMemo(() => locations.data ?? [], [locations.data])
  const selectedLocationId = useMemo(() => {
    if (locationParam && locationList.some((l) => l.id === locationParam)) return locationParam
    return locationList[0]?.id ?? ""
  }, [locationParam, locationList])

  // Drafts and inactive items can be opened from their own pages. Keep
  // that subject selected even though the usual list excludes it.
  const selectedItemId = itemParam || allCommodities[0]?.id || ""
  const detail = useCommodity(selectedItemId || undefined, {
    enabled: enabled && mode === "item" && !!selectedItemId,
  })
  const imageFilesQuery = useFiles(
    {
      linkedEntityType: "commodity",
      linkedEntityId: selectedItemId,
      category: "images",
      type: "image",
      perPage: 100,
    },
    // A successful empty list is printable. A failed or paused request isn't.
    { enabled: enabled && mode === "item" && !!selectedItemId }
  )

  // Resolve "{Location} · {Area}" for any area id.
  const areaLabelFor = useMemo(() => {
    const areaById = new Map<string, { name: string; locationId?: string }>()
    for (const a of areas.data ?? []) {
      if (a.id) areaById.set(a.id, { name: a.name ?? "", locationId: a.location_id })
    }
    const locationById = new Map<string, string>()
    for (const l of locations.data ?? []) {
      if (l.id) locationById.set(l.id, l.name ?? "")
    }
    return (areaId?: string) => {
      if (!areaId) return ""
      const area = areaById.get(areaId)
      if (!area) return ""
      const locationName = area.locationId ? (locationById.get(area.locationId) ?? "") : ""
      return locationName ? `${locationName} · ${area.name}` : area.name
    }
  }, [areas.data, locations.data])

  // The name of the seller an item was bought from, "" for none, and null
  // when the sellers could not be loaded: the report then leaves the seller
  // empty with a note instead of claiming the item has none.
  const sellersFailed = sellers.isError
  const sellerNameFor = useMemo(() => {
    const nameById = new Map<string, string>()
    for (const s of sellers.data ?? []) nameById.set(s.id, s.name ?? "")
    return (sellerId?: string): string | null => {
      if (!sellerId) return ""
      const name = nameById.get(sellerId)
      if (name !== undefined) return name
      return sellersFailed ? null : ""
    }
  }, [sellers.data, sellersFailed])

  // Location mode: filter commodities to those whose area belongs to the
  // selected location.
  const locationAreaIds = useMemo(() => {
    const ids = new Set<string>()
    for (const a of areas.data ?? []) {
      if (a.location_id === selectedLocationId && a.id) ids.add(a.id)
    }
    return ids
  }, [areas.data, selectedLocationId])
  const locationCommodities = useMemo(
    () => allCommodities.filter((c) => c.area_id && locationAreaIds.has(c.area_id)),
    [allCommodities, locationAreaIds]
  )

  const selectedLocation = locationList.find((l) => l.id === selectedLocationId)
  const commodity = detail.data?.commodity.id === selectedItemId ? detail.data.commodity : undefined
  const itemList =
    commodity && !allCommodities.some((c) => c.id === selectedItemId)
      ? [commodity, ...allCommodities]
      : allCommodities

  // Pin an implicit first selection so a reload or Back cannot pick
  // another item if the list changes in the meantime.
  useEffect(() => {
    if (mode !== "item" || itemParam || !selectedItemId || commoditiesQuery.isPlaceholderData)
      return
    const params = new URLSearchParams(searchParams)
    params.set("item", selectedItemId)
    setSearchParams(params, { replace: true })
  }, [
    mode,
    itemParam,
    selectedItemId,
    commoditiesQuery.isPlaceholderData,
    searchParams,
    setSearchParams,
  ])

  // Document title — mirror CommodityPrintPage. Uses the active subject's
  // name once it resolves.
  const subjectName = mode === "item" ? (commodity?.name ?? "") : (selectedLocation?.name ?? "")
  useEffect(() => {
    if (typeof document === "undefined") return
    document.title = subjectName
      ? t("reports:insurance.documentTitle", { name: subjectName })
      : t("reports:insurance.title")
  }, [subjectName, t])

  const generatedDate = useMemo(() => formatDateTime(new Date(), { dateStyle: "long" }), [])

  const backHref = slug ? `/g/${encodeURIComponent(slug)}/reports` : "#"

  function setParams(next: {
    mode?: ReportMode
    item?: string
    location?: string
    photos?: PhotoSize
  }) {
    const params = new URLSearchParams(searchParams)
    if (next.mode !== undefined) params.set("mode", next.mode)
    if (next.item !== undefined) params.set("item", next.item)
    if (next.location !== undefined) params.set("location", next.location)
    if (next.photos !== undefined) {
      if (next.photos === "thumb") params.delete("photos")
      else params.set("photos", next.photos)
    }
    setSearchParams(params, { replace: next.photos !== undefined })
  }

  // Both modes depend on `areas` — item mode for the "{Location} · {Area}"
  // breadcrumb, location mode for filtering items by area + the per-location
  // totals. Location mode additionally depends on `locations` (the selector
  // + header). Gate on these so the report doesn't flash an empty state /
  // zero totals while `areas` is still resolving after commodities settle
  // (#1370 review). Photos (`useFiles`) stay ungated — see the query above.
  // The report prints each item's seller by name, so it waits for the
  // sellers when an item in it has one; otherwise that seller would print as
  // "—" (#2804). A failed sellers request does not fail the report: the
  // seller cells stay empty with a note (see sellerNameFor).
  const reportItems = mode === "item" ? (commodity ? [commodity] : []) : locationCommodities
  const needsSellers = reportItems.some((c) => !!c.seller_id)
  const isLoading =
    commoditiesQuery.isPlaceholderData ||
    (needsSellers && sellers.isLoading) ||
    (mode === "item"
      ? detail.isLoading || commoditiesQuery.isLoading || areas.isLoading
      : commoditiesQuery.isLoading || locations.isLoading || areas.isLoading)
  const isError =
    mode === "item"
      ? detail.isError || commoditiesQuery.isError || areas.isError
      : commoditiesQuery.isError || locations.isError || areas.isError

  const sheetRef = useRef<HTMLElement>(null)
  const photosReady = imageFilesQuery.isSuccess && !imageFilesQuery.isPlaceholderData
  const canPrint =
    !isLoading && !isError && (mode === "item" ? !!commodity && photosReady : !!selectedLocation)

  // Print media can switch a picture's source after the browser has
  // already taken its snapshot. Request the print variants first and
  // wait for them before opening the dialog. Cancel on a subject change.
  const [printSubject, setPrintSubject] = useState<URLSearchParams>()
  const preparing = printSubject === searchParams && canPrint
  if (printSubject && !preparing) setPrintSubject(undefined)
  useEffect(() => {
    if (!preparing || !sheetRef.current) return
    const sheet = sheetRef.current
    let canceled = false
    async function print() {
      // A failed size may switch to a smaller variant. Wait for that
      // fallback too, bounded by the original and three thumbnail sizes.
      for (let attempt = 0; attempt < 4; attempt++) {
        const images = Array.from(sheet.querySelectorAll("img"))
        const ready = await Promise.allSettled(images.map((img) => img.decode()))
        if (canceled) return
        if (ready.every((result) => result.status === "fulfilled")) break
        await new Promise((resolve) => requestAnimationFrame(resolve))
        if (canceled) return
      }
      window.print()
      setPrintSubject(undefined)
    }
    void print()
    return () => {
      canceled = true
    }
  }, [preparing])

  return (
    <>
      <RouteTitle title={t("reports:insurance.title")} />
      <style>{`
        @media print {
          .print-hide { display: none !important; }
          body { background: white !important; }
          .print-sheet { box-shadow: none !important; border: 0 !important; border-radius: 0 !important; }
          .print-section { break-inside: avoid; }
        }
      `}</style>
      <div className="min-h-svh bg-muted py-8" data-testid="page-insurance-report">
        <div className="mx-auto flex w-full max-w-3xl flex-col gap-6">
          {/* Toolbar — hidden on paper. */}
          <div
            className="print-hide flex flex-wrap items-center gap-2 print:hidden"
            data-testid="insurance-report-toolbar"
          >
            <Button asChild variant="ghost" size="sm" className="gap-1">
              <Link to={backHref}>
                <ArrowLeft className="size-4" aria-hidden="true" />
                {t("reports:insurance.back")}
              </Link>
            </Button>

            <Separator orientation="vertical" className="h-4" />

            {/* Mode toggle (segmented buttons — the app has no ToggleGroup
                primitive; see design-deviations). */}
            <div
              role="tablist"
              aria-label={t("reports:insurance.title")}
              className="flex items-center gap-1 rounded-lg bg-background p-1"
              data-testid="insurance-report-mode"
            >
              <ModeButton
                active={mode === "item"}
                onClick={() => setParams({ mode: "item" })}
                icon={Package}
                label={t("reports:insurance.modes.item")}
                testId="insurance-report-mode-item"
              />
              <ModeButton
                active={mode === "location"}
                onClick={() => setParams({ mode: "location" })}
                icon={MapPin}
                label={t("reports:insurance.modes.location")}
                testId="insurance-report-mode-location"
              />
            </div>

            {/* Selector */}
            {mode === "item" ? (
              <Select value={selectedItemId} onValueChange={(v) => setParams({ item: v })}>
                <SelectTrigger
                  size="sm"
                  className="w-52"
                  aria-label={t("reports:insurance.modes.item")}
                  data-testid="insurance-report-item-select"
                >
                  <SelectValue placeholder={t("reports:insurance.selectItem")} />
                </SelectTrigger>
                <SelectContent>
                  {withId(itemList).map((c) => (
                    <SelectItem key={c.id} value={c.id}>
                      {brandedName(c)}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            ) : (
              <Select
                value={selectedLocationId || undefined}
                onValueChange={(v) => setParams({ location: v })}
              >
                <SelectTrigger
                  size="sm"
                  className="w-52"
                  aria-label={t("reports:insurance.modes.location")}
                  data-testid="insurance-report-location-select"
                >
                  <SelectValue placeholder={t("reports:insurance.selectLocation")} />
                </SelectTrigger>
                <SelectContent>
                  {withId(locationList).map((l) => (
                    <SelectItem key={l.id} value={l.id}>
                      {l.icon ? `${l.icon} ` : ""}
                      {l.name}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            )}

            {/* Photo size toggle + Print */}
            <div className="ml-auto flex items-center gap-2">
              <span className="hidden text-xs text-muted-foreground sm:block">
                {t("reports:insurance.photos.label")}
              </span>
              <div
                role="group"
                aria-label={t("reports:insurance.photos.label")}
                className="flex items-center gap-1 rounded-lg bg-background p-1"
                data-testid="insurance-report-photo-size"
              >
                <ModeButton
                  kind="toggle"
                  active={photoSize === "thumb"}
                  onClick={() => setParams({ photos: "thumb" })}
                  icon={LayoutGrid}
                  label={t("reports:insurance.photos.thumbnails")}
                  testId="insurance-report-photo-thumb"
                  hideLabelOnMobile
                />
                <ModeButton
                  kind="toggle"
                  active={photoSize === "full"}
                  onClick={() => setParams({ photos: "full" })}
                  icon={Rows3}
                  label={t("reports:insurance.photos.full")}
                  testId="insurance-report-photo-full"
                  hideLabelOnMobile
                />
              </div>

              <Separator orientation="vertical" className="h-4" />

              <Button
                type="button"
                size="sm"
                className="gap-1.5"
                disabled={!canPrint || preparing}
                aria-busy={preparing}
                onClick={() => setPrintSubject(searchParams)}
                data-testid="insurance-report-print"
              >
                <Printer className="size-4" aria-hidden="true" />
                {/* Below sm only the icon shows; the label stays as the name
                    (#3292). */}
                <span className="sr-only sm:not-sr-only">{t("reports:insurance.print")}</span>
              </Button>
            </div>
          </div>

          {/* Report sheet */}
          <article
            ref={sheetRef}
            className="print-sheet overflow-hidden rounded-2xl border border-border bg-card shadow-sm print:rounded-none print:border-0 print:shadow-none"
            data-testid="insurance-report-sheet"
          >
            {/* Half the padding below sm, so a phone keeps room for the
                header and the amounts (#3293). Paper is wider than sm. */}
            <div className="px-5 py-6 sm:px-10 sm:py-8">
              {isError ? (
                <Alert variant="destructive" data-testid="insurance-report-error">
                  <AlertTitle>{t("commodities:detail.errorTitle")}</AlertTitle>
                  <AlertDescription>{t("commodities:detail.errorDescription")}</AlertDescription>
                </Alert>
              ) : mode === "item" && commodity && imageFilesQuery.isError ? (
                <Alert variant="destructive" data-testid="insurance-report-photos-error">
                  <AlertTitle>{t("files:entityPanel.errorTitle")}</AlertTitle>
                  <AlertDescription>
                    <Button
                      type="button"
                      size="sm"
                      variant="outline"
                      disabled={imageFilesQuery.isFetching}
                      onClick={() => void imageFilesQuery.refetch()}
                    >
                      {t("common:serverError.retry")}
                    </Button>
                  </AlertDescription>
                </Alert>
              ) : isLoading || (mode === "item" && commodity && !photosReady) ? (
                <div data-testid="insurance-report-loading">
                  <Skeleton className="h-8 w-64 max-w-full" />
                  <Skeleton className="mt-3 h-4 w-40" />
                  <div className="mt-6 grid grid-cols-2 gap-4">
                    {Array.from({ length: 2 }).map((_, i) => (
                      <Skeleton key={i} className="h-24 rounded-xl" />
                    ))}
                  </div>
                </div>
              ) : mode === "item" ? (
                commodity ? (
                  <ItemReport
                    commodity={commodity}
                    imageFiles={imageFilesQuery.data?.files ?? []}
                    imageSize={photoSize}
                    forPrint={preparing}
                    areaLabel={areaLabelFor(commodity.area_id)}
                    sellerName={sellerNameFor(commodity.seller_id)}
                    groupCurrency={groupCurrency}
                    purchaseCurrency={commodity.original_price_currency ?? groupCurrency}
                    generatedDate={generatedDate}
                    linkedItems={detail.data?.linkedItems}
                  />
                ) : (
                  <EmptyState message={t("reports:insurance.empty.noItem")} />
                )
              ) : selectedLocation ? (
                <LocationReport
                  locationName={selectedLocation.name ?? ""}
                  locationIcon={selectedLocation.icon}
                  groupName={groupName}
                  commodities={locationCommodities}
                  covers={covers}
                  areaLabelFor={areaLabelFor}
                  sellerNameFor={sellerNameFor}
                  imageSize={photoSize}
                  forPrint={preparing}
                  groupCurrency={groupCurrency}
                  generatedDate={generatedDate}
                />
              ) : (
                <EmptyState message={t("reports:insurance.empty.noLocation")} />
              )}

              {/* Footer */}
              <Separator className="mb-6 mt-10" />
              <div
                className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2 pb-2 text-xs text-muted-foreground sm:flex-nowrap"
                data-testid="insurance-report-footer"
              >
                <div className="flex min-w-0 items-center gap-2">
                  <Building2 className="size-3.5 shrink-0" aria-hidden="true" />
                  <span>{t("reports:insurance.footer", { group: groupName })}</span>
                </div>
                <span className="shrink-0">
                  {t("reports:insurance.footerGenerated", { date: generatedDate })}
                </span>
              </div>
            </div>
          </article>
        </div>
      </div>
    </>
  )
}

interface ModeButtonProps {
  // "tab" inside the mode tablist; "toggle" for a pressed/unpressed button
  // in a plain group, which has no tablist to belong to.
  kind?: "tab" | "toggle"
  active: boolean
  onClick: () => void
  icon: typeof Package
  label: string
  testId: string
  hideLabelOnMobile?: boolean
}

function ModeButton({
  kind = "tab",
  active,
  onClick,
  icon: Icon,
  label,
  testId,
  hideLabelOnMobile,
}: ModeButtonProps) {
  return (
    <button
      type="button"
      role={kind === "tab" ? "tab" : undefined}
      aria-selected={kind === "tab" ? active : undefined}
      aria-pressed={kind === "toggle" ? active : undefined}
      onClick={onClick}
      className={cn(
        "flex items-center gap-1.5 rounded-md px-2.5 py-1 text-xs font-medium transition-all",
        "focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring",
        active
          ? "bg-muted text-foreground shadow-sm"
          : "text-muted-foreground hover:text-foreground"
      )}
      data-testid={testId}
      data-state={active ? "active" : "inactive"}
    >
      <Icon className="size-3.5" aria-hidden="true" />
      {/* Below sm only the icon shows; the label stays as the name. */}
      <span className={hideLabelOnMobile ? "sr-only sm:not-sr-only" : undefined}>{label}</span>
    </button>
  )
}

function EmptyState({ message }: { message: string }) {
  return (
    <div
      className="rounded-xl border border-dashed border-border p-10 text-center"
      data-testid="insurance-report-empty"
    >
      <Package className="mx-auto mb-3 size-10 text-muted-foreground/30" aria-hidden="true" />
      <p className="text-sm text-muted-foreground">{message}</p>
    </div>
  )
}
