import { useTranslation } from "react-i18next"

import { Badge } from "@/components/ui/badge"
import type { CommodityQuery } from "@/features/commodities/query"
import { queryConditions, sortCondition } from "@/features/commodities/queryConditions"
import type { CustomField } from "@/features/customFields/api"
import { cn } from "@/lib/utils"

import type { StaleReferences } from "./view"

interface QueryConditionsProps {
  query: CommodityQuery
  // Area names by ID, for the area condition.
  areaNames: ReadonlyMap<string, string>
  // Location names by ID, for the location condition; undefined while they
  // are not known.
  locationNames?: ReadonlyMap<string, string>
  // Tag labels by slug.
  tagLabel: (slug: string) => string
  // Seller names by ID, for the seller conditions.
  sellerNames: ReadonlyMap<string, string>
  // Item type labels by slug.
  typeLabel: (slug: string) => string
  // The group's custom fields, for the custom field conditions and sort;
  // undefined while they are not known.
  customFields?: readonly CustomField[]
  stale?: StaleReferences
}

// QueryConditions spells out a view's filter and sort as small badges, so
// a list of views says what each one shows. A condition naming something
// that no longer exists is marked as such.
export function QueryConditions({
  query,
  areaNames,
  locationNames,
  tagLabel,
  sellerNames,
  typeLabel,
  customFields,
  stale,
}: QueryConditionsProps) {
  const { t } = useTranslation()
  const sort = sortCondition(t, query, customFields)
  const chips: { key: string; label: string; stale?: boolean }[] = [
    ...queryConditions(t, query, {
      areaNames,
      locationNames,
      tagLabel,
      sellerNames,
      typeLabel,
      customFields,
      stale,
    }),
    { key: "sort", ...sort },
  ]

  return (
    <ul className="flex flex-wrap gap-1" data-testid="saved-view-conditions">
      {chips.map((chip) => (
        <li key={chip.key}>
          <Badge
            variant="outline"
            className={cn(
              "font-normal",
              chip.stale && "border-status-expiring/40 bg-status-expiring/10 text-status-expiring"
            )}
            data-stale={chip.stale ? "true" : undefined}
          >
            {chip.label}
          </Badge>
        </li>
      ))}
    </ul>
  )
}
