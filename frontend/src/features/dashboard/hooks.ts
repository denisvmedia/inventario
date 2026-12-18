import { useMemo } from "react"

import {
  useCommodities,
  useCommoditiesValue,
  useCommodityCounts,
} from "@/features/commodities/hooks"
import type { Commodity } from "@/features/commodities/api"
import {
  coveredWarrantyCount,
  effectiveWarrantyExpiry,
  type CommodityWarrantyStatus,
} from "@/features/commodities/constants"
import { useCurrentGroup } from "@/features/group/GroupContext"

// The figures the overview and the profile render. Aggregates two upstream
// queries (the server's item counts and the values endpoint) into a single
// shape so the page component stays dumb. Both count the whole group on the
// server, so every figure is complete whatever the group's size.
export interface DashboardData {
  // True while any upstream query is on its first fetch. `isLoading`
  // (not `isFetching`) so a stale-while-revalidate refetch doesn't
  // flicker the skeleton state.
  isLoading: boolean
  // True if any upstream query errored out. The page renders an
  // empty-state-plus-toast in this case rather than partial data.
  isError: boolean
  // Total number of commodities in the active group. Drives the
  // "Total Items" stat card.
  totalItems: number
  // Item type slug and its item count, most items first. Like the item
  // count, it counts every item, drafts and inactive items included.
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
  // Warranty bucket counts (active / expiring / expired / none) over the
  // items All Items lists by default, as its warranty filter selects them.
  // The buckets are disjoint, so they drive the "Warranty health"
  // distribution without counting an item twice.
  warrantyStatusCounts: Record<CommodityWarrantyStatus, number>
  // Items whose warranty covers them today (ends today or later): the
  // active and expiring buckets together. Reports and Profile show this
  // as "Covered today", with the expiring bucket as the part that ends
  // soon.
  coveredWarranties: number
}

// The two lists the overview shows besides its figures. Each is the
// server's first page in the list's order, so it is complete in a group of
// any size.
export interface DashboardLists {
  isLoading: boolean
  isError: boolean
  // Five most recently added commodities, sorted by registered_date
  // descending (falling back to last_modified_date if registered_date
  // is missing). The list is what the "Recently Added" card renders.
  recent: Commodity[]
  // The five items whose warranty ends next among those in the "expiring"
  // bucket (≤60 days from expiry), next-to-expire first. Drives the
  // "Expiring Warranties" panel.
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

// Rows the "Expiring Warranties" and "Recently Added" panels show.
const LIST_LIMIT = 5

// expiringRows pairs each item the server listed with its warranty end
// date, in the server's order.
export function expiringRows(commodities: Commodity[]): ExpiringWarrantyRow[] {
  const rows: ExpiringWarrantyRow[] = []
  for (const commodity of commodities) {
    const expiresAt = effectiveWarrantyExpiry({
      warranty_expires_at: commodity.warranty_expires_at,
    })
    if (expiresAt) rows.push({ commodity, expiresAt })
  }
  return rows
}

// useDashboardData composes the two upstream queries the figures need.
// Returning a single object keeps Dashboard.tsx free of TanStack
// machinery — it just renders against a plain shape.
//
// Every query is gated behind `currentGroup`: the http client rewrites
// /commodities → /g/{slug}/commodities only after the GroupProvider's
// useEffect has populated the slug slot. Firing before that would issue
// /commodities and 404 in CI; gating here keeps the hook's contract
// "results are scoped to the URL's group" without leaking timing
// concerns to callers.
export function useDashboardData(): DashboardData {
  const { currentGroup } = useCurrentGroup()
  const enabled = !!currentGroup
  // Counted on the server: types over every item, warranty statuses over
  // the items All Items lists by default (#3367).
  const counts = useCommodityCounts({ enabled })
  const values = useCommoditiesValue({ enabled })

  return useMemo<DashboardData>(() => {
    const byType = Object.entries(counts.data?.types ?? {})
    const warranties = counts.data?.warrantyStatuses ?? {
      active: 0,
      expiring: 0,
      expired: 0,
      none: 0,
    }
    return {
      // Treat "waiting for group" as still-loading so the page renders
      // skeletons rather than an empty state.
      isLoading: !enabled || counts.isLoading || values.isLoading,
      isError: counts.isError || values.isError,
      // Most items first; a tie reads in slug order, so it does not move
      // between loads.
      types: byType
        .filter(([type]) => type)
        .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0])),
      // Every item has one type, so the type counts add up to the items.
      totalItems: byType.reduce((sum, [, n]) => sum + n, 0),
      totalValue: values.data?.globalValue ?? 0,
      valuedCount: values.data?.valuedCount ?? 0,
      unvaluedCount: values.data?.unvaluedCount ?? 0,
      draftCount: values.data?.draftCount ?? 0,
      inactiveCount: values.data?.inactiveCount ?? 0,
      warrantyStatusCounts: warranties,
      coveredWarranties: coveredWarrantyCount(warranties),
    }
  }, [
    enabled,
    counts.data,
    counts.isLoading,
    counts.isError,
    values.data,
    values.isLoading,
    values.isError,
  ])
}

// useDashboardLists reads the overview's two lists from the server, gated
// on the group like useDashboardData. The expiring warranties keep the
// items All Items lists by default, like the warranty counts; the recent
// additions count every item, like the item count.
export function useDashboardLists(): DashboardLists {
  const { currentGroup } = useCurrentGroup()
  const enabled = !!currentGroup
  const expiring = useCommodities(
    {
      warrantyStatuses: ["expiring"],
      includeInactive: false,
      sort: "warranty_expires_at",
      perPage: LIST_LIMIT,
    },
    { enabled }
  )
  const recent = useCommodities(
    { includeInactive: true, sort: "registered_date", sortDesc: true, perPage: LIST_LIMIT },
    { enabled }
  )
  return useMemo<DashboardLists>(
    () => ({
      isLoading: !enabled || expiring.isLoading || recent.isLoading,
      isError: expiring.isError || recent.isError,
      // The server orders by registered_date and puts items without one
      // last; recentlyAdded applies the last_modified_date fallback to them.
      recent: recentlyAdded(recent.data?.commodities ?? [], LIST_LIMIT),
      expiringWarranties: expiringRows(expiring.data?.commodities ?? []),
    }),
    [
      enabled,
      expiring.data,
      expiring.isLoading,
      expiring.isError,
      recent.data,
      recent.isLoading,
      recent.isError,
    ]
  )
}
