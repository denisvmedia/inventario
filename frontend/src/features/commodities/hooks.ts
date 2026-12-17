import { useEffect, useRef } from "react"
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query"

import { useCurrentGroup, useOptionalCurrentGroup } from "@/features/group/GroupContext"
import { invalidateItemCounts } from "./invalidateItemCounts"
import { sellerKeys } from "@/features/sellers/keys"
import { tagKeys } from "@/features/tags/keys"
import { useInvalidateTrash } from "@/features/trash/hooks"
import { useUtcDay } from "@/hooks/useUtcDay"

import {
  bulkDeleteCommodities,
  bulkMoveCommodities,
  bulkUpdateCommodities,
  createCommodity,
  deleteCommodity,
  getCommoditiesValue,
  getCommodity,
  getCommodityCounts,
  getCommodityTagCounts,
  isCommodityRevisionConflict,
  listCommodities,
  listCommodityBrands,
  listCommodityEvents,
  setCommodityCover,
  tagCountsOptions,
  updateCommodity,
  type CommoditiesValue,
  type Commodity,
  type CommodityCounts,
  type CommodityBulkPatch,
  type CommodityBulkResult,
  type CommodityCover,
  type CommodityEvent,
  type CommodityEventKind,
  type CommodityMeta,
  type CommoditySelection,
  type CreateCommodityRequest,
  type LinkedItemSummary,
  type ListCommoditiesOptions,
  type UpdateCommodityRequest,
} from "./api"
import {
  bulkMoveCommoditiesToGroup,
  moveCommodityToGroup,
  type CommodityGroupMoveResult,
  type MoveCommodityToGroupRequest,
} from "./api"
import { commodityKeys } from "./keys"
import type { CommoditySearchMatch } from "./query"

interface QueryOptions {
  // Gate the query — typically the caller wires this to
  // `!!currentGroup` so the request doesn't fire before the
  // GroupProvider has populated the http client's slug slot. Defaults
  // to `true` for non-group-aware callers.
  enabled?: boolean
}

// Fetches commodities for the active group with full filter/sort/search
// support. The dashboard (#1408) calls this with `{}` for the default
// "active items, name asc" view. The items list page (#1410) wires
// every toolbar control through the same call.
export function useCommodities(opts: ListCommoditiesOptions = {}, query: QueryOptions = {}) {
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  const enabled = query.enabled ?? true
  // `covers` is additive (#1370): existing consumers destructure only
  // `commodities` / `total`, so surfacing the per-id cover map alongside
  // them is non-breaking. The insurance report's Location mode reads it
  // to render each item's cover thumbnail.
  return useQuery<{
    commodities: Commodity[]
    total: number
    covers: Record<string, CommodityCover>
    matches: Record<string, CommoditySearchMatch[]>
    selectionDigest: string
    linkedItems: Record<string, LinkedItemSummary>
  }>({
    queryKey: commodityKeys.list(slug, opts),
    queryFn: ({ signal }) => listCommodities({ ...opts, signal }),
    enabled,
    placeholderData: (prev) => prev,
  })
}

// useCommodityTagCounts counts the items per tag for the tag picker of the
// items list: the query of opts with its tag filter set aside. Pass
// enabled=false until the picker opens.
export function useCommodityTagCounts(opts: ListCommoditiesOptions, query: QueryOptions = {}) {
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  const keyOpts = tagCountsOptions(opts)
  return useQuery({
    queryKey: commodityKeys.tagCounts(slug, keyOpts),
    queryFn: ({ signal }) => getCommodityTagCounts({ ...keyOpts, signal }),
    enabled: (query.enabled ?? true) && slug.length > 0,
    placeholderData: (prev) => prev,
  })
}

// How many brand suggestions the brand input shows.
export const BRAND_SUGGESTION_LIMIT = 6

// useCommodityBrands loads the brands the group's items carry that contain
// query, most used first, for the brand input's suggestions. Pass
// enabled=false while there is nothing to suggest for. Outside a group (the
// anonymous first-item dialog) it suggests nothing.
export function useCommodityBrands(query: string, options: QueryOptions = {}) {
  const slug = useOptionalCurrentGroup()?.currentGroup?.slug ?? ""
  return useQuery({
    queryKey: commodityKeys.brands(slug, query),
    queryFn: ({ signal }) => listCommodityBrands(query, BRAND_SUGGESTION_LIMIT, signal),
    enabled: (options.enabled ?? true) && slug.length > 0,
    placeholderData: (prev) => prev,
    staleTime: 30_000,
  })
}

// Page size to request per loop iteration. The list endpoint caps
// `per_page` at 100 (apiserver `parsePagination`: values >100 fall back to
// the default 50), so 100 is the largest honored page and the minimum
// number of round-trips.
const ALL_COMMODITIES_PAGE_SIZE = 100
// Defensive ceiling so a misbehaving endpoint (e.g. one that never returns
// a short page) can't spin forever — 100 pages × 100 rows = 10k items.
const ALL_COMMODITIES_MAX_PAGES = 100

// Fetches EVERY commodity for the active group by paging the list endpoint
// in 100-row batches and accumulating the rows + merging the per-id cover
// map. `useCommodities({ perPage: 1000 })` silently truncates at the BE's
// 100-cap, which would give an insurance report incomplete location lists
// and wrong per-location totals (#1370 review). This hook loops until a
// page returns fewer than a full batch OR the accumulated count reaches the
// reported `total`. Returns the same `{ commodities, total, covers }` shape
// as a single `listCommodities` call so consumers don't special-case it.
export function useAllCommodities(opts: ListCommoditiesOptions = {}, query: QueryOptions = {}) {
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  const enabled = query.enabled ?? true
  return useQuery<{
    commodities: Commodity[]
    total: number
    covers: Record<string, CommodityCover>
  }>({
    queryKey: commodityKeys.allList(slug, opts),
    queryFn: async ({ signal }) => {
      const commodities: Commodity[] = []
      const covers: Record<string, CommodityCover> = {}
      let total = 0
      for (let page = 1; page <= ALL_COMMODITIES_MAX_PAGES; page++) {
        const res = await listCommodities({
          ...opts,
          page,
          perPage: ALL_COMMODITIES_PAGE_SIZE,
          signal,
        })
        commodities.push(...res.commodities)
        Object.assign(covers, res.covers)
        total = res.total
        // Stop on a short (final) page or once we've collected everything
        // the server says exists. The length guard alone would loop one
        // extra empty page when total is an exact multiple of the batch.
        if (res.commodities.length < ALL_COMMODITIES_PAGE_SIZE || commodities.length >= total) {
          break
        }
      }
      return { commodities, total, covers }
    },
    enabled,
    placeholderData: (prev) => prev,
  })
}

// The items a delete of an area or a location acts on: every item in it
// that is not in Trash, drafts and items in an end status included.
// `inactive` is how many of them are drafts or in an end status, the items
// the default item views and the area and location item counts leave out.
export interface ContainerItemCount {
  total: number
  inactive: number
}

export type ContainerItemScope = { areaId: string } | { locationId: string }

// Imperatively fetch the item count of an area or a location from the
// server, for a click handler to await before it picks the delete prompt
// (#2137, #3356). The counts on the location pages read one capped page of
// active items, so they cannot tell an empty container from one whose items
// are inactive or past the cap. The lookups use the query keys of
// `useCommodities({ areaId | locationId, perPage: 1, includeInactive })`, so
// a page that already holds one of them reuses it.
export function useContainerItemCounter() {
  const qc = useQueryClient()
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  const fetchTotal = async (opts: ListCommoditiesOptions): Promise<number> => {
    const res = await qc.fetchQuery({
      queryKey: commodityKeys.list(slug, opts),
      queryFn: ({ signal }) => listCommodities({ ...opts, signal }),
    })
    return res.total
  }
  return async (scope: ContainerItemScope): Promise<ContainerItemCount> => {
    const [total, active] = await Promise.all([
      fetchTotal({ ...scope, perPage: 1, includeInactive: true }),
      fetchTotal({ ...scope, perPage: 1, includeInactive: false }),
    ])
    return { total, inactive: Math.max(0, total - active) }
  }
}

// Fetches the precomputed value totals for the active group's commodities.
export function useCommoditiesValue({ enabled = true }: QueryOptions = {}) {
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  return useQuery<CommoditiesValue>({
    queryKey: commodityKeys.values(slug),
    queryFn: ({ signal }) => getCommoditiesValue(signal),
    enabled,
  })
}

// Fetches the active group's item counts per type and per warranty status.
// The server buckets warranties by its UTC day, so a new UTC day reads them
// again; the counts stay on screen while they reload. The sidebar's totals
// invalidate the whole group on the same day change, and a read already
// under way is kept rather than sent twice.
export function useCommodityCounts({ enabled = true }: QueryOptions = {}) {
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  const client = useQueryClient()
  const day = useUtcDay()
  const lastDay = useRef(day)
  useEffect(() => {
    if (day === lastDay.current) return
    lastDay.current = day
    if (slug) {
      void client.invalidateQueries(
        { queryKey: commodityKeys.counts(slug) },
        { cancelRefetch: false }
      )
    }
  }, [day, client, slug])
  return useQuery<CommodityCounts>({
    queryKey: commodityKeys.counts(slug),
    queryFn: ({ signal }) => getCommodityCounts(signal),
    enabled,
  })
}

interface CommodityEventsOptions {
  page?: number
  perPage?: number
  kinds?: CommodityEventKind[]
}

// Fetches the audit timeline for a commodity (issue #1450). Defaults to
// page 1, per_page=50 — large enough to render the timeline without
// infinite-scrolling while staying under the BE's 100-cap.
export function useCommodityEvents(
  id: string | undefined,
  opts: CommodityEventsOptions = {},
  query: QueryOptions = {}
) {
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  // Gate on currentGroup so the request doesn't fire before the http
  // client's /g/{slug}/ rewrite has been populated — same pattern as
  // useCommodities / useTags / etc. The id check covers callers that
  // pass `undefined` while a sibling query loads.
  const enabled = (query.enabled ?? true) && !!id && !!currentGroup
  return useQuery<{ events: CommodityEvent[]; total: number }>({
    queryKey: commodityKeys.events(slug, id ?? "", {
      page: opts.page,
      perPage: opts.perPage,
      kinds: opts.kinds,
    }),
    queryFn: ({ signal }) => {
      if (!id) throw new Error("useCommodityEvents called without an id")
      return listCommodityEvents(id, { ...opts, signal })
    },
    enabled,
    placeholderData: (prev) => prev,
  })
}

// Fetches a single commodity + its attached file lists.
export function useCommodity(id: string | undefined, { enabled = true }: QueryOptions = {}) {
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  return useQuery<{
    commodity: Commodity
    meta: CommodityMeta
    linkedItems?: Record<string, LinkedItemSummary>
  }>({
    queryKey: commodityKeys.detail(slug, id ?? ""),
    queryFn: ({ signal }) => {
      if (!id) throw new Error("useCommodity called without an id")
      return getCommodity(id, signal)
    },
    enabled: enabled && !!id,
  })
}

// invalidateAll wipes the entire commodities namespace for the active
// group. Used after any mutation — list pages can be sliced by a dozen
// different filter keys, so a focused invalidation would miss the cached
// permutations the user might switch back to.
function useInvalidate() {
  const qc = useQueryClient()
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  return {
    all: () => qc.invalidateQueries({ queryKey: commodityKeys.group(slug) }),
    relatedCounts: () => invalidateItemCounts(qc, slug),
    detail: (id: string) => qc.invalidateQueries({ queryKey: commodityKeys.detail(slug, id) }),
  }
}

// A commodity write can auto-create tags from the text typed in its tag
// field and changes tag usage counts, so it refreshes the group's tag
// queries too (labels on cards, the Tags page).
function useInvalidateTags() {
  const qc = useQueryClient()
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  return () => qc.invalidateQueries({ queryKey: tagKeys.group(slug) })
}

// The Sellers page shows how many items each seller has, so a write that can
// pick, change or clear an item's seller, or move an item to Trash, refreshes
// the group's seller queries too.
function useInvalidateSellers() {
  const qc = useQueryClient()
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  return () => qc.invalidateQueries({ queryKey: sellerKeys.group(slug) })
}

export function useCreateCommodity() {
  const invalidate = useInvalidate()
  const invalidateTags = useInvalidateTags()
  const invalidateSellers = useInvalidateSellers()
  return useMutation<Commodity, Error, CreateCommodityRequest>({
    mutationFn: (req) => createCommodity(req),
    onSuccess: () => {
      invalidate.all()
      invalidateTags()
      invalidateSellers()
    },
  })
}

// The item to write is named with each call, not when the hook is
// rendered: a call that waits for a dialog or an upload still writes the
// item it was started for after the page has moved to another one.
export interface UpdateCommodityVars {
  id: string
  values: UpdateCommodityRequest
}

export function useUpdateCommodity() {
  const qc = useQueryClient()
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  const invalidateTags = useInvalidateTags()
  const invalidateSellers = useInvalidateSellers()
  return useMutation<Commodity, Error, UpdateCommodityVars>({
    mutationFn: ({ id, values }) => updateCommodity(id, values),
    onSuccess: (commodity, { id }) => {
      // Patch the cached detail query in place so the page rerenders
      // immediately with the new values. The detail GET also returns
      // attached file lists in `meta`; preserve whatever was cached
      // there since the update endpoint's response doesn't repopulate
      // it.
      const detailKey = commodityKeys.detail(slug, id)
      const cached = qc.getQueryData<{
        commodity: Commodity
        meta: CommodityMeta
        linkedItems?: Record<string, LinkedItemSummary>
      }>(detailKey)
      qc.setQueryData(detailKey, {
        commodity: { ...commodity, id },
        meta: cached?.meta ?? {},
        linkedItems: cached?.linkedItems,
      })
      qc.invalidateQueries({ queryKey: commodityKeys.group(slug) })
      invalidateTags()
      invalidateSellers()
    },
    onError: (err, { id }) => {
      // The item was written after the values were read: read it again, so
      // the next save starts from it.
      if (isCommodityRevisionConflict(err)) {
        qc.invalidateQueries({ queryKey: commodityKeys.detail(slug, id) })
      }
    },
  })
}

// Deleting moves the item to Trash, so the Trash lists and the storage
// breakdown change with it, and its seller counts one item fewer.
export function useDeleteCommodity() {
  const invalidate = useInvalidate()
  const invalidateTrash = useInvalidateTrash()
  return useMutation<void, Error, string>({
    mutationFn: (id) => deleteCommodity(id),
    onSuccess: () => {
      invalidate.all()
      invalidateTrash()
      invalidate.relatedCounts()
    },
  })
}

// Mutation for setting / clearing the explicit cover-photo override
// (issue #1451 option B). The mutation result patches the cached detail
// query so the hero / cards re-render with the new cover without a
// round-trip; the list cache is invalidated since the resolved cover
// also surfaces under `meta.covers[id]`.
// As with useUpdateCommodity, the item is named with each call.
export function useSetCommodityCover() {
  const qc = useQueryClient()
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  return useMutation<
    { commodity: Commodity; meta: CommodityMeta },
    Error,
    { id: string; fileId: string | null }
  >({
    mutationFn: ({ id, fileId }) => setCommodityCover(id, fileId),
    onSuccess: ({ commodity, meta }, { id }) => {
      const detailKey = commodityKeys.detail(slug, id)
      const cached = qc.getQueryData<{ linkedItems?: Record<string, LinkedItemSummary> }>(detailKey)
      qc.setQueryData(detailKey, {
        commodity: { ...commodity, id },
        meta,
        linkedItems: cached?.linkedItems,
      })
      qc.invalidateQueries({ queryKey: commodityKeys.group(slug) })
    },
  })
}

// The bulk hooks refresh the list when the request settles, failed or
// not: a 409 bulk.selection_changed means the list on screen is out of date.
export function useBulkDeleteCommodities() {
  const invalidate = useInvalidate()
  const invalidateTrash = useInvalidateTrash()
  return useMutation<CommodityBulkResult, Error, CommoditySelection>({
    mutationFn: (selection) => bulkDeleteCommodities(selection),
    onSettled: () => {
      invalidate.all()
      invalidateTrash()
      invalidate.relatedCounts()
    },
  })
}

interface BulkMoveVars {
  selection: CommoditySelection
  areaId: string
}

export function useBulkMoveCommodities() {
  const invalidate = useInvalidate()
  return useMutation<CommodityBulkResult, Error, BulkMoveVars>({
    mutationFn: ({ selection, areaId }) => bulkMoveCommodities(selection, areaId),
    onSettled: () => {
      invalidate.all()
    },
  })
}

interface MoveToGroupVars {
  id: string
  req: MoveCommodityToGroupRequest
}

// Moves one item to another group. Every cached list and item can change
// (the source group loses it, the target group gains it and maybe tags and
// sellers), so everything is read again.
export function useMoveCommodityToGroup() {
  const queryClient = useQueryClient()
  return useMutation<CommodityGroupMoveResult, Error, MoveToGroupVars>({
    mutationFn: ({ id, req }) => moveCommodityToGroup(id, req),
    onSettled: () => queryClient.invalidateQueries(),
  })
}

interface BulkMoveToGroupVars {
  selection: CommoditySelection
  targetGroup: string
  areaId: string
  expectedCurrency?: string
}

export function useBulkMoveCommoditiesToGroup() {
  const queryClient = useQueryClient()
  return useMutation<CommodityBulkResult, Error, BulkMoveToGroupVars>({
    mutationFn: ({ selection, targetGroup, areaId, expectedCurrency }) =>
      bulkMoveCommoditiesToGroup(selection, targetGroup, areaId, expectedCurrency),
    onSettled: () => queryClient.invalidateQueries(),
  })
}

interface BulkUpdateVars {
  selection: CommoditySelection
  patch: CommodityBulkPatch
}

export function useBulkUpdateCommodities() {
  const invalidate = useInvalidate()
  const invalidateTags = useInvalidateTags()
  return useMutation<CommodityBulkResult, Error, BulkUpdateVars>({
    mutationFn: ({ selection, patch }) => bulkUpdateCommodities(selection, patch),
    onSettled: () => {
      invalidate.all()
      invalidateTags()
    },
  })
}
