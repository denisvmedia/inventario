import { useUtcDay } from "@/hooks/useUtcDay"
import { useMemo } from "react"

import { useAllCommodities, useCommoditiesValue } from "@/features/commodities/hooks"
import type { Commodity } from "@/features/commodities/api"
import {
  coveredWarrantyCount,
  effectiveWarrantyExpiry,
  isListedByDefault,
  warrantyStatus,
  type CommodityWarrantyStatus,
} from "@/features/commodities/constants"
import { useCurrentGroup } from "@/features/group/GroupContext"

// What the Dashboard page renders. Aggregates two upstream queries
// (commodities list + values endpoint) into a single shape so the page
// component stays dumb. Warranty status counts ship now (#1367 / #1529)
// — both `warrantyStatusCounts` and `expiringWarranties` are derived
// from the same commodities list query, no extra round-trip.
export interface DashboardData {
  // True while either upstream query is on its first fetch. `isLoading`
  // (not `isFetching`) so a stale-while-revalidate refetch doesn't
  // flicker the skeleton state.
  isLoading: boolean
  // True if either upstream query errored out. The page renders an
  // empty-state-plus-toast in this case rather than partial data.
  isError: boolean
  // Total number of commodities in the active group. Drives the
  // "Total Items" stat card.
  totalItems: number
  types: [string, number][]
  // Sum of the known item values in the group currency, precomputed by
  // `/commodities/values`: the current value, else the purchase price.
  // Only in-use items that are not drafts count.
  totalValue: number
  // In-use, non-draft items whose value `totalValue` includes. Zero means
  // there is no known value to show, which is not the same as a total of 0.
  valuedCount: number
  // Items left out of `totalValue` because neither amount is known.
  unvaluedCount: number
  // Items no total includes: drafts (whatever their status), and the other
  // items that are not in use. With the two counts above they add up to
  // every item, so `totalItems` minus the value's items is never a mystery.
  draftCount: number
  inactiveCount: number
  // Five most recently added commodities, sorted by registered_date
  // descending (falling back to last_modified_date if registered_date
  // is missing). The list is what the "Recently Added" card renders.
  recent: Commodity[]
  // Warranty bucket counts (active / expiring / expired / none) over
  // the loaded commodities slice. The buckets are disjoint, so they drive
  // the "Warranty health" distribution without counting an item twice.
  warrantyStatusCounts: Record<CommodityWarrantyStatus, number>
  // Items whose warranty covers them today (ends today or later): the
  // active and expiring buckets together. Reports and Profile show this
  // as "Covered today", with the expiring bucket as the part that ends
  // soon.
  coveredWarranties: number
  // Items whose warranty status is "expiring" (≤60 days from expiry),
  // sorted by expiry ascending (next-to-expire first). Drives the
  // "Expiring Warranties" panel — capped at five rows so the panel
  // doesn't outgrow its tile.
  expiringWarranties: ExpiringWarrantyRow[]
}

export interface ExpiringWarrantyRow {
  commodity: Commodity
  expiresAt: string
}

// Date string ↦ Unix epoch (ms). Returns 0 for missing/unparseable
// values so they sort last when a sibling has a real date.
function parseDate(value: string | undefined): number {
  if (!value) return 0
  const ms = new Date(value).getTime()
  return Number.isNaN(ms) ? 0 : ms
}

// recentlyAdded picks the N most recently added commodities. Sort key is
// registered_date (when the user added the item to Inventario), falling
// back to last_modified_date when registered_date is unset (older
// commodities created before the field was a thing). Pure function so it
// can be unit-tested without hooks/MSW.
export function recentlyAdded(commodities: Commodity[], limit: number): Commodity[] {
  return [...commodities]
    .sort((a, b) => {
      const ad = parseDate(a.registered_date) || parseDate(a.last_modified_date)
      const bd = parseDate(b.registered_date) || parseDate(b.last_modified_date)
      return bd - ad
    })
    .slice(0, limit)
}

// warrantyBuckets walks the commodity list once and returns the
// per-status counts plus the slice destined for the "Expiring
// Warranties" panel. Single-pass so adding a third derived view
// later doesn't multiply the work.
export function warrantyBuckets(
  commodities: Commodity[],
  expiringLimit: number,
  now = new Date()
): {
  counts: Record<CommodityWarrantyStatus, number>
  expiring: ExpiringWarrantyRow[]
} {
  const counts: Record<CommodityWarrantyStatus, number> = {
    active: 0,
    expiring: 0,
    expired: 0,
    none: 0,
  }
  const expiringRows: ExpiringWarrantyRow[] = []
  for (const c of commodities) {
    const expiresAt = effectiveWarrantyExpiry({ warranty_expires_at: c.warranty_expires_at })
    const s = warrantyStatus({ warranty_expires_at: c.warranty_expires_at }, now)
    counts[s]++
    // `expiring` only resolves when expiresAt is a parseable
    // YYYY-MM-DD, so this branch is always reached with a real date.
    if (s === "expiring" && expiresAt) {
      expiringRows.push({ commodity: c, expiresAt })
    }
  }
  expiringRows.sort((a, b) => a.expiresAt.localeCompare(b.expiresAt))
  return { counts, expiring: expiringRows.slice(0, expiringLimit) }
}

// useDashboardData composes the two upstream queries the page needs.
// Returning a single object keeps Dashboard.tsx free of TanStack
// machinery — it just renders against a plain shape.
//
// Both queries are gated behind `currentGroup`: the http client rewrites
// /commodities → /g/{slug}/commodities only after the GroupProvider's
// useEffect has populated the slug slot. Firing before that would issue
// /commodities and 404 in CI; gating here keeps the hook's contract
// "results are scoped to the URL's group" without leaking timing
// concerns to callers.
export function useDashboardData(): DashboardData {
  const { currentGroup } = useCurrentGroup()
  const enabled = !!currentGroup
  const today = useUtcDay()
  // The whole set, not the first page. Warranty health is presented as a
  // group-wide distribution, and computing it from 100 rows made the
  // percentages quietly wrong past that — and an expiring warranty on item
  // 101 invisible — next to a group-wide item count on the same screen
  // (#2128). useAllCommodities stops after one request when the group fits
  // in a page, so the extra cost only appears where the truncation did.
  const commodities = useAllCommodities({ includeInactive: true }, { enabled })
  const values = useCommoditiesValue({ enabled })

  return useMemo<DashboardData>(() => {
    const list = commodities.data?.commodities ?? []
    // Warranty figures count the items All Items lists by default; the
    // item count and the types count every item.
    const { counts, expiring } = warrantyBuckets(list.filter(isListedByDefault), 5, new Date(today))
    const byType = new Map<string, number>()
    for (const { type } of list) {
      if (type) byType.set(type, (byType.get(type) ?? 0) + 1)
    }
    return {
      // Treat "waiting for group" as still-loading so the page renders
      // skeletons rather than an empty state.
      isLoading: !enabled || commodities.isLoading || values.isLoading,
      isError: commodities.isError || values.isError,
      types: [...byType].sort((a, b) => b[1] - a[1]),
      totalItems: commodities.data?.total ?? list.length,
      totalValue: values.data?.globalValue ?? 0,
      valuedCount: values.data?.valuedCount ?? 0,
      unvaluedCount: values.data?.unvaluedCount ?? 0,
      draftCount: values.data?.draftCount ?? 0,
      inactiveCount: values.data?.inactiveCount ?? 0,
      recent: recentlyAdded(list, 5),
      warrantyStatusCounts: counts,
      coveredWarranties: coveredWarrantyCount(counts),
      expiringWarranties: expiring,
    }
  }, [
    enabled,
    today,
    commodities.data,
    commodities.isLoading,
    commodities.isError,
    values.data,
    values.isLoading,
    values.isError,
  ])
}
