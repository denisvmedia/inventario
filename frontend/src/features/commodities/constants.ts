// Hard-coded enum values + display metadata for commodities. The status
// values must match models.CommodityStatus on the BE (kept in sync via
// openapi codegen — see src/types/api.d.ts). Item types belong to each
// group and live in features/itemTypes.

export const COMMODITY_STATUSES = [
  "in_use",
  "sold",
  "lost",
  "disposed",
  "written_off",
  "donated",
  "stolen",
] as const

export type CommodityStatusValue = (typeof COMMODITY_STATUSES)[number]

// The statuses an item moves to from in_use. The status transition
// dialog opens only for these; going back to in_use is a plain confirm.
export const TERMINAL_COMMODITY_STATUSES = [
  "sold",
  "lost",
  "disposed",
  "written_off",
  "donated",
  "stolen",
] as const

export type TerminalCommodityStatusValue = (typeof TERMINAL_COMMODITY_STATUSES)[number]

// The color of each status, as text: the icon of a Change status menu
// entry. The item-status-* tokens live in src/index.css, with a
// dark-mode value of their own.
export const COMMODITY_STATUS_TEXT_TONES: Record<CommodityStatusValue, string> = {
  in_use: "text-item-status-in-use",
  sold: "text-item-status-sold",
  lost: "text-item-status-lost",
  disposed: "text-item-status-disposed",
  written_off: "text-item-status-written-off",
  donated: "text-item-status-donated",
  stolen: "text-item-status-stolen",
}

// Tailwind classes for each status pill and the item page's status
// card: the text color of COMMODITY_STATUS_TEXT_TONES on a /10 tint,
// with the mock's `border-current/20` border.
// src/__tests__/item-status-contrast.test.ts checks that each label
// reaches 4.5:1 on its tint in both themes.
export const COMMODITY_STATUS_TONES: Record<CommodityStatusValue, string> = {
  in_use: "text-item-status-in-use border-current/20 bg-item-status-in-use/10",
  sold: "text-item-status-sold border-current/20 bg-item-status-sold/10",
  lost: "text-item-status-lost border-current/20 bg-item-status-lost/10",
  disposed: "text-item-status-disposed border-current/20 bg-item-status-disposed/10",
  written_off: "text-item-status-written-off border-current/20 bg-item-status-written-off/10",
  donated: "text-item-status-donated border-current/20 bg-item-status-donated/10",
  stolen: "text-item-status-stolen border-current/20 bg-item-status-stolen/10",
}

export const COMMODITY_SORT_OPTIONS = [
  "name",
  "registered_date",
  "purchase_date",
  "current_price",
  "original_price",
  "count",
] as const

export type CommoditySortOption = (typeof COMMODITY_SORT_OPTIONS)[number]

// Warranty status the list-page filter dropdown exposes. The values
// mirror the design mock's `WarrantyStatus` union and the
// `--status-{active,expiring,expired,none}` design tokens. The set
// matches `models.WarrantyStatus` on the BE 1:1; the
// `warranty_status=` query param accepts the same tokens.
export const COMMODITY_WARRANTY_STATUSES = ["active", "expiring", "expired", "none"] as const

export type CommodityWarrantyStatus = (typeof COMMODITY_WARRANTY_STATUSES)[number]

// WARRANTY_EXPIRING_DAYS — items inside this window count as "expiring
// soon". 60 days matches `models.WarrantyExpiringWindowDays` so the
// FE pill and the BE filter agree on the boundary.
const WARRANTY_EXPIRING_DAYS = 60

// WARRANTY_RECENT_EXPIRED_DAYS — the Warranties page lists and counts the
// warranties that expired at most this many days ago. An older one is still
// expired; All Items lists it under the Expired warranty filter.
export const WARRANTY_RECENT_EXPIRED_DAYS = 90

// recentExpiredStart returns the first day (YYYY-MM-DD) of the recently
// expired window: the UTC day of utcDay minus WARRANTY_RECENT_EXPIRED_DAYS.
// utcDay is a timestamp in that day, as useUtcDay returns it, so the window
// moves at midnight UTC with the warranty statuses.
export function recentExpiredStart(utcDay: number): string {
  const d = new Date(utcDay)
  return new Date(
    Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() - WARRANTY_RECENT_EXPIRED_DAYS)
  )
    .toISOString()
    .slice(0, 10)
}

// warrantyStatus derives the warranty bucket from a commodity's
// `warranty_expires_at` column (#1367). The pre-#1535 fallback that
// read the date out of a `warranty:YYYY-MM-DD` tag was removed once
// migration 1779400000 drained those tags into the column.
export function warrantyStatus(
  input: { warranty_expires_at?: string },
  now = new Date()
): CommodityWarrantyStatus {
  const effective = effectiveWarrantyExpiry(input)
  if (!effective) return "none"
  // Explicit null check, not truthy: parseWarrantyDate returns 0 for
  // `1970-01-01` (Date.parse anchor), which a `ms ? ...` ternary would
  // misclassify as "none" instead of "expired".
  const ms = parseWarrantyDate(effective)
  return ms !== null ? classifyDays(ms, now) : "none"
}

// The statuses whose warranty still covers the item today: it ends today or
// later. Every count labeled "covered" sums exactly these, so a warranty
// that ends within the expiring window is covered and also counted as
// ending soon, while the four statuses above stay disjoint for charts and
// filters.
export const COVERED_WARRANTY_STATUSES = [
  "active",
  "expiring",
] as const satisfies readonly CommodityWarrantyStatus[]

export function isWarrantyCovered(status: CommodityWarrantyStatus): boolean {
  return (COVERED_WARRANTY_STATUSES as readonly CommodityWarrantyStatus[]).includes(status)
}

// isListedByDefault says whether All Items lists the item without "Show
// hidden items": it is in use and not marked as draft. Every warranty
// figure (Reports, the Warranties page, the profile, the sidebar count)
// counts only these items, so a summary, the page it opens and the All
// Items warranty filter list the same items. A sold or stolen item's
// warranty no longer covers anything the household has.
export function isListedByDefault(item: { draft?: boolean; status?: string }): boolean {
  return !item.draft && (item.status ?? "in_use") === "in_use"
}

// coveredWarrantyCount sums the per-status counts into the number of items
// covered today.
export function coveredWarrantyCount(counts: Record<CommodityWarrantyStatus, number>): number {
  return COVERED_WARRANTY_STATUSES.reduce((sum, status) => sum + counts[status], 0)
}

// effectiveWarrantyExpiry returns the YYYY-MM-DD string the rest of
// the warranty UI should render, or `undefined` when no warranty is
// tracked. Kept as a thin alias so the call sites keep reading like
// `effectiveWarrantyExpiry(commodity)` instead of a raw field access
// — the helper used to dual-source from a legacy tag (see migration
// 1779400000), and the call sites still want to be coupled to a
// single source of truth so a future move (e.g., a separate warranty
// table) is a one-line change.
export function effectiveWarrantyExpiry(input: {
  warranty_expires_at?: string
}): string | undefined {
  return input.warranty_expires_at || undefined
}

function parseWarrantyDate(s: string | undefined): number | null {
  if (!s) return null
  const t = Date.parse(`${s}T00:00:00Z`)
  return Number.isNaN(t) ? null : t
}

// classifyDays buckets a parsed expiry-date timestamp against today's
// UTC midnight — same anchor as the BE's models.ComputeWarrantyStatus.
// Using `Date.now()` directly here would let the status flip mid-day
// (e.g., "expiring" at 23:00 UTC, "expired" at 00:30 UTC the next day
// purely from the wall-clock hours offset) and disagree with the
// server-side filter, which buckets by whole UTC days.
function classifyDays(expiresAt: number, now: Date): CommodityWarrantyStatus {
  const todayUTC = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate())
  const days = (expiresAt - todayUTC) / (1000 * 60 * 60 * 24)
  if (days < 0) return "expired"
  if (days <= WARRANTY_EXPIRING_DAYS) return "expiring"
  return "active"
}

// Tone classes for the warranty pill used to live here as
// `COMMODITY_WARRANTY_TONES`. Per #1529 the canonical rendering surface
// is `<WarrantyBadge>` (frontend/src/components/warranty/) which reads
// `WARRANTY_STATUS_CONFIG`; importing tones from here is no longer
// supported. New code: render `<WarrantyBadge status={...} />` instead.
