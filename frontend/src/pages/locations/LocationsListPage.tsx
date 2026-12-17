import { useEffect, useMemo, useState } from "react"
import { Link, useMatch, useNavigate, useSearchParams } from "react-router-dom"
import { useTranslation } from "react-i18next"
import {
  ChevronRight,
  Layers,
  MapPin,
  MoreHorizontal,
  Package,
  Plus,
  Search,
  Trash2,
} from "lucide-react"

import { GuidedEmpty } from "@/components/common/GuidedEmpty"
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Button } from "@/components/ui/button"
import { Card, CardHeader } from "@/components/ui/card"
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu"
import { Input } from "@/components/ui/input"
import { Page, PageHeader } from "@/components/ui/page"
import { Skeleton } from "@/components/ui/skeleton"
import { LocationFormDialog } from "@/components/locations/LocationFormDialog"
import { AreaFormDialog } from "@/components/locations/AreaFormDialog"
import { DeleteWithItemsDialog } from "@/components/locations/DeleteWithItemsDialog"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { useAreas, useCreateArea } from "@/features/areas/hooks"
import {
  useCommodities,
  useContainerItemCounter,
  type ContainerItemCount,
} from "@/features/commodities/hooks"
import { useCreateLocation, useDeleteLocation, useLocations } from "@/features/locations/hooks"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useGroupPermissions } from "@/features/group/roles"
import { matchesEveryTerm, splitSearchTerms } from "@/features/search/terms"
import { useAppToast } from "@/hooks/useAppToast"
import { toastMutationError } from "@/lib/mutation-error-toast"
import { useConfirm } from "@/hooks/useConfirm"
import { cn } from "@/lib/utils"
import type { DeleteStrategy } from "@/features/areas/api"
import type { Location } from "@/features/locations/api"

interface LocationsListPageProps {
  // When mounted at /locations/new the dialog opens on first paint.
  initialMode?: "create"
}

// Cap the single page-level commodities fetch used to derive per-location
// item-count chips. 100 is the BE's max per_page (parsePagination caps at
// 100 and silently falls back to 50 above that), so this is the largest
// single-page sample the API actually honors; partial counts past it are
// surfaced as "{N}+" so the chip stays useful instead of silently
// undercounting.
const ITEM_COUNT_FETCH_CAP = 100

// How long typing in the search box pauses before the query goes into the
// URL; the list itself filters on every keystroke.
const SEARCH_DEBOUNCE_MS = 250

// /locations — list of every location in the active group. Each card is
// a click-through tile (MapPin avatar + name + address + areas/items
// stat chips + chevron) routed to the location detail. Per
// `design-mocks/src/views/LocationPickerView.tsx` Level 1; the previous
// inline area list was dropped because the mock surfaces areas only on
// the detail page. Add buttons open the matching dialog
// (`LocationFormDialog` / `AreaFormDialog`); /locations/new mounts this
// same page with `initialMode="create"` so a deep link can open the
// create modal on top of the list.
export function LocationsListPage({ initialMode }: LocationsListPageProps = {}) {
  const { t } = useTranslation()
  const navigate = useNavigate()
  const { currentGroup } = useCurrentGroup()
  const enabled = !!currentGroup
  const slug = currentGroup?.slug

  const locations = useLocations({ enabled })
  const areas = useAreas({ enabled })
  // Active-only, page-level fetch used purely for per-area count
  // aggregation behind the stat chips. Capped at ITEM_COUNT_FETCH_CAP —
  // a partial sample on bigger groups is still useful (chip becomes
  // "{N}+") and the cap avoids paying full inventory-scan cost on a
  // route that historically didn't read commodities at all.
  const itemsForCounts = useCommodities(
    { perPage: ITEM_COUNT_FETCH_CAP, includeInactive: false },
    { enabled }
  )
  // Locations and areas take writes from admins and owners only; other
  // members get the page without the actions the server would refuse.
  const { canManageLocations } = useGroupPermissions()
  const createLocation = useCreateLocation()
  const deleteLocation = useDeleteLocation()
  const countItems = useContainerItemCounter()
  const createArea = useCreateArea()

  const toast = useAppToast()
  const confirm = useConfirm()

  // Search filters locations + their areas client-side. The list is
  // typically small (single-digit) so paging / server-side search
  // would be over-engineered. The query lives in `?q=`, which the search
  // page's and the palette's links to the list carry.
  //
  // The input keeps its own state: the router applies URL changes in a
  // transition, and a text input controlled by a lagging value loses
  // keystrokes. A new `q` from a link or from back/forward replaces what
  // is typed; the URL catching up with the input leaves it alone, so a
  // trailing space being typed survives.
  const [searchParams, setSearchParams] = useSearchParams()
  const urlQuery = searchParams.get("q") ?? ""
  const [query, setQuery] = useState(urlQuery)
  const [seenUrlQuery, setSeenUrlQuery] = useState(urlQuery)
  if (urlQuery !== seenUrlQuery) {
    setSeenUrlQuery(urlQuery)
    if (urlQuery !== query.trim()) setQuery(urlQuery)
  }

  // Write the typed query into the URL once typing pauses, so a reload,
  // a shared link or back/forward keeps the filter.
  useEffect(() => {
    const trimmed = query.trim()
    if (trimmed === urlQuery) return
    const timer = window.setTimeout(() => {
      setSearchParams(
        (prev) => {
          const next = new URLSearchParams(prev)
          if (trimmed) {
            next.set("q", trimmed)
          } else {
            next.delete("q")
          }
          return next
        },
        { replace: true }
      )
    }, SEARCH_DEBOUNCE_MS)
    return () => window.clearTimeout(timer)
  }, [query, urlQuery, setSearchParams])

  // Target for the non-empty cascade/unlink delete dialog (#2137); null
  // when closed.
  type DeleteTarget = {
    id: string
    name: string
    itemCount: number
    inactiveCount: number
    areaCount: number
  }
  const [deleteTarget, setDeleteTarget] = useState<DeleteTarget | null>(null)

  // Dialog state. We track both kinds in one state slot so the page
  // never tries to mount two modals at once.
  type DialogState =
    { kind: "none" } | { kind: "create-location" } | { kind: "create-area"; locationId?: string }
  const [dialog, setDialog] = useState<DialogState>(() =>
    initialMode === "create" ? { kind: "create-location" } : { kind: "none" }
  )

  // Deep link: /locations/new auto-opens the create dialog. Closing
  // the dialog navigates back to /locations so the URL doesn't keep
  // re-opening the dialog on a re-render.
  const newMatch = useMatch({ path: "/g/:groupSlug/locations/new", end: true })
  useEffect(() => {
    if (newMatch && dialog.kind === "none") {
      // Deep-link sync from URL → local dialog state. The cascading
      // render is intentional and bounded (one extra render per nav).
      // eslint-disable-next-line react-hooks/set-state-in-effect
      setDialog({ kind: "create-location" })
    }
  }, [newMatch, dialog.kind])

  function closeDialog() {
    setDialog({ kind: "none" })
    if (newMatch && slug) {
      navigate(`/g/${encodeURIComponent(slug)}/locations`, { replace: true })
    }
  }

  // Per-area item counts derived once from the page-level commodities
  // fetch. The map is empty while loading or on error; LocationCard
  // handles both branches by rendering "—" instead of the count digit.
  const areaItemCounts = useMemo(() => {
    const map = new Map<string, number>()
    for (const c of itemsForCounts.data?.commodities ?? []) {
      if (c.area_id) map.set(c.area_id, (map.get(c.area_id) ?? 0) + 1)
    }
    return map
  }, [itemsForCounts.data])
  // Network/API failure → counts are unknown, not zero. Funnel `isError`
  // into the same "loading" branch the chip already renders as "—" so
  // the UI doesn't claim an exact 0 when the request bombed out. Match
  // by truncation only when the data actually exists.
  const itemsCountIsUnknown = itemsForCounts.isLoading || itemsForCounts.isError
  const itemsCountTruncated =
    !!itemsForCounts.data &&
    (itemsForCounts.data.total ?? 0) > (itemsForCounts.data.commodities.length ?? 0)

  const filteredLocations = useMemo(() => {
    const list = locations.data ?? []
    const terms = splitSearchTerms(query)
    if (terms.length === 0) return list
    const areaList = areas.data ?? []
    // Every term has to be found in the location's name or address, as
    // the search page matches locations, or in the name of one of its
    // areas — which keeps search useful when the user remembers the room
    // name but not the building it's in.
    return list.filter((l) =>
      matchesEveryTerm(terms, [
        l.name,
        l.address,
        ...areaList.filter((a) => a.location_id === l.id).map((a) => a.name),
      ])
    )
  }, [locations.data, areas.data, query])

  async function handleCreateLocation(values: {
    name: string
    address: string
    icon: string
    description: string
  }) {
    await createLocation.mutateAsync({
      name: values.name,
      address: values.address,
      icon: values.icon,
      description: values.description,
    })
    toast.success(t("locations:toast.locationCreated"))
  }

  async function handleCreateArea(values: { name: string; location_id: string; icon: string }) {
    await createArea.mutateAsync(values)
    toast.success(t("locations:toast.areaCreated"))
  }

  async function runDeleteLocation(id: string, strategy?: DeleteStrategy) {
    try {
      await deleteLocation.mutateAsync({ id, strategy })
      toast.success(t("locations:toast.locationDeleted"))
    } catch (err) {
      toastMutationError(err, t("locations:toast.locationDeleteError"))
    }
  }

  async function handleDeleteLocation(loc: Location) {
    if (!loc.id) return
    const locAreas = (areas.data ?? []).filter((a) => a.location_id === loc.id)
    const areaCount = locAreas.length
    // The choice dialog is for a location whose areas hold items, and it
    // states how many the delete would take with it, so the number has to
    // be the server's: the stat chips read one capped page of active items,
    // which undercounts a location whose items live past the cap or are
    // inactive (#2140, #3356). A location without areas holds no items. If
    // the lookup fails, the sample stands in; it can only undercount, and
    // the plain path below keeps any item it missed.
    let items: ContainerItemCount = { total: 0, inactive: 0 }
    if (areaCount > 0) {
      try {
        items = await countItems({ locationId: loc.id })
      } catch {
        const sampled = locAreas.reduce(
          (sum, a) => sum + (a.id ? (areaItemCounts.get(a.id) ?? 0) : 0),
          0
        )
        items = { total: sampled, inactive: 0 }
      }
    }
    if (items.total > 0) {
      setDeleteTarget({
        id: loc.id,
        name: loc.name ?? "",
        itemCount: items.total,
        inactiveCount: items.inactive,
        areaCount,
      })
      return
    }
    const ok = await confirm({
      title: t("locations:delete.locationTitle", { name: loc.name ?? "" }),
      description:
        areaCount > 0
          ? t("locations:delete.locationWithAreasDescription", { count: areaCount })
          : t("locations:delete.locationDescription"),
      confirmLabel: t("common:actions.delete"),
      destructive: true,
    })
    if (!ok) return
    // The server deletes a location with areas only with a strategy. Unlink
    // removes the empty areas and keeps any item filed in the meantime.
    await runDeleteLocation(loc.id, areaCount > 0 ? "unlink" : undefined)
  }

  function handleDeleteResolve(strategy: DeleteStrategy | null) {
    const target = deleteTarget
    setDeleteTarget(null)
    if (target && strategy) void runDeleteLocation(target.id, strategy)
  }

  const isLoading = locations.isLoading || areas.isLoading
  const isError = locations.isError || areas.isError
  const isEmpty =
    !!slug &&
    locations.isSuccess &&
    !locations.isPlaceholderData &&
    !isLoading &&
    !isError &&
    locations.data.length === 0

  const createButton = canManageLocations ? (
    <Button
      type="button"
      onClick={() => setDialog({ kind: "create-location" })}
      data-testid="locations-add-button"
      className="gap-2"
    >
      <Plus className="size-4" aria-hidden="true" />
      {t("locations:list.addLocation")}
    </Button>
  ) : undefined
  return (
    <>
      <RouteTitle title={t("locations:list.documentTitle")} />
      <Page width="wide" className="max-sm:px-0" data-testid="page-locations">
        <PageHeader
          title={t("locations:list.heading")}
          subtitle={t("locations:list.subtitle")}
          subtitleClassName="leading-7"
          actions={isEmpty ? undefined : createButton}
        />

        {!isEmpty && !isError ? (
          <div className="relative">
            <Search
              className="absolute left-3 top-1/2 -translate-y-1/2 size-4 text-muted-foreground"
              aria-hidden="true"
            />
            <Input
              type="search"
              placeholder={t("locations:list.searchPlaceholder")}
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              className="pl-9"
              data-testid="locations-search"
            />
          </div>
        ) : null}

        {isError ? (
          <Alert variant="destructive" data-testid="locations-error">
            <AlertTitle>{t("locations:list.errorTitle")}</AlertTitle>
            <AlertDescription>{t("locations:list.errorDescription")}</AlertDescription>
          </Alert>
        ) : isLoading ? (
          <div className="space-y-3" data-testid="locations-loading">
            {Array.from({ length: 2 }).map((_, i) => (
              <Card key={i}>
                <CardHeader>
                  <Skeleton className="h-5 w-40" />
                  <Skeleton className="h-3 w-64" />
                </CardHeader>
              </Card>
            ))}
          </div>
        ) : isEmpty ? (
          <GuidedEmpty
            testId="locations-empty"
            icon={MapPin}
            title={t("locations:list.emptyTitle")}
            description={
              canManageLocations
                ? t("locations:list.emptyDescription")
                : t("locations:list.firstViewer")
            }
          >
            {createButton ?? (
              <Button size="sm" asChild>
                <Link to={`/g/${encodeURIComponent(slug ?? "")}/commodities`}>
                  {t("common:tracking.openItems")}
                </Link>
              </Button>
            )}
          </GuidedEmpty>
        ) : (
          <ul className="space-y-3">
            {filteredLocations.map((loc) => {
              const locAreas = (areas.data ?? []).filter((a) => a.location_id === loc.id)
              const itemCount = locAreas.reduce(
                (sum, a) => sum + (a.id ? (areaItemCounts.get(a.id) ?? 0) : 0),
                0
              )
              return (
                <li key={loc.id}>
                  <LocationCard
                    location={loc}
                    areaCount={locAreas.length}
                    itemCount={itemCount}
                    itemCountLoading={itemsCountIsUnknown}
                    itemCountTruncated={itemsCountTruncated}
                    onAddArea={
                      canManageLocations
                        ? () => setDialog({ kind: "create-area", locationId: loc.id })
                        : undefined
                    }
                    onDeleteLocation={
                      canManageLocations ? () => handleDeleteLocation(loc) : undefined
                    }
                  />
                </li>
              )
            })}
            {filteredLocations.length === 0 ? (
              <li className="text-sm text-muted-foreground" data-testid="locations-search-empty">
                {t("locations:list.searchEmpty")}{" "}
                <Button type="button" size="sm" variant="outline" onClick={() => setQuery("")}>
                  {t("common:tracking.showAll")}
                </Button>
              </li>
            ) : null}
          </ul>
        )}
      </Page>

      <LocationFormDialog
        open={canManageLocations && dialog.kind === "create-location"}
        onOpenChange={(open) => (open ? null : closeDialog())}
        onSubmit={handleCreateLocation}
        isPending={createLocation.isPending}
      />
      <AreaFormDialog
        open={canManageLocations && dialog.kind === "create-area"}
        onOpenChange={(open) => (open ? null : setDialog({ kind: "none" }))}
        locations={locations.data ?? []}
        defaultLocationId={dialog.kind === "create-area" ? dialog.locationId : undefined}
        onSubmit={handleCreateArea}
        isPending={createArea.isPending}
      />

      <DeleteWithItemsDialog
        open={canManageLocations && deleteTarget !== null}
        kind="location"
        name={deleteTarget?.name ?? ""}
        itemCount={deleteTarget?.itemCount ?? 0}
        inactiveCount={deleteTarget?.inactiveCount ?? 0}
        areaCount={deleteTarget?.areaCount ?? 0}
        isPending={deleteLocation.isPending}
        onResolve={handleDeleteResolve}
      />
    </>
  )
}

interface LocationCardProps {
  location: Location
  areaCount: number
  itemCount: number
  itemCountLoading: boolean
  itemCountTruncated: boolean
  // Left out for a member who may not change locations; the card then has
  // no actions menu.
  onAddArea?: () => void
  onDeleteLocation?: () => void
}

// LocationCard renders one location as a click-through tile per the
// Level 1 mock (`design-mocks/src/views/LocationPickerView.tsx`
// L546-L600). The icon avatar shows `location.icon` (emoji) when set,
// otherwise falls back to the generic MapPin glyph. The subtitle
// prefers `location.description` (the mock's muted one-liner) and
// falls back to `location.address` for rows created before the
// description field existed.
function LocationCard({
  location,
  areaCount,
  itemCount,
  itemCountLoading,
  itemCountTruncated,
  onAddArea,
  onDeleteLocation,
}: LocationCardProps) {
  const { t } = useTranslation()
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug
  const detailHref =
    slug && location.id
      ? `/g/${encodeURIComponent(slug)}/locations/${encodeURIComponent(location.id)}`
      : "#"
  // Tile is link-only when the slug + id route exists; otherwise render
  // as a plain card to keep the page usable while the GroupContext
  // resolves (the hooks gate on !!currentGroup, so this is rare but
  // possible during first paint).
  const interactive = detailHref !== "#"
  // Truncation states: we sampled a capped page of commodities, so any
  // location whose items happen to live past the cap can sample to 0
  // even when the real count is non-zero. Surface that ambiguity
  // explicitly instead of rendering "0" (which would imply emptiness).
  // - loading                              → "—"
  // - truncated AND ≥1 in the sample       → "{n}+" (at-least)
  // - truncated AND 0 in the sample        → "—" (true count unknown)
  // - not truncated                        → exact count
  const itemCountLabel = itemCountLoading
    ? "—"
    : itemCountTruncated
      ? itemCount >= 1
        ? `${itemCount}+`
        : "—"
      : String(itemCount)
  return (
    <div
      className={cn(
        "group relative flex items-center gap-4 rounded-2xl border border-border bg-card p-5 transition-all",
        interactive && "hover:-translate-y-0.5 hover:border-primary/20 hover:shadow-sm"
      )}
      data-testid="location-card"
      data-location-id={location.id}
    >
      {interactive ? (
        // Card-wide click target. Positioned-absolute fill so the
        // dropdown trigger + items below it can sit on top with their
        // own pointer events. aria-label gives screen readers the same
        // affordance as the visible title without duplicating it.
        <Link
          to={detailHref}
          aria-label={location.name ?? ""}
          className="absolute inset-0 rounded-2xl focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring/50"
          data-testid="location-card-link"
        />
      ) : null}
      {/* Inert decorative + text columns — `pointer-events-none` lets
          the overlay <Link> above receive clicks anywhere on the card.
          The actions column re-enables pointer events on its
          interactive children (dropdown trigger) only. */}
      <div
        className="pointer-events-none flex size-14 shrink-0 items-center justify-center rounded-xl bg-muted text-3xl text-muted-foreground"
        data-testid="location-card-icon"
      >
        {location.icon ? (
          <span aria-hidden="true">{location.icon}</span>
        ) : (
          <MapPin className="size-6" aria-hidden="true" />
        )}
      </div>
      <div className="pointer-events-none flex min-w-0 flex-1 flex-col gap-1">
        <p className="truncate text-base font-semibold">{location.name}</p>
        {location.description ? (
          <p
            className="truncate text-sm text-muted-foreground"
            data-testid="location-card-description"
          >
            {location.description}
          </p>
        ) : location.address ? (
          <p className="truncate text-sm text-muted-foreground">{location.address}</p>
        ) : null}
        <div className="mt-1 flex flex-wrap items-center gap-3">
          <span
            className="inline-flex items-center gap-1 text-xs text-muted-foreground"
            data-testid="location-card-stat-areas"
          >
            <Layers className="size-3.5" aria-hidden="true" />
            {t("locations:list.statsAreas", { count: areaCount })}
          </span>
          <span
            className="inline-flex items-center gap-1 text-xs text-muted-foreground"
            data-testid="location-card-stat-items"
          >
            <Package className="size-3.5" aria-hidden="true" />
            {t("locations:list.statsItems", { count: itemCount, formatted: itemCountLabel })}
          </span>
        </div>
      </div>
      {/* `relative z-10` is required even though the absolute overlay
          `<Link>` sits earlier in the DOM. CSS painting order puts
          positioned descendants (the Link, at z-auto = 0) above
          in-flow non-positioned descendants (this actions cluster),
          so without a stacking-context bump the trigger Button
          loses every click to the Link even though it has
          `pointer-events-auto`. Issue #1654. */}
      <div className="pointer-events-none relative z-10 flex shrink-0 items-center gap-1">
        {onAddArea || onDeleteLocation ? (
          <DropdownMenu>
            <DropdownMenuTrigger asChild>
              <Button
                type="button"
                variant="ghost"
                size="icon"
                // `cursor-pointer` is intentional: Tailwind v4 preflight
                // strips `cursor: pointer` from native <button>; same
                // workaround pattern as AppSidebar.tsx (sidebar Add-item).
                className="pointer-events-auto size-8 cursor-pointer opacity-0 transition-opacity focus-visible:opacity-100 group-hover:opacity-100 data-[state=open]:opacity-100"
                aria-label={t("locations:list.actionsLabel", { name: location.name ?? "" })}
                data-testid="location-card-menu"
              >
                <MoreHorizontal className="size-4" aria-hidden="true" />
              </Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="end">
              <DropdownMenuItem onSelect={onAddArea} data-testid="location-card-add-area">
                <Plus className="mr-2 size-4" aria-hidden="true" />
                {t("locations:list.addArea")}
              </DropdownMenuItem>
              <DropdownMenuSeparator />
              <DropdownMenuItem
                variant="destructive"
                onSelect={onDeleteLocation}
                data-testid="location-card-delete"
              >
                <Trash2 className="mr-2 size-4" aria-hidden="true" />
                {t("common:actions.delete")}
              </DropdownMenuItem>
            </DropdownMenuContent>
          </DropdownMenu>
        ) : null}
        <ChevronRight
          className="size-4 text-muted-foreground transition-colors group-hover:text-foreground"
          aria-hidden="true"
        />
      </div>
    </div>
  )
}
