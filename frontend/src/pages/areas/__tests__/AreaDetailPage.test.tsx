import { http, HttpResponse } from "msw"
import { beforeEach, describe, expect, it } from "vitest"
import { Route } from "react-router-dom"
import { screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"

import { AreaDetailPage } from "@/pages/areas/AreaDetailPage"
import { GroupProvider } from "@/features/group/GroupContext"
import { ConfirmProvider } from "@/hooks/useConfirm"
import { pickRadixSelect } from "@/test/radix"
import { renderWithProviders } from "@/test/render"
import { WhenRoleKnown } from "@/test/role-known"
import { server } from "@/test/server"
import {
  apiUrl,
  areaHandlers,
  commodityHandlers,
  fileHandlers,
  groupHandlers,
  locationHandlers,
  memberHandlers,
  sellerHandlers,
  serviceHandlers,
  loanHandlers,
  tagHandlers,
} from "@/test/handlers"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import type { Schema } from "@/types"

const SLUG = "household"
const groupFixture: Schema<"models.LocationGroup">[] = [
  { id: "g1", slug: SLUG, name: "Household", group_currency: "USD" },
]

function locationResource(id: string, attrs: { name: string; address?: string }) {
  return { id, type: "locations", attributes: { ...attrs, id } }
}

function areaResource(id: string, attrs: { name: string; location_id: string }) {
  return { id, type: "areas", attributes: { ...attrs, id } }
}

interface CommodityAttrs {
  name: string
  area_id: string
  status?: string
  type?: string
  short_name?: string
  current_price?: number
  draft?: boolean
}

function commodityResource(id: string, attrs: CommodityAttrs) {
  return { id, type: "commodities", attributes: { ...attrs, id } }
}

function commodityListBody(items: ReturnType<typeof commodityResource>[]) {
  return { data: items, meta: { commodities: items.length } }
}

function renderDetail(initialPath: string, props: { initialMode?: "edit" } = {}) {
  setAccessToken("good-token")
  return renderWithProviders({
    withAuth: true,
    initialPath,
    routes: (
      <Route
        path="/g/:groupSlug/areas/:id"
        element={
          <ConfirmProvider>
            <GroupProvider>
              <WhenRoleKnown>
                <AreaDetailPage {...props} />
              </WhenRoleKnown>
            </GroupProvider>
          </ConfirmProvider>
        }
      />
    ),
  })
}

// The page offers write actions by the caller's role. Every test runs as
// the group's owner unless it registers another role with
// memberHandlers.asRole before rendering.
beforeEach(() => {
  localStorage.removeItem("commodities:viewMode")
  localStorage.removeItem("areaItems:viewMode")
  localStorage.removeItem("commodities:pageSize")
  server.use(
    ...memberHandlers.asRole("g1", "owner"),
    ...areaHandlers.list(SLUG, [areaResource("a1", { name: "Kitchen", location_id: "loc1" })]),
    ...sellerHandlers.list(SLUG, []),
    ...loanHandlers.counts(SLUG),
    ...serviceHandlers.counts(SLUG),
    ...tagHandlers.list(SLUG),
    http.get(apiUrl(`/g/${SLUG}/settings`), () => HttpResponse.json({}))
  )
})

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
})

describe("<AreaDetailPage />", () => {
  it("renders the area's name + parent-location breadcrumb", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.detail(
        SLUG,
        "a1",
        areaResource("a1", {
          name: "Kitchen",
          location_id: "loc1",
        })
      ),
      ...locationHandlers.detail(
        SLUG,
        "loc1",
        locationResource("loc1", {
          name: "Main House",
        })
      ),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.values(SLUG, {
        areaTotals: [{ name: "Kitchen", total: 0 }],
      }),
      ...fileHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/areas/a1`)
    await waitFor(() =>
      expect(screen.getByRole("heading", { name: "Kitchen" })).toBeInTheDocument()
    )
    // Parent-location resolves on a chained fetch (area → location_id
    // → /locations/:id), so wait again for the breadcrumb to fill in.
    const crumbs = await screen.findByTestId("area-detail-breadcrumb")
    await waitFor(() => {
      expect(within(crumbs).getByTestId("breadcrumb-location")).toHaveTextContent("Main House")
    })
    expect(within(crumbs).getByTestId("breadcrumb-locations")).toHaveAttribute(
      "href",
      `/g/${SLUG}/locations`
    )
    expect(within(crumbs).getByTestId("breadcrumb-location")).toHaveAttribute(
      "href",
      `/g/${SLUG}/locations/loc1`
    )
    expect(within(crumbs).getByTestId("breadcrumb-current")).toHaveTextContent("Kitchen")
    // Stats strip + empty-state list.
    expect(await screen.findByTestId("area-detail-items-stats")).toBeInTheDocument()
    expect(await screen.findByTestId("commodities-empty")).toBeInTheDocument()
    // Delete is the red outline trigger of a detail surface (#2914).
    const deleteTrigger = screen.getByTestId("area-detail-delete")
    expect(deleteTrigger).toHaveAttribute("data-variant", "outline")
    expect(deleteTrigger).toHaveClass(
      "text-destructive",
      "hover:bg-destructive/10",
      "hover:text-destructive"
    )
  })

  it("offers the area label and the area-plus-items label sheet (#2807)", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.detail(
        SLUG,
        "a1",
        areaResource("a1", { name: "Cellar", location_id: "loc1" })
      ),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Home" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Home" })]),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.values(SLUG, { areaTotals: [] }),
      ...fileHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/areas/a1`)
    await user.click(await screen.findByTestId("area-detail-print-labels"))
    expect(await screen.findByTestId("area-detail-print-area-label")).toHaveAttribute(
      "href",
      `/g/${SLUG}/labels?area=a1`
    )
    expect(screen.getByTestId("area-detail-print-item-labels")).toHaveAttribute(
      "href",
      `/g/${SLUG}/labels?area=a1&area_items=a1`
    )
  })

  it("auto-opens the edit dialog when initialMode='edit'", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.detail(
        SLUG,
        "a1",
        areaResource("a1", {
          name: "Workshop",
          location_id: "loc1",
        })
      ),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Garage" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Garage" })]),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.values(SLUG, { areaTotals: [] }),
      ...fileHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/areas/a1`, { initialMode: "edit" })
    expect(await screen.findByTestId("area-form-dialog")).toBeInTheDocument()
  })

  it("renders the per-area items list with stats, rows, and detail links", async () => {
    // The page calls useCommodities with includeInactive: false, so the
    // BE would filter to in_use rows; the values endpoint sums only
    // non-draft in_use commodities. Both fixtures stay in_use so the
    // numbers line up with real behaviour.
    const items = [
      commodityResource("c1", {
        name: "Espresso machine",
        area_id: "a1",
        status: "in_use",
        type: "white_goods",
        short_name: "Coffee bar",
        current_price: 350,
      }),
      commodityResource("c2", {
        name: "Toaster",
        area_id: "a1",
        status: "in_use",
        type: "white_goods",
        current_price: 25,
      }),
    ]
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.detail(
        SLUG,
        "a1",
        areaResource("a1", { name: "Kitchen", location_id: "loc1" })
      ),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      // commodityHandlers.list reports total=data.length when no meta is
      // passed; the "Items" stat reads from total, so we want it to match.
      http.get(apiUrl(`/g/${SLUG}/commodities`), () => HttpResponse.json(commodityListBody(items))),
      // Match by id (BE NamedTotal shape after #1632 deserializer fix).
      ...commodityHandlers.values(SLUG, {
        areaTotals: [{ id: "a1", name: "Kitchen", value: 375 }],
      }),
      ...fileHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/areas/a1?view=list`)

    const list = await screen.findByTestId("commodities-table")
    const rows = within(list).getAllByTestId("commodity-row")
    expect(rows).toHaveLength(2)
    for (const link of ["commodity-row-link", "commodity-page-link"]) {
      const href = within(rows[0]!).getByTestId(link).getAttribute("href")!
      const url = new URL(href, "https://example.test")
      expect(url.pathname).toBe(`/g/${SLUG}/commodities/c1`)
      expect(url.searchParams.get("from")).toEqual(`/g/${SLUG}/areas/a1?view=list`)
    }
    expect(within(rows[0]!).getByText("Espresso machine")).toBeInTheDocument()
    expect(within(rows[0]!).getByText("Coffee bar")).toBeInTheDocument()
    // Stats: count = 2 in_use, total = $375.00.
    const stats = screen.getByTestId("area-detail-items-stats")
    expect(within(stats).getByTestId("area-detail-items-total")).toHaveTextContent("2")
    expect(within(stats).getByText("$375.00")).toBeInTheDocument()
  })

  it("shows the empty state when the area has no items", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.detail(
        SLUG,
        "a1",
        areaResource("a1", { name: "Attic", location_id: "loc1" })
      ),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.values(SLUG, { areaTotals: [] }),
      ...fileHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/areas/a1`)
    expect(await screen.findByTestId("commodities-empty")).toBeInTheDocument()
    expect(screen.queryByTestId("commodities-table")).not.toBeInTheDocument()
  })

  // #3356: the Items stat counts what the list shows, active items by
  // default; the delete takes the inactive ones too. The dialog states the
  // server's count and how many of the items are inactive.
  it("states how many of the area's items are inactive in the delete dialog", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.detail(
        SLUG,
        "a1",
        areaResource("a1", { name: "Kitchen", location_id: "loc1" })
      ),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...commodityHandlers.values(SLUG, { areaTotals: [] }),
      ...fileHandlers.list(SLUG, []),
      http.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const url = new URL(request.url)
        const active = [
          commodityResource("c1", { name: "Espresso", area_id: "a1", status: "in_use" }),
          commodityResource("c2", { name: "Toaster", area_id: "a1", status: "in_use" }),
        ]
        if (url.searchParams.get("include_inactive") === "true") {
          return HttpResponse.json(
            commodityListBody([
              ...active,
              commodityResource("c3", { name: "Old Blender", area_id: "a1", status: "sold" }),
            ])
          )
        }
        return HttpResponse.json(commodityListBody(active))
      })
    )
    renderDetail(`/g/${SLUG}/areas/a1`)
    await waitFor(() =>
      expect(screen.getByTestId("area-detail-items-total")).toHaveTextContent("2")
    )
    await user.click(screen.getByTestId("area-detail-delete"))
    const dialog = await screen.findByTestId("delete-with-items-dialog")
    expect(
      within(dialog).getByText(
        "This area still holds 3 items, 1 of them inactive. Choose what happens to them."
      )
    ).toBeInTheDocument()
  })

  // #3303: the area's estimated value reads like the group's in Reports.
  describe("what the area's estimated value covers (#3303)", () => {
    async function renderArea(areaTotal: Parameters<typeof commodityHandlers.values>[1]) {
      server.use(
        ...groupHandlers.list(groupFixture),
        ...areaHandlers.detail(
          SLUG,
          "a1",
          areaResource("a1", { name: "Kitchen", location_id: "loc1" })
        ),
        ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
        ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
        ...commodityHandlers.list(SLUG, []),
        ...commodityHandlers.values(SLUG, areaTotal),
        ...fileHandlers.list(SLUG, [])
      )
      renderDetail(`/g/${SLUG}/areas/a1`)
      const cell = await screen.findByTestId("area-detail-items-value")
      await waitFor(() => expect(cell).toHaveTextContent("Est. value"))
      await waitFor(() => expect(cell.querySelector(".animate-pulse")).toBeNull())
      return cell
    }

    it("shows no number and names the items to review for an area of drafts", async () => {
      const cell = await renderArea({
        areaTotals: [{ id: "a1", name: "Kitchen", value: 0, draftCount: 2 }],
      })
      expect(cell).toHaveTextContent("—")
      expect(cell).toHaveTextContent("No items in use to value yet")
      const note = await screen.findByTestId("area-detail-value-note")
      expect(note).toHaveTextContent("Not in the estimated value: 2 items to review.")
    })

    it("tells an unknown value apart from a zero", async () => {
      const cell = await renderArea({
        areaTotals: [{ id: "a1", name: "Kitchen", value: 0, valuedCount: 0, unvaluedCount: 2 }],
      })
      expect(cell).toHaveTextContent("—")
      expect(cell).not.toHaveTextContent("$0")
      expect(cell).toHaveTextContent("No value known for any of the 2 items in use")
      expect(screen.queryByTestId("area-detail-value-note")).toBeNull()
    })

    it("shows a genuine zero and links to the area's items not in use", async () => {
      const cell = await renderArea({
        areaTotals: [{ id: "a1", name: "Kitchen", value: 0, valuedCount: 1, inactiveCount: 1 }],
      })
      expect(cell).toHaveTextContent("$0.00")
      expect(cell).toHaveTextContent("Current value or purchase price of 1 item")
      const link = within(await screen.findByTestId("area-detail-value-note")).getByRole("link", {
        name: "Show items not in use",
      })
      const href = new URL(link.getAttribute("href") ?? "", "http://x")
      expect(href.searchParams.get("area")).toBe("a1")
      expect(href.searchParams.get("inactive")).toBeNull()
    })

    it("shows no number for an area that holds no item", async () => {
      const cell = await renderArea({ areaTotals: [] })
      expect(cell).toHaveTextContent("—")
      expect(cell).toHaveTextContent("No items in use to value yet")
    })
  })

  it("renders the toolbar (search + filters + sort + view-mode toggles) and the covered-warranties stat", async () => {
    const items = [
      commodityResource("c1", {
        name: "Espresso",
        area_id: "a1",
        status: "in_use",
        type: "white_goods",
        current_price: 100,
      }),
    ]
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.detail(
        SLUG,
        "a1",
        areaResource("a1", { name: "Kitchen", location_id: "loc1" })
      ),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      http.get(apiUrl(`/g/${SLUG}/commodities`), () => HttpResponse.json(commodityListBody(items))),
      ...commodityHandlers.values(SLUG, {
        areaTotals: [{ id: "a1", name: "Kitchen", value: 100 }],
      }),
      ...fileHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/areas/a1`)
    await screen.findByTestId("commodities-toolbar")
    expect(screen.getByTestId("commodities-search")).toBeInTheDocument()
    expect(screen.getByTestId("commodities-filter-type")).toBeInTheDocument()
    expect(screen.getByTestId("commodities-filter-status")).toBeInTheDocument()
    expect(screen.getByTestId("commodities-filter-warranty")).toBeInTheDocument()
    expect(screen.getByTestId("commodities-sort")).toBeInTheDocument()
    expect(screen.getByTestId("commodities-view-grid")).toBeInTheDocument()
    expect(screen.getByTestId("commodities-view-list")).toBeInTheDocument()
    expect(screen.getByTestId("commodities-view-compact")).toBeInTheDocument()
    // Covered-warranties stat — third stat cell, mock-parity Level 3.
    expect(screen.getByTestId("area-detail-items-covered-warranties")).toBeInTheDocument()
  })

  it("counts warranties that end soon as covered today (#3288)", async () => {
    const items = [
      commodityResource("c1", { name: "Kettle", area_id: "a1", status: "in_use" }),
      commodityResource("c2", { name: "Fridge", area_id: "a1", status: "in_use" }),
    ]
    const warrantyQueries: string[][] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.detail(
        SLUG,
        "a1",
        areaResource("a1", { name: "Kitchen", location_id: "loc1" })
      ),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      http.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const statuses = new URL(request.url).searchParams.getAll("warranty_status")
        if (statuses.length === 0) return HttpResponse.json(commodityListBody(items))
        warrantyQueries.push(statuses.sort())
        // One warranty ends in 27 days, the other in a year: both cover
        // their item today.
        return HttpResponse.json({ data: items.slice(0, 1), meta: { commodities: 2 } })
      }),
      ...commodityHandlers.values(SLUG, { areaTotals: [] }),
      ...fileHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/areas/a1`)
    const stat = await screen.findByTestId("area-detail-items-covered-warranties")
    await waitFor(() => expect(stat).toHaveTextContent("2"))
    expect(stat).toHaveTextContent("Covered today")
    expect(warrantyQueries.at(-1)).toEqual(["active", "expiring"])
  })

  it("typing in the toolbar search debounces a refetch with the q= filter applied", async () => {
    const commodityRequestQueries: string[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.detail(
        SLUG,
        "a1",
        areaResource("a1", { name: "Kitchen", location_id: "loc1" })
      ),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      // Capture every commodities request so we can assert the debounced
      // search round-tripped into the BE query. MemoryRouter doesn't
      // mutate window.location, so the URL itself isn't observable — the
      // refetch IS, and that's what users actually feel.
      http.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        commodityRequestQueries.push(new URL(request.url).search)
        return HttpResponse.json(commodityListBody([]))
      }),
      ...commodityHandlers.values(SLUG, { areaTotals: [] }),
      ...fileHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/areas/a1`)
    const search = await screen.findByTestId("commodities-search")
    const user = userEvent.setup()
    await user.type(search, "drill")
    await waitFor(
      () => {
        expect(commodityRequestQueries.some((q) => /[?&]q=drill\b/.test(q))).toBe(true)
      },
      { timeout: 2000 }
    )
  })

  it("keeps area scope on clear, tag links and bulk edits, even with conflicting filters", async () => {
    const edits: Record<string, unknown>[] = []
    const requests: URLSearchParams[] = []
    const user = userEvent.setup()
    localStorage.setItem("areaItems:viewMode", "list")
    server.use(
      ...commodityHandlers.bulkUpdate(SLUG, {
        onRequest: (attrs) => edits.push(attrs),
        respond: () => commodityHandlers.bulkResultResponse({ succeeded: ["c1"] }),
      }),
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.detail(
        SLUG,
        "a1",
        areaResource("a1", { name: "Kitchen", location_id: "loc1" })
      ),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "House" })),
      ...locationHandlers.list(SLUG, []),
      ...commodityHandlers.values(SLUG, { areaTotals: [] }),
      ...fileHandlers.list(SLUG, []),
      http.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const params = new URL(request.url).searchParams
        requests.push(params)
        const data =
          params.has("q") || params.has("warranty_status")
            ? []
            : [
                {
                  id: "c1",
                  type: "commodities",
                  attributes: { id: "c1", name: "Clock", area_id: "a1", tags: ["new"] },
                },
              ]
        return HttpResponse.json({
          data,
          meta: { commodities: data.length ? 50 : 0, selection_digest: "kitchen-items" },
        })
      })
    )
    renderDetail(`/g/${SLUG}/areas/a1?q=absent&area=a2&location=bad&unassigned=1&per_page=48`)
    await screen.findByTestId("commodities-empty-filtered")
    expect(screen.queryByTestId("commodities-filter-location")).not.toBeInTheDocument()
    expect(screen.queryByTestId("commodities-filter-area")).not.toBeInTheDocument()
    expect(screen.queryByTestId("commodities-filter-unassigned")).not.toBeInTheDocument()
    await user.click(screen.getByTestId("commodities-clear-filters"))
    await screen.findByTestId("commodity-row")
    expect(screen.queryByTestId("commodities-clear-filters")).not.toBeInTheDocument()
    await user.click(screen.getByTestId("commodities-view-grid"))
    const tag = await screen.findByTestId("commodity-card-tag")
    expect(tag.getAttribute("href")).toContain(`/g/${SLUG}/areas/a1?`)
    await user.click(tag)
    await waitFor(() => expect(requests.some((p) => p.get("tags") === "new")).toBe(true))
    expect(requests.some((p) => p.get("per_page") === "48" && !p.has("q"))).toBe(true)
    await user.click(screen.getByTestId("commodity-select"))
    await user.click(await screen.findByTestId("commodities-select-all-matching"))
    await user.click(screen.getByTestId("commodities-bulk-edit"))
    await user.click(await screen.findByTestId("commodities-bulk-edit-type"))
    await screen.findByTestId("bulk-type-dialog")
    await pickRadixSelect(user, /^Type$/i, { optionLabel: /^Electronics$/i })
    await user.click(screen.getByTestId("bulk-type-confirm"))
    await waitFor(() => expect(edits).toHaveLength(1))
    expect(edits[0].expected_digest).toBe("kitchen-items")
    const bulkQuery = new URLSearchParams(edits[0].query as string)
    expect(bulkQuery.get("area_id")).toBe("a1")
    expect(bulkQuery.get("tags")).toBe("new")
    for (const params of requests) {
      expect(params.get("area_id")).toBe("a1")
      expect(params.has("location_id")).toBe(false)
      expect(params.has("unassigned")).toBe(false)
    }
  })

  it("renders the Area Files panel under the items section (linked_entity_type=area)", async () => {
    let filesUrl: URL | undefined
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.detail(
        SLUG,
        "a1",
        areaResource("a1", { name: "Kitchen", location_id: "loc1" })
      ),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.values(SLUG, { areaTotals: [] }),
      // Capture the query string so we can verify the panel scoped its
      // GET to this area via linked_entity_type=area. The handler still
      // returns an empty list so the panel renders its empty state.
      http.get(apiUrl(`/g/${SLUG}/files`), ({ request }) => {
        filesUrl = new URL(request.url)
        return HttpResponse.json({ data: [], meta: { files: 0, total: 0 } })
      })
    )
    renderDetail(`/g/${SLUG}/areas/a1`)
    // The Files panel mounts unconditionally on area-detail once the
    // area resolves. Wait for its empty state then verify the GET that
    // backed it carried the right linkage query params.
    await screen.findByText(/no files attached/i)
    await waitFor(() => {
      expect(filesUrl?.searchParams.get("linked_entity_type")).toBe("area")
      expect(filesUrl?.searchParams.get("linked_entity_id")).toBe("a1")
    })
  })

  it("swaps the items into a grid when the view-grid toggle is clicked", async () => {
    const items = [
      commodityResource("c1", {
        name: "Espresso",
        area_id: "a1",
        status: "in_use",
        type: "white_goods",
        current_price: 100,
      }),
      commodityResource("c2", {
        name: "Toaster",
        area_id: "a1",
        status: "in_use",
        type: "white_goods",
        current_price: 25,
      }),
    ]
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.detail(
        SLUG,
        "a1",
        areaResource("a1", { name: "Kitchen", location_id: "loc1" })
      ),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      http.get(apiUrl(`/g/${SLUG}/commodities`), () => HttpResponse.json(commodityListBody(items))),
      ...commodityHandlers.values(SLUG, {
        areaTotals: [{ id: "a1", name: "Kitchen", value: 125 }],
      }),
      ...fileHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/areas/a1?view=list`)
    // The URL explicitly requests rows.
    await screen.findByTestId("commodities-table")
    expect(screen.queryByTestId("commodities-grid")).not.toBeInTheDocument()
    // Click the grid toggle; renderer flips. The same backing rows are
    // re-rendered as cards, so the count must match.
    const user = userEvent.setup()
    await user.click(screen.getByTestId("commodities-view-grid"))
    const grid = await screen.findByTestId("commodities-grid")
    expect(within(grid).getAllByTestId("commodity-card")).toHaveLength(2)
    expect(screen.queryByTestId("commodities-table")).not.toBeInTheDocument()
  })

  it("requests the selected page when the total exceeds the page size", async () => {
    // The server reports 50 items, so the first page of 24 has a successor.
    const items = Array.from({ length: 24 }).map((_, i) =>
      commodityResource(`c${i}`, {
        name: `Item ${i}`,
        area_id: "a1",
        status: "in_use",
        type: "other",
      })
    )
    const commodityRequestQueries: string[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.detail(
        SLUG,
        "a1",
        areaResource("a1", { name: "Workshop", location_id: "loc1" })
      ),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Garage" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Garage" })]),
      http.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        commodityRequestQueries.push(new URL(request.url).search)
        // total > items.length forces the pagination block to render.
        // The FE list-shape reads `meta.commodities` as the total
        // (`features/commodities/api.ts`), so that's the value that
        // matters here.
        return HttpResponse.json({
          data: items,
          meta: { commodities: 50, page: 1, per_page: 24, total_pages: 3 },
        })
      }),
      ...commodityHandlers.values(SLUG, { areaTotals: [] }),
      ...fileHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/areas/a1`)
    await screen.findByTestId("commodities-pagination")
    const user = userEvent.setup()
    await user.click(screen.getByTestId("commodities-pagination-page-2"))
    await waitFor(
      () => {
        expect(commodityRequestQueries.some((q) => /[?&]page=2\b/.test(q))).toBe(true)
      },
      { timeout: 2000 }
    )
  })

  it("ignores an unknown ?sort= field and falls back to name ascending (no surprise -name desc)", async () => {
    // Regression guard for the sort fallback: `?sort=-bogus` used to
    // leak `desc=true` into the request because the panel split the
    // raw string before validating the field. The fallback now also
    // resets the direction so the user never sees a surprise Z→A sort.
    const commodityRequestQueries: string[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.detail(
        SLUG,
        "a1",
        areaResource("a1", { name: "Kitchen", location_id: "loc1" })
      ),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      http.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        commodityRequestQueries.push(new URL(request.url).search)
        return HttpResponse.json(commodityListBody([]))
      }),
      ...commodityHandlers.values(SLUG, { areaTotals: [] }),
      ...fileHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/areas/a1?sort=-bogus`)
    await waitFor(() => {
      expect(commodityRequestQueries.length).toBeGreaterThan(0)
    })
    // The request must carry sort=name (ascending — the `-` prefix
    // emits when sortDesc is true). It must NOT carry sort=-name.
    const last = commodityRequestQueries[commodityRequestQueries.length - 1]!
    expect(last).toMatch(/[?&]sort=name\b/)
    expect(last).not.toMatch(/[?&]sort=-/)
  })

  it("falls through to the area-error Alert when the area request fails", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      http.get(apiUrl(`/g/${SLUG}/areas/a1`), () =>
        HttpResponse.json({ error: "boom" }, { status: 500 })
      )
    )
    renderDetail(`/g/${SLUG}/areas/a1`)
    expect(await screen.findByTestId("area-detail-error")).toBeInTheDocument()
  })
})

describe("<AreaDetailPage /> in a group that hides warranties (#1607)", () => {
  it("leaves out the covered-warranties stat", async () => {
    server.use(
      ...groupHandlers.list([{ ...groupFixture[0], hidden_sections: ["warranties"] }]),
      ...areaHandlers.detail(
        SLUG,
        "a1",
        areaResource("a1", { name: "Kitchen", location_id: "loc1" })
      ),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      http.get(apiUrl(`/g/${SLUG}/commodities`), () =>
        HttpResponse.json(
          commodityListBody([commodityResource("c1", { name: "Espresso", area_id: "a1" })])
        )
      ),
      ...commodityHandlers.values(SLUG, {
        areaTotals: [{ id: "a1", name: "Kitchen", value: 100 }],
      }),
      ...fileHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/areas/a1`)
    const stats = await screen.findByTestId("area-detail-items-stats")
    await waitFor(() => expect(stats).toHaveClass("sm:grid-cols-2"))
    expect(screen.queryByTestId("area-detail-items-covered-warranties")).not.toBeInTheDocument()
    expect(screen.getByTestId("area-detail-items-value")).toBeInTheDocument()
  })
})

describe("<AreaDetailPage /> by role (#2886)", () => {
  // The server takes area writes from admins and owners, and file writes
  // from users too.
  function seedShelf() {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.detail(
        SLUG,
        "a1",
        areaResource("a1", { name: "Shelf", location_id: "loc1" })
      ),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Garage" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Garage" })]),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.values(SLUG, { areaTotals: [] }),
      ...fileHandlers.list(SLUG, [])
    )
  }

  it("offers a viewer no edit, delete or attach, and keeps Print labels", async () => {
    server.use(...memberHandlers.asRole("g1", "viewer"))
    seedShelf()
    renderDetail(`/g/${SLUG}/areas/a1`)
    expect(await screen.findByRole("heading", { name: "Shelf" })).toBeInTheDocument()
    expect(await screen.findByText(/no files attached/i)).toBeInTheDocument()
    expect(screen.getByTestId("area-detail-print-labels")).toBeVisible()
    expect(screen.queryByTestId("area-detail-edit")).not.toBeInTheDocument()
    expect(screen.queryByTestId("area-detail-delete")).not.toBeInTheDocument()
    expect(screen.queryByTestId("entity-files-panel-add")).not.toBeInTheDocument()
    expect(screen.queryByTestId("entity-files-panel-attach")).not.toBeInTheDocument()
    expect(screen.queryByTestId("commodities-add-button")).not.toBeInTheDocument()
    expect(screen.queryByRole("button", { name: "Add item" })).not.toBeInTheDocument()
  })

  it("offers a user the files but not the area's edit or delete", async () => {
    server.use(...memberHandlers.asRole("g1", "user"))
    seedShelf()
    renderDetail(`/g/${SLUG}/areas/a1`)
    expect(await screen.findByTestId("entity-files-panel-add")).toBeVisible()
    expect(await screen.findByTestId("commodities-add-button")).toBeVisible()
    expect(screen.queryByTestId("area-detail-edit")).not.toBeInTheDocument()
    expect(screen.queryByTestId("area-detail-delete")).not.toBeInTheDocument()
  })

  it("opens no edit dialog for a user who follows an edit link", async () => {
    server.use(...memberHandlers.asRole("g1", "user"))
    seedShelf()
    renderDetail(`/g/${SLUG}/areas/a1`, { initialMode: "edit" })
    expect(await screen.findByRole("heading", { name: "Shelf" })).toBeInTheDocument()
    expect(screen.queryByTestId("area-form-dialog")).not.toBeInTheDocument()
  })
})
