import { useTranslation } from "react-i18next"
import { Link, useLocation, useNavigate } from "react-router-dom"
import { Package, Plus, ShieldCheck, ShieldOff, Sparkles, TrendingUp } from "lucide-react"

import { commodityListHref, commodityTypeHref } from "@/features/commodities/query"
import { useItemTypeLookup } from "@/features/itemTypes/hooks"
import { StatCard } from "@/components/dashboard/StatCard"
import { RecentlyAdded } from "@/components/dashboard/RecentlyAdded"
import { NeedsAttentionCard } from "@/components/dashboard/NeedsAttentionCard"
import { SavedViewsSection } from "@/components/dashboard/SavedViewsSection"
import { ExpiringWarranties } from "@/components/dashboard/ExpiringWarranties"
import { WarrantyHealth } from "@/components/dashboard/WarrantyHealth"
import { ValueCoverageNote } from "@/components/dashboard/ValueCoverageNote"
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Card } from "@/components/ui/card"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useGroupPermissions } from "@/features/group/roles"
import { useSectionVisible } from "@/features/group/sections"
import { useDashboardData, useDashboardLists } from "@/features/dashboard/hooks"
import { formatValueTotal, useValueCaption } from "@/features/dashboard/valueSummary"
import { useGroupMigrationLock } from "@/features/currency-migration/lock"
import { cn } from "@/lib/utils"

export function InventoryOverview() {
  const { t } = useTranslation()
  const navigate = useNavigate()
  const location = useLocation()
  const { currentGroup } = useCurrentGroup()
  const data = useDashboardData()
  const lists = useDashboardLists()
  const migrationLock = useGroupMigrationLock()
  const showWarranties = useSectionVisible("warranties")
  const slug = currentGroup?.slug
  const currency = currentGroup?.group_currency ?? "USD"
  const itemsHref = slug ? commodityListHref(slug, { includeInactive: true }) : undefined
  // Offered only to a role that adds items (features/group/roles.ts).
  const canAddItems = useGroupPermissions().canEditContent
  const addItemHref =
    slug && canAddItems ? `/g/${encodeURIComponent(slug)}/commodities/new` : undefined
  // Warranty stat cards drill into the dedicated WarrantiesListPage with
  // the tab that lists the same items preselected — `?tab=covered|expired`
  // matches the param the page reads in `parseTab(searchParams.get("tab"))`.
  const warrantiesHref = slug ? `/g/${encodeURIComponent(slug)}/warranties` : undefined
  const coveredWarrantiesHref = warrantiesHref ? `${warrantiesHref}?tab=covered` : undefined
  const expiredWarrantiesHref = warrantiesHref ? `${warrantiesHref}?tab=expired` : undefined
  // `compact: true` drops the cents — long currency strings ("CZK
  // 329,849.30") otherwise clip at narrow stat-card widths on mobile
  // and run to the edge on desktop. Matches the design-mock
  // `formatCurrency` (maximumFractionDigits: 0). Cents on a six-figure
  // total are noise; the per-item detail pages keep full precision.
  //
  // Threshold-based switch to K/M/B notation (#1684): even cents-dropped
  // totals exceed the half-screen stat-card cell when the currency is
  // low-denomination (HUF 100,000,000 = 14 chars and still clips). At
  // 1e7 and above we hand off to `notation: "compact"` so the hero
  // renders "$329K" / "HUF 100M" / "HUF 1.2B" instead. The threshold
  // preserves the existing "$329,849" reading for typical totals — only
  // the long-tail (low-denom currency, very-high-inventory groups)
  // surface the K/M/B form.
  //
  // With no known value at all the card shows "—" instead of 0, and the
  // caption says whether nothing counts yet or the values are unknown
  // (#3303); a known 0 still reads as 0.
  const useCompactNotation = data.totalValue >= 1e7
  const formattedValue = data.isLoading
    ? "—"
    : formatValueTotal(
        data,
        currency,
        useCompactNotation ? { notation: "compact" } : { compact: true }
      )
  const valueCaption = useValueCaption(data)
  const coveredCount = data.coveredWarranties
  const expiringCount = data.warrantyStatusCounts.expiring
  const expiredCount = data.warrantyStatusCounts.expired
  return (
    <section className="@container flex flex-col gap-6" data-testid="page-dashboard">
      <div>
        <h2 className="text-xl font-semibold">{t("dashboard:heading")}</h2>
        <p className="mt-1 text-sm text-muted-foreground">{t("dashboard:tagline", { currency })}</p>
      </div>

      {addItemHref ? (
        // Real <button>, not <Link>, so the cursor matches the
        // design-mock DashboardView exactly: Tailwind v4 preflight
        // drops `cursor: pointer` from buttons, so an <a> here would
        // visually diverge. Navigate imperatively in onClick.
        <button
          type="button"
          data-testid="dashboard-mobile-add-item"
          aria-disabled={migrationLock.locked || undefined}
          title={migrationLock.locked ? t("errors:lockedDuringMigration") : undefined}
          onClick={() => {
            if (migrationLock.locked) return
            // Pass `state.background` so the modal-overlay tree
            // (router.tsx) renders the create dialog on top of the
            // current page instead of swapping the backdrop to the
            // items list.
            navigate(addItemHref, { state: { background: location } })
          }}
          className={cn(
            "group flex w-full items-center gap-4 rounded-2xl border border-border bg-card px-5 py-4 text-left transition-all md:hidden",
            migrationLock.locked
              ? "cursor-not-allowed opacity-60"
              : "hover:border-primary/30 hover:bg-muted/40 hover:shadow-sm active:scale-[0.98]"
          )}
        >
          <div className="flex size-12 shrink-0 items-center justify-center rounded-xl bg-primary text-primary-foreground shadow-sm transition-transform group-active:scale-95">
            <Plus aria-hidden="true" className="size-5" />
          </div>
          <div className="flex-1 min-w-0">
            <p className="text-base font-semibold leading-tight">
              {t("dashboard:mobileCta.title")}
            </p>
            <p className="mt-0.5 text-sm text-muted-foreground">
              {t("dashboard:mobileCta.subtitle")}
            </p>
          </div>
          <Sparkles aria-hidden="true" className="size-4 shrink-0 text-muted-foreground/50" />
        </button>
      ) : null}

      <NeedsAttentionCard />
      {data.isError || lists.isError ? (
        // Error state: render the heading + an alert instead of stat
        // cards. Showing skeletal "0 / $0.00 / Nothing here" on a
        // failed load would read as "you have no inventory" — exactly
        // the wrong story. The alert leaves the chrome (sidebar,
        // top-bar, etc.) intact so the user can navigate away.
        <Alert variant="destructive" data-testid="dashboard-error">
          <AlertTitle>{t("dashboard:error.title")}</AlertTitle>
          <AlertDescription>{t("dashboard:error.description")}</AlertDescription>
        </Alert>
      ) : !data.isLoading && data.totalItems === 0 ? (
        <>
          <Card
            className="flex flex-col items-center gap-3 p-8 text-center"
            data-testid="analytics-empty"
          >
            <Package className="size-10 text-muted-foreground" aria-hidden="true" />
            <p>{t("dashboard:empty")}</p>
            {itemsHref ? (
              <Link className="text-primary underline underline-offset-4" to={itemsHref}>
                {t("common:nav.items")}
              </Link>
            ) : null}
          </Card>
        </>
      ) : (
        <>
          <div
            className={cn(
              "grid grid-cols-1 gap-4 @md:grid-cols-2",
              showWarranties && "@4xl:grid-cols-4"
            )}
          >
            <StatCard
              label={t("dashboard:stats.totalItems")}
              value={data.isLoading ? "—" : data.totalItems}
              sub={t("dashboard:stats.totalItemsSub")}
              icon={Package}
              to={itemsHref}
              isLoading={data.isLoading}
              testId="dashboard-commodities-count"
            />
            {showWarranties ? (
              <>
                <StatCard
                  // Covered today includes the warranties that end within
                  // 60 days; the sub-line says how many of them that is.
                  label={t("dashboard:stats.covered")}
                  value={data.isLoading ? "—" : coveredCount}
                  // Always-truthy `sub` so `StatCard` reserves the
                  // sub-line skeleton during loading and the card height
                  // doesn't change once data resolves. While loading,
                  // `expiringCount` is 0 (initial state); the rendered
                  // text is hidden behind the skeleton so the placeholder
                  // never paints.
                  sub={t("dashboard:stats.coveredSub", { count: expiringCount })}
                  icon={ShieldCheck}
                  tone="text-status-active"
                  to={coveredWarrantiesHref}
                  isLoading={data.isLoading}
                  testId="dashboard-covered-warranties"
                />
                <StatCard
                  label={t("dashboard:stats.expiredWarranties")}
                  value={data.isLoading ? "—" : expiredCount}
                  sub={t("dashboard:stats.expiredWarrantiesSub")}
                  icon={ShieldOff}
                  tone="text-status-expired"
                  to={expiredWarrantiesHref}
                  isLoading={data.isLoading}
                  testId="dashboard-expired-warranties"
                />
              </>
            ) : null}
            <StatCard
              label={t("dashboard:stats.totalValue")}
              value={formattedValue}
              // Says which items the total sums, how many it leaves out
              // for an unknown value, or why there is no number.
              sub={valueCaption}
              icon={TrendingUp}
              to={slug ? commodityListHref(slug, {}) : undefined}
              isLoading={data.isLoading}
              testId="dashboard-total-value"
            />
          </div>

          {slug && !data.isLoading ? (
            <ValueCoverageNote
              slug={slug}
              draftCount={data.draftCount}
              inactiveCount={data.inactiveCount}
              testId="dashboard-value-note"
            />
          ) : null}
          {slug && data.types.length ? <Types slug={slug} types={data.types} /> : null}
          {showWarranties ? (
            <>
              <div className="grid grid-cols-1 gap-6 @3xl:grid-cols-2">
                <ExpiringWarranties items={lists.expiringWarranties} isLoading={lists.isLoading} />
                <RecentlyAdded items={lists.recent} isLoading={lists.isLoading} />
              </div>

              <WarrantyHealth counts={data.warrantyStatusCounts} isLoading={data.isLoading} />
            </>
          ) : (
            <RecentlyAdded items={lists.recent} isLoading={lists.isLoading} />
          )}
        </>
      )}
      <SavedViewsSection />
    </section>
  )
}

function Types({ slug, types }: { slug: string; types: [string, number][] }) {
  const { t } = useTranslation()
  const lookup = useItemTypeLookup()
  return (
    <Card className="space-y-3 p-5" data-testid="analytics-types">
      <h3 className="font-semibold">{t("dashboard:byType")}</h3>
      <ul className="grid gap-x-6 gap-y-1 sm:grid-cols-2 lg:grid-cols-3">
        {types.map(([type, count]) => (
          <li key={type} className="min-w-0">
            <Link
              to={commodityTypeHref(slug, type)}
              className="flex items-center justify-between gap-2 rounded-md p-2 text-sm hover:bg-muted"
            >
              <span className="break-words [overflow-wrap:anywhere]">
                {lookup.get(type)?.label ?? type}
              </span>
              <span className="font-medium tabular-nums">{count}</span>
            </Link>
          </li>
        ))}
      </ul>
    </Card>
  )
}
