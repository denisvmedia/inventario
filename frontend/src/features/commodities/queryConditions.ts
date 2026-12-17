import type { TFunction } from "i18next"

import type { CustomField } from "@/features/customFields/api"
import { customFieldConditionLabel } from "@/features/customFields/conditionLabel"
import type { StaleReferences } from "@/features/saved-views/view"

import { withTagFilter, type CommodityQuery } from "./query"

// One condition of an item query in words, and the query without it.
export interface QueryCondition {
  key: string
  label: string
  // The condition names something that no longer exists.
  stale?: boolean
  // query with this condition removed and every other part kept.
  without: (query: CommodityQuery) => CommodityQuery
}

export interface QueryConditionLookups {
  // Area names by ID, for the area condition.
  areaNames: ReadonlyMap<string, string>
  // Location names by ID; undefined while they are not known.
  locationNames?: ReadonlyMap<string, string>
  tagLabel: (slug: string) => string
  // Seller names by ID.
  sellerNames: ReadonlyMap<string, string>
  typeLabel: (slug: string) => string
  // The group's custom fields; undefined while they are not known.
  customFields?: readonly CustomField[]
  stale?: StaleReferences
}

function without<T>(values: readonly T[], value: T): T[] {
  return values.filter((v) => v !== value)
}

// The filter conditions of query, in the order the toolbar offers them.
// The sort is not a filter; sortCondition describes it.
export function queryConditions(
  t: TFunction,
  query: CommodityQuery,
  lookups: QueryConditionLookups
): QueryCondition[] {
  const { stale } = lookups
  const staleTags = new Set(stale?.tags ?? [])
  const staleSellers = new Set(stale?.sellers ?? [])
  const staleTypes = new Set(stale?.types ?? [])
  const conditions: QueryCondition[] = []

  if (query.text) {
    conditions.push({
      key: "text",
      label: t("commodities:savedViews.conditions.text", { text: query.text }),
      without: (q) => ({ ...q, text: "" }),
    })
  }
  // A deleted type says so in words, like a deleted tag.
  for (const type of query.types) {
    const gone = staleTypes.has(type)
    const label = lookups.typeLabel(type)
    conditions.push({
      key: `type-${type}`,
      label: gone ? t("commodities:savedViews.conditions.deletedType", { type: label }) : label,
      stale: gone,
      without: (q) => ({ ...q, types: without(q.types, type) }),
    })
  }
  for (const status of query.statuses) {
    conditions.push({
      key: `status-${status}`,
      label: t(`commodities:status.${status}`),
      without: (q) => ({ ...q, statuses: without(q.statuses, status) }),
    })
  }
  if (query.locationId) {
    conditions.push({
      key: "location",
      label: stale?.location
        ? t("commodities:savedViews.conditions.deletedLocation")
        : (lookups.locationNames?.get(query.locationId) ?? t("commodities:filter.location")),
      stale: stale?.location,
      without: (q) => ({ ...q, locationId: "" }),
    })
  }
  if (query.areaId) {
    conditions.push({
      key: "area",
      label: stale?.area
        ? t("commodities:savedViews.conditions.deletedArea")
        : (lookups.areaNames.get(query.areaId) ?? t("commodities:filter.area")),
      stale: stale?.area,
      without: (q) => ({ ...q, areaId: "" }),
    })
  }
  if (query.unassigned) {
    conditions.push({
      key: "unassigned",
      label: t("commodities:filter.unassigned"),
      without: (q) => ({ ...q, unassigned: false }),
    })
  }
  for (const id of query.sellerIds) {
    const gone = staleSellers.has(id)
    const name = lookups.sellerNames.get(id)
    conditions.push({
      key: `seller-${id}`,
      label: gone
        ? t("commodities:filter.sellerUnknown")
        : name
          ? t("commodities:savedViews.conditions.seller", { seller: name })
          : t("commodities:filter.seller"),
      stale: gone,
      without: (q) => ({ ...q, sellerIds: without(q.sellerIds, id) }),
    })
  }
  for (const w of query.warrantyStatuses) {
    // The filter's ranges are disjoint; the chip names the one picked.
    conditions.push({
      key: `warranty-${w}`,
      label: t(`commodities:savedViews.conditions.warrantyRange.${w}`),
      without: (q) => ({ ...q, warrantyStatuses: without(q.warrantyStatuses, w) }),
    })
  }
  if (query.lentOut) {
    conditions.push({
      key: "lent",
      label: t("commodities:filter.lentOut"),
      without: (q) => ({ ...q, lentOut: false }),
    })
  }
  // A deleted tag says so in words, not only in color.
  const tagLabel = (slug: string, condition: string) =>
    staleTags.has(slug)
      ? t("commodities:savedViews.conditions.deletedTag", { condition })
      : condition
  for (const slug of query.tags.include) {
    const condition =
      query.tags.mode === "any" && query.tags.include.length > 1
        ? t("commodities:savedViews.conditions.tagAny", { tag: lookups.tagLabel(slug) })
        : t("commodities:savedViews.conditions.tag", { tag: lookups.tagLabel(slug) })
    conditions.push({
      key: `tag-${slug}`,
      label: tagLabel(slug, condition),
      stale: staleTags.has(slug),
      without: (q) => withTagFilter(q, { ...q.tags, include: without(q.tags.include, slug) }),
    })
  }
  for (const slug of query.tags.exclude) {
    conditions.push({
      key: `not-tag-${slug}`,
      label: tagLabel(
        slug,
        t("commodities:savedViews.conditions.notTag", { tag: lookups.tagLabel(slug) })
      ),
      stale: staleTags.has(slug),
      without: (q) => withTagFilter(q, { ...q.tags, exclude: without(q.tags.exclude, slug) }),
    })
  }
  if (query.tags.untagged) {
    conditions.push({
      key: "untagged",
      label: t("commodities:savedViews.conditions.untagged"),
      without: (q) => withTagFilter(q, { ...q.tags, untagged: false }),
    })
  }
  if (query.noPhoto) {
    conditions.push({
      key: "noPhoto",
      label: t("commodities:filter.missingOptions.noPhoto"),
      without: (q) => ({ ...q, noPhoto: false }),
    })
  }
  if (query.noPurchasePrice) {
    conditions.push({
      key: "noPurchasePrice",
      label: t("commodities:filter.missingOptions.noPurchasePrice"),
      without: (q) => ({ ...q, noPurchasePrice: false }),
    })
  }
  if (query.noPurchaseDate) {
    conditions.push({
      key: "noPurchaseDate",
      label: t("commodities:filter.missingOptions.noPurchaseDate"),
      without: (q) => ({ ...q, noPurchaseDate: false }),
    })
  }
  // A condition on a deleted custom field reads "Deleted field".
  for (const raw of query.customFields) {
    const { label, stale } = customFieldConditionLabel(t, raw, lookups.customFields)
    conditions.push({
      key: `cf-${raw}`,
      label,
      stale,
      without: (q) => ({ ...q, customFields: without(q.customFields, raw) }),
    })
  }
  if (query.includeInactive) {
    conditions.push({
      key: "inactive",
      label: t("commodities:savedViews.conditions.inactive"),
      without: (q) => ({ ...q, includeInactive: false }),
    })
  }
  return conditions
}

// The sort of query in words. A sort by a field the group no longer has is
// marked stale.
export function sortCondition(
  t: TFunction,
  query: CommodityQuery,
  customFields: readonly CustomField[] | undefined
): { label: string; stale: boolean } {
  const sortField = query.customFieldSort
    ? customFields?.find((f) => f.id === query.customFieldSort)
    : undefined
  const stale = query.customFieldSort !== "" && !!customFields && !sortField
  return {
    stale,
    label: t("commodities:savedViews.conditions.sort", {
      field: !query.customFieldSort
        ? t(`commodities:sort.${query.sort}`)
        : sortField
          ? sortField.name
          : stale
            ? t("customFields:filter.deletedField")
            : t("customFields:filter.someField"),
      direction: query.sortDesc
        ? t("commodities:savedViews.conditions.descending")
        : t("commodities:savedViews.conditions.ascending"),
    }),
  }
}
