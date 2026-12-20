import { ShieldCheck } from "lucide-react"
import { GuidedEmpty } from "@/components/common/GuidedEmpty"
import { Button } from "@/components/ui/button"
import { useGroupPermissions } from "@/features/group/roles"
import { useUtcDay } from "@/hooks/useUtcDay"
import { useMemo, type ReactNode } from "react"
import { useTranslation } from "react-i18next"
import { Link, useSearchParams } from "react-router-dom"

import { RouteTitle } from "@/components/routing/RouteTitle"
import { Badge } from "@/components/ui/badge"
import { ListLoadError } from "@/components/common/ListLoadError"
import { Card, CardContent, CardHeader } from "@/components/ui/card"
import { Page, PageHeader } from "@/components/ui/page"
import {
  ItemCollection,
  ItemCollectionRow,
  ItemViewToggle,
  useStoredItemView,
} from "@/components/items/ItemCollection"
import { FOLLOW_UP_VIEW_MODE_KEYS } from "@/features/commodities/viewMode"
import { WARRANTY_STATUS_CONFIG } from "@/components/warranty/config"
import { useAreas } from "@/features/areas/hooks"
import { useAllCommodities, useCommodities } from "@/features/commodities/hooks"
import {
  COVERED_WARRANTY_STATUSES,
  effectiveWarrantyExpiry,
  recentExpiredStart,
  warrantyStatus,
  type CommodityWarrantyStatus,
} from "@/features/commodities/constants"
import type { Commodity, ListCommoditiesOptions } from "@/features/commodities/api"
import { commodityListHref } from "@/features/commodities/query"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { formatDate } from "@/lib/intl"
import { cn } from "@/lib/utils"

// The tabs answer two questions: what is covered today ("covered": the
// warranty ends today or later) and what needs attention ("expiring",
// the part of covered that ends within 60 days; "expired", the warranties
// that ended in the last 90 days; "none", no end date). Covered includes
// the expiring rows, so the two tabs overlap on purpose; the summary cards
// above stay disjoint. The default tab is "expiring" (the most actionable
// list); the URL omits ?tab when on the default so a fresh load looks the
// same with or without the param.
const VALID_TABS = ["covered", "expiring", "expired", "none"] as const
type WarrantyTab = (typeof VALID_TABS)[number]

const DEFAULT_TAB: WarrantyTab = "expiring"
// Tabs that show a counter Badge next to the label. "none" intentionally
// omits the badge per the design mock — that bucket is the catch-all
// rather than something the user is monitoring, so the count would
// just be visual noise.
const TAB_COUNTERS: ReadonlySet<WarrantyTab> = new Set(["covered", "expiring", "expired"])
// Visual binding per tab: covered reads in the active tone.
const TAB_STATUS: Record<WarrantyTab, CommodityWarrantyStatus> = {
  covered: "active",
  expiring: "expiring",
  expired: "expired",
  none: "none",
}
// Disjoint summary: covered, expired in the last 90 days, and no end date.
// A warranty that expired earlier is in none of them, so the three add up
// to every item only when no warranty is that old.
const SUMMARY_TABS = ["covered", "expired", "none"] as const satisfies readonly WarrantyTab[]

// What each tab reads from the server: the warranty statuses it holds and
// its order. The server buckets by UTC day with the same 60-day window as
// warrantyStatus. Covered and Ending soon put the next to end on top,
// Expired the most recently lapsed; No end date lists by name, as All Items
// does. Expired also keeps only the warranties that ended on the start of
// its window (recentExpiredStart of today) or later.
type TabQuery = Pick<ListCommoditiesOptions, "warrantyStatuses" | "sort" | "sortDesc">
const TAB_QUERY: Record<WarrantyTab, TabQuery> = {
  covered: { warrantyStatuses: [...COVERED_WARRANTY_STATUSES], sort: "warranty_expires_at" },
  expiring: { warrantyStatuses: ["expiring"], sort: "warranty_expires_at" },
  expired: { warrantyStatuses: ["expired"], sort: "warranty_expires_at", sortDesc: true },
  none: { warrantyStatuses: ["none"], sort: "name" },
}

// The number of items a tab holds: the total of a one-row read with the
// tab's filter, so it counts every item in a group of any size. Only the
// items All Items lists by default count (in use, not drafts), as
// everywhere a warranty is counted. The Ending soon read is the one the
// sidebar count sends, so the two share a cache entry.
function useTabTotal(tab: WarrantyTab, recentStart: string, enabled: boolean) {
  return useCommodities(
    {
      perPage: 1,
      includeInactive: false,
      warrantyStatuses: TAB_QUERY[tab].warrantyStatuses,
      warrantyExpiresFrom: tab === "expired" ? recentStart : undefined,
    },
    { enabled }
  )
}

function parseTab(raw: string | null): WarrantyTab {
  // ?tab=active predates the covered tab; it listed part of what covered
  // lists now, so old links and bookmarks land there.
  if (raw === "active") return "covered"
  return (VALID_TABS as readonly string[]).includes(raw ?? "") ? (raw as WarrantyTab) : DEFAULT_TAB
}

function daysUntil(dateStr: string | undefined): number | null {
  if (!dateStr) return null
  const t = Date.parse(`${dateStr}T00:00:00Z`)
  if (Number.isNaN(t)) return null
  const now = new Date()
  const todayUTC = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate())
  return Math.round((t - todayUTC) / (1000 * 60 * 60 * 24))
}

// WarrantiesListPage is the dedicated `/g/:slug/warranties` surface
// (#1367, polish #1529). Group-wide list of commodities by warranty
// status with four tabs (Covered / Expiring soon / Expired / No end date),
// three tinted summary cards above, and a row layout that
// surfaces the next-action ("N days left" or "N days ago") in the
// status colour. The status pill itself is the canonical
// `WarrantyBadge` so all four warranty surfaces (badge / list rows /
// dashboard / item-detail tab) read the same `--status-*` tokens.
//
// Counts and rows come from the server, filtered per tab: the badges and
// summary cards are the totals of one-row reads with each tab's filter, and
// the open tab lists the rows of a read with its filter in its order. The
// server's day decides the bucket; at UTC midnight the sidebar's
// useNavigationTotals refetches every item read of the group, these
// included, and the start of the Expired window moves with useUtcDay. The
// count reads stay mounted, so the badges hold still when the user moves
// between tabs. Expired ends with a line that counts the warranties that
// expired before its window and links to All Items, which lists them all.
export function WarrantiesListPage() {
  const { t } = useTranslation(["warranties", "commodities", "common"])
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  const { canEditContent } = useGroupPermissions()
  const [searchParams, setSearchParams] = useSearchParams()
  const tab = parseTab(searchParams.get("tab"))

  // Every query is gated on `currentGroup` because the http client
  // rewrites /commodities → /g/{slug}/commodities only after the
  // GroupProvider's useEffect has populated the slug slot (same
  // pattern useDashboardData uses). Firing before that would 404.
  const enabled = !!currentGroup
  const today = useUtcDay()
  const recentStart = recentExpiredStart(today)
  // Whether the group holds any item at all, drafts and items in an end
  // status included: a group without one gets the first-use guide.
  const anyItem = useCommodities({ perPage: 1, includeInactive: true }, { enabled })
  const totals = {
    covered: useTabTotal("covered", recentStart, enabled),
    expiring: useTabTotal("expiring", recentStart, enabled),
    expired: useTabTotal("expired", recentStart, enabled),
    none: useTabTotal("none", recentStart, enabled),
  }
  // The expired warranties before the Expired window, counted for the
  // line at the end of that tab and read only while it is open. Like the
  // area names, the count is extra: when the read fails, the line is left
  // out and the rows stay.
  const olderExpired = useCommodities(
    {
      perPage: 1,
      includeInactive: false,
      warrantyStatuses: ["expired"],
      warrantyExpiresBefore: recentStart,
    },
    { enabled: enabled && tab === "expired" }
  )
  // The open tab's rows, paged in 100-row batches by useAllCommodities. It
  // stops at 10,000 rows: a tab that holds more lists its first 10,000 in
  // the tab's order, while its count still says how many it holds.
  const list = useAllCommodities(
    {
      includeInactive: false,
      ...TAB_QUERY[tab],
      warrantyExpiresFrom: tab === "expired" ? recentStart : undefined,
    },
    { enabled }
  )
  const areas = useAreas({ enabled })
  const areaName = useMemo(() => {
    const map = new Map<string, string>()
    for (const a of areas.data ?? []) {
      if (a.id && a.name) map.set(a.id, a.name)
    }
    return (id: string | undefined) => (id ? (map.get(id) ?? "") : "")
  }, [areas.data])

  // Each row keeps its own status for its tone, so a covered row that ends
  // soon reads in the ending soon tone on the Covered tab.
  const rows = useMemo<BucketRow[]>(() => {
    const now = new Date(today)
    const out = (list.data?.commodities ?? []).map((c) => ({
      commodity: c,
      expiresAt: effectiveWarrantyExpiry({ warranty_expires_at: c.warranty_expires_at }),
      status: warrantyStatus({ warranty_expires_at: c.warranty_expires_at }, now),
    }))
    // The server orders by end date and breaks ties by id; rows that end on
    // the same day read by name, and Expired lists the latest first with
    // its ties in reverse, as the tab always has.
    out.sort(
      (a, b) =>
        (a.expiresAt ?? "").localeCompare(b.expiresAt ?? "") ||
        (a.commodity.name ?? "").toLowerCase().localeCompare((b.commodity.name ?? "").toLowerCase())
    )
    if (tab === "expired") out.reverse()
    return out
  }, [list.data?.commodities, today, tab])

  // The figures show once every count has arrived, so the cards and the
  // badges always add up.
  const countsReady = VALID_TABS.every((s) => totals[s].isSuccess && !totals[s].isPlaceholderData)
  const counts: Record<WarrantyTab, number> = {
    covered: totals.covered.data?.total ?? 0,
    expiring: totals.expiring.data?.total ?? 0,
    expired: totals.expired.data?.total ?? 0,
    none: totals.none.data?.total ?? 0,
  }
  const olderCount =
    olderExpired.isSuccess && !olderExpired.isPlaceholderData ? olderExpired.data.total : 0
  // Any failed item read puts the error in place of the list; Retry repeats
  // the reads that failed.
  const failed = [list, anyItem, ...VALID_TABS.map((s) => totals[s])].filter((q) => q.isError)
  const rowsLoading = list.isPending || list.isPlaceholderData || areas.isLoading
  const firstUse = anyItem.isSuccess && !anyItem.isPlaceholderData && anyItem.data.total === 0
  // Shown at the end of the Expired list, or in its empty state.
  const olderNote =
    tab === "expired" && olderCount > 0 ? <OlderExpiredNote count={olderCount} slug={slug} /> : null
  const [view, setView] = useStoredItemView(FOLLOW_UP_VIEW_MODE_KEYS.warranties)

  function setTab(next: WarrantyTab) {
    const params = new URLSearchParams(searchParams)
    if (next === DEFAULT_TAB) params.delete("tab")
    else params.set("tab", next)
    setSearchParams(params, { replace: true })
  }

  return (
    <Page width="wide" className="max-sm:px-0" data-testid="page-warranties">
      <RouteTitle title={t("warranties:list.title")} />
      <PageHeader
        title={t("warranties:list.title")}
        subtitle={t("warranties:list.subtitle")}
        actions={
          firstUse ? null : (
            <ItemViewToggle value={view} onChange={setView} testIdPrefix="warranties" />
          )
        }
      />

      {firstUse ? (
        <GuidedEmpty
          icon={ShieldCheck}
          title={t("warranties:list.firstTitle")}
          testId="warranties-empty"
          description={
            canEditContent ? t("warranties:list.firstGuide") : t("warranties:list.firstViewer")
          }
        >
          <Button size="sm" asChild>
            <Link to={`/g/${encodeURIComponent(slug)}/commodities`}>
              {t("common:tracking.openItems")}
            </Link>
          </Button>
        </GuidedEmpty>
      ) : (
        <>
          {/* Status summary: three disjoint counts. Expired counts the
              last 90 days, as its tab lists them. Covered says how many of
              its warranties end within 60 days, so ending soon never reads
              as uncovered. */}
          <div className="grid grid-cols-2 gap-3 sm:grid-cols-3" data-testid="warranties-summary">
            {SUMMARY_TABS.map((tab) => {
              const visual = WARRANTY_STATUS_CONFIG[TAB_STATUS[tab]]
              const Icon = visual.icon
              return (
                <Card
                  key={tab}
                  className={cn(
                    "gap-3 border",
                    visual.bg,
                    visual.border,
                    tab === "covered" && "col-span-2 sm:col-span-1"
                  )}
                  data-testid={`warranties-summary-${tab}`}
                >
                  <CardHeader className="pb-1">
                    <Icon className={cn("size-5", visual.text)} aria-hidden="true" />
                  </CardHeader>
                  <CardContent>
                    <p className={cn("text-2xl font-bold", visual.text)}>
                      {countsReady ? counts[tab] : "—"}
                    </p>
                    <p className="text-xs text-muted-foreground mt-0.5">
                      {t(`warranties:list.summary.${tab}`)}
                    </p>
                    {tab === "covered" && countsReady ? (
                      <p
                        className="mt-0.5 text-xs text-status-expiring"
                        data-testid="warranties-summary-covered-expiring"
                      >
                        {t("warranties:list.summary.coveredExpiring", { count: counts.expiring })}
                      </p>
                    ) : null}
                  </CardContent>
                </Card>
              )
            })}
          </div>

          <div
            role="tablist"
            className="flex flex-wrap gap-1 border-b border-border"
            data-testid="warranties-tabs"
          >
            {VALID_TABS.map((s) => {
              const visual = WARRANTY_STATUS_CONFIG[TAB_STATUS[s]]
              const showCounter = TAB_COUNTERS.has(s) && counts[s] > 0
              return (
                <button
                  key={s}
                  role="tab"
                  type="button"
                  aria-selected={tab === s}
                  onClick={() => setTab(s)}
                  data-testid={`warranties-tab-${s}`}
                  className={cn(
                    "inline-flex items-center gap-1.5 px-3 py-2 text-sm border-b-2 -mb-px",
                    tab === s
                      ? "border-primary text-foreground"
                      : "border-transparent text-muted-foreground hover:text-foreground"
                  )}
                >
                  {t(`warranties:list.tab.${s}`)}
                  {showCounter ? (
                    <Badge
                      variant="outline"
                      className={cn("h-4 px-1 text-[10px]", visual.text, visual.border)}
                      data-testid={`warranties-tab-${s}-count`}
                    >
                      {counts[s]}
                    </Badge>
                  ) : null}
                </button>
              )
            })}
          </div>

          {failed.length > 0 && !rowsLoading ? (
            // Only the item reads. areas just supplies a name lookup that
            // falls back to "", so failing it costs a label, not the rows.
            <ListLoadError
              testId="warranties-error"
              onRetry={() => {
                for (const q of failed) void q.refetch()
              }}
            />
          ) : (
            <ItemCollection
              view={view}
              rows={rows}
              rowKey={(row) => row.commodity.id ?? ""}
              testId="warranties"
              label={t("warranties:list.title")}
              loading={rowsLoading}
              empty={<EmptyState tab={tab} slug={slug} note={olderNote} />}
              itemHeader={t("warranties:list.column.item")}
              columns={[
                { id: "area", header: t("warranties:list.column.area") },
                { id: "ends", header: t("warranties:list.column.ends") },
                { id: "status", header: t("warranties:list.column.status") },
              ]}
              renderRow={(row) => (
                <WarrantyRow {...row} slug={slug} areaName={areaName(row.commodity.area_id)} />
              )}
            />
          )}
          {failed.length === 0 && !rowsLoading && rows.length > 0 ? olderNote : null}
        </>
      )}
    </Page>
  )
}

function EmptyState({ tab, slug, note }: { tab: WarrantyTab; slug: string; note: ReactNode }) {
  const { t } = useTranslation(["warranties", "common"])
  const visual = WARRANTY_STATUS_CONFIG[TAB_STATUS[tab]]
  const Icon = visual.icon
  return (
    <div
      className="flex flex-col items-center gap-2 py-12 text-center"
      data-testid="warranties-empty"
    >
      <Icon className="size-8 text-muted-foreground/30" aria-hidden="true" />
      <p className="text-sm text-muted-foreground">{t(`warranties:list.empty.${tab}`)}</p>
      {note}
      <Button variant="outline" size="sm" asChild>
        <Link to={`/g/${encodeURIComponent(slug)}/commodities?inactive=1`}>
          {t("common:tracking.openItems")}
        </Link>
      </Button>
    </div>
  )
}

// The quiet line that counts the warranties that expired before the Expired
// tab's window. Its link opens All Items with the Expired warranty filter,
// which lists every expired warranty, the recent ones included, with the
// same scope as the counts (in use, not drafts).
function OlderExpiredNote({ count, slug }: { count: number; slug: string }) {
  const { t } = useTranslation("warranties")
  return (
    <p className="text-sm text-muted-foreground" data-testid="warranties-expired-older">
      {t("warranties:list.olderExpired", { count })}{" "}
      <Link
        className="text-primary underline-offset-4 hover:underline"
        to={commodityListHref(slug, { warrantyStatuses: ["expired"] })}
      >
        {t("warranties:list.olderExpiredLink")}
      </Link>
    </p>
  )
}

interface BucketRow {
  commodity: Commodity
  // Resolved expiry date from `warranty_expires_at`. Undefined only
  // for rows in the "none" bucket.
  expiresAt: string | undefined
  // The row's own status, so a covered row that ends soon keeps the
  // expiring tone in the Covered tab.
  status: CommodityWarrantyStatus
}

interface WarrantyRowProps extends BucketRow {
  slug: string
  areaName: string
}

function WarrantyRow({ commodity, expiresAt, slug, status, areaName }: WarrantyRowProps) {
  const { t } = useTranslation(["warranties", "commodities"])
  const visual = WARRANTY_STATUS_CONFIG[status]
  const Icon = visual.icon
  const days = daysUntil(expiresAt)
  const id = commodity.id ?? ""
  const shortName =
    commodity.short_name && commodity.short_name !== commodity.name ? commodity.short_name : null
  const subtitle = [shortName, areaName]
    .filter((part): part is string => Boolean(part && part.length > 0))
    .join(" · ")
  const date = expiresAt ? formatDate(expiresAt) : null
  const left =
    days === null
      ? null
      : days >= 0
        ? t("warranties:list.row.daysLeft", { count: days })
        : t("warranties:list.row.daysAgo", { count: -days })
  // The status icon names the status, so the tone is not the only cue.
  const icon = (
    <Icon
      role="img"
      aria-label={t(visual.i18nKey)}
      className={cn("size-4 shrink-0", visual.text)}
      data-status={status}
      data-testid="warranty-status-icon"
    />
  )
  return (
    <ItemCollectionRow
      entry={{
        name: commodity.name ?? "",
        href: id
          ? `/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(id)}?tab=warranty`
          : undefined,
        cover: commodity.cover,
        type: commodity.type,
        testId: id ? `warranties-row-${id}` : "warranties-row-unknown",
        details: [subtitle],
        // The table has an area column, so its item cell adds only the
        // short name.
        subtitle: shortName,
        status: (
          <span className="inline-flex min-w-0 items-center gap-1.5">
            {icon}
            {date ? (
              <span className="wrap-anywhere">
                <span className="font-medium">{date}</span>
                {left ? <span className={visual.text}> · {left}</span> : null}
              </span>
            ) : (
              <span className="text-muted-foreground">{t("warranties:list.row.noDate")}</span>
            )}
          </span>
        ),
      }}
      cells={[
        <span key="area" className="text-muted-foreground">
          {areaName || "—"}
        </span>,
        <span key="ends" className="whitespace-nowrap">
          {date ?? <span className="text-muted-foreground">{t("warranties:list.row.noDate")}</span>}
        </span>,
        <span key="status" className="inline-flex items-center gap-1.5 whitespace-nowrap">
          {icon}
          {left ? <span className={cn("text-xs", visual.text)}>{left}</span> : null}
        </span>,
      ]}
    />
  )
}
