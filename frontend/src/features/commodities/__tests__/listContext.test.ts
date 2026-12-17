import { afterEach, describe, expect, it } from "vitest"

import {
  COMMODITIES_PAGE_SIZE,
  commodityHref,
  commoditiesListOptions,
  parseCommoditiesListParams,
  parsePageSize,
  storeCommoditiesPageSize,
} from "@/features/commodities/listContext"
import { parseListContext } from "@/lib/list-context"

const SLUG = "home"
const SCOPE = `/g/${SLUG}`

afterEach(() => {
  localStorage.removeItem("commodities:pageSize")
})

describe("parseCommoditiesListParams", () => {
  it("reads the page and every filter the Items list writes to its URL", () => {
    const params = parseCommoditiesListParams(
      new URLSearchParams(
        "page=3&q=lamp&type=electronics&type=furniture&status=sold&area=a1&seller=s1&warranty=expiring&lent_out=1&unassigned=1&inactive=1&tags=red,blue&tag_mode=any&no_photo=1&no_purchase_price=1&no_purchase_date=1&cf=f1:set&sort=-purchase_date"
      )
    )
    expect(params).toEqual({
      page: 3,
      perPage: COMMODITIES_PAGE_SIZE,
      query: {
        text: "lamp",
        types: ["electronics", "furniture"],
        statuses: ["sold"],
        areaId: "a1",
        locationId: "",
        unassigned: true,
        sellerIds: ["s1"],
        includeInactive: true,
        warrantyStatuses: ["expiring"],
        lentOut: true,
        tags: { include: ["red", "blue"], mode: "any", exclude: [], untagged: false },
        noPhoto: true,
        noPurchasePrice: true,
        noPurchaseDate: true,
        customFields: ["f1:set"],
        sort: "purchase_date",
        sortDesc: true,
        customFieldSort: "",
        unreadable: {},
      },
    })
  })

  it("reads the location filter (#2897)", () => {
    const params = parseCommoditiesListParams(new URLSearchParams("location=l1&area=a1"))
    expect(params.query.locationId).toBe("l1")
    expect(params.query.areaId).toBe("a1")
  })

  it("falls back to page 1 and name order for junk values", () => {
    const params = parseCommoditiesListParams(new URLSearchParams("page=abc&sort=colour"))
    expect(params.page).toBe(1)
    expect(params.query.sort).toBe("name")
    expect(params.query.sortDesc).toBe(false)
  })

  it("reads the page size from the URL, then from the last choice on this device", () => {
    expect(parseCommoditiesListParams(new URLSearchParams("per_page=96")).perPage).toBe(96)
    expect(parseCommoditiesListParams(new URLSearchParams("per_page=50")).perPage).toBe(
      COMMODITIES_PAGE_SIZE
    )
    storeCommoditiesPageSize(48)
    expect(parseCommoditiesListParams(new URLSearchParams("")).perPage).toBe(48)
    expect(parseCommoditiesListParams(new URLSearchParams("page=1")).perPage).toBe(48)
    expect(parseCommoditiesListParams(new URLSearchParams("per_page=24")).perPage).toBe(24)
  })

  it("counts pages of 24 past the first page when the URL names no size", () => {
    storeCommoditiesPageSize(48)
    expect(parseCommoditiesListParams(new URLSearchParams("page=3")).perPage).toBe(24)
    expect(parseCommoditiesListParams(new URLSearchParams("page=3&per_page=48")).perPage).toBe(48)
  })

  it("ignores the size picked on this device when asked to", () => {
    storeCommoditiesPageSize(96)
    const params = new URLSearchParams("")
    expect(parseCommoditiesListParams(params, { remembered: false }).perPage).toBe(24)
  })
})

describe("parsePageSize", () => {
  it("accepts only the offered sizes", () => {
    expect(parsePageSize("24")).toBe(24)
    expect(parsePageSize("48")).toBe(48)
    expect(parsePageSize("96")).toBe(96)
    expect(parsePageSize("100")).toBeUndefined()
    expect(parsePageSize("")).toBeUndefined()
    expect(parsePageSize(null)).toBeUndefined()
  })
})

describe("commoditiesListOptions", () => {
  it("builds the request the list page sends", () => {
    const opts = commoditiesListOptions(
      parseCommoditiesListParams(new URLSearchParams("q=lamp&warranty=active"))
    )
    expect(opts).toEqual({
      page: 1,
      perPage: COMMODITIES_PAGE_SIZE,
      search: "lamp",
      types: [],
      statuses: [],
      areaId: undefined,
      unassigned: undefined,
      includeInactive: false,
      warrantyStatuses: ["active"],
      lentOut: undefined,
      tags: undefined,
      tagMode: undefined,
      tagsExclude: undefined,
      noTags: undefined,
      sort: "name",
      sortDesc: false,
    })
  })
})

describe("commodityHref", () => {
  it("links the item page or its edit form, carrying the list", () => {
    const ctx = parseListContext(`${SCOPE}/commodities?q=lamp`, SCOPE)
    expect(commodityHref(SLUG, "c 1", null)).toBe(`${SCOPE}/commodities/c%201`)
    expect(commodityHref(SLUG, "c1", ctx)).toBe(
      `${SCOPE}/commodities/c1?from=${encodeURIComponent(`${SCOPE}/commodities?q=lamp`)}`
    )
    expect(commodityHref(SLUG, "c1", ctx, { edit: true })).toBe(
      `${SCOPE}/commodities/c1/edit?from=${encodeURIComponent(`${SCOPE}/commodities?q=lamp`)}`
    )
  })
})
