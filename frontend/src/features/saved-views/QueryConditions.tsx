import { useTranslation } from "react-i18next"

import { Badge } from "@/components/ui/badge"
import type { CommodityQuery } from "@/features/commodities/query"
import type { CustomField } from "@/features/customFields/api"
import { customFieldConditionLabel } from "@/features/customFields/conditionLabel"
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
  const staleTags = new Set(stale?.tags ?? [])
  const staleSellers = new Set(stale?.sellers ?? [])
  const staleTypes = new Set(stale?.types ?? [])
  const chips: { key: string; label: string; stale?: boolean }[] = []

  if (query.text) {
    chips.push({
      key: "text",
      label: t("commodities:savedViews.conditions.text", { text: query.text }),
    })
  }
  // A deleted type says so in words, like a deleted tag.
  for (const type of query.types) {
    const gone = staleTypes.has(type)
    const label = typeLabel(type)
    chips.push({
      key: `type-${type}`,
      label: gone ? t("commodities:savedViews.conditions.deletedType", { type: label }) : label,
      stale: gone,
    })
  }
  for (const status of query.statuses) {
    chips.push({ key: `status-${status}`, label: t(`commodities:status.${status}`) })
  }
  if (query.locationId) {
    chips.push({
      key: "location",
      label: stale?.location
        ? t("commodities:savedViews.conditions.deletedLocation")
        : (locationNames?.get(query.locationId) ?? t("commodities:filter.location")),
      stale: stale?.location,
    })
  }
  if (query.areaId) {
    chips.push({
      key: "area",
      label: stale?.area
        ? t("commodities:savedViews.conditions.deletedArea")
        : (areaNames.get(query.areaId) ?? t("commodities:filter.area")),
      stale: stale?.area,
    })
  }
  if (query.unassigned) {
    chips.push({ key: "unassigned", label: t("commodities:filter.unassigned") })
  }
  for (const id of query.sellerIds) {
    const gone = staleSellers.has(id)
    const name = sellerNames.get(id)
    chips.push({
      key: `seller-${id}`,
      label: gone
        ? t("commodities:filter.sellerUnknown")
        : name
          ? t("commodities:savedViews.conditions.seller", { seller: name })
          : t("commodities:filter.seller"),
      stale: gone,
    })
  }
  for (const w of query.warrantyStatuses) {
    // The filter's ranges are disjoint, so the chip names the range.
    chips.push({
      key: `warranty-${w}`,
      label: t(`commodities:savedViews.conditions.warrantyRange.${w}`),
    })
  }
  if (query.lentOut) chips.push({ key: "lent", label: t("commodities:filter.lentOut") })
  // A deleted tag says so in words, not only in color.
  const tagChip = (key: string, slug: string, condition: string) => {
    const stale = staleTags.has(slug)
    chips.push({
      key,
      label: stale ? t("commodities:savedViews.conditions.deletedTag", { condition }) : condition,
      stale,
    })
  }
  for (const slug of query.tags.include) {
    tagChip(
      `tag-${slug}`,
      slug,
      query.tags.mode === "any" && query.tags.include.length > 1
        ? t("commodities:savedViews.conditions.tagAny", { tag: tagLabel(slug) })
        : t("commodities:savedViews.conditions.tag", { tag: tagLabel(slug) })
    )
  }
  for (const slug of query.tags.exclude) {
    tagChip(
      `not-tag-${slug}`,
      slug,
      t("commodities:savedViews.conditions.notTag", { tag: tagLabel(slug) })
    )
  }
  if (query.tags.untagged) {
    chips.push({ key: "untagged", label: t("commodities:savedViews.conditions.untagged") })
  }
  if (query.noPhoto) {
    chips.push({ key: "noPhoto", label: t("commodities:filter.missingOptions.noPhoto") })
  }
  if (query.noPurchasePrice) {
    chips.push({
      key: "noPurchasePrice",
      label: t("commodities:filter.missingOptions.noPurchasePrice"),
    })
  }
  if (query.noPurchaseDate) {
    chips.push({
      key: "noPurchaseDate",
      label: t("commodities:filter.missingOptions.noPurchaseDate"),
    })
  }
  // A condition on a deleted custom field reads "Deleted field".
  for (const raw of query.customFields) {
    const { label, stale } = customFieldConditionLabel(t, raw, customFields)
    chips.push({ key: `cf-${raw}`, label, stale })
  }
  if (query.includeInactive) {
    chips.push({ key: "inactive", label: t("commodities:savedViews.conditions.inactive") })
  }
  const sortField = query.customFieldSort
    ? customFields?.find((f) => f.id === query.customFieldSort)
    : undefined
  const sortStale = query.customFieldSort !== "" && !!customFields && !sortField
  chips.push({
    key: "sort",
    stale: sortStale,
    label: t("commodities:savedViews.conditions.sort", {
      field: !query.customFieldSort
        ? t(`commodities:sort.${query.sort}`)
        : sortField
          ? sortField.name
          : sortStale
            ? t("customFields:filter.deletedField")
            : t("customFields:filter.someField"),
      direction: query.sortDesc
        ? t("commodities:savedViews.conditions.descending")
        : t("commodities:savedViews.conditions.ascending"),
    }),
  })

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
