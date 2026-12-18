import {
  useCallback,
  useContext,
  useEffect,
  useId,
  useMemo,
  useRef,
  useState,
  type ReactNode,
  type RefObject,
} from "react"
import {
  NavigationType,
  useLocation,
  useNavigate,
  useNavigationType,
  useSearchParams,
} from "react-router-dom"
import { useTranslation } from "react-i18next"
import {
  ArrowUpDown,
  CircleHelp,
  ChevronDown,
  Eye,
  EyeOff,
  FileUp,
  LayoutGrid,
  LayoutList,
  List,
  ListFilter,
  MapPinOff,
  Package,
  Plus,
  Search,
  type LucideIcon,
} from "lucide-react"

import { GuidedEmpty } from "@/components/common/GuidedEmpty"
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import { Checkbox } from "@/components/ui/checkbox"
import { Page, PageHeader } from "@/components/ui/page"
import {
  DropdownMenu,
  DropdownMenuCheckboxItem,
  DropdownMenuContent,
  DropdownMenuLabel,
  DropdownMenuRadioGroup,
  DropdownMenuRadioItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from "@/components/ui/dropdown-menu"
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover"
import { Input } from "@/components/ui/input"
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select"
import { Separator } from "@/components/ui/separator"
import {
  Sheet,
  SheetClose,
  SheetContent,
  SheetDescription,
  SheetFooter,
  SheetHeader,
  SheetTitle,
  SheetTrigger,
} from "@/components/ui/sheet"
import { useBelowSm, useCloseOnHistoryBack } from "@/components/ui/dialog-phone"
import { Skeleton } from "@/components/ui/skeleton"
import {
  CustomFieldColumnItems,
  CustomFieldColumnsMenu,
} from "@/components/customFields/CustomFieldColumnsMenu"
import { CustomFieldFilterMenu } from "@/components/customFields/CustomFieldFilterMenu"
import { CustomFieldValue } from "@/components/customFields/CustomFieldValue"
import { ActiveFilterChips } from "@/components/items/ActiveFilterChips"
import { CommodityBulkActions } from "@/components/items/CommodityBulkActions"
import {
  CommodityPhotoCard,
  CommodityBadges,
  CommodityPhotoGrid,
  CommodityPhotoGridSkeleton,
  type CommodityCardProps,
} from "@/components/items/CommodityPhotoCard"
import { CommodityFormDialog } from "@/components/items/CommodityFormDialog"
import { pageHeading } from "@/components/ui/dialog-focus"
import { InventorySummary } from "@/components/items/InventorySummary"
import { InboxNotice } from "@/components/items/InboxNotice"
import { IntakeCard } from "@/components/items/IntakeCard"
import { IntakeUploadDialog } from "@/components/items/IntakeUploadDialog"
import { SearchMatchHint } from "@/components/items/SearchMatchHint"
import { TagFilterMenu } from "@/components/tags/TagFilterMenu"
import { CommodityCompactCard } from "@/components/items/CommodityCompactCard"
import { CommodityPageLink, CommodityPreviewLink } from "@/components/items/CommodityListLinks"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { useAreas } from "@/features/areas/hooks"
import type { CustomField } from "@/features/customFields/api"
import { useCustomFieldColumns } from "@/features/customFields/columns"
import { isSortableField, sortsDescendingFirst } from "@/features/customFields/conditions"
import { useCustomFields } from "@/features/customFields/hooks"
import { ItemBackdropContext } from "@/hooks/useItemReturn"
import { useLocations } from "@/features/locations/hooks"
import { brandModelText } from "@/features/commodities/brand"
import { CommodityThumb } from "@/features/commodities/CommodityThumb"
import { formatPrice } from "@/features/commodities/price"
import { useCommodities, useCommodityTagCounts } from "@/features/commodities/hooks"
import { useSubmitNewItem, type DraftRef } from "@/features/drafts/hooks"
import {
  COMMODITY_SORT_OPTIONS,
  COMMODITY_STATUSES,
  COMMODITY_WARRANTY_STATUSES,
  type CommoditySortOption,
  type CommodityStatusValue,
  type CommodityWarrantyStatus,
} from "@/features/commodities/constants"
import {
  useItemTypeFilterOptions,
  useItemTypeLookup,
  type ItemTypeDisplay,
} from "@/features/itemTypes/hooks"
import type {
  Commodity,
  CreateCommodityRequest,
  ListCommoditiesOptions,
  LinkedItemSummary,
} from "@/features/commodities/api"
import {
  DEFAULT_COMMODITY_QUERY,
  hasCommodityFilters,
  parseCommodityQuery,
  primarySearchMatch,
  unreadableTagParamCount,
  withIncludedTag,
  withTagFilter,
  writeCommodityQuery,
  type CommodityQuery,
  type CommoditySearchMatch,
  type CommodityTagFilter,
} from "@/features/commodities/query"
import { queryConditions, type QueryCondition } from "@/features/commodities/queryConditions"
import {
  COMMODITIES_PAGE_SIZE,
  COMMODITIES_PAGE_SIZES,
  COMMODITIES_PAGE_SIZE_PARAM,
  commodityHref,
  commoditiesListOptions,
  parsePageSize,
  parseCommoditiesListParams,
  storeCommoditiesPageSize,
  type CommoditiesPageSize,
} from "@/features/commodities/listContext"
import { useCommoditySelection } from "@/features/commodities/selection"
import { AREA_VIEW_MODE_KEY, COMMODITIES_VIEW_MODE_KEY } from "@/features/commodities/viewMode"
import { useGroupMigrationLock } from "@/features/currency-migration/lock"
import { useOptionalAuth } from "@/features/auth/AuthContext"
import { addItemSlot } from "@/features/commodities/draft"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useGroupPermissions } from "@/features/group/roles"
import type { IntakeSessionDetail } from "@/features/intake/api"
import { useIntakeLimits } from "@/features/intake/hooks"
import { useFileDrop } from "@/features/intake/useFileDrop"
import { useUserSettings } from "@/features/settings/hooks"
import { useLoanCounts } from "@/features/loans/hooks"
import { useServiceCounts } from "@/features/services/hooks"
import type { Seller } from "@/features/sellers/api"
import { useSellers } from "@/features/sellers/hooks"
import { useTagIndex, type ResolvedTag } from "@/features/tags/hooks"
import {
  SavedViewControl,
  SavedViewQueryErrorAlert,
  SavedViewUnavailableAlert,
  useOpenedSavedView,
  useStaleReferences,
} from "@/features/saved-views/SavedViewControl"
import { useAppToast } from "@/hooks/useAppToast"
import { formatCurrency } from "@/lib/intl"
import { listContextFromLocation, type ListContext } from "@/lib/list-context"
import { getServerErrorCode, getServerErrorMeta } from "@/lib/server-error"
import { cn } from "@/lib/utils"
import { Pagination } from "@/components/common/Pagination"

// "grid" is the photo card grid, "compact" the cards with a small
// thumbnail, "list" the table.
type ViewMode = "grid" | "compact" | "list"

function isViewMode(value: unknown): value is ViewMode {
  return value === "grid" || value === "compact" || value === "list"
}

// /commodities — full Items list with server-side pagination, filter,
// sort, search, bulk select + actions, a photo cards / compact cards / list
// toggle, a page size choice, and a hide-inactive switch. URL state keeps
// everything refresh-survivable.
//
// Filter dropdowns are checkbox-multi (Type, Status); area is single-
// select. Sort is a radio dropdown that emits `field` or `-field` for
// the BE. The layout toggle and the page size persist per device via
// localStorage and are also URL-syncable for shared links.
//
// Bulk actions (CommodityBulkActions): move, edit tags, type and status,
// print labels and delete, on the picked rows or on every item the query
// matches. A new query clears the selection.
export function CommoditiesListPage() {
  return <CommodityBrowser />
}

interface CommodityBrowserProps {
  fixedAreaId?: string
  summary?: (options: ListCommoditiesOptions, total: number | null | undefined) => ReactNode
}

export function CommodityBrowser({ fixedAreaId, summary }: CommodityBrowserProps) {
  const { t } = useTranslation()
  const { currentGroup } = useCurrentGroup()
  const enabled = !!currentGroup
  const slug = currentGroup?.slug
  const userId = useOptionalAuth()?.user?.id
  const migrationLock = useGroupMigrationLock()
  const navigate = useNavigate()
  const [searchParams, setSearchParams] = useSearchParams()
  // `useLocation` is captured here (not inside the row click handler)
  // so each navigation pushes the SAME backdrop URL — i.e. the list
  // location at the moment the user opened the row. The router
  // re-renders on tab/filter changes, so this hook re-runs and the
  // closure always carries the freshest list URL.
  const listLocation = useLocation()
  const backdrop = useContext(ItemBackdropContext)

  // ---- URL → state ------------------------------------------------------
  // The filter half of the URL is the item query contract
  // (features/commodities/query). The item page reads the same URL through
  // the same parser when it walks this list (features/commodities/listContext),
  // so both share the cache.
  // An area's path owns the scope. Ignore conflicting location filters
  // even on hand-edited links. The same query drives the list, counts,
  // tag facets and the server's "select all matching" request.
  const listParams = useMemo(() => {
    if (!fixedAreaId) return parseCommoditiesListParams(searchParams)
    const scoped = new URLSearchParams(searchParams)
    scoped.delete("location")
    scoped.delete("unassigned")
    scoped.set("area", fixedAreaId)
    return parseCommoditiesListParams(scoped)
  }, [searchParams, fixedAreaId])
  const { page, perPage, query } = listParams
  const search = query.text
  const types = query.types
  const statuses = query.statuses as CommodityStatusValue[]
  const areaId = query.areaId
  const locationId = query.locationId
  const warrantyFilter = query.warrantyStatuses as CommodityWarrantyStatus[]
  const lentOutOnly = query.lentOut
  const unassignedOnly = query.unassigned
  const includeInactive = query.includeInactive
  const validSort = query.sort
  const sortDesc = query.sortDesc
  // One string per distinct query, for effects that react to any change.
  const queryKey = writeCommodityQuery(new URLSearchParams(), query).toString()
  // Items opened from here carry the exact collection URL for Back.
  const listContext = listContextFromLocation(listLocation)
  const urlView = searchParams.get("view")
  // Local override remembers a toolbar flip per-device. `null` means
  // "this device has never explicitly chosen" — in that case we fall
  // back to the user's Preferences default
  // (`appearance.default_items_view`) once it loads. Setting via the
  // toolbar writes to localStorage but NOT to user_preferences, so a
  // toolbar flip stays scoped to one device. Changing the setting in
  // Settings drops the flip on the device it is changed on.
  const [storedView, setStoredView] = useState<ViewMode | null>(() => {
    if (typeof window === "undefined") return null
    try {
      const raw =
        localStorage.getItem(COMMODITIES_VIEW_MODE_KEY) ??
        (fixedAreaId ? localStorage.getItem(AREA_VIEW_MODE_KEY) : null)
      return isViewMode(raw) ? raw : null
    } catch {
      return null
    }
  })
  const settingsQuery = useUserSettings()
  // Validate the server value the same way we validate `urlView` and
  // localStorage — `models.SettingsObject.appearanceDefaultItemsView`
  // is typed as `string | undefined` on the wire, so a misbehaving BE
  // (or stale row from a future enum) won't end up as `viewMode` and
  // break the toolbar/list rendering downstream.
  const rawPreferencesDefault = settingsQuery.data?.appearanceDefaultItemsView
  const preferencesDefault: ViewMode | null = isViewMode(rawPreferencesDefault)
    ? rawPreferencesDefault
    : null
  const viewMode: ViewMode = isViewMode(urlView)
    ? urlView
    : (storedView ?? preferencesDefault ?? "grid")

  // ---- Live search input (decoupled from URL) ---------------------------
  // Typing pushes the URL on a debounce; the URL still drives the query.
  // This lets us keep the input snappy without firing a refetch on every
  // keystroke.
  //
  // The debounce captures `searchParams` at scheduling time, so a
  // filter / sort / page change fired during the 300ms window would be
  // clobbered when the timeout finally writes back the URL. Read the
  // latest URL directly via a ref instead so the search update merges
  // into whatever is current.
  const [searchInput, setSearchInput] = useState(search)
  const setSearchParamsRef = useRef(setSearchParams)
  // eslint-disable-next-line react-hooks/refs -- assigning the latest setter is the well-known "always-current ref" pattern; the ref isn't read during render below.
  setSearchParamsRef.current = setSearchParams
  // The size remembered on this device applies at page 1 of a URL without
  // one (features/commodities/listContext). Writing it into the URL keeps the
  // page numbers, and the list context of an item opened from here, the
  // same on any device and in any tab.
  const urlPageSize = parsePageSize(searchParams.get(COMMODITIES_PAGE_SIZE_PARAM))
  useEffect(() => {
    if (urlPageSize !== undefined || perPage === COMMODITIES_PAGE_SIZE) return
    // As the backdrop of an open item the list must not navigate.
    if (!slug || window.location.pathname !== listLocation.pathname) return
    setSearchParamsRef.current(
      (prev) => {
        const next = new URLSearchParams(prev)
        next.set(COMMODITIES_PAGE_SIZE_PARAM, String(perPage))
        return next
      },
      { replace: true }
    )
  }, [urlPageSize, perPage, slug, listLocation.pathname])
  // Re-seed input when URL search param changes (back/forward).
  // eslint-disable-next-line react-hooks/set-state-in-effect
  useEffect(() => setSearchInput(search), [search])
  useEffect(() => {
    const trimmed = searchInput.trim()
    // Until the user types, the input holds the list's own query and there
    // is nothing to write. Writing it anyway breaks an item opened within
    // the 300ms: by then window.location is the item's URL, so the write
    // navigates back to the list and closes the item's panel.
    if (trimmed === search) return
    const pathWhenTyped = window.location.pathname
    const handle = window.setTimeout(() => {
      // The list can still be mounted underneath Quick view.
      if (window.location.pathname !== pathWhenTyped) return
      const live = new URLSearchParams(window.location.search)
      const liveQuery = parseCommodityQuery(live)
      if (liveQuery.text === trimmed) return
      const next = writeCommodityQuery(live, { ...liveQuery, text: trimmed })
      next.delete("page")
      setSearchParamsRef.current(next, { replace: true })
    }, 300)
    return () => window.clearTimeout(handle)
  }, [searchInput, search])

  // ---- Data --------------------------------------------------------------
  // Every filter is applied by the server, so the page, the total and
  // the pager describe the same set (#2128). includeInactive is always
  // sent, so the server applies the active-only default.
  const listOptions = commoditiesListOptions(listParams)
  // A list opened from a saved view whose stored query cannot run does not
  // run (see useOpenedSavedView); until the views load, or while they fail
  // to, it cannot tell.
  const openedView = useOpenedSavedView()
  const listEnabled = enabled && !openedView.pending && !openedView.unknown && !openedView.broken
  const list = useCommodities(listOptions, { enabled: listEnabled })
  // An empty active list can still have matches (notably a first item
  // saved as a draft). Keep every filter, including search, and ask for
  // just one row and the total. The Inbox counts are group-wide and
  // cannot say whether a particular serial number matched.
  const checkHidden =
    listEnabled && !includeInactive && !list.isPlaceholderData && list.data?.total === 0
  const inclusive = useCommodities(
    { ...listOptions, page: 1, perPage: 1, includeInactive: true },
    { enabled: checkHidden }
  )
  const hidden = checkHidden && !inclusive.isPlaceholderData ? inclusive.data : undefined
  // Tag counts load when the Tags menu opens, for the rest of the query.
  const [tagMenuOpen, setTagMenuOpen] = useState(false)
  const tagCounts = useCommodityTagCounts(listOptions, { enabled: listEnabled && tagMenuOpen })
  const areas = useAreas({ enabled })
  const sellers = useSellers()
  // The group's custom fields, for the filter, the sort and the columns.
  const customFields = useCustomFields()
  const [columnIds, setColumnIds] = useCustomFieldColumns(slug ?? "")
  // Locations populate the create-dialog's Location → Area paired
  // selects. The schema only carries area_id; location_id is UI-only.
  const locationsQuery = useLocations({ enabled })

  const create = useSubmitNewItem()
  const toast = useAppToast()

  // ---- Batch intake (#2810) ----------------------------------------------
  // Files dropped on the page, or picked with "Add from files", go to the
  // intake dialog, which uploads them and queues them for the AI scan.
  const canWrite = useGroupPermissions().canEditContent
  const intakeLimits = useIntakeLimits(enabled && canWrite && !fixedAreaId)
  const intakeEnabled =
    !fixedAreaId && canWrite && !migrationLock.locked && !!intakeLimits.data?.enabled
  const [intakeOpen, setIntakeOpen] = useState(false)
  const [intakeFiles, setIntakeFiles] = useState<File[]>([])
  const drop = useFileDrop(intakeEnabled && !intakeOpen, (files) => {
    setIntakeFiles(files)
    setIntakeOpen(true)
  })
  function openIntake() {
    setIntakeFiles([])
    setIntakeOpen(true)
  }
  function handleIntakeQueued(session: IntakeSessionDetail) {
    setIntakeOpen(false)
    toast.success(t("commodities:intake.upload.queued", { count: session.summary.sources }))
    if (slug) {
      navigate(`/g/${encodeURIComponent(slug)}/intake/${encodeURIComponent(session.id)}`)
    }
  }

  // ---- Selection ---------------------------------------------------------
  // Picked rows, or every item the query matches ("Select all N matching").
  // A new query clears it, and so does a new page or page size unless every
  // matching item is selected. Back to this list's history entry, from an
  // item's page, brings it back without the items the list no longer holds;
  // see features/commodities/selection.
  const navigationType = useNavigationType()
  const selection = useCommoditySelection(queryKey, `${page}/${perPage}`, {
    entry: listLocation.key,
    replaced: navigationType === NavigationType.Replace,
    holding:
      listEnabled && list.isSuccess && !list.isPlaceholderData && !list.isFetching
        ? list.data
        : undefined,
  })

  // ---- Dialogs -----------------------------------------------------------
  const [createOpen, setCreateOpen] = useState(false)
  // The toolbar's Add item, where the focus goes when the dialog closes and
  // the control that opened it is gone: /commodities/new opened from the
  // address, or a launcher the list no longer shows (#3302).
  const addButtonRef = useRef<HTMLButtonElement>(null)
  // Counts the openings of the create dialog: it moves on every open, close
  // and unmount. An item made after its dialog closed (browser Back while
  // the promotion runs) leaves the user where they went.
  const createOpeningRef = useRef(0)
  useEffect(() => {
    const opening = createOpeningRef.current + 1
    createOpeningRef.current = opening
    return () => {
      createOpeningRef.current = opening + 1
    }
  }, [createOpen])
  // /g/:slug/commodities/new mounts this same list page and is
  // expected to auto-open the create dialog (router comment, AppSidebar
  // Add-item entry, Dashboard mobile CTA all point here). Detect the
  // pathname suffix and flip the dialog open. The matching close
  // handler (`handleCreateOpenChange` below) navigates back to
  // /commodities so the URL doesn't stay pinned to /new after the
  // dialog dismisses without a successful submit.
  const isCreateRoute = listLocation.pathname.endsWith("/commodities/new")
  // /commodities/new?draft=<id> opens a server draft to finish it (#2812).
  const resumeDraftId = isCreateRoute ? new URLSearchParams(listLocation.search).get("draft") : null
  useEffect(() => {
    // Mirror the disabled state of the toolbar's Add button: while a
    // currency migration is running on this group, commodity writes
    // are off-limits, so the URL-driven auto-open path also bows out
    // and bounces back to /commodities. Without this gate the locked
    // user could still reach the create dialog by typing /new in the
    // address bar — the toolbar Add is disabled, but the URL side-
    // effect is the same write affordance.
    if (isCreateRoute && migrationLock.locked && slug) {
      // Close the dialog BEFORE navigating away so the redirect doesn't
      // leave `createOpen=true` while the URL is back at /commodities.
      // Without this, a user who deep-linked to /new after a migration
      // started would see the dialog flash open on the redirected URL.
      // eslint-disable-next-line react-hooks/set-state-in-effect -- mirroring the open-side branch below: the URL is the authority, and we have to flip local state to match.
      setCreateOpen(false)
      navigate(`/g/${encodeURIComponent(slug)}/commodities`, { replace: true })
      return
    }
    // Two-way URL→dialog sync. The open branch handles direct hits to
    // /commodities/new and entry from the modal-overlay route. The
    // close branch covers the reverse: user hits browser Back from
    // /new → /commodities, the route changes away but `createOpen`
    // would otherwise stay true (the dialog only flips itself off via
    // its own onOpenChange). Closing here keeps history navigation
    // in lockstep with the dialog's visible state. The rule's
    // pure-derived-state heuristic accepts this shape (set-from-prop
    // sync), so no disable directive needed.
    setCreateOpen(isCreateRoute)
  }, [isCreateRoute, migrationLock.locked, slug, navigate])
  // ---- URL helpers -------------------------------------------------------
  function updateParams(patch: (params: URLSearchParams) => void, opts?: { keepPage?: boolean }) {
    const next = new URLSearchParams(searchParams)
    patch(next)
    if (!opts?.keepPage) next.delete("page")
    setSearchParams(next, { replace: true })
  }

  // Changes part of the query; any change of filter or sort goes back to
  // the first page. Parameters the query does not own stay as they are.
  function updateQuery(patch: Partial<CommodityQuery>) {
    const next = writeCommodityQuery(searchParams, { ...query, ...patch })
    if (fixedAreaId) next.delete("area")
    next.delete("page")
    setSearchParams(next, { replace: true })
  }

  function toggled<T>(values: T[], value: T): T[] {
    return values.includes(value) ? values.filter((v) => v !== value) : [...values, value]
  }

  function toggleType(type: string) {
    updateQuery({ types: toggled(query.types, type) })
  }
  function toggleStatus(status: CommodityStatusValue) {
    updateQuery({ statuses: toggled(query.statuses, status) })
  }
  function setAreaFilter(id: string) {
    updateQuery({ areaId: id })
  }
  // A location keeps an area of that location and drops one elsewhere, and
  // ends "No location": an item without an area is in no location.
  function setLocationFilter(id: string) {
    const area = areas.data?.find((a) => a.id === areaId)
    updateQuery({
      locationId: id,
      areaId: id && area && area.location_id !== id ? "" : areaId,
      unassigned: id ? false : unassignedOnly,
    })
  }
  function toggleSeller(id: string) {
    updateQuery({ sellerIds: toggled(query.sellerIds, id) })
  }
  function toggleWarranty(status: CommodityWarrantyStatus) {
    updateQuery({ warrantyStatuses: toggled(query.warrantyStatuses, status) })
  }
  function setSort(field: CommoditySortOption) {
    // Toggle direction when the same field is selected; otherwise
    // start the new field in its natural direction (ascending for
    // name, descending for dates / price — matching what users
    // typically expect).
    const isDateOrPrice = field !== "name" && field !== "count"
    const same = query.sort === field && !query.customFieldSort
    const desc = same ? !query.sortDesc : isDateOrPrice
    updateQuery({ sort: field, sortDesc: desc, customFieldSort: "" })
  }
  // Sorts by a custom field, the same way: picking it again reverses the
  // order.
  function setCustomFieldSort(field: CustomField) {
    const desc = query.customFieldSort === field.id ? !query.sortDesc : sortsDescendingFirst(field)
    updateQuery({ sort: "name", sortDesc: desc, customFieldSort: field.id })
  }
  function clearFilters() {
    // The sort is not a filter and survives.
    updateQuery({
      ...DEFAULT_COMMODITY_QUERY,
      sort: query.sort,
      sortDesc: query.sortDesc,
      customFieldSort: query.customFieldSort,
    })
    setSearchInput("")
  }
  function toggleInactive() {
    updateQuery({ includeInactive: !includeInactive })
  }
  function toggleLentOut() {
    updateQuery({ lentOut: !lentOutOnly })
  }
  function toggleMissing(key: MissingFilter) {
    updateQuery({ [key]: !query[key] })
  }
  function toggleUnassigned() {
    updateQuery({
      unassigned: !unassignedOnly,
      locationId: unassignedOnly ? locationId : "",
    })
  }
  function setViewMode(mode: ViewMode) {
    setStoredView(mode)
    try {
      localStorage.setItem(COMMODITIES_VIEW_MODE_KEY, mode)
    } catch {
      // The URL still records the layout when storage is disabled.
    }
    updateParams((p) => p.set("view", mode), { keepPage: true })
  }
  function goToPage(p: number) {
    updateParams((params) => params.set("page", String(p)), { keepPage: true })
  }
  // A new page size keeps the first item of the current page in view.
  function setPageSize(size: CommoditiesPageSize) {
    storeCommoditiesPageSize(size)
    const firstPage = Math.floor(((page - 1) * perPage) / size) + 1
    updateParams(
      (params) => {
        params.set(COMMODITIES_PAGE_SIZE_PARAM, String(size))
        if (firstPage > 1) params.set("page", String(firstPage))
        else params.delete("page")
      },
      { keepPage: true }
    )
  }

  // ---- Derived -----------------------------------------------------------
  const allRows = list.data?.commodities ?? []
  // Warranty status reads the BE-computed `warranty_expires_at`
  // (#1367). The warranty filter is applied by the BE, so the page, the
  // total and the pager all describe the same filtered set (#2128).
  const rows = allRows
  // Open-loan counts for the visible page only (#1452). The hook
  // skips the request when commodityIDsForCounts is empty (e.g. while
  // the list is still loading), so the badge column simply doesn't
  // render until the first row resolves. Using `rows` (post-warranty
  // filter) instead of `allRows` keeps the count batch sized to what's
  // actually on screen.
  const commodityIDsForCounts = rows.map((r) => r.id ?? "").filter(Boolean)
  const loanCountsQuery = useLoanCounts(commodityIDsForCounts)
  const loanCounts = loanCountsQuery.data ?? {}
  const serviceCountsQuery = useServiceCounts(commodityIDsForCounts)
  const serviceCounts = serviceCountsQuery.data ?? {}
  const total = list.data?.total ?? 0
  const totalPages = Math.max(1, Math.ceil(total / perPage))
  // Moving the last row off the last page must not hide earlier pages.
  // Wait for the current query, and never navigate under an open preview.
  const beyondLastPage =
    listEnabled &&
    !backdrop &&
    list.isSuccess &&
    !list.isPlaceholderData &&
    !list.isFetching &&
    page > totalPages
  useEffect(() => {
    if (!beyondLastPage) return
    const next = new URLSearchParams(searchParams)
    if (totalPages > 1) next.set("page", String(totalPages))
    else next.delete("page")
    setSearchParams(next, { replace: true })
  }, [beyondLastPage, totalPages, searchParams, setSearchParams])

  // The rows of this page the selection covers, for the row checkboxes.
  const pageIds = rows.map((r) => r.id ?? "").filter(Boolean)
  const checked = selection.checkedOn(pageIds)
  const isLoading =
    !enabled ||
    list.isLoading ||
    beyondLastPage ||
    (total === 0 && list.isFetching) ||
    (checkHidden && (inclusive.isFetching || inclusive.isPlaceholderData))
  const isError = list.isError || (checkHidden && inclusive.isError)
  const isEmpty = !isLoading && !isError && rows.length === 0
  const hasFilters = hasCommodityFilters(fixedAreaId ? { ...query, areaId: "" } : query)
  // What a screen reader hears when a search, a filter, the sort or the
  // page changes the results, since the count on the page changes without a
  // word. The region empties while a new query loads (the first load, or the
  // previous results shown as placeholder data), so the count is said again
  // even when it is the same. A refetch of the same query (window focus, a
  // change saved elsewhere) keeps the text, so the region speaks again only
  // when that refetch changes the count.
  const resultsStatus =
    !listEnabled || !list.isSuccess || list.isPlaceholderData || beyondLastPage
      ? ""
      : total > 0
        ? t("commodities:list.subtitle", { count: total })
        : hasFilters
          ? t("commodities:list.emptyFilteredTitle")
          : t("commodities:list.emptyTitle")
  // A link can carry a filter the server refuses (a hand-edited URL, a
  // value from a newer version). The 400 names the parameter; the page
  // says so instead of showing a generic load error.
  const invalidQuery =
    isError && getServerErrorCode(list.error) === "query.invalid_parameter"
      ? (getServerErrorMeta(list.error)?.parameter ?? "")
      : null
  const matches = list.data?.matches ?? {}
  const linkedItems = list.data?.linkedItems
  // The custom field columns of the list layout, in the order picked; a
  // deleted field is no longer a column.
  const columns = useMemo(
    () =>
      columnIds
        .map((id) => customFields.data?.find((f) => f.id === id))
        .filter((f): f is CustomField => !!f),
    [columnIds, customFields.data]
  )

  const areaName = useMemo(() => {
    const map = new Map<string, string>()
    for (const a of areas.data ?? []) {
      if (a.id) map.set(a.id, a.name ?? "")
    }
    return (id?: string) => (id ? (map.get(id) ?? "") : "")
  }, [areas.data])
  const itemTypes = useItemTypeLookup()
  const typeIcon = useCallback((type?: string) => itemTypes.get(type)?.Icon, [itemTypes])
  const typeOptions = useItemTypeFilterOptions(types)
  const tagIndex = useTagIndex("commodity")
  const resolveTag = tagIndex.resolve
  const tagLabel = useCallback((slug: string) => resolveTag(slug).label, [resolveTag])
  // The applied filters, named under the phone bar.
  const phone = useBelowSm()
  const stale = useStaleReferences(phone ? query : undefined)
  const conditions = phone
    ? queryConditions(t, query, {
        areaNames: new Map((areas.data ?? []).map((a) => [a.id ?? "", a.name ?? ""])),
        locationNames: locationsQuery.data
          ? new Map(locationsQuery.data.map((l) => [l.id ?? "", l.name ?? ""]))
          : undefined,
        tagLabel,
        sellerNames: new Map((sellers.data ?? []).map((s) => [s.id, s.name ?? ""])),
        typeLabel: (type) => itemTypes.get(type)?.label ?? type,
        customFields: customFields.data,
        stale,
      }).filter((c) => c.key !== "text" && !(fixedAreaId && c.key === "area"))
    : []
  // A card's tag links to this list narrowed to that tag as well; the other
  // filters stay and the list starts again at the first page.
  const tagHref = useCallback(
    (tagSlug: string) => {
      if (!slug) return undefined
      const next = writeCommodityQuery(searchParams, withIncludedTag(query, tagSlug))
      next.delete("page")
      if (fixedAreaId) next.delete("area")
      return `${listLocation.pathname}?${next.toString()}`
    },
    [slug, searchParams, query, fixedAreaId, listLocation.pathname]
  )

  // ---- Handlers ----------------------------------------------------------
  // After a successful create, drop the user on the new commodity's
  // detail page. The Vue app did the same, and the design mock keeps
  // the just-created item front-and-centre so the user can immediately
  // attach files / fix typos. The list page is one back-button away.
  async function handleCreate(values: CreateCommodityRequest, draft?: DraftRef) {
    const opening = createOpeningRef.current
    const created = await create.submit(
      fixedAreaId ? { ...values, area_id: fixedAreaId } : values,
      draft
    )
    toast.success(t("commodities:toast.created"))
    if (createOpeningRef.current !== opening) return created
    setCreateOpen(false)
    if (slug && created?.id) {
      // The item page puts the focus on the new item's name (#3302).
      if (fixedAreaId) {
        navigate(commodityHref(slug, created.id, listContext), {
          state: { fromCollection: true, focusName: true },
        })
      } else {
        navigate(`/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(created.id)}`, {
          state: { focusName: true },
        })
      }
    }
    // The draft brought the Files step's attachments along. The dialog
    // uses the returned id only when it has no draft (edit mode).
    return created
  }

  // Wrap setCreateOpen so dismissing the dialog after entering via
  // /commodities/new lands back on /commodities — otherwise the URL
  // stays on /new and any future navigation away + back would re-open
  // the dialog from the URL effect above.
  function handleCreateOpenChange(open: boolean) {
    setCreateOpen(open)
    if (!open && isCreateRoute && slug) {
      navigate(`/g/${encodeURIComponent(slug)}/commodities`, { replace: true })
    }
  }

  const initialValues = useMemo(
    () => (fixedAreaId ? { area_id: fixedAreaId } : undefined),
    [fixedAreaId]
  )
  const addButton = canWrite ? (
    <Button
      ref={addButtonRef}
      type="button"
      onClick={() => setCreateOpen(true)}
      data-testid="commodities-add-button"
      className="gap-2"
      disabled={migrationLock.locked}
      title={migrationLock.locked ? t("errors:lockedDuringMigration") : undefined}
      aria-disabled={migrationLock.locked || undefined}
    >
      <Plus className="size-4" aria-hidden="true" />
      {t("commodities:list.addItem")}
    </Button>
  ) : null
  const first =
    isEmpty &&
    !hasFilters &&
    !searchInput &&
    !fixedAreaId &&
    listEnabled &&
    !list.isPlaceholderData &&
    total === 0 &&
    hidden?.total === 0
  const browser = (
    <>
      <Toolbar
        phone={phone}
        first={first}
        fixedArea={!!fixedAreaId}
        searchInput={searchInput}
        onSearchInput={setSearchInput}
        types={types}
        typeOptions={typeOptions}
        statuses={statuses}
        areaId={areaId}
        locationId={locationId}
        locations={locationsQuery.data ?? []}
        warrantyFilter={warrantyFilter}
        lentOutOnly={lentOutOnly}
        unassignedOnly={unassignedOnly}
        includeInactive={includeInactive}
        sort={validSort}
        sortDesc={sortDesc}
        viewMode={viewMode}
        areas={areas.data ?? []}
        sellerIds={query.sellerIds}
        sellers={sellers.data ?? []}
        hasFilters={hasFilters}
        conditions={conditions}
        onRemoveCondition={(condition) => updateQuery(condition.without(query))}
        resultCount={listEnabled && list.isSuccess && !list.isPlaceholderData ? total : undefined}
        onToggleType={toggleType}
        onToggleStatus={toggleStatus}
        onSetArea={setAreaFilter}
        onSetLocation={setLocationFilter}
        onToggleSeller={toggleSeller}
        onToggleWarranty={toggleWarranty}
        onToggleLentOut={toggleLentOut}
        onToggleUnassigned={toggleUnassigned}
        missing={query}
        onToggleMissing={toggleMissing}
        tagFilter={query.tags}
        tagOptions={tagIndex.tags}
        tagCounts={tagCounts.data}
        tagFilterUnreadable={unreadableTagParamCount(query)}
        onSetTagFilter={(tags) => updateQuery(withTagFilter(query, tags))}
        onTagMenuOpenChange={setTagMenuOpen}
        onSetSort={setSort}
        onSetSortDesc={(desc) => updateQuery({ sortDesc: desc })}
        customFields={customFields.data}
        customFieldConditions={query.customFields}
        onSetCustomFieldConditions={(conditions) => updateQuery({ customFields: conditions })}
        customFieldSort={query.customFieldSort}
        onSetCustomFieldSort={setCustomFieldSort}
        columnsMenu={
          !phone && viewMode === "list" && (customFields.data?.length ?? 0) > 0 ? (
            <CustomFieldColumnsMenu
              fields={customFields.data ?? []}
              columns={columnIds}
              onChange={setColumnIds}
            />
          ) : undefined
        }
        columnsItems={
          phone && viewMode === "list" && (customFields.data?.length ?? 0) > 0 ? (
            <CustomFieldColumnItems
              fields={customFields.data ?? []}
              columns={columnIds}
              onChange={setColumnIds}
            />
          ) : undefined
        }
        onToggleInactive={toggleInactive}
        onClearFilters={clearFilters}
        onSetViewMode={setViewMode}
        savedViews={
          fixedAreaId ? undefined : (
            <SavedViewControl query={query} layout={viewMode} compact={phone} />
          )
        }
      />

      <p role="status" className="sr-only" data-testid="commodities-results-status">
        {resultsStatus}
      </p>

      <CommodityBulkActions
        selection={selection}
        rows={rows}
        total={total}
        // A placeholder is the previous query's page, whose digest names
        // other items; "Select all matching" waits for the real one.
        selectionDigest={list.isPlaceholderData ? "" : (list.data?.selectionDigest ?? "")}
        query={query}
        slug={slug}
        areas={areas.data ?? []}
        listContext={listContext}
        locked={migrationLock.locked}
        canEdit={canWrite}
      />

      {openedView.broken ? (
        <SavedViewQueryErrorAlert view={openedView.broken} />
      ) : openedView.unknown ? (
        <SavedViewUnavailableAlert onRetry={openedView.retry} />
      ) : openedView.pending ? (
        <ListLoading viewMode={viewMode} />
      ) : invalidQuery !== null ? (
        <Alert variant="destructive" data-testid="commodities-invalid-query">
          <AlertTitle>{t("commodities:list.invalidQueryTitle")}</AlertTitle>
          <AlertDescription className="flex flex-col items-start gap-2">
            <span>
              {t("commodities:list.invalidQueryDescription", { parameter: invalidQuery })}
            </span>
            <Button variant="outline" size="sm" onClick={clearFilters}>
              {t("commodities:filter.clear")}
            </Button>
          </AlertDescription>
        </Alert>
      ) : isError ? (
        <Alert variant="destructive" data-testid="commodities-error">
          <AlertTitle>{t("commodities:list.errorTitle")}</AlertTitle>
          <AlertDescription>{t("commodities:list.errorDescription")}</AlertDescription>
        </Alert>
      ) : isLoading ? (
        <ListLoading viewMode={viewMode} />
      ) : hidden && hidden.total > 0 ? (
        <Card data-testid="commodities-hidden">
          <CardHeader>
            <CardTitle>{t("commodities:list.hiddenTitle", { count: hidden.total })}</CardTitle>
            <CardDescription className="[overflow-wrap:anywhere]">
              {hidden.total === 1 && hidden.commodities[0]?.draft && hidden.commodities[0].name
                ? t("commodities:list.hiddenDraft", { name: hidden.commodities[0].name })
                : t("commodities:list.hiddenDescription")}
            </CardDescription>
          </CardHeader>
          <CardContent>
            <Button onClick={toggleInactive} data-testid="commodities-show-hidden">
              {t("commodities:list.showHidden")}
            </Button>
          </CardContent>
        </Card>
      ) : first ? (
        <GuidedEmpty
          icon={Package}
          title={t("commodities:list.emptyTitle")}
          testId="commodities-empty"
          description={
            canWrite ? t("commodities:list.emptyDescription") : t("commodities:list.firstViewer")
          }
        ></GuidedEmpty>
      ) : isEmpty ? (
        <EmptyState hasFilters={hasFilters} onClear={clearFilters} inArea={!!fixedAreaId} />
      ) : viewMode !== "list" ? (
        <CommoditiesGrid
          variant={viewMode === "grid" ? "photo" : "compact"}
          rows={rows}
          slug={slug}
          listContext={listContext}
          selected={checked}
          onToggleSelected={(id) => selection.toggle(id, pageIds)}
          areaName={areaName}
          typeIcon={typeIcon}
          tagLabel={tagLabel}
          resolveTag={resolveTag}
          tagHref={tagHref}
          currency={currentGroup?.group_currency ?? "USD"}
          loanCounts={loanCounts}
          serviceCounts={serviceCounts}
          matches={matches}
        />
      ) : (
        <CommoditiesTable
          rows={rows}
          slug={slug}
          listContext={listContext}
          selected={checked}
          onToggleSelected={(id) => selection.toggle(id, pageIds)}
          onToggleSelectAll={() => selection.togglePage(pageIds)}
          columns={columns}
          linkedItems={linkedItems}
          areaName={areaName}
          typeIcon={typeIcon}
          tagLabel={tagLabel}
          resolveTag={resolveTag}
          tagHref={tagHref}
          currency={currentGroup?.group_currency ?? "USD"}
          loanCounts={loanCounts}
          serviceCounts={serviceCounts}
          matches={matches}
        />
      )}

      {/* The page size choice shows once there is more than the smallest
            page to show. */}
      {!isError && total > COMMODITIES_PAGE_SIZES[0] ? (
        <div className="flex flex-wrap items-center justify-center gap-3 sm:justify-between [&>nav]:flex-wrap">
          <PageSizeSelect value={perPage} onChange={setPageSize} />
          {totalPages > 1 ? (
            <Pagination
              page={page}
              totalPages={totalPages}
              onChange={goToPage}
              testId="commodities-pagination"
            />
          ) : null}
        </div>
      ) : null}
    </>
  )
  return (
    <>
      {fixedAreaId ? (
        <>
          {summary?.(
            listOptions,
            isError ? null : list.isPlaceholderData ? undefined : list.data?.total
          )}
          {addButton && <div className="flex justify-end">{addButton}</div>}
          {browser}
        </>
      ) : (
        <>
          <RouteTitle title={t("commodities:list.documentTitle")} />
          <Page
            width="wide"
            className="min-w-0 max-sm:px-0"
            data-testid="page-commodities"
            {...drop.handlers}
          >
            {drop.dragging ? (
              <div
                className="pointer-events-none fixed inset-0 z-50 flex items-center justify-center bg-background/80 p-6"
                data-testid="intake-drop-overlay"
              >
                <div className="flex flex-col items-center gap-2 rounded-xl border-2 border-dashed border-primary bg-card px-10 py-8 text-center">
                  <FileUp className="size-8 text-primary" aria-hidden="true" />
                  <p className="text-base font-medium">{t("commodities:intake.drop.title")}</p>
                  <p className="text-sm text-muted-foreground">
                    {t("commodities:intake.drop.description")}
                  </p>
                </div>
              </div>
            ) : null}
            <PageHeader
              className="max-sm:[&>div]:flex-col"
              title={t("commodities:list.heading")}
              subtitle={
                locationId || (listEnabled && total > 0 && !list.isPlaceholderData) ? (
                  <InventorySummary
                    key={slug}
                    query={query}
                    total={
                      listEnabled && !list.isPlaceholderData && list.isSuccess ? total : undefined
                    }
                    location={locationsQuery.data?.find((l) => l.id === locationId)?.name}
                    onClearLocation={() => updateQuery({ locationId: "", areaId: "" })}
                  />
                ) : undefined
              }
              subtitleClassName="leading-7"
              actions={
                <div className="flex flex-wrap items-center gap-2">
                  {intakeEnabled ? (
                    <Button
                      type="button"
                      variant="outline"
                      onClick={openIntake}
                      data-testid="commodities-add-from-files"
                      className="gap-2"
                    >
                      <FileUp className="size-4" aria-hidden="true" />
                      {t("commodities:intake.addFromFiles")}
                    </Button>
                  ) : null}
                  {addButton}
                </div>
              }
            />

            <IntakeCard />

            <InboxNotice
              onShowHidden={!includeInactive && total > 0 ? toggleInactive : undefined}
            />

            {browser}
          </Page>
        </>
      )}

      <CommodityFormDialog
        key={resumeDraftId ?? "new"}
        open={canWrite && createOpen}
        onOpenChange={handleCreateOpenChange}
        mode="create"
        initialValues={initialValues}
        areas={areas.data ?? []}
        locations={locationsQuery.data ?? []}
        defaultCurrency={currentGroup?.group_currency ?? "USD"}
        onSubmit={handleCreate}
        isPending={create.isPending}
        draftKey={slug && userId ? addItemSlot(userId, slug, fixedAreaId) : undefined}
        serverDrafts
        resumeDraftId={resumeDraftId}
        returnFocusFallback={() => addButtonRef.current ?? pageHeading()}
      />

      {!fixedAreaId && intakeLimits.data ? (
        <IntakeUploadDialog
          open={intakeOpen}
          onOpenChange={setIntakeOpen}
          limits={intakeLimits.data}
          initialFiles={intakeFiles}
          onQueued={handleIntakeQueued}
        />
      ) : null}

      {/*
        The dedicated preview Sheet that used to live here was
        replaced in #1546 by the modal-routes pattern: a row click
        navigates to /commodities/:id with `state.background` set,
        and the router renders <CommodityDetailSheet> on top of this
        list page (see app/router.tsx). The full detail surface — not
        the trimmed preview — is now what shows on a quick drill-in.
      */}
    </>
  )
}

// ---- Toolbar -------------------------------------------------------------

// The missing-data filters (#2794), in menu order.
const MISSING_FILTERS = ["noPhoto", "noPurchasePrice", "noPurchaseDate"] as const
type MissingFilter = (typeof MISSING_FILTERS)[number]

interface ToolbarProps {
  // Below `sm`: the filters move into a panel (#3298).
  phone: boolean
  first: boolean
  fixedArea: boolean
  searchInput: string
  onSearchInput: (v: string) => void
  types: string[]
  // The types the filter offers, in the order shown.
  typeOptions: ItemTypeDisplay[]
  statuses: CommodityStatusValue[]
  areaId: string
  locationId: string
  warrantyFilter: CommodityWarrantyStatus[]
  lentOutOnly: boolean
  unassignedOnly: boolean
  includeInactive: boolean
  sort: CommoditySortOption
  sortDesc: boolean
  viewMode: ViewMode
  areas: { id?: string; name?: string; location_id?: string }[]
  locations: { id?: string; name?: string }[]
  sellerIds: string[]
  sellers: Seller[]
  hasFilters: boolean
  // The applied filters as chips on a phone, without the search, which the
  // search box shows, and without the area an area's page is fixed to.
  conditions: QueryCondition[]
  onRemoveCondition: (condition: QueryCondition) => void
  // How many items match, for the panel's footer; undefined while loading.
  resultCount: number | undefined
  onToggleType: (t: string) => void
  onToggleStatus: (s: CommodityStatusValue) => void
  onSetArea: (id: string) => void
  onSetLocation: (id: string) => void
  onToggleSeller: (id: string) => void
  onToggleWarranty: (s: CommodityWarrantyStatus) => void
  onToggleLentOut: () => void
  onToggleUnassigned: () => void
  missing: Record<MissingFilter, boolean>
  onToggleMissing: (key: MissingFilter) => void
  tagFilter: CommodityTagFilter
  // Tag-filter parameters in the URL whose value cannot be read.
  tagFilterUnreadable: number
  tagOptions: ResolvedTag[]
  tagCounts: { tags: Record<string, number>; untagged: number } | undefined
  onSetTagFilter: (tags: CommodityTagFilter) => void
  onTagMenuOpenChange: (open: boolean) => void
  onSetSort: (f: CommoditySortOption) => void
  onSetSortDesc: (desc: boolean) => void
  // The group's custom fields; undefined while they load.
  customFields: readonly CustomField[] | undefined
  customFieldConditions: string[]
  onSetCustomFieldConditions: (conditions: string[]) => void
  // The id of the custom field the list is sorted by, or "".
  customFieldSort: string
  onSetCustomFieldSort: (field: CustomField) => void
  // The custom field columns control, shown in the list layout: a menu of
  // its own on a wide screen, a part of the sort and layout menu on a phone.
  columnsMenu?: ReactNode
  columnsItems?: ReactNode
  onToggleInactive: () => void
  onClearFilters: () => void
  onSetViewMode: (v: ViewMode) => void
  // The saved views control, shown before the layout switch.
  savedViews?: ReactNode
}

function missingFilterLabel(t: ReturnType<typeof useTranslation>["t"], key: MissingFilter) {
  switch (key) {
    case "noPhoto":
      return t("commodities:filter.missingOptions.noPhoto")
    case "noPurchasePrice":
      return t("commodities:filter.missingOptions.noPurchasePrice")
    case "noPurchaseDate":
      return t("commodities:filter.missingOptions.noPurchaseDate")
  }
}

function MissingFilterMenu({
  missing,
  onToggle,
}: {
  missing: Record<MissingFilter, boolean>
  onToggle: (key: MissingFilter) => void
}) {
  const { t } = useTranslation()
  const active = MISSING_FILTERS.filter((key) => missing[key]).length
  return (
    <DropdownMenu>
      <DropdownMenuTrigger asChild>
        <Button
          variant={active > 0 ? "default" : "outline"}
          size="sm"
          className="gap-1.5"
          data-testid="commodities-filter-missing"
        >
          <ListFilter className="size-3.5" aria-hidden="true" />
          {t("commodities:filter.missing")}
          {active > 0 ? (
            <Badge variant="secondary" className="ml-0.5 h-4 px-1 text-xs">
              {active}
            </Badge>
          ) : null}
          <ChevronDown className="size-3.5" aria-hidden="true" />
        </Button>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="start" className="w-52">
        <DropdownMenuLabel>{t("commodities:filter.missing")}</DropdownMenuLabel>
        <DropdownMenuSeparator />
        {MISSING_FILTERS.map((key) => (
          <DropdownMenuCheckboxItem
            key={key}
            checked={missing[key]}
            onCheckedChange={() => onToggle(key)}
            data-testid={`commodities-filter-missing-${key}`}
          >
            {missingFilterLabel(t, key)}
          </DropdownMenuCheckboxItem>
        ))}
      </DropdownMenuContent>
    </DropdownMenu>
  )
}

// Keep saved views mounted when the initial response is empty. A group can
// have saved searches before its first item or after its last one is deleted.
// Below `sm` the filters move into a panel, the sort and the layout share
// one menu, and chips under the bar name the applied filters, so the first
// item stays in view on a phone (#3298). Both layouts are one tree: the
// search box and saved views keep their place when a phone turns sideways,
// and with it the focus, the typed search and an open saved view dialog.
function Toolbar(props: ToolbarProps) {
  const { t } = useTranslation()
  const filtersRef = useRef<HTMLButtonElement>(null)
  const { phone, first } = props
  let filters: ReactNode = null
  let layout: ReactNode = null
  if (!first) {
    filters = phone ? (
      <FiltersPanel {...props} triggerRef={filtersRef} />
    ) : (
      <FilterControls {...props} />
    )
    layout = phone ? <ViewOptionsMenu {...props} /> : <LayoutToggles {...props} />
  }
  return (
    <div
      className={cn("flex min-w-0 gap-2", phone ? "flex-col" : "flex-wrap items-center")}
      data-testid="commodities-toolbar"
    >
      {!first && <SearchBox {...props} />}
      {/* On a wide screen the row's parts flow in the toolbar itself. */}
      <div
        className={phone ? "flex min-w-0 flex-wrap items-center gap-2" : "contents"}
        data-testid={phone ? "commodities-phone-controls" : undefined}
      >
        {filters}
        {!first && !phone && props.hasFilters ? (
          <Button
            variant="ghost"
            size="sm"
            onClick={props.onClearFilters}
            data-testid="commodities-clear-filters"
          >
            {t("commodities:filter.clear")}
          </Button>
        ) : null}
        <div
          className={cn(
            "ml-auto flex max-w-full items-center gap-1",
            phone ? "min-w-0" : "flex-wrap justify-end"
          )}
        >
          {!first && props.columnsMenu}
          {props.savedViews}
          {layout}
        </div>
      </div>
      {!first && phone ? (
        <ActiveFilterChips
          conditions={props.conditions}
          onRemove={props.onRemoveCondition}
          onClearAll={props.onClearFilters}
          fallbackFocus={filtersRef}
        />
      ) : null}
    </div>
  )
}

function SearchBox(props: ToolbarProps) {
  const { t } = useTranslation()
  return (
    <search
      aria-label={t("commodities:list.searchLabel")}
      className="relative min-w-[min(100%,15rem)] max-w-md flex-1"
    >
      <Search
        className="absolute left-3 top-1/2 -translate-y-1/2 size-4 text-muted-foreground"
        aria-hidden="true"
      />
      <Input
        type="search"
        aria-label={t("commodities:list.searchLabel")}
        placeholder={t("commodities:list.searchPlaceholder")}
        value={props.searchInput}
        onChange={(e) => props.onSearchInput(e.target.value)}
        className="pr-10 pl-9"
        data-testid="commodities-search"
      />
      {/* The searchable fields are in the help, the next stop after the
          field, and not in the field's description, which a screen reader
          reads every time the field gets the focus (#3400). */}
      <Popover>
        <PopoverTrigger asChild>
          <Button
            type="button"
            variant="ghost"
            size="icon"
            className="absolute top-1/2 right-0.5 size-8 -translate-y-1/2 text-muted-foreground"
            aria-label={t("commodities:list.searchHelp")}
            data-testid="commodities-search-help"
          >
            <CircleHelp className="size-4" aria-hidden="true" />
          </Button>
        </PopoverTrigger>
        <PopoverContent
          align="end"
          className="max-w-[calc(100vw-2rem)] text-sm"
          aria-label={t("commodities:list.searchHelp")}
        >
          {t("commodities:list.searchFields")}
        </PopoverContent>
      </Popover>
    </search>
  )
}

// The filters, in the toolbar on a wide screen and in the panel on a phone.
// The panel leaves the sort out: the phone bar has its own sort menu.
function FilterControls(props: ToolbarProps & { inPanel?: boolean }) {
  const { t } = useTranslation()
  // With a location picked, the area filter offers that location's areas,
  // and the area picked before, so it can be cleared.
  const areaOptions = props.locationId
    ? props.areas.filter((a) => a.location_id === props.locationId || a.id === props.areaId)
    : props.areas
  return (
    <>
      <DropdownMenu>
        <DropdownMenuTrigger asChild>
          <Button
            variant={props.types.length > 0 ? "default" : "outline"}
            size="sm"
            className="gap-1.5"
            data-testid="commodities-filter-type"
          >
            <ListFilter className="size-3.5" aria-hidden="true" />
            {t("commodities:filter.type")}
            {props.types.length > 0 ? (
              <Badge variant="secondary" className="ml-0.5 h-4 px-1 text-xs">
                {props.types.length}
              </Badge>
            ) : null}
            <ChevronDown className="size-3.5" aria-hidden="true" />
          </Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent align="start" className="w-44">
          <DropdownMenuLabel>{t("commodities:filter.type")}</DropdownMenuLabel>
          <DropdownMenuSeparator />
          {props.typeOptions.map(({ slug, label, Icon }) => (
            <DropdownMenuCheckboxItem
              key={slug}
              checked={props.types.includes(slug)}
              onCheckedChange={() => props.onToggleType(slug)}
              data-testid={`commodities-filter-type-${slug}`}
            >
              <Icon aria-hidden="true" />
              {label}
            </DropdownMenuCheckboxItem>
          ))}
        </DropdownMenuContent>
      </DropdownMenu>

      <DropdownMenu>
        <DropdownMenuTrigger asChild>
          <Button
            variant={props.statuses.length > 0 ? "default" : "outline"}
            size="sm"
            className="gap-1.5"
            data-testid="commodities-filter-status"
          >
            <ListFilter className="size-3.5" aria-hidden="true" />
            {t("commodities:filter.status")}
            {props.statuses.length > 0 ? (
              <Badge variant="secondary" className="ml-0.5 h-4 px-1 text-xs">
                {props.statuses.length}
              </Badge>
            ) : null}
            <ChevronDown className="size-3.5" aria-hidden="true" />
          </Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent align="start" className="w-48">
          <DropdownMenuLabel>{t("commodities:filter.status")}</DropdownMenuLabel>
          <DropdownMenuSeparator />
          {COMMODITY_STATUSES.map((s) => (
            <DropdownMenuCheckboxItem
              key={s}
              checked={props.statuses.includes(s)}
              onCheckedChange={() => props.onToggleStatus(s)}
            >
              {t(`commodities:status.${s}`)}
            </DropdownMenuCheckboxItem>
          ))}
        </DropdownMenuContent>
      </DropdownMenu>

      {!props.fixedArea && (
        <>
          <DropdownMenu>
            <DropdownMenuTrigger asChild>
              <Button
                variant={props.locationId ? "default" : "outline"}
                size="sm"
                className="gap-1.5"
                data-testid="commodities-filter-location"
              >
                <ListFilter className="size-3.5" aria-hidden="true" />
                {t("commodities:filter.location")}
                <ChevronDown className="size-3.5" aria-hidden="true" />
              </Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="start" className="w-56">
              <DropdownMenuLabel>{t("commodities:filter.location")}</DropdownMenuLabel>
              <DropdownMenuSeparator />
              <DropdownMenuRadioGroup value={props.locationId} onValueChange={props.onSetLocation}>
                <DropdownMenuRadioItem value="">
                  {t("commodities:filter.locationAll")}
                </DropdownMenuRadioItem>
                {props.locations.map((l) => (
                  <DropdownMenuRadioItem
                    key={l.id}
                    value={l.id ?? ""}
                    data-testid={`commodities-filter-location-${l.id}`}
                  >
                    {l.name}
                  </DropdownMenuRadioItem>
                ))}
              </DropdownMenuRadioGroup>
            </DropdownMenuContent>
          </DropdownMenu>

          <DropdownMenu>
            <DropdownMenuTrigger asChild>
              <Button
                variant={props.areaId ? "default" : "outline"}
                size="sm"
                className="gap-1.5"
                data-testid="commodities-filter-area"
              >
                <ListFilter className="size-3.5" aria-hidden="true" />
                {t("commodities:filter.area")}
                <ChevronDown className="size-3.5" aria-hidden="true" />
              </Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="start" className="w-56">
              <DropdownMenuLabel>{t("commodities:filter.area")}</DropdownMenuLabel>
              <DropdownMenuSeparator />
              <DropdownMenuRadioGroup value={props.areaId} onValueChange={props.onSetArea}>
                <DropdownMenuRadioItem value="">
                  {t("commodities:filter.areaAll")}
                </DropdownMenuRadioItem>
                {areaOptions.map((a) => (
                  <DropdownMenuRadioItem key={a.id} value={a.id ?? ""}>
                    {a.name}
                  </DropdownMenuRadioItem>
                ))}
              </DropdownMenuRadioGroup>
            </DropdownMenuContent>
          </DropdownMenu>
        </>
      )}
      {/* Shown once the group has a seller, or while the URL filters by
        one (a deleted seller's link), so the filter can be cleared. */}
      {props.sellers.length > 0 || props.sellerIds.length > 0 ? (
        <DropdownMenu>
          <DropdownMenuTrigger asChild>
            <Button
              variant={props.sellerIds.length > 0 ? "default" : "outline"}
              size="sm"
              className="gap-1.5"
              data-testid="commodities-filter-seller"
            >
              <ListFilter className="size-3.5" aria-hidden="true" />
              {t("commodities:filter.seller")}
              {props.sellerIds.length > 0 ? (
                <Badge variant="secondary" className="ml-0.5 h-4 px-1 text-xs">
                  {props.sellerIds.length}
                </Badge>
              ) : null}
              <ChevronDown className="size-3.5" aria-hidden="true" />
            </Button>
          </DropdownMenuTrigger>
          <DropdownMenuContent align="start" className="max-h-80 w-56 overflow-y-auto">
            <DropdownMenuLabel>{t("commodities:filter.seller")}</DropdownMenuLabel>
            <DropdownMenuSeparator />
            {props.sellers.map((s) => (
              <DropdownMenuCheckboxItem
                key={s.id}
                checked={props.sellerIds.includes(s.id)}
                onCheckedChange={() => props.onToggleSeller(s.id)}
              >
                <span className="truncate">{s.name}</span>
              </DropdownMenuCheckboxItem>
            ))}
            {props.sellerIds
              .filter((id) => !props.sellers.some((s) => s.id === id))
              .map((id) => (
                <DropdownMenuCheckboxItem
                  key={id}
                  checked
                  onCheckedChange={() => props.onToggleSeller(id)}
                >
                  <span className="truncate italic text-muted-foreground in-data-[highlighted]:text-current">
                    {t("commodities:filter.sellerUnknown")}
                  </span>
                </DropdownMenuCheckboxItem>
              ))}
          </DropdownMenuContent>
        </DropdownMenu>
      ) : null}

      <DropdownMenu>
        <DropdownMenuTrigger asChild>
          <Button
            variant={props.warrantyFilter.length > 0 ? "default" : "outline"}
            size="sm"
            className="gap-1.5"
            data-testid="commodities-filter-warranty"
          >
            <ListFilter className="size-3.5" aria-hidden="true" />
            {t("commodities:filter.warranty")}
            {props.warrantyFilter.length > 0 ? (
              <Badge variant="secondary" className="ml-0.5 h-4 px-1 text-xs">
                {props.warrantyFilter.length}
              </Badge>
            ) : null}
            <ChevronDown className="size-3.5" aria-hidden="true" />
          </Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent align="start" className="w-56">
          <DropdownMenuLabel>{t("commodities:filter.warranty")}</DropdownMenuLabel>
          <DropdownMenuSeparator />
          {/* The options are disjoint ranges of the end date, "Expiring
              soon" named as on the badge: picking the first two lists
              everything covered today. */}
          {COMMODITY_WARRANTY_STATUSES.map((w) => (
            <DropdownMenuCheckboxItem
              key={w}
              checked={props.warrantyFilter.includes(w)}
              onCheckedChange={() => props.onToggleWarranty(w)}
            >
              {t(`commodities:warrantyRange.${w}`)}
            </DropdownMenuCheckboxItem>
          ))}
        </DropdownMenuContent>
      </DropdownMenu>

      <TagFilterMenu
        label={t("commodities:filter.tags")}
        testIdPrefix="commodities-filter-tags"
        tags={props.tagOptions}
        value={props.tagFilter}
        unreadable={props.tagFilterUnreadable}
        onChange={props.onSetTagFilter}
        counts={props.tagCounts?.tags}
        untaggedCount={props.tagCounts?.untagged}
        allowExclude
        allowMode
        allowUntagged
        onOpenChange={props.onTagMenuOpenChange}
      />

      {/* Shown once the group has a custom field, or while the URL has a
        condition (on a deleted field), so it can be removed. */}
      {(props.customFields?.length ?? 0) > 0 || props.customFieldConditions.length > 0 ? (
        <CustomFieldFilterMenu
          fields={props.customFields}
          conditions={props.customFieldConditions}
          onChange={props.onSetCustomFieldConditions}
        />
      ) : null}

      <Button
        type="button"
        variant={props.lentOutOnly ? "default" : "outline"}
        size="sm"
        className="gap-1.5"
        onClick={props.onToggleLentOut}
        aria-pressed={props.lentOutOnly}
        data-testid="commodities-filter-lent-out"
      >
        <ListFilter className="size-3.5" aria-hidden="true" />
        {t("commodities:filter.lentOut")}
      </Button>

      {!props.fixedArea && (
        <Button
          type="button"
          variant={props.unassignedOnly ? "default" : "outline"}
          size="sm"
          className="gap-1.5"
          onClick={props.onToggleUnassigned}
          aria-pressed={props.unassignedOnly}
          data-testid="commodities-filter-unassigned"
        >
          <MapPinOff className="size-3.5" aria-hidden="true" />
          {t("commodities:filter.unassigned")}
        </Button>
      )}
      <MissingFilterMenu missing={props.missing} onToggle={props.onToggleMissing} />

      {props.inPanel ? null : <SortMenu {...props} />}

      <Button
        variant={props.includeInactive ? "secondary" : "ghost"}
        size="sm"
        className="gap-1.5"
        onClick={props.onToggleInactive}
        data-testid="commodities-toggle-inactive"
      >
        {props.includeInactive ? (
          <Eye className="size-3.5" aria-hidden="true" />
        ) : (
          <EyeOff className="size-3.5" aria-hidden="true" />
        )}
        {props.includeInactive
          ? t("commodities:filter.inactiveShown")
          : t("commodities:filter.inactiveHidden")}
      </Button>
    </>
  )
}

// The name of the custom field the list is sorted by. A sort by a field
// the group no longer has falls back to name on the server; the menus say
// which field it was.
function sortFieldLabel(t: ReturnType<typeof useTranslation>["t"], props: ToolbarProps) {
  if (!props.customFieldSort) return ""
  return (
    props.customFields?.find((f) => f.id === props.customFieldSort)?.name ??
    (props.customFields
      ? t("customFields:filter.deletedField")
      : t("customFields:filter.someField"))
  )
}

function SortMenu(props: ToolbarProps) {
  const { t } = useTranslation()
  const sortableFields = (props.customFields ?? []).filter(isSortableField)
  const fieldLabel = sortFieldLabel(t, props)
  return (
    <DropdownMenu>
      <DropdownMenuTrigger asChild>
        <Button variant="outline" size="sm" className="gap-1.5" data-testid="commodities-sort">
          <ArrowUpDown className="size-3.5" aria-hidden="true" />
          {props.customFieldSort ? (
            <span className="max-w-32 truncate">{fieldLabel}</span>
          ) : (
            t(`commodities:sort.${props.sort}`)
          )}
          {props.sortDesc ? (
            <span aria-hidden="true" className="text-xs">
              ↓
            </span>
          ) : (
            <span aria-hidden="true" className="text-xs">
              ↑
            </span>
          )}
          <ChevronDown className="size-3.5" aria-hidden="true" />
        </Button>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="start" className="w-48">
        <DropdownMenuLabel>{t("commodities:sort.label")}</DropdownMenuLabel>
        <DropdownMenuSeparator />
        {COMMODITY_SORT_OPTIONS.map((f) => (
          <DropdownMenuCheckboxItem
            key={f}
            checked={!props.customFieldSort && props.sort === f}
            onCheckedChange={() => props.onSetSort(f)}
          >
            {t(`commodities:sort.${f}`)}
          </DropdownMenuCheckboxItem>
        ))}
        {sortableFields.length > 0 ? (
          <>
            <DropdownMenuSeparator />
            <DropdownMenuLabel>{t("customFields:sort.label")}</DropdownMenuLabel>
            {sortableFields.map((f) => (
              <DropdownMenuCheckboxItem
                key={f.id}
                checked={props.customFieldSort === f.id}
                onCheckedChange={() => props.onSetCustomFieldSort(f)}
                data-testid={`commodities-sort-cf-${f.id}`}
              >
                <span className="truncate">{f.name}</span>
              </DropdownMenuCheckboxItem>
            ))}
          </>
        ) : null}
      </DropdownMenuContent>
    </DropdownMenu>
  )
}

function useViewModes(): { mode: ViewMode; label: string; Icon: LucideIcon }[] {
  const { t } = useTranslation()
  return [
    { mode: "grid", label: t("commodities:list.viewGrid"), Icon: LayoutGrid },
    { mode: "compact", label: t("commodities:list.viewCompact"), Icon: LayoutList },
    { mode: "list", label: t("commodities:list.viewList"), Icon: List },
  ]
}

function LayoutToggles(props: ToolbarProps) {
  const modes = useViewModes()
  return modes.map(({ mode, label, Icon }) => (
    <Button
      key={mode}
      variant={props.viewMode === mode ? "secondary" : "ghost"}
      size="icon"
      className="size-8"
      onClick={() => props.onSetViewMode(mode)}
      aria-label={label}
      aria-pressed={props.viewMode === mode}
      title={label}
      data-testid={`commodities-view-${mode}`}
    >
      <Icon className="size-4" aria-hidden="true" />
    </Button>
  ))
}

// The phone's filter panel: a bottom sheet with the same filter menus as the
// wide toolbar. Filters apply as they are picked; the footer says how many
// items match. Back closes it and stays on the list, with the filters picked
// in it: they replace the list's URL while it is open.
function FiltersPanel({
  triggerRef,
  ...props
}: ToolbarProps & { triggerRef: RefObject<HTMLButtonElement | null> }) {
  const { t } = useTranslation()
  const [open, setOpen] = useState(false)
  useCloseOnHistoryBack(open, () => setOpen(false), { keepLocation: true })
  const doneRef = useRef<HTMLButtonElement>(null)
  const count = props.conditions.length
  return (
    <Sheet open={open} onOpenChange={setOpen}>
      <SheetTrigger asChild>
        <Button
          ref={triggerRef}
          type="button"
          variant={count > 0 ? "secondary" : "outline"}
          size="sm"
          data-testid="commodities-toggle-filters"
        >
          <ListFilter className="size-4" aria-hidden="true" />
          {t("commodities:filter.filters")}
          {count > 0 ? (
            <>
              <Badge aria-hidden="true" className="ml-0.5 h-4 px-1 text-xs">
                {count}
              </Badge>
              {/* The space keeps the name "Filters 2 filters applied" in
                  every accessible name computation. */}{" "}
              <span className="sr-only">{t("commodities:filter.applied", { count })}</span>
            </>
          ) : null}
        </Button>
      </SheetTrigger>
      <SheetContent
        side="bottom"
        className="max-h-[85dvh] gap-0 rounded-t-xl"
        data-testid="commodities-filters-panel"
      >
        <SheetHeader className="border-b pr-12">
          <SheetTitle>{t("commodities:filter.filters")}</SheetTitle>
          <SheetDescription>{t("commodities:filter.panelDescription")}</SheetDescription>
        </SheetHeader>
        <div className="min-h-0 flex-1 overflow-y-auto p-4">
          <div className="flex flex-wrap gap-2">
            <FilterControls {...props} inPanel />
          </div>
        </div>
        <SheetFooter className="flex-row flex-wrap border-t pb-[max(1rem,env(safe-area-inset-bottom))]">
          {count > 0 ? (
            <Button
              type="button"
              variant="outline"
              className="grow"
              onClick={() => {
                props.onClearFilters()
                // The button goes with the last filter; the focus stays in
                // the panel, on the button that closes it.
                doneRef.current?.focus()
              }}
              data-testid="commodities-filters-panel-clear"
            >
              {t("commodities:filter.clear")}
            </Button>
          ) : null}
          <SheetClose asChild>
            <Button
              ref={doneRef}
              type="button"
              className="grow"
              data-testid="commodities-filters-done"
            >
              {props.resultCount === undefined
                ? t("commodities:filter.showItems")
                : t("commodities:filter.showResults", { count: props.resultCount })}
            </Button>
          </SheetClose>
        </SheetFooter>
      </SheetContent>
    </Sheet>
  )
}

// The phone's sort and layout menu. Picking another field sorts by it in its
// usual direction; the order is a choice of its own.
function ViewOptionsMenu(props: ToolbarProps) {
  const { t } = useTranslation()
  const modes = useViewModes()
  const sortableFields = (props.customFields ?? []).filter(isSortableField)
  const current = props.customFieldSort ? `cf:${props.customFieldSort}` : props.sort
  // A sort by a field that cannot be picked (a deleted one) still shows.
  const unlisted =
    !!props.customFieldSort && !sortableFields.some((f) => f.id === props.customFieldSort)
  const LayoutIcon = modes.find((m) => m.mode === props.viewMode)?.Icon ?? LayoutGrid
  const label = t("commodities:list.sortAndLayout")
  const [open, setOpen] = useState(false)
  // A menu opens on pointerdown. This one is taller than the room under the
  // button, so it opens above it, and the click that ends a tap can land on
  // one of its items and pick it. A touch opens the menu on that click.
  const touch = useRef(false)
  function pickSort(value: string) {
    if (value === current) return
    if (value.startsWith("cf:")) {
      const field = sortableFields.find((f) => `cf:${f.id}` === value)
      if (field) props.onSetCustomFieldSort(field)
      return
    }
    const option = COMMODITY_SORT_OPTIONS.find((f) => f === value)
    if (option) props.onSetSort(option)
  }
  return (
    <DropdownMenu open={open} onOpenChange={setOpen}>
      <DropdownMenuTrigger asChild>
        <Button
          variant="outline"
          size="sm"
          aria-label={label}
          title={label}
          data-testid="commodities-view-options"
          onPointerDown={(event) => {
            touch.current = event.pointerType !== "mouse"
            if (touch.current) event.preventDefault()
          }}
          onKeyDown={() => {
            touch.current = false
          }}
          onClick={() => {
            if (touch.current) setOpen((value) => !value)
            touch.current = false
          }}
        >
          <ArrowUpDown className="size-3.5" aria-hidden="true" />
          <LayoutIcon className="size-3.5" aria-hidden="true" />
          <ChevronDown className="size-3.5" aria-hidden="true" />
        </Button>
      </DropdownMenuTrigger>
      <DropdownMenuContent
        align="end"
        className="max-h-(--radix-dropdown-menu-content-available-height) w-64 overflow-y-auto"
      >
        <DropdownMenuLabel>{t("commodities:sort.label")}</DropdownMenuLabel>
        <DropdownMenuRadioGroup value={current} onValueChange={pickSort}>
          {COMMODITY_SORT_OPTIONS.map((f) => (
            <DropdownMenuRadioItem key={f} value={f} data-testid={`commodities-sort-option-${f}`}>
              {t(`commodities:sort.${f}`)}
            </DropdownMenuRadioItem>
          ))}
          {sortableFields.length > 0 || unlisted ? (
            <>
              <DropdownMenuSeparator />
              <DropdownMenuLabel>{t("customFields:sort.label")}</DropdownMenuLabel>
              {sortableFields.map((f) => (
                <DropdownMenuRadioItem
                  key={f.id}
                  value={`cf:${f.id}`}
                  data-testid={`commodities-sort-cf-${f.id}`}
                >
                  <span className="truncate">{f.name}</span>
                </DropdownMenuRadioItem>
              ))}
              {unlisted ? (
                <DropdownMenuRadioItem value={current} disabled>
                  <span className="truncate">{sortFieldLabel(t, props)}</span>
                </DropdownMenuRadioItem>
              ) : null}
            </>
          ) : null}
        </DropdownMenuRadioGroup>
        <DropdownMenuSeparator />
        <DropdownMenuLabel>{t("commodities:sort.order")}</DropdownMenuLabel>
        <DropdownMenuRadioGroup
          value={props.sortDesc ? "desc" : "asc"}
          onValueChange={(v) => props.onSetSortDesc(v === "desc")}
        >
          <DropdownMenuRadioItem value="asc" data-testid="commodities-sort-asc">
            {t("commodities:sort.ascending")}
          </DropdownMenuRadioItem>
          <DropdownMenuRadioItem value="desc" data-testid="commodities-sort-desc">
            {t("commodities:sort.descending")}
          </DropdownMenuRadioItem>
        </DropdownMenuRadioGroup>
        <DropdownMenuSeparator />
        <DropdownMenuLabel>{t("commodities:list.layout")}</DropdownMenuLabel>
        <DropdownMenuRadioGroup
          value={props.viewMode}
          onValueChange={(v) => {
            if (isViewMode(v)) props.onSetViewMode(v)
          }}
        >
          {modes.map(({ mode, label, Icon }) => (
            <DropdownMenuRadioItem key={mode} value={mode} data-testid={`commodities-view-${mode}`}>
              <Icon aria-hidden="true" />
              {label}
            </DropdownMenuRadioItem>
          ))}
        </DropdownMenuRadioGroup>
        {props.columnsItems ? (
          <>
            <DropdownMenuSeparator />
            {props.columnsItems}
          </>
        ) : null}
      </DropdownMenuContent>
    </DropdownMenu>
  )
}

// ---- Loading / Empty ----------------------------------------------------

function ListLoading({ viewMode }: { viewMode: ViewMode }) {
  if (viewMode === "grid") return <CommodityPhotoGridSkeleton />
  if (viewMode === "list") {
    return (
      <Card className="overflow-hidden p-0" data-testid="commodities-loading">
        <ul>
          {Array.from({ length: 5 }).map((_, i) => (
            <li key={i}>
              {i > 0 ? <Separator /> : null}
              <div className="flex items-center gap-3 px-5 py-3.5">
                <Skeleton className="size-9 rounded-lg" />
                <div className="flex-1 space-y-1.5">
                  <Skeleton className="h-3 w-full max-w-40" />
                  <Skeleton className="h-3 w-full max-w-24" />
                </div>
                <Skeleton className="h-3 w-full max-w-20" />
              </div>
            </li>
          ))}
        </ul>
      </Card>
    )
  }
  return (
    <div
      className="grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-3"
      data-testid="commodities-loading"
    >
      {Array.from({ length: 6 }).map((_, i) => (
        <Card key={i}>
          <CardHeader>
            <Skeleton className="size-9 rounded-lg" />
            <Skeleton className="mt-2 h-4 w-32" />
            <Skeleton className="h-3 w-full max-w-24" />
          </CardHeader>
          <CardContent>
            <div className="flex justify-between">
              <Skeleton className="h-3 w-full max-w-20" />
              <Skeleton className="h-3 w-12" />
            </div>
          </CardContent>
        </Card>
      ))}
    </div>
  )
}

interface EmptyStateProps {
  inArea: boolean
  hasFilters: boolean
  onClear: () => void
}

function EmptyState({ inArea, hasFilters, onClear }: EmptyStateProps) {
  const { t } = useTranslation()
  if (hasFilters) {
    return (
      <Card data-testid="commodities-empty-filtered">
        <CardHeader>
          <CardTitle>{t("commodities:list.emptyFilteredTitle")}</CardTitle>
          <CardDescription>{t("commodities:list.emptyFilteredDescription")}</CardDescription>
        </CardHeader>
        <CardContent>
          <Button variant="outline" onClick={onClear}>
            {t("commodities:filter.clear")}
          </Button>
        </CardContent>
      </Card>
    )
  }
  return (
    <Card data-testid="commodities-empty">
      <CardHeader>
        <CardTitle>
          {inArea ? t("locations:areaDetail.items.empty") : t("commodities:list.emptyTitle")}
        </CardTitle>
        <CardDescription>
          {inArea ? t("locations:areaDetail.items.guide") : t("commodities:list.emptyDescription")}
        </CardDescription>
      </CardHeader>
    </Card>
  )
}

// ---- Grid + Table -------------------------------------------------------

interface CommoditiesGridProps {
  rows: Commodity[]
  slug?: string
  // The list the rows belong to; item links carry it in `?from=`.
  listContext: ListContext
  selected: ReadonlySet<string>
  onToggleSelected: (id: string) => void
  areaName: (id?: string) => string
  // The icon of an item type, by slug.
  typeIcon: (type?: string) => LucideIcon | undefined
  // Resolves a stored tag slug to the tag's label (slug while unknown).
  tagLabel: (slug: string) => string
  // Resolves a stored tag slug to its label and color.
  resolveTag: (slug: string) => ResolvedTag
  // Where a tag on a row links to.
  tagHref: (tagSlug: string) => string | undefined
  currency: string
  // Map of commodity_id → open-loan count (#1452). Rows with count > 0
  // render a "Lent out" pill. Empty / missing keys mean "not lent" so
  // the parent can pass a stale map without flicker while the loan
  // counts query refetches in the background.
  loanCounts?: Record<string, number>
  // Map of commodity_id → open-service count (#1508). Same flicker-free
  // semantics as loanCounts. Rendered as a separate "In service" pill —
  // an item can technically only be in one holding kind at a time
  // (cross-kind invariant), but we render whichever the BE reports.
  serviceCounts?: Record<string, number>
  // Per commodity id, why it matched the search text (meta.matches).
  // Empty without a search.
  matches?: Record<string, CommoditySearchMatch[]>
}

function CommoditiesGrid({
  variant,
  rows,
  slug,
  listContext,
  selected,
  onToggleSelected,
  areaName,
  typeIcon,
  tagLabel,
  resolveTag,
  tagHref,
  currency,
  loanCounts,
  serviceCounts,
  matches,
}: CommoditiesGridProps & { variant: "photo" | "compact" }) {
  const cards = rows.map((row) => {
    const props: CommodityCardProps = {
      row,
      slug,
      listContext,
      selected: selected.has(row.id ?? ""),
      onToggleSelected,
      areaName,
      typeIcon,
      tagLabel,
      resolveTag,
      tagHref,
      currency,
      lent: (loanCounts?.[row.id ?? ""] ?? 0) > 0,
      inService: (serviceCounts?.[row.id ?? ""] ?? 0) > 0,
      match: primarySearchMatch(matches?.[row.id ?? ""]),
    }
    return variant === "photo" ? (
      <CommodityPhotoCard key={row.id} {...props} />
    ) : (
      <CommodityCompactCard key={row.id} {...props} />
    )
  })
  if (variant === "photo") {
    return (
      <CommodityPhotoGrid data-testid="commodities-grid" data-view="grid">
        {cards}
      </CommodityPhotoGrid>
    )
  }
  return (
    <div className="@container">
      <div
        className="grid grid-cols-1 gap-2 @2xl:grid-cols-2 @5xl:grid-cols-3 @7xl:grid-cols-4"
        data-testid="commodities-grid"
        data-view="compact"
      >
        {cards}
      </div>
    </div>
  )
}

interface CommoditiesTableProps extends CommoditiesGridProps {
  onToggleSelectAll: () => void
  // The custom fields shown as columns, in order.
  columns: readonly CustomField[]
  // Names of the items link values point at (meta.linked_items).
  linkedItems?: Record<string, LinkedItemSummary>
}

function CommoditiesTable({
  rows,
  slug,
  listContext,
  selected,
  onToggleSelected,
  onToggleSelectAll,
  areaName,
  typeIcon,
  tagLabel,
  currency,
  loanCounts,
  serviceCounts,
  matches,
  columns,
  linkedItems,
}: CommoditiesTableProps) {
  const { t } = useTranslation()
  const allSelected = rows.length > 0 && rows.every((r) => selected.has(r.id ?? ""))
  // Match header and row tracks to the table's available width. Below
  // 48rem the area and badges sit below the name. Extra columns that
  // cannot fit move into a labeled grid in each row, with the full value.
  const inlineFields = columns.length <= 2
  const tracks = cn(
    "grid grid-cols-[1.25rem_minmax(0,1fr)_5rem] items-center gap-2 px-2 [overflow-wrap:anywhere]",
    "@lg:grid-cols-[1.25rem_minmax(0,1fr)_7rem_5rem] @lg:gap-3 @lg:px-4",
    "@3xl:grid-cols-[1.25rem_minmax(0,2fr)_minmax(0,1fr)_minmax(0,1fr)_7rem_5rem]",
    columns.length === 1 &&
      "@5xl:grid-cols-[1.25rem_minmax(0,2fr)_repeat(3,minmax(0,1fr))_7rem_5rem]",
    columns.length === 2 &&
      "@5xl:grid-cols-[1.25rem_minmax(0,2fr)_repeat(4,minmax(0,1fr))_7rem_5rem]"
  )
  return (
    <Card className="@container min-w-0 gap-0 p-0" data-testid="commodities-table">
      <div
        className={cn(
          tracks,
          "border-b py-2 text-xs font-medium tracking-wide text-muted-foreground uppercase"
        )}
      >
        <Checkbox
          checked={allSelected}
          onCheckedChange={onToggleSelectAll}
          aria-label={t("commodities:list.selectAll")}
          className="relative size-5 after:absolute after:-inset-2"
        />
        <span className="@lg:pl-11">{t("commodities:list.headerName")}</span>
        <span className="hidden @3xl:block">{t("commodities:list.headerArea")}</span>
        <span className="hidden @3xl:block">{t("commodities:list.headerStatus")}</span>
        {inlineFields &&
          columns.map((f) => (
            <span key={f.id} className="hidden @5xl:block">
              {f.name}
            </span>
          ))}
        <span className="hidden text-right @lg:block">{t("commodities:list.headerValue")}</span>
      </div>
      <ul className="divide-y">
        {rows.map((row) => {
          const id = row.id ?? ""
          const href = slug && id ? commodityHref(slug, id, listContext) : "#"
          const price = formatPrice(row.current_price, currency, "—", formatCurrency)
          const subtitle = brandModelText(row) || row.short_name
          const area = areaName(row.area_id)
          return (
            <li
              key={id}
              data-testid="commodity-row"
              data-commodity-id={id}
              className={cn(tracks, "relative py-2 transition-colors hover:bg-muted/50")}
            >
              <CommodityPreviewLink href={href} name={row.name} row />
              <Checkbox
                checked={selected.has(id)}
                onCheckedChange={() => onToggleSelected(id)}
                aria-label={t("commodities:list.selectItem", { name: row.name ?? "" })}
                data-testid="commodity-row-select"
                className="relative z-10 size-5 after:absolute after:-inset-2"
              />
              <div className="pointer-events-none flex min-w-0 items-center gap-2">
                <div className="hidden shrink-0 @lg:block">
                  <CommodityThumb
                    cover={row.cover}
                    type={row.type}
                    icon={typeIcon(row.type)}
                    name={row.name}
                    size={36}
                    testId="commodity-row-thumb"
                  />
                </div>
                <div className="min-w-0 space-y-0.5">
                  <p className="text-sm font-medium" data-testid="commodity-row-title">
                    {row.name}
                  </p>
                  {subtitle && subtitle !== row.name ? (
                    <p
                      className="text-xs text-muted-foreground"
                      data-testid="commodity-row-subtitle"
                    >
                      {subtitle}
                    </p>
                  ) : null}
                  <SearchMatchHint
                    match={primarySearchMatch(matches?.[id])}
                    tagLabel={tagLabel}
                    className="whitespace-normal"
                  />
                  {area && <p className="text-xs text-muted-foreground @3xl:hidden">{area}</p>}
                  <p className="text-xs font-medium tabular-nums @lg:hidden">{price}</p>
                </div>
              </div>
              <span className="pointer-events-none hidden text-xs text-muted-foreground @3xl:block">
                {area || "—"}
              </span>
              <div className="pointer-events-none col-start-2 row-start-2 @lg:pl-11 @3xl:col-start-auto @3xl:row-start-auto @3xl:pl-0 empty:hidden @3xl:empty:block">
                <CommodityBadges
                  row={row}
                  lent={(loanCounts?.[id] ?? 0) > 0}
                  inService={(serviceCounts?.[id] ?? 0) > 0}
                  table
                />
              </div>
              {!!columns.length && (
                <dl
                  className={cn(
                    "pointer-events-none order-last col-span-full grid min-w-0 gap-2 border-t border-dashed pt-2 text-xs @sm:grid-cols-2 @3xl:grid-cols-3",
                    inlineFields && "@5xl:order-none @5xl:contents"
                  )}
                >
                  {columns.map((f) => {
                    const raw = (row.custom_fields as Record<string, unknown> | undefined)?.[f.id]
                    return (
                      <div key={f.id} className="min-w-0">
                        <dt
                          className={cn(
                            "font-medium text-muted-foreground",
                            inlineFields && "@5xl:sr-only"
                          )}
                          data-testid={`commodities-column-header-${f.id}`}
                        >
                          {f.name}
                        </dt>
                        <dd
                          className="[&>span]:max-w-full"
                          data-testid={`commodity-row-cf-${f.id}`}
                        >
                          {raw == null ? (
                            "—"
                          ) : (
                            <CustomFieldValue field={f} raw={raw} linkedItems={linkedItems} plain />
                          )}
                        </dd>
                      </div>
                    )
                  })}
                </dl>
              )}
              <span className="pointer-events-none hidden text-right text-sm font-medium tabular-nums @lg:block">
                {price}
              </span>
              <CommodityPageLink href={href} name={row.name} />
            </li>
          )
        })}
      </ul>
    </Card>
  )
}

// ---- Page size -----------------------------------------------------------

function PageSizeSelect({
  value,
  onChange,
}: {
  value: CommoditiesPageSize
  onChange: (size: CommoditiesPageSize) => void
}) {
  const { t } = useTranslation()
  const labelId = useId()
  return (
    <div className="flex min-w-0 flex-wrap items-center justify-center gap-2 text-sm text-muted-foreground">
      <span id={labelId}>{t("commodities:list.pageSize")}</span>
      <Select
        value={String(value)}
        onValueChange={(v) => {
          const size = parsePageSize(v)
          if (size) onChange(size)
        }}
      >
        <SelectTrigger
          size="sm"
          className="w-20"
          aria-labelledby={labelId}
          data-testid="commodities-page-size"
        >
          <SelectValue />
        </SelectTrigger>
        <SelectContent>
          {COMMODITIES_PAGE_SIZES.map((size) => (
            <SelectItem key={size} value={String(size)}>
              {size}
            </SelectItem>
          ))}
        </SelectContent>
      </Select>
    </div>
  )
}
