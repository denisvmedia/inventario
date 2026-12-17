import { describe, expect, it } from "vitest"

import { DEFAULT_COMMODITY_QUERY, type CommodityQuery } from "@/features/commodities/query"
import {
  queryConditions,
  sortCondition,
  type QueryConditionLookups,
} from "@/features/commodities/queryConditions"
import { i18next } from "@/i18n"

const t = i18next.getFixedT("en")

const lookups: QueryConditionLookups = {
  areaNames: new Map([["a1", "Garage"]]),
  locationNames: new Map([["l1", "Home"]]),
  tagLabel: (slug) => slug.toUpperCase(),
  sellerNames: new Map([["s1", "Ikea"]]),
  typeLabel: (slug) => (slug === "furniture" ? "Furniture" : slug),
}

function query(patch: Partial<CommodityQuery>): CommodityQuery {
  return { ...DEFAULT_COMMODITY_QUERY, ...patch }
}

describe("queryConditions", () => {
  it("names nothing for the default query", () => {
    expect(queryConditions(t, DEFAULT_COMMODITY_QUERY, lookups)).toEqual([])
  })

  it("names every filter in toolbar order and removes each one alone", () => {
    const full = query({
      text: "lamp",
      types: ["furniture"],
      statuses: ["in_use"],
      locationId: "l1",
      areaId: "a1",
      sellerIds: ["s1"],
      warrantyStatuses: ["expiring"],
      lentOut: true,
      tags: { include: ["red", "blue"], mode: "any", exclude: ["old"], untagged: false },
      noPhoto: true,
      noPurchasePrice: true,
      noPurchaseDate: true,
      includeInactive: true,
      sort: "original_price",
      sortDesc: true,
    })
    const conditions = queryConditions(t, full, lookups)
    expect(conditions.map((c) => c.label)).toEqual([
      "Search “lamp”",
      "Furniture",
      "In Use",
      "Home",
      "Garage",
      "Seller Ikea",
      "Warranty ends within 60 days",
      "Lent out",
      "Any of: RED",
      "Any of: BLUE",
      "Not OLD",
      "No photo",
      "No purchase price",
      "No purchase date",
      "Inactive included",
    ])
    for (const condition of conditions) {
      const rest = queryConditions(t, condition.without(full), lookups)
      expect(rest.map((c) => c.key)).toEqual(
        conditions.filter((c) => c !== condition).map((c) => c.key)
      )
      // The sort is not a filter and stays.
      expect(condition.without(full).sort).toBe("original_price")
      expect(condition.without(full).sortDesc).toBe(true)
    }
  })

  it("drops an unreadable tag parameter with the tag condition it replaces", () => {
    const q = query({
      tags: { include: [], mode: "all", exclude: [], untagged: true },
      unreadable: { tag_mode: "sometimes" },
    })
    const [untagged] = queryConditions(t, q, lookups)
    expect(untagged.label).toBe("No tags")
    expect(untagged.without(q)).toMatchObject({
      tags: { untagged: false },
      unreadable: {},
    })
  })

  it("says when a condition names something deleted", () => {
    const q = query({ types: ["gone"], sellerIds: ["s9"], areaId: "a9" })
    const conditions = queryConditions(t, q, {
      ...lookups,
      stale: {
        tags: [],
        sellers: ["s9"],
        types: ["gone"],
        customFields: [],
        area: true,
        location: false,
      },
    })
    expect(conditions.map((c) => [c.label, c.stale])).toEqual([
      ["gone (deleted)", true],
      ["Deleted area", true],
      ["Deleted seller", true],
    ])
  })
})

describe("sortCondition", () => {
  it("names the field and the direction", () => {
    expect(sortCondition(t, query({ sort: "purchase_date", sortDesc: true }), [])).toEqual({
      label: "Sorted by Purchase date, descending",
      stale: false,
    })
  })
})
