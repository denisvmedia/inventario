import { useTranslation } from "react-i18next"
import { Package, ShieldCheck, TrendingUp } from "lucide-react"

import { Skeleton } from "@/components/ui/skeleton"
import { useCommodities, useCommoditiesValue } from "@/features/commodities/hooks"
import type { ListCommoditiesOptions } from "@/features/commodities/api"
import { COVERED_WARRANTY_STATUSES } from "@/features/commodities/constants"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useSectionVisible } from "@/features/group/sections"
import { formatCurrency } from "@/lib/intl"
import { cn } from "@/lib/utils"
import { CommodityBrowser } from "@/pages/commodities/CommoditiesListPage"

export function AreaItemsPanel({ areaId }: { areaId: string }) {
  // Remount when changing areas. Neither the old query's placeholder rows
  // nor a bulk selection or an open form should cross that boundary.
  return (
    <section className="flex min-w-0 flex-col gap-4" data-testid="area-detail-items">
      <CommodityBrowser
        key={areaId}
        fixedAreaId={areaId}
        summary={(options, total) => <AreaStats options={options} total={total} />}
      />
    </section>
  )
}

function AreaStats({ options, total }: { options: ListCommoditiesOptions; total?: number | null }) {
  const { t } = useTranslation()
  const { currentGroup } = useCurrentGroup()
  const enabled = !!currentGroup
  const areaId = options.areaId
  const showWarranties = useSectionVisible("warranties")
  // Count across the entire filtered area, including pages we haven't
  // opened. Covered today means the same as in Reports: the warranty ends
  // today or later, so the ones ending within 60 days count too. A
  // warranty filter narrows that to the covered statuses it selects.
  const coveredStatuses: string[] = options.warrantyStatuses?.length
    ? COVERED_WARRANTY_STATUSES.filter((s) => options.warrantyStatuses?.includes(s))
    : [...COVERED_WARRANTY_STATUSES]
  const includeCovered = coveredStatuses.length > 0
  const warranties = useCommodities(
    { ...options, page: 1, perPage: 1, warrantyStatuses: coveredStatuses },
    { enabled: enabled && includeCovered && showWarranties }
  )
  const covered = !includeCovered
    ? 0
    : warranties.isPlaceholderData
      ? undefined
      : warranties.data?.total
  // Estimated value rollup — area totals come from the dedicated summary
  // endpoint keyed by area_id (not name), so multi-area-with-same-name
  // setups still resolve to the right value.
  const values = useCommoditiesValue({ enabled })
  const currency = currentGroup?.group_currency ?? "USD"
  const areaValueEntry = values.data?.areaTotals.find((entry) => entry.id === areaId)
  const valueCell: { value: string; loading: boolean } = values.isLoading
    ? { value: "", loading: true }
    : values.isError || !areaValueEntry
      ? { value: "—", loading: false }
      : { value: formatCurrency(areaValueEntry.value, currency), loading: false }
  // Items the area total leaves out because their value is unknown.
  const unvaluedInArea = areaValueEntry?.unvaluedCount ?? 0

  return (
    <div
      className={cn("grid gap-3", showWarranties ? "sm:grid-cols-3" : "sm:grid-cols-2")}
      data-testid="area-detail-items-stats"
    >
      <StatCell
        icon={Package}
        label={t("locations:areaDetail.items.statsItems")}
        testId="area-detail-items-total"
        value={total == null ? "—" : String(total)}
        loading={total === undefined}
      />
      {showWarranties ? (
        <StatCell
          icon={ShieldCheck}
          label={t("locations:areaDetail.items.statsCoveredWarranties")}
          value={covered == null ? "—" : String(covered)}
          loading={includeCovered && warranties.isLoading}
          valueClassName="text-status-active"
          iconClassName="text-status-active"
          testId="area-detail-items-covered-warranties"
        />
      ) : null}
      <StatCell
        icon={TrendingUp}
        label={t("locations:areaDetail.items.statsValue")}
        value={valueCell.value}
        loading={valueCell.loading}
        note={
          unvaluedInArea > 0
            ? t("locations:areaDetail.items.statsValueExcludes", { count: unvaluedInArea })
            : undefined
        }
        testId="area-detail-items-value"
      />
    </div>
  )
}

interface StatCellProps {
  icon: React.ElementType
  label: string
  value: string
  loading?: boolean
  // A second muted line under the label, e.g. what a total leaves out.
  note?: string
  testId?: string
  valueClassName?: string
  iconClassName?: string
}

function StatCell({
  icon: Icon,
  label,
  value,
  loading,
  note,
  testId,
  valueClassName,
  iconClassName,
}: StatCellProps) {
  return (
    <div
      className="flex items-center min-w-0 gap-3 rounded-xl border border-border bg-card px-4 py-3"
      data-testid={testId}
    >
      <Icon
        className={cn("size-4 shrink-0 text-muted-foreground", iconClassName)}
        aria-hidden="true"
      />
      <div className="min-w-0 [overflow-wrap:anywhere]">
        {loading ? (
          <Skeleton className="h-4 w-16" />
        ) : (
          <p className={cn("text-sm font-semibold leading-tight", valueClassName)}>{value}</p>
        )}
        <p className="text-xs text-muted-foreground">{label}</p>
        {note && !loading ? (
          <p className="text-xs text-muted-foreground" data-testid={testId && `${testId}-note`}>
            {note}
          </p>
        ) : null}
      </div>
    </div>
  )
}
