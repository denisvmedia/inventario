import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { http as msw, HttpResponse } from "msw"
import { Route, useLocation } from "react-router-dom"
import { act, screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"

import { CommoditiesListPage } from "@/pages/commodities/CommoditiesListPage"
import { GroupProvider } from "@/features/group/GroupContext"
import { ConfirmProvider } from "@/hooks/useConfirm"
import { renderWithProviders } from "@/test/render"
import { WhenRoleKnown } from "@/test/role-known"
import { server } from "@/test/server"
import {
  apiUrl,
  areaHandlers,
  commodityHandlers,
  groupHandlers,
  memberHandlers,
  savedViewHandlers,
  sellerHandlers,
} from "@/test/handlers"
import { setAccessToken, clearAuth } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import type { Schema } from "@/types"

// The items toolbar below `sm` (#3298): the filters wait in a panel, chips
// name the applied ones, and sort and layout share one menu.

const SLUG = "household"
const groupFixture: Schema<"models.LocationGroup">[] = [
  { id: "g1", slug: SLUG, name: "Household", group_currency: "USD" },
]
const areaFixture = [
  { id: "a1", type: "areas", attributes: { id: "a1", name: "Garage", location_id: "l1" } },
]

function UrlProbe() {
  const location = useLocation()
  return <span data-testid="url-probe">{location.search}</span>
}

function renderList(search = "") {
  setAccessToken("good-token")
  return renderWithProviders({
    withAuth: true,
    initialPath: `/g/${SLUG}/commodities${search}`,
    routes: (
      <Route
        path="/g/:groupSlug/commodities"
        element={
          <GroupProvider>
            <ConfirmProvider>
              <WhenRoleKnown>
                <CommoditiesListPage />
                <UrlProbe />
              </WhenRoleKnown>
            </ConfirmProvider>
          </GroupProvider>
        }
      />
    ),
  })
}

// Below `sm` until a test turns the phone sideways.
let belowSm = true
const mediaListeners = new Set<EventListener>()

function turnPhone(phone: boolean) {
  belowSm = phone
  act(() => mediaListeners.forEach((listener) => listener(new Event("change"))))
}

function url() {
  return new URLSearchParams(screen.getByTestId("url-probe").textContent ?? "")
}

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
  localStorage.removeItem("commodities:viewMode")
  // Below `sm`, the query the page reads to pick the phone toolbar.
  belowSm = true
  mediaListeners.clear()
  vi.spyOn(window, "matchMedia").mockImplementation((query: string) => ({
    get matches() {
      return query === "(width < 40rem)" && belowSm
    },
    media: query,
    onchange: null,
    addListener: vi.fn(),
    removeListener: vi.fn(),
    addEventListener: (_type: string, listener: EventListener) => {
      mediaListeners.add(listener)
    },
    removeEventListener: (_type: string, listener: EventListener) => {
      mediaListeners.delete(listener)
    },
    dispatchEvent: vi.fn(),
  }))
  server.use(
    ...memberHandlers.asRole("g1", "owner"),
    msw.get(apiUrl(`/g/${SLUG}/settings`), () => HttpResponse.json({})),
    ...sellerHandlers.list(SLUG, []),
    ...savedViewHandlers.none(SLUG),
    ...groupHandlers.list(groupFixture),
    ...areaHandlers.list(SLUG, areaFixture),
    ...commodityHandlers.list(SLUG, [
      {
        id: "c1",
        type: "commodities",
        attributes: { id: "c1", name: "Chair", count: 1, status: "in_use", area_id: "a1" },
      },
    ])
  )
})

afterEach(() => {
  vi.restoreAllMocks()
})

describe("<CommoditiesListPage /> on a phone", () => {
  it("keeps the filters in a panel and names the applied ones", async () => {
    const user = userEvent.setup()
    renderList("?q=chair&lent_out=1&status=in_use&area=a1")
    await screen.findByTestId("commodity-card")

    // The bar holds search, the Filters button, saved views and one menu.
    expect(screen.getByTestId("commodities-search")).toBeInTheDocument()
    expect(screen.queryByTestId("commodities-filter-type")).not.toBeInTheDocument()
    expect(screen.queryByTestId("commodities-sort")).not.toBeInTheDocument()
    expect(screen.getByTestId("saved-views-menu-label")).toHaveClass("sr-only")
    const trigger = screen.getByTestId("commodities-toggle-filters")
    // Search shows in its own box, so it is not counted.
    await waitFor(() => expect(trigger).toHaveAccessibleName("Filters 3 filters applied"))
    const chips = screen.getAllByTestId("commodities-active-filter")
    expect(chips.map((c) => c.textContent)).toEqual(["In Use", "Garage", "Lent out"])
    expect(chips[0]).toHaveAccessibleName("Remove filter: In Use")

    // Removing one keeps the rest and the search, and moves the focus on.
    await user.click(chips[0])
    await waitFor(() => expect(url().get("status")).toBeNull())
    expect(url().get("q")).toBe("chair")
    expect(url().get("lent_out")).toBe("1")
    await waitFor(() => expect(screen.getAllByTestId("commodities-active-filter")[0]).toHaveFocus())
    expect(screen.getAllByTestId("commodities-active-filter")[0]).toHaveTextContent("Garage")

    // The panel holds every filter but the sort.
    await user.click(trigger)
    const panel = await screen.findByTestId("commodities-filters-panel")
    for (const id of ["type", "status", "location", "area", "warranty", "lent-out", "missing"]) {
      expect(within(panel).getByTestId(`commodities-filter-${id}`)).toBeInTheDocument()
    }
    expect(within(panel).getByTestId("commodities-toggle-inactive")).toBeInTheDocument()
    expect(within(panel).queryByTestId("commodities-sort")).not.toBeInTheDocument()
    expect(within(panel).getByTestId("commodities-filters-done")).toHaveTextContent("Show 1 item")
    await user.click(within(panel).getByTestId("commodities-filter-lent-out"))
    await waitFor(() => expect(url().get("lent_out")).toBeNull())
    await user.click(within(panel).getByTestId("commodities-filters-done"))
    await waitFor(() =>
      expect(screen.queryByTestId("commodities-filters-panel")).not.toBeInTheDocument()
    )
    expect(trigger).toHaveFocus()
    expect(screen.getAllByTestId("commodities-active-filter")).toHaveLength(1)

    // Clear filters empties the search too and returns the focus to Filters.
    await user.click(screen.getByTestId("commodities-clear-filters"))
    await waitFor(() =>
      expect(screen.queryByTestId("commodities-active-filters")).not.toBeInTheDocument()
    )
    expect(url().get("area")).toBeNull()
    expect(url().get("q")).toBeNull()
    expect(trigger).toHaveFocus()
    expect(trigger).toHaveAccessibleName("Filters")
  })

  it("keeps the focus on the panel's last button when Clear filters goes", async () => {
    const user = userEvent.setup()
    renderList("?lent_out=1")
    await screen.findByTestId("commodity-card")
    await user.click(screen.getByTestId("commodities-toggle-filters"))
    const panel = await screen.findByTestId("commodities-filters-panel")
    within(panel).getByTestId("commodities-filters-panel-clear").focus()
    await user.keyboard("{Enter}")
    await waitFor(() => expect(url().get("lent_out")).toBeNull())
    expect(within(panel).queryByTestId("commodities-filters-panel-clear")).not.toBeInTheDocument()
    expect(within(panel).getByTestId("commodities-filters-done")).toHaveFocus()
  })

  // #3326: the router's own history is not the browser's in this harness;
  // dialog-phone.test.tsx and e2e/tests/item-phone-toolbar.spec.ts cover
  // the URL the step back lands on.
  it("closes the filter panel on Back and keeps the filters picked in it", async () => {
    const user = userEvent.setup()
    renderList()
    await screen.findByTestId("commodity-card")
    const trigger = screen.getByTestId("commodities-toggle-filters")
    await user.click(trigger)
    const panel = await screen.findByTestId("commodities-filters-panel")
    await user.click(within(panel).getByTestId("commodities-filter-lent-out"))
    await waitFor(() => expect(url().get("lent_out")).toBe("1"))

    act(() => window.history.back())

    await waitFor(() =>
      expect(screen.queryByTestId("commodities-filters-panel")).not.toBeInTheDocument()
    )
    expect(url().get("lent_out")).toBe("1")
    expect(screen.getAllByTestId("commodities-active-filter")).toHaveLength(1)
    await waitFor(() => expect(trigger).toHaveFocus())
  })

  it("keeps the search and an open save view dialog when the phone turns", async () => {
    const user = userEvent.setup()
    renderList("?lent_out=1")
    await screen.findByTestId("commodity-card")
    const search = screen.getByTestId("commodities-search")
    await user.type(search, "cha")

    turnPhone(false)
    expect(await screen.findByTestId("commodities-filter-type")).toBeInTheDocument()
    expect(screen.queryByTestId("commodities-toggle-filters")).not.toBeInTheDocument()
    expect(screen.getByTestId("commodities-search")).toBe(search)
    expect(search).toHaveFocus()
    expect(search).toHaveValue("cha")
    turnPhone(true)
    expect(await screen.findByTestId("commodities-toggle-filters")).toBeInTheDocument()
    expect(search).toHaveFocus()

    await user.click(screen.getByTestId("saved-views-menu"))
    await user.click(await screen.findByTestId("saved-views-save-new"))
    const name = await screen.findByTestId("saved-view-name")
    await user.type(name, "Lent chairs")
    turnPhone(false)
    expect(await screen.findByTestId("commodities-filter-type")).toBeInTheDocument()
    expect(screen.getByTestId("saved-view-dialog")).toBeInTheDocument()
    expect(screen.getByTestId("saved-view-name")).toHaveValue("Lent chairs")
    expect(screen.getByTestId("saved-view-name")).toHaveFocus()
  })

  it("opens the sort and layout menu when a tap ends", async () => {
    const user = userEvent.setup()
    renderList("?view=grid")
    await screen.findByTestId("commodity-card")
    const menu = screen.getByTestId("commodities-view-options")
    // A menu open under the finger would take the click that ends the tap.
    await user.pointer({ keys: "[TouchA>]", target: menu })
    expect(screen.queryByRole("menu")).not.toBeInTheDocument()
    await user.pointer({ keys: "[/TouchA]", target: menu })
    expect(await screen.findByRole("menu")).toBeInTheDocument()
    expect(url().get("view")).toBe("grid")
  })

  it("sorts, orders and switches the layout from one menu", async () => {
    const user = userEvent.setup()
    renderList("?view=grid")
    await screen.findByTestId("commodity-card")
    const menu = screen.getByTestId("commodities-view-options")
    expect(menu).toHaveAccessibleName("Sort and layout")

    await user.click(menu)
    expect(await screen.findByTestId("commodities-sort-option-name")).toHaveAttribute(
      "aria-checked",
      "true"
    )
    // Picking the sort already in use changes nothing.
    await user.click(screen.getByTestId("commodities-sort-option-name"))
    expect(url().get("sort")).toBeNull()

    await user.click(menu)
    await user.click(await screen.findByTestId("commodities-sort-option-original_price"))
    await waitFor(() => expect(url().get("sort")).toBe("-original_price"))

    await user.click(menu)
    expect(await screen.findByTestId("commodities-sort-desc")).toHaveAttribute(
      "aria-checked",
      "true"
    )
    await user.click(screen.getByTestId("commodities-sort-asc"))
    await waitFor(() => expect(url().get("sort")).toBe("original_price"))

    await user.click(menu)
    await user.click(await screen.findByTestId("commodities-view-list"))
    await waitFor(() => expect(url().get("view")).toBe("list"))
    expect(await screen.findByTestId("commodities-table")).toBeInTheDocument()
    expect(url().get("sort")).toBe("original_price")
  })
})
