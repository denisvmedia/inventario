import { useTranslation } from "react-i18next"
import { Link, useSearchParams } from "react-router-dom"

import { useCommodities } from "@/features/commodities/hooks"
import {
  hasCommodityFilters,
  writeCommodityQuery,
  type CommodityQuery,
} from "@/features/commodities/query"
import { useSectionVisible } from "@/features/group/sections"

interface SummaryProps {
  query: CommodityQuery
  total?: number
  location?: string
  onClearLocation: () => void
}

// Only offer group-wide shortcuts on the default inventory. Their target
// queries have exactly the same active-only scope as the counts.
export function InventorySummary({ query, total, location, onClearLocation }: SummaryProps) {
  const { t } = useTranslation()
  const [params] = useSearchParams()
  const enabled = !!total && !hasCommodityFilters(query)
  const showWarranties = useSectionVisible("warranties")
  const first = { page: 1, perPage: 1, includeInactive: false }
  const missing = useCommodities({ ...first, unassigned: true }, { enabled })
  const expiring = useCommodities(
    { ...first, warrantyStatuses: ["expiring"] },
    { enabled: enabled && showWarranties }
  )
  function href(change: Partial<CommodityQuery>) {
    const next = writeCommodityQuery(params, { ...query, ...change })
    next.delete("page")
    return "?" + next.toString()
  }

  return (
    <span className="flex flex-wrap items-baseline gap-x-3 text-sm" data-testid="inventory-summary">
      {query.locationId ? (
        <span className="inline-flex max-w-full items-baseline gap-2">
          <span className="truncate">{location ?? t("commodities:filter.location")}</span>
          <button
            type="button"
            className="shrink-0 text-primary underline-offset-4 hover:underline"
            onClick={onClearLocation}
          >
            {t("commodities:list.clearLocation")}
          </button>
        </span>
      ) : null}
      {total !== undefined && total > 0 ? t("commodities:list.subtitle", { count: total }) : null}
      {enabled && !missing.isPlaceholderData && missing.isSuccess && missing.data.total > 0 ? (
        <Link
          className="text-primary underline-offset-4 hover:underline"
          to={href({ unassigned: true })}
        >
          {t("commodities:list.unplaced", { count: missing.data.total })}
        </Link>
      ) : null}
      {enabled &&
      showWarranties &&
      !expiring.isPlaceholderData &&
      expiring.isSuccess &&
      expiring.data.total > 0 ? (
        <Link
          className="text-primary underline-offset-4 hover:underline"
          to={href({ warrantyStatuses: ["expiring"] })}
        >
          {t("commodities:list.expiring", { count: expiring.data.total })}
        </Link>
      ) : null}
    </span>
  )
}
