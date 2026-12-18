import { beforeEach, describe, expect, it } from "vitest"
import { useState, type ReactNode } from "react"
import { http as msw, HttpResponse } from "msw"
import {
  Link,
  Outlet,
  Route,
  Routes,
  useLocation,
  useNavigate,
  type Location,
} from "react-router-dom"
import { fireEvent, screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { axe } from "jest-axe"

import { CommoditiesListPage } from "@/pages/commodities/CommoditiesListPage"
import { useAuth } from "@/features/auth/AuthContext"
import { GroupProvider } from "@/features/group/GroupContext"
import { ConfirmProvider } from "@/hooks/useConfirm"
import { renderWithProviders } from "@/test/render"
import { WhenRoleKnown } from "@/test/role-known"
import { server } from "@/test/server"
import {
  apiUrl,
  areaHandlers,
  authHandlers,
  commodityHandlers,
  draftHandlers,
  groupHandlers,
  inboxHandlers,
  intakeHandlers,
  locationHandlers,
  memberHandlers,
  savedViewHandlers,
  sellerHandlers,
  tagHandlers,
} from "@/test/handlers"
import { pickRadixSelect } from "@/test/radix"
import { setAccessToken, clearAuth } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import { formatDate } from "@/lib/intl"
import { toastSpies } from "@/test/global-mocks"
import type { Schema } from "@/types"

const SLUG = "household"
const groupFixture: Schema<"models.LocationGroup">[] = [
  { id: "g1", slug: SLUG, name: "Household", group_currency: "USD" },
]

const areaFixture = [
  { id: "a1", type: "areas", attributes: { id: "a1", name: "Garage", location_id: "l1" } },
  { id: "a2", type: "areas", attributes: { id: "a2", name: "Kitchen", location_id: "l1" } },
]

function commodityRes(id: string, attrs: Record<string, unknown>) {
  return {
    id,
    type: "commodities",
    attributes: { id, count: 1, status: "in_use", type: "other", area_id: "a1", ...attrs },
  }
}

// SignedIn renders the page once the user is known, as the app's route
// guard does: Add item keeps its input per user (#2920).
function SignedIn({ children }: { children: ReactNode }) {
  const { user } = useAuth()
  return user ? children : null
}

function renderList(initialPath = `/g/${SLUG}/commodities`) {
  setAccessToken("good-token")
  return renderWithProviders({
    withAuth: true,
    initialPath,
    routes: (
      <Route
        path="/g/:groupSlug/commodities"
        element={
          <GroupProvider>
            <ConfirmProvider>
              <WhenRoleKnown>
                <CommoditiesListPage />
              </WhenRoleKnown>
            </ConfirmProvider>
          </GroupProvider>
        }
      />
    ),
  })
}

// The page offers write actions by the caller's role. Every test runs as
// the group's owner unless it registers another role with
// memberHandlers.asRole before rendering.
beforeEach(() => {
  server.use(...memberHandlers.asRole("g1", "owner"))
})

// settingsStub returns a GET /g/{slug}/settings handler with the given
// body. The CommoditiesListPage always mounts `useUserSettings()` once
// the group loads, and the suite's MSW server runs in
// `onUnhandledFrame: "error"` mode (frontend/src/test/setup.ts) — so
// every render path through this page needs a stub registered. The
// baseline below (empty SettingsObject) lets unrelated cases stay
// silent on this endpoint; the three preference-driven tests override
// it with their own bodies via `server.use(settingsStub({...}))`.
function settingsStub(body: Record<string, unknown> = {}) {
  return msw.get(apiUrl(`/g/${SLUG}/settings`), () => HttpResponse.json(body))
}

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
  // The view-mode toggle persists to localStorage and overrides the
  // user's `appearance.default_items_view` preference. Wipe the cache
  // before each test so the default-view assertions land deterministically.
  localStorage.removeItem("commodities:viewMode")
  localStorage.removeItem("commodities:pageSize")
  // Baseline /settings stub for every case. The page reads
  // `appearance.default_items_view` to compute the initial viewMode and
  // would otherwise issue an unhandled request the moment the group
  // context resolves. Tests that care about the value override this with
  // their own `server.use(settingsStub({...}))` later in the case.
  server.use(settingsStub(), ...sellerHandlers.list(SLUG, []))
  // The toolbar's saved views control lists the group's views.
  server.use(...savedViewHandlers.none(SLUG))
})

describe("<CommoditiesListPage />", () => {
  it("renders the empty state when the group has no items", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [])
    )
    renderList()
    expect(await screen.findByTestId("commodities-empty")).toBeInTheDocument()
  })

  it.each(["", "?q=SN8286&type=electronics"])(
    "reveals a saved draft without suggesting a duplicate, keeping filters (%s)",
    async (search) => {
      const user = userEvent.setup()
      const queries: URLSearchParams[] = []
      server.use(
        ...groupHandlers.list(groupFixture),
        ...areaHandlers.list(SLUG, areaFixture),
        ...locationHandlers.list(SLUG),
        ...tagHandlers.list(SLUG),
        ...intakeHandlers.backend(SLUG).handlers,
        ...inboxHandlers.backend(SLUG, [inboxHandlers.itemDraft("c1", "Camera")]).handlers,
        msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
          const query = new URL(request.url).searchParams
          queries.push(query)
          const data =
            query.get("include_inactive") === "true"
              ? [
                  commodityRes("c1", {
                    name: "Camera",
                    draft: true,
                    serial_number: "SN8286",
                    type: "electronics",
                  }),
                ]
              : []
          return HttpResponse.json({ data, meta: { commodities: data.length } })
        })
      )
      renderList(`/g/${SLUG}/commodities${search}`)
      const reveal = await screen.findByRole("button", { name: "Show hidden items" })
      expect(screen.getByText(/Camera.*saved as a draft/)).toBeInTheDocument()
      expect(screen.queryByText("0 items in this group")).toBeNull()
      expect(screen.queryByTestId("commodities-empty")).toBeNull()
      expect(screen.queryByTestId("commodities-empty-filtered")).toBeNull()
      expect(queries.at(-1)?.get("per_page")).toBe("1")
      await user.click(reveal)
      expect(await screen.findByTestId("commodity-card")).toHaveTextContent("Camera")
      expect(queries.at(-1)?.get("include_inactive")).toBe("true")
      for (const [key, value] of new URLSearchParams(search)) {
        expect(queries.every((query) => query.get(key) === value)).toBe(true)
      }
    }
  )

  it("only calls a search empty when there are no hidden matches either", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...locationHandlers.list(SLUG),
      ...tagHandlers.list(SLUG),
      ...intakeHandlers.backend(SLUG).handlers,
      ...inboxHandlers.backend(SLUG, [inboxHandlers.itemDraft("c1", "Camera")]).handlers,
      ...commodityHandlers.list(SLUG, [])
    )
    renderList(`/g/${SLUG}/commodities?q=unknown`)
    expect(await screen.findByTestId("commodities-empty-filtered")).toBeInTheDocument()
    expect(await screen.findByTestId("items-inbox-notice")).toHaveTextContent("1 item to review")
    expect(screen.queryByRole("button", { name: "Show hidden items" })).toBeNull()
    expect(screen.queryByText("0 items in this group")).toBeNull()
  })

  it("does not suggest adding another item if checking for hidden matches fails", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...locationHandlers.list(SLUG),
      ...tagHandlers.list(SLUG),
      ...intakeHandlers.backend(SLUG).handlers,
      ...inboxHandlers.empty(SLUG),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) =>
        new URL(request.url).searchParams.get("include_inactive") === "true"
          ? new HttpResponse(null, { status: 500 })
          : HttpResponse.json({ data: [] })
      )
    )
    renderList()
    expect(await screen.findByTestId("commodities-error")).toBeInTheDocument()
    expect(screen.queryByTestId("commodities-empty")).toBeNull()
  })

  it("lists commodities returned from the BE", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [
        commodityRes("c1", { name: "MacBook Pro", short_name: "Laptop", current_price: 2400 }),
        commodityRes("c2", { name: "Coffee grinder", current_price: 200 }),
      ])
    )
    renderList()
    await waitFor(() => expect(screen.getAllByTestId("commodity-card").length).toBe(2))
    expect(screen.getByText("MacBook Pro")).toBeInTheDocument()
    expect(screen.getByText("Coffee grinder")).toBeInTheDocument()
  })

  it("shows the tag label on grid cards and the slug for a tag it does not know", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...tagHandlers.list(SLUG, [
        { id: "t1", slug: "usb-кабель", label: "USB кабель", color: "blue" },
      ]),
      ...commodityHandlers.list(SLUG, [
        commodityRes("c1", { name: "Charger", tags: ["usb-кабель", "orphan"] }),
      ])
    )
    renderList()
    const card = await screen.findByTestId("commodity-card")
    expect(await within(card).findByText("USB кабель")).toBeInTheDocument()
    expect(within(card).getByText("orphan")).toBeInTheDocument()
    expect(within(card).queryByText("usb-кабель")).toBeNull()
  })

  it("shows the purchase date chip on grid cards and omits it when missing", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [
        commodityRes("c1", { name: "MacBook Pro", purchase_date: "2024-09-12" }),
        commodityRes("c2", { name: "Coffee grinder" }),
      ])
    )
    renderList()
    const cards = await screen.findAllByTestId("commodity-card")
    const withDate = cards.find((c) => c.getAttribute("data-commodity-id") === "c1")
    const withoutDate = cards.find((c) => c.getAttribute("data-commodity-id") === "c2")
    expect(withDate).toBeDefined()
    expect(withoutDate).toBeDefined()
    // Compute the expected rendered text via the same helper the
    // component uses, so the assertion isn't pinned to one runtime's
    // Intl/ICU output (en short-date varies across Node versions).
    const expectedDate = formatDate("2024-09-12", { style: "short" })
    const chip = within(withDate!).getByTestId("commodity-card-purchase-date")
    expect(chip).toHaveTextContent(expectedDate)
    expect(chip.getAttribute("aria-label")).toBe(`Purchased ${expectedDate}`)
    expect(within(withoutDate!).queryByTestId("commodity-card-purchase-date")).toBeNull()
  })

  it("renders the cover thumbnail when meta.covers is present and falls back to type icon otherwise", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(
        SLUG,
        [
          commodityRes("c1", { name: "MacBook Pro", type: "electronics" }),
          commodityRes("c2", { name: "Coffee grinder", type: "other" }),
        ],
        {
          c1: {
            file_id: "f1",
            thumbnails: { small: "https://example.test/c1.jpg" },
            source: "first_photo",
          },
        }
      )
    )
    renderList()
    await waitFor(() => expect(screen.getAllByTestId("commodity-card").length).toBe(2))
    // c1 has a cover → image renders with the alt text.
    const withCover = screen
      .getAllByTestId("commodity-card-thumb")
      .find((el) => el.getAttribute("data-state") === "image")
    expect(withCover).toBeTruthy()
    expect(
      within(withCover as HTMLElement)
        .getByRole("img")
        .getAttribute("alt")
    ).toBe("MacBook Pro")
    // c2 has no cover → fallback Lucide icon renders (#1392). The
    // slot exposes the type via `data-commodity-type` so the test does
    // not have to peek at the exact SVG glyph.
    const withoutCover = screen
      .getAllByTestId("commodity-card-thumb")
      .find((el) => el.getAttribute("data-state") === "fallback")
    expect(withoutCover).toBeTruthy()
    expect(withoutCover!.getAttribute("data-commodity-type")).toBe("other")
    expect((withoutCover as HTMLElement).querySelector("svg")).not.toBeNull()
  })

  it("shows brand · model under the name, the short name without either, and the area (#2804)", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [
        commodityRes("c1", { name: "Dishwasher", brand: "Bosch", model: "SMV6ZCX42E" }),
        commodityRes("c2", { name: "Kettle", brand: "Bosch", model: "" }),
        commodityRes("c3", { name: "Coffee grinder", short_name: "Grinder" }),
      ])
    )
    renderList()
    const card = (id: string) =>
      screen
        .getAllByTestId("commodity-card")
        .find((c) => c.getAttribute("data-commodity-id") === id)!
    await screen.findAllByTestId("commodity-card")
    // Photo cards show brand · model when the item has either, and nothing
    // in its place otherwise: the photo and the name carry the card.
    expect(within(card("c1")).getByTestId("commodity-card-subtitle")).toHaveTextContent(
      /^Bosch · SMV6ZCX42E$/
    )
    expect(within(card("c2")).getByTestId("commodity-card-subtitle")).toHaveTextContent(/^Bosch$/)
    expect(within(card("c3")).queryByTestId("commodity-card-subtitle")).toBeNull()

    await user.click(screen.getByTestId("commodities-view-compact"))
    await waitFor(() =>
      expect(screen.getAllByTestId("commodity-card")[0]).toHaveAttribute("data-variant", "compact")
    )
    const subtitle = (id: string) => within(card(id)).getByTestId("commodity-card-subtitle")
    expect(subtitle("c1")).toHaveTextContent(/^Bosch · SMV6ZCX42E$/)
    expect(subtitle("c2")).toHaveTextContent(/^Bosch$/)
    expect(subtitle("c3")).toHaveTextContent(/^Grinder$/)
    for (const id of ["c1", "c2", "c3"]) {
      expect(within(card(id)).getByTestId("commodity-card-area")).toBeInTheDocument()
    }

    await user.click(screen.getByTestId("commodities-view-list"))
    const rows = await screen.findAllByTestId("commodity-row-subtitle")
    expect(rows.map((r) => r.textContent)).toEqual(["Bosch · SMV6ZCX42E", "Bosch", "Grinder"])
  })

  it("toggles between grid and list view", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "Item" })])
    )
    renderList()
    await screen.findByTestId("commodity-card")
    await user.click(screen.getByTestId("commodities-view-list"))
    await waitFor(() => expect(screen.getByTestId("commodities-table")).toBeInTheDocument())
    expect(screen.queryByTestId("commodities-grid")).not.toBeInTheDocument()
  })

  it("shows photo cards by default and switches to compact cards (#2797)", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "Item" })], {
        c1: {
          file_id: "f1",
          thumbnails: {
            small: "https://example.test/c1-small.jpg",
            medium: "https://example.test/c1-medium.jpg",
            large: "https://example.test/c1-large.jpg",
          },
          source: "first_photo",
        },
      })
    )
    const { container } = renderList()
    const card = await screen.findByTestId("commodity-card")
    expect(card).toHaveAttribute("data-variant", "photo")
    expect(screen.getByTestId("commodities-grid")).toHaveAttribute("data-view", "grid")
    expect(screen.getByTestId("commodities-view-grid")).toHaveAttribute("aria-pressed", "true")
    // The photo card offers every thumbnail size; the browser picks one
    // for the card's width.
    const img = within(card).getByRole("img")
    expect(img.getAttribute("srcset")).toContain("https://example.test/c1-large.jpg 600w")
    expect(img).toHaveAttribute("loading", "lazy")
    // An item without a known value shows a dash, not a zero.
    expect(within(card).getByText("—")).toBeInTheDocument()
    expect(await axe(container)).toHaveNoViolations()

    await user.click(screen.getByTestId("commodities-view-compact"))
    await waitFor(() =>
      expect(screen.getByTestId("commodity-card")).toHaveAttribute("data-variant", "compact")
    )
    expect(screen.getByTestId("commodities-grid")).toHaveAttribute("data-view", "compact")
    expect(screen.getByTestId("commodities-view-compact")).toHaveAttribute("aria-pressed", "true")
    expect(localStorage.getItem("commodities:viewMode")).toBe("compact")
  })

  it("uses preferences default_items_view='compact' as the initial view mode (#2797)", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "Item" })]),
      settingsStub({ appearanceDefaultItemsView: "compact" })
    )
    renderList()
    await waitFor(() =>
      expect(screen.getByTestId("commodities-grid")).toHaveAttribute("data-view", "compact")
    )
  })

  // #1643 acceptance: with no URL ?view= override and an empty
  // localStorage, the initial viewMode falls back to the user's
  // `appearance.default_items_view` preference. The Settings → Appearance
  // → Default view selector flips this; the Items list must respect it.
  it("uses preferences default_items_view='list' as the initial view mode", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "Item" })]),
      // Overrides the empty-body baseline stub registered in beforeEach.
      settingsStub({ appearanceDefaultItemsView: "list" })
    )
    renderList()
    // The table renders without a manual toolbar click — the preference
    // pushed it past the grid default.
    await waitFor(() => expect(screen.getByTestId("commodities-table")).toBeInTheDocument())
    expect(screen.queryByTestId("commodities-grid")).not.toBeInTheDocument()
  })

  it("ignores an unrecognised default_items_view and stays on grid", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "Item" })]),
      settingsStub({ appearanceDefaultItemsView: "garbage" })
    )
    renderList()
    // Validator rejects unknown values; the page should land on grid
    // rather than crash or render an empty table.
    await screen.findByTestId("commodity-card")
    expect(screen.getByTestId("commodities-grid")).toBeInTheDocument()
    expect(screen.queryByTestId("commodities-table")).not.toBeInTheDocument()
  })

  it("localStorage override wins over preferences default_items_view", async () => {
    // Per-device toolbar flips are cached under `commodities:viewMode`;
    // an explicit local choice must beat the synced server preference,
    // matching the comment in CommoditiesListPage about scoping flips to
    // one device.
    localStorage.setItem("commodities:viewMode", "grid")
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "Item" })]),
      settingsStub({ appearanceDefaultItemsView: "list" })
    )
    renderList()
    await screen.findByTestId("commodity-card")
    expect(screen.getByTestId("commodities-grid")).toBeInTheDocument()
    expect(screen.queryByTestId("commodities-table")).not.toBeInTheDocument()
  })

  it("opens the bulk action bar when at least one row is selected", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [
        commodityRes("c1", { name: "First" }),
        commodityRes("c2", { name: "Second" }),
      ])
    )
    renderList()
    const cards = await screen.findAllByTestId("commodity-card")
    const checkbox = within(cards[0]).getByTestId("commodity-select")
    await user.click(checkbox)
    expect(await screen.findByTestId("commodities-bulk-bar")).toBeInTheDocument()
    expect(screen.getByTestId("commodities-bulk-count")).toHaveTextContent("1 item selected")
    // A screen reader hears the count from a live region that stays on the
    // page while the bar comes and goes.
    const status = screen.getByTestId("commodities-selection-status")
    expect(status).toHaveAttribute("role", "status")
    expect(status).toHaveTextContent("1 item selected")
    await user.click(checkbox)
    expect(status).toBeEmptyDOMElement()
  })

  it("says in a live region how many items the list found", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [
        commodityRes("c1", { name: "First" }),
        commodityRes("c2", { name: "Second" }),
      ])
    )
    renderList()
    const status = await screen.findByTestId("commodities-results-status")
    expect(status).toHaveAttribute("role", "status")
    await waitFor(() => expect(status).toHaveTextContent("2 items"))
  })

  it("names the search field without reading the searchable fields on focus (#3400)", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "First" })])
    )
    const user = userEvent.setup()
    renderList()
    const search = await screen.findByTestId("commodities-search")
    expect(search).toHaveAccessibleName("Search items")
    expect(search).toHaveAccessibleDescription("")
    // The help next to the field lists them.
    const help = screen.getByTestId("commodities-search-help")
    expect(help).toHaveAccessibleName("What can I search for?")
    await user.click(help)
    expect(await screen.findByRole("dialog", { name: "What can I search for?" })).toHaveTextContent(
      /Search by name, short name, brand/
    )
  })

  it("keeps what the live region said while the same list loads again", async () => {
    // A window focus refetches the list; an empty list must not empty the
    // region and say "No items yet" once more.
    let hold: Promise<void> | null = null
    let release = () => {}
    let held = 0
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), async () => {
        if (hold) {
          held++
          await hold
        }
        return HttpResponse.json({ data: [] })
      })
    )
    const { queryClient } = renderList()
    const status = await screen.findByTestId("commodities-results-status")
    await waitFor(() => expect(status).toHaveTextContent("No items yet"))
    await waitFor(() => expect(queryClient.isFetching()).toBe(0))

    const said: string[] = []
    const observer = new MutationObserver(() => said.push(status.textContent ?? ""))
    observer.observe(status, { childList: true, characterData: true, subtree: true })
    hold = new Promise<void>((resolve) => (release = resolve))
    void queryClient.refetchQueries({ type: "active" })
    await waitFor(() => expect(held).toBeGreaterThan(0))
    expect(status).toHaveTextContent("No items yet")
    release()
    await waitFor(() => expect(queryClient.isFetching()).toBe(0))
    observer.disconnect()
    expect(status).toHaveTextContent("No items yet")
    expect(said).toEqual([])
  })

  it("links the selection to a label sheet (#2807)", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [
        commodityRes("c1", { name: "First" }),
        commodityRes("c2", { name: "Second" }),
      ])
    )
    renderList()
    const cards = await screen.findAllByTestId("commodity-card")
    await user.click(within(cards[0]).getByTestId("commodity-select"))
    await user.click(within(cards[1]).getByTestId("commodity-select"))
    expect(await screen.findByTestId("commodities-bulk-print-labels")).toHaveAttribute(
      "href",
      `/g/${SLUG}/labels?item=c1&item=c2`
    )
  })

  // #3329: Back from an item's page mounts the list again; the selection
  // comes back with it, without the items the list no longer holds, and a
  // list opened again from a link starts without one.
  describe("selection across an item's page", () => {
    function ItemPage() {
      const navigate = useNavigate()
      return (
        <>
          <button type="button" data-testid="item-back" onClick={() => navigate(-1)}>
            Back
          </button>
          <Link to={`/g/${SLUG}/commodities`} data-testid="item-all-items">
            All items
          </Link>
        </>
      )
    }

    // The group stays mounted around both pages, as the app's shell keeps it,
    // with the shell's link to the list.
    function renderListAndItem(initialPath = `/g/${SLUG}/commodities`) {
      setAccessToken("good-token")
      return renderWithProviders({
        withAuth: true,
        initialPath,
        routes: (
          <Route
            path="/g/:groupSlug"
            element={
              <GroupProvider>
                <ConfirmProvider>
                  <WhenRoleKnown>
                    <Link to={`/g/${SLUG}/commodities`} data-testid="shell-items">
                      Items
                    </Link>
                    <Outlet />
                  </WhenRoleKnown>
                </ConfirmProvider>
              </GroupProvider>
            }
          >
            <Route path="commodities" element={<CommoditiesListPage />} />
            <Route path="commodities/:id" element={<ItemPage />} />
          </Route>
        ),
      })
    }

    const items = [
      commodityRes("c1", { name: "First" }),
      commodityRes("c2", { name: "Second" }),
      commodityRes("c3", { name: "Third" }),
    ]

    async function selectTwoAndOpenFirst(user: ReturnType<typeof userEvent.setup>) {
      const cards = await screen.findAllByTestId("commodity-card")
      await user.click(within(cards[0]).getByTestId("commodity-select"))
      await user.click(within(cards[1]).getByTestId("commodity-select"))
      expect(screen.getByTestId("commodities-bulk-count")).toHaveTextContent("2 items selected")
      await user.click(within(cards[0]).getByTestId("commodity-page-link"))
      await screen.findByTestId("item-back")
    }

    function checked() {
      return screen
        .getAllByTestId("commodity-card")
        .filter((card) => within(card).getByTestId("commodity-select").ariaChecked === "true")
        .map((card) => card.dataset.commodityId)
    }

    it("brings the selection back on Back", async () => {
      const user = userEvent.setup()
      server.use(
        ...groupHandlers.list(groupFixture),
        ...areaHandlers.list(SLUG, areaFixture),
        ...commodityHandlers.list(SLUG, items)
      )
      renderListAndItem()
      await selectTwoAndOpenFirst(user)

      await user.click(screen.getByTestId("item-back"))

      expect(await screen.findByTestId("commodities-bulk-count")).toHaveTextContent(
        "2 items selected"
      )
      expect(checked()).toEqual(["c1", "c2"])
    })

    it("drops an item the list no longer holds", async () => {
      const user = userEvent.setup()
      server.use(
        ...groupHandlers.list(groupFixture),
        ...areaHandlers.list(SLUG, areaFixture),
        ...commodityHandlers.list(SLUG, items)
      )
      renderListAndItem()
      await selectTwoAndOpenFirst(user)
      // The second item was deleted meanwhile.
      server.use(...commodityHandlers.list(SLUG, [items[0], items[2]]))

      await user.click(screen.getByTestId("item-back"))

      await waitFor(() =>
        expect(screen.getByTestId("commodities-bulk-count")).toHaveTextContent("1 item selected")
      )
      expect(checked()).toEqual(["c1"])
    })

    it("starts without a selection when the list is opened from a link", async () => {
      const user = userEvent.setup()
      server.use(
        ...groupHandlers.list(groupFixture),
        ...areaHandlers.list(SLUG, areaFixture),
        ...commodityHandlers.list(SLUG, items)
      )
      renderListAndItem()
      await selectTwoAndOpenFirst(user)

      await user.click(screen.getByTestId("item-all-items"))

      await screen.findAllByTestId("commodity-card")
      expect(checked()).toEqual([])
      expect(screen.queryByTestId("commodities-bulk-count")).not.toBeInTheDocument()
    })

    it("starts without a selection from a link to the list on screen", async () => {
      const user = userEvent.setup()
      server.use(
        ...groupHandlers.list(groupFixture),
        ...areaHandlers.list(SLUG, areaFixture),
        ...commodityHandlers.list(SLUG, items)
      )
      // The view is not part of the query: the list stays mounted.
      renderListAndItem(`/g/${SLUG}/commodities?view=compact`)
      const rows = await screen.findAllByTestId("commodity-card")
      await user.click(within(rows[0]).getByTestId("commodity-select"))

      await user.click(screen.getByTestId("shell-items"))

      await waitFor(() => expect(checked()).toEqual([]))
      expect(screen.queryByTestId("commodities-bulk-count")).not.toBeInTheDocument()
    })
  })

  it("renders an error alert when the list endpoint 5xx", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.error(SLUG, 500)
    )
    renderList()
    expect(await screen.findByTestId("commodities-error")).toBeInTheDocument()
  })

  it("opens the create dialog when the Add Item button is clicked", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [])
    )
    renderList()
    await screen.findByTestId("commodities-empty")
    await user.click(screen.getByTestId("commodities-add-button"))
    // Create mode opens on the AI step first (see CommodityFormDialog
    // `initialStep`). Walk past it via the AI step's inline "Fill
    // manually" affordance (`commodity-form-ai-fill-manually` testid,
    // distinct from the form-step Next button). Once we're on Basics
    // the numbered stepper renders with the `Form steps` aria-label.
    await user.click(await screen.findByTestId("commodity-form-ai-fill-manually"))
    expect(await screen.findByLabelText(/form steps/i)).toBeInTheDocument()
  })

  it("toggles include-inactive via the toolbar button", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "Active" })])
    )
    renderList()
    await screen.findByTestId("commodity-card")
    const toggle = screen.getByTestId("commodities-toggle-inactive")
    expect(toggle).toHaveTextContent(/Hide inactive/i)
    await user.click(toggle)
    await waitFor(() => expect(toggle).toHaveTextContent(/Showing inactive/i))
  })

  it("opens the bulk-move dialog and lists target areas", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "Item" })])
    )
    renderList()
    const card = await screen.findByTestId("commodity-card")
    await user.click(within(card).getByTestId("commodity-select"))
    await user.click(await screen.findByTestId("commodities-bulk-move"))
    // The dialog renders a <select> populated from the areas fixture.
    const select = await screen.findByTestId("bulk-move-area")
    expect(select).toHaveAttribute("data-slot", "native-select")
    expect(within(select as HTMLSelectElement).getByText(/Garage/i)).toBeInTheDocument()
    expect(within(select as HTMLSelectElement).getByText(/Kitchen/i)).toBeInTheDocument()
  })

  it("toggles a Type filter via the dropdown", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "Chair", type: "furniture" })])
    )
    renderList()
    await screen.findByTestId("commodity-card")
    await user.click(screen.getByTestId("commodities-filter-type"))
    // Furniture is one of the group's item types (the built-in ones the
    // default MSW handler serves), listed with its icon.
    await user.click(await screen.findByRole("menuitemcheckbox", { name: /Furniture/i }))
    // After toggling, the badge counter on the trigger flips to 1.
    await waitFor(() => {
      expect(screen.getByTestId("commodities-filter-type")).toHaveTextContent("1")
    })
  })

  it("filters by Donated and Stolen and shows their status pills", async () => {
    const user = userEvent.setup()
    const seen: string[][] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      msw.get(`${window.location.origin}/api/v1/g/${SLUG}/commodities`, ({ request }) => {
        seen.push(new URL(request.url).searchParams.getAll("status"))
        return HttpResponse.json({
          data: [
            commodityRes("c1", { name: "Bike", status: "donated" }),
            commodityRes("c2", { name: "Laptop", status: "stolen" }),
          ],
        })
      })
    )
    renderList()
    const cards = await screen.findAllByTestId("commodity-card")
    expect(within(cards[0]).getByText("Donated")).toHaveClass("text-item-status-donated")
    expect(within(cards[1]).getByText("Stolen")).toHaveClass("text-item-status-stolen")

    await user.click(screen.getByTestId("commodities-filter-status"))
    const options = await screen.findAllByRole("menuitemcheckbox")
    expect(options.map((o) => o.textContent)).toEqual([
      "In Use",
      "Sold",
      "Lost",
      "Disposed",
      "Written Off",
      "Donated",
      "Stolen",
    ])
    await user.click(screen.getByRole("menuitemcheckbox", { name: "Stolen" }))
    await waitFor(() => expect(seen.at(-1)).toEqual(["stolen"]))
  })

  it("flips the sort field via the sort dropdown", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "Chair" })])
    )
    renderList()
    await screen.findByTestId("commodity-card")
    await user.click(screen.getByTestId("commodities-sort"))
    await user.click(await screen.findByRole("menuitemcheckbox", { name: /Date added/i }))
    await waitFor(() => {
      expect(screen.getByTestId("commodities-sort")).toHaveTextContent(/Date added/i)
    })
  })

  it("toggles the Lent out chip and rounds-trips lent_out=true to the BE (#1510)", async () => {
    const user = userEvent.setup()
    const queries: string[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const url = new URL(request.url)
        if (url.searchParams.get("per_page") !== "1") queries.push(url.search)
        return HttpResponse.json({ data: [commodityRes("c1", { name: "Item" })] })
      })
    )
    renderList()
    await screen.findByTestId("commodity-card")
    const chip = screen.getByTestId("commodities-filter-lent-out")
    expect(chip).toHaveAttribute("aria-pressed", "false")

    await user.click(chip)
    await waitFor(() => {
      expect(chip).toHaveAttribute("aria-pressed", "true")
    })
    await waitFor(() => {
      expect(queries.some((q) => /[?&]lent_out=true\b/.test(q))).toBe(true)
    })

    // The Clear-filters button surfaces because `lent_out` flips
    // hasFilters on. Click it and verify the chip un-presses AND the
    // next BE request omits the lent_out param entirely.
    await user.click(screen.getByTestId("commodities-clear-filters"))
    await waitFor(() => {
      expect(chip).toHaveAttribute("aria-pressed", "false")
    })
    await waitFor(() => {
      // At least one request after the clear must NOT include lent_out.
      const tail = queries[queries.length - 1] ?? ""
      expect(/[?&]lent_out=/.test(tail)).toBe(false)
    })
  })

  it("toggles the No-location chip and round-trips unassigned=true to the BE (#1986)", async () => {
    const user = userEvent.setup()
    const queries: string[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const url = new URL(request.url)
        if (url.searchParams.get("per_page") !== "1") queries.push(url.search)
        return HttpResponse.json({ data: [commodityRes("c1", { name: "Item" })] })
      })
    )
    renderList()
    await screen.findByTestId("commodity-card")
    const chip = screen.getByTestId("commodities-filter-unassigned")
    expect(chip).toHaveAttribute("aria-pressed", "false")

    await user.click(chip)
    await waitFor(() => {
      expect(chip).toHaveAttribute("aria-pressed", "true")
    })
    await waitFor(() => {
      expect(queries.some((q) => /[?&]unassigned=true\b/.test(q))).toBe(true)
    })

    // Clear-filters surfaces because `unassigned` flips hasFilters on;
    // clicking it un-presses the chip and drops the param entirely.
    await user.click(screen.getByTestId("commodities-clear-filters"))
    await waitFor(() => {
      expect(chip).toHaveAttribute("aria-pressed", "false")
    })
    await waitFor(() => {
      const tail = queries[queries.length - 1] ?? ""
      expect(/[?&]unassigned=/.test(tail)).toBe(false)
    })
  })

  it("filters by location from the Location menu and narrows the area menu (#2897)", async () => {
    const user = userEvent.setup()
    const queries: string[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, [
        ...areaFixture,
        { id: "a3", type: "areas", attributes: { id: "a3", name: "Boathouse", location_id: "l2" } },
      ]),
      ...locationHandlers.list(SLUG, [
        { id: "l1", type: "locations", attributes: { id: "l1", name: "Home" } },
        { id: "l2", type: "locations", attributes: { id: "l2", name: "Cottage" } },
      ]),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const url = new URL(request.url)
        if (url.searchParams.get("per_page") !== "1") queries.push(url.search)
        return HttpResponse.json({ data: [commodityRes("c1", { name: "Item" })] })
      })
    )
    renderList(`/g/${SLUG}/commodities?unassigned=1`)
    await screen.findByTestId("commodity-card")

    await user.click(screen.getByTestId("commodities-filter-location"))
    await user.click(await screen.findByTestId("commodities-filter-location-l2"))
    await waitFor(() => {
      expect(queries.some((q) => /[?&]location_id=l2\b/.test(q))).toBe(true)
    })
    // An item without an area is in no location, so the location ends
    // "No location", which the server refuses alongside it.
    expect(screen.getByTestId("commodities-filter-unassigned")).toHaveAttribute(
      "aria-pressed",
      "false"
    )
    expect(/[?&]unassigned=/.test(queries[queries.length - 1] ?? "")).toBe(false)

    // The area menu offers the areas of that location only.
    await user.click(screen.getByTestId("commodities-filter-area"))
    const menu = await screen.findByRole("menu")
    expect(within(menu).getByRole("menuitemradio", { name: "Boathouse" })).toBeInTheDocument()
    expect(within(menu).queryByRole("menuitemradio", { name: "Garage" })).not.toBeInTheDocument()
  })

  it("filters by missing details from the Missing menu and keeps them in the URL (#2794)", async () => {
    const user = userEvent.setup()
    const queries: string[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const url = new URL(request.url)
        if (url.searchParams.get("per_page") !== "1") queries.push(url.search)
        return HttpResponse.json({ data: [commodityRes("c1", { name: "Item" })] })
      })
    )
    renderList()
    await screen.findByTestId("commodity-card")

    const trigger = screen.getByTestId("commodities-filter-missing")
    await user.click(trigger)
    await user.click(await screen.findByTestId("commodities-filter-missing-noPhoto"))
    await waitFor(() => {
      expect(queries.some((q) => /[?&]no_photo=true\b/.test(q))).toBe(true)
    })
    await user.click(trigger)
    await user.click(await screen.findByTestId("commodities-filter-missing-noPurchaseDate"))
    await waitFor(() => {
      const tail = queries[queries.length - 1] ?? ""
      expect(tail).toMatch(/[?&]no_photo=true\b/)
      expect(tail).toMatch(/[?&]no_purchase_date=true\b/)
      expect(tail).not.toMatch(/no_purchase_price/)
    })
    expect(trigger).toHaveTextContent("2")

    await user.click(screen.getByTestId("commodities-clear-filters"))
    await waitFor(() => {
      const tail = queries[queries.length - 1] ?? ""
      expect(tail).not.toMatch(/no_photo|no_purchase_date/)
    })
  })

  it("clears all active filters via Clear filters", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "Chair", type: "furniture" })])
    )
    renderList()
    await screen.findByTestId("commodity-card")
    await user.click(screen.getByTestId("commodities-filter-type"))
    await user.click(await screen.findByRole("menuitemcheckbox", { name: /Furniture/i }))
    expect(await screen.findByTestId("commodities-clear-filters")).toBeInTheDocument()
    await user.click(screen.getByTestId("commodities-clear-filters"))
    await waitFor(() => {
      expect(screen.queryByTestId("commodities-clear-filters")).not.toBeInTheDocument()
    })
  })

  it("confirms a bulk delete and clears the selection", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [
        commodityRes("c1", { name: "First" }),
        commodityRes("c2", { name: "Second" }),
      ]),
      ...commodityHandlers.bulkDelete(SLUG)
    )
    renderList()
    const cards = await screen.findAllByTestId("commodity-card")
    await user.click(within(cards[0]).getByTestId("commodity-select"))
    await user.click(within(cards[1]).getByTestId("commodity-select"))
    await user.click(await screen.findByTestId("commodities-bulk-delete"))
    // ConfirmProvider mounts a generic Dialog (role="dialog"). Use its
    // body-scrolllock signature to wait for it before clicking Delete.
    await waitFor(() => expect(document.body).toHaveAttribute("data-scroll-locked"))
    const buttons = screen.getAllByRole("button", { name: /^Delete$/i })
    // Pick the dialog's primary action: it's the only button with that
    // exact name inside the confirm dialog (the bulk-bar button has a
    // different label rendered).
    await user.click(buttons[buttons.length - 1])
    await waitFor(() =>
      expect(screen.queryByTestId("commodities-bulk-bar")).not.toBeInTheDocument()
    )
    await waitFor(() =>
      expect(screen.queryByTestId("commodities-bulk-bar")).not.toBeInTheDocument()
    )
  })

  it("submits a new item via the create dialog and clears the form", async () => {
    // Replays the regression that motivated #1629: walk past the
    // initial AI placeholder step, fill Basics (Name and Type; the
    // short name follows the name), walk Purchase → Warranty →
    // Extras → Files, then submit. Add item saves the form as a server
    // draft and promotes it (#1626); then the dialog closes and the page
    // navigates to /commodities/:newId.
    const user = userEvent.setup()
    const requests: Record<string, unknown>[] = []
    const drafts = draftHandlers.backend(SLUG)
    server.use(
      ...authHandlers.signedIn(),
      ...drafts.handlers,
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...locationHandlers.list(SLUG, [
        { id: "l1", type: "locations", attributes: { id: "l1", name: "Home" } },
      ]),
      ...commodityHandlers.list(SLUG, []),
      // An item made without the draft would land here.
      msw.post(apiUrl(`/g/${SLUG}/commodities`), async ({ request }) => {
        requests.push((await request.json()) as Record<string, unknown>)
        return HttpResponse.json(
          {
            data: {
              id: "new-1",
              type: "commodities",
              attributes: {
                id: "new-1",
                name: "Couch",
                short_name: "Couch",
                type: "furniture",
                area_id: "a1",
                status: "in_use",
                count: 1,
                draft: true,
              },
            },
          },
          { status: 201 }
        )
      })
    )
    function NavSentinel() {
      const location = useLocation()
      return <span data-testid="nav-sentinel-path">{location.pathname}</span>
    }
    setAccessToken("good-token")
    renderWithProviders({
      withAuth: true,
      initialPath: `/g/${SLUG}/commodities`,
      routes: (
        <>
          <Route
            path="/g/:groupSlug/commodities"
            element={
              <SignedIn>
                <GroupProvider>
                  <ConfirmProvider>
                    <CommoditiesListPage />
                  </ConfirmProvider>
                </GroupProvider>
              </SignedIn>
            }
          />
          <Route path="/g/:groupSlug/commodities/:id" element={<NavSentinel />} />
        </>
      ),
    })
    await screen.findByTestId("commodities-empty")
    // Add item shows once the member list has the user's role.
    await user.click(await screen.findByTestId("commodities-add-button"))
    // Past the AI placeholder step → Basics. Post-#1720 the AI step
    // owns its own primary actions inline; `commodity-form-ai-fill-manually`
    // is the canonical "skip the scanner" affordance.
    await user.click(await screen.findByTestId("commodity-form-ai-fill-manually"))
    await user.type(await screen.findByLabelText(/^Name$/i), "Couch")
    await pickRadixSelect(user, /^Type$/i, { optionLabel: /^Furniture$/i })
    await user.click(screen.getByTestId("commodity-form-next"))
    // Walk Purchase → Warranty → Extras → Files.
    await screen.findByLabelText(/Purchase date/i)
    await user.click(screen.getByTestId("commodity-form-next"))
    await screen.findByTestId("commodity-form-warranty-step")
    await user.click(screen.getByTestId("commodity-form-next"))
    await screen.findByTestId("commodity-tags-input")
    await user.click(screen.getByTestId("commodity-form-next"))
    await screen.findByTestId("commodity-form-submit")
    await user.click(screen.getByTestId("commodity-form-submit"))
    // Page navigates to the new item's detail route — the sentinel
    // resolves once react-router has replaced the URL.
    expect(await screen.findByTestId("nav-sentinel-path")).toHaveTextContent(
      `/g/${SLUG}/commodities/item-from-${drafts.drafts[0]?.id}`
    )
    // The mapped payload landed on the BE — anchor on the schema
    // fields the dialog test pins (#1629 success criterion). The
    // hook wraps the payload in a JSON:API envelope.
    expect(requests).toHaveLength(0)
    expect(drafts.promotions).toHaveLength(1)
    expect(drafts.promotions[0]?.body).toMatchObject({
      data: {
        type: "commodities",
        attributes: {
          name: "Couch",
          short_name: "Couch",
          type: "furniture",
          status: "in_use",
          draft: false,
        },
      },
    })
  })

  it("stays where the user went when the item is made after Back closed the dialog", async () => {
    const user = userEvent.setup()
    const drafts = draftHandlers.backend(SLUG)
    let release = () => {}
    const held = new Promise<void>((resolve) => {
      release = resolve
    })
    server.use(
      ...authHandlers.signedIn(),
      ...drafts.handlers,
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...locationHandlers.list(SLUG, [
        { id: "l1", type: "locations", attributes: { id: "l1", name: "Home" } },
      ]),
      ...commodityHandlers.list(SLUG, [])
    )
    // The promotion answers only once the dialog is gone.
    let promoting = false
    server.use(
      msw.post(apiUrl(`/g/${SLUG}/drafts/:id/promote`), async () => {
        promoting = true
        await held
        return undefined
      })
    )
    function Shell() {
      const location = useLocation()
      const navigate = useNavigate()
      return (
        <>
          <span data-testid="nav-sentinel-path">{location.pathname}</span>
          <button data-testid="back" type="button" onClick={() => navigate(-1)}>
            Back
          </button>
          <SignedIn>
            <GroupProvider>
              <ConfirmProvider>
                <CommoditiesListPage />
              </ConfirmProvider>
            </GroupProvider>
          </SignedIn>
        </>
      )
    }
    setAccessToken("good-token")
    renderWithProviders({
      withAuth: true,
      initialEntries: [
        { pathname: `/g/${SLUG}/commodities` },
        { pathname: `/g/${SLUG}/commodities/new` },
      ],
      routes: (
        <>
          <Route path="/g/:groupSlug/commodities" element={<Shell />} />
          <Route path="/g/:groupSlug/commodities/new" element={<Shell />} />
          <Route path="/g/:groupSlug/commodities/:id" element={<span data-testid="item-page" />} />
        </>
      ),
    })
    await user.click(await screen.findByTestId("commodity-form-ai-fill-manually"))
    await user.type(await screen.findByLabelText(/^Name$/i), "Couch")
    await pickRadixSelect(user, /^Type$/i, { optionLabel: /^Furniture$/i })
    await user.click(screen.getByTestId("commodity-form-next"))
    await screen.findByLabelText(/Purchase date/i)
    await user.click(screen.getByTestId("commodity-form-next"))
    await screen.findByTestId("commodity-form-warranty-step")
    await user.click(screen.getByTestId("commodity-form-next"))
    await screen.findByTestId("commodity-tags-input")
    await user.click(screen.getByTestId("commodity-form-next"))
    await user.click(await screen.findByTestId("commodity-form-submit"))
    await waitFor(() => expect(promoting).toBe(true))

    // Browser Back; the open dialog blocks pointer events on the page.
    fireEvent.click(screen.getByTestId("back"))
    await waitFor(() =>
      expect(screen.queryByTestId("commodity-form-submit")).not.toBeInTheDocument()
    )
    release()
    await waitFor(() => expect(drafts.drafts[0]?.status).toBe("promoted"))
    await waitFor(() => expect(toastSpies.success).toHaveBeenCalled())
    expect(screen.queryByTestId("item-page")).not.toBeInTheDocument()
    expect(screen.getByTestId("nav-sentinel-path")).toHaveTextContent(`/g/${SLUG}/commodities`)
    expect(screen.getByTestId("nav-sentinel-path")).not.toHaveTextContent("/new")
  })

  // #2128: the filter is applied by the server, not over the fetched page.
  // Filtering client-side left total and totalPages describing the unfiltered
  // set, so a page whose rows held no match read as "no matches" beside a
  // pager offering more, and matches further in never surfaced.
  it("sends the warranty filter to the server and renders what comes back", async () => {
    const user = userEvent.setup()
    const seen: string[][] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      msw.get(`${window.location.origin}/api/v1/g/${SLUG}/commodities`, ({ request }) => {
        const statuses = new URL(request.url).searchParams.getAll("warranty_status")
        seen.push(statuses)
        const rows =
          statuses.length > 0
            ? [commodityRes("c1", { name: "Chair", warranty_expires_at: "2099-12-31" })]
            : [
                commodityRes("c1", { name: "Chair", warranty_expires_at: "2099-12-31" }),
                commodityRes("c2", { name: "Couch" }),
              ]
        return HttpResponse.json({ data: rows })
      })
    )
    renderList()
    await waitFor(() => expect(screen.getAllByTestId("commodity-card").length).toBe(2))

    await user.click(screen.getByTestId("commodities-filter-warranty"))
    await user.click(
      await screen.findByRole("menuitemcheckbox", { name: "More than 60 days left" })
    )

    await waitFor(() => {
      const rows = screen.queryAllByTestId("commodity-card")
      expect(rows).toHaveLength(1)
      expect(rows[0]).toHaveTextContent(/Chair/)
    })
    expect(seen.at(-1)).toContain("active")
  })

  it("renders WarrantyBadge with status derived from warranty_expires_at on grid cards (#1657)", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [
        commodityRes("c1", { name: "Active", warranty_expires_at: "2099-12-31" }),
        commodityRes("c2", { name: "None" }),
      ])
    )
    renderList()
    const cards = await screen.findAllByTestId("commodity-card")
    const active = cards.find((c) => c.getAttribute("data-commodity-id") === "c1")
    const none = cards.find((c) => c.getAttribute("data-commodity-id") === "c2")
    expect(within(active!).getByTestId("commodity-card-warranty")).toHaveAttribute(
      "data-status",
      "active"
    )
    expect(within(none!).getByTestId("commodity-card-warranty")).toHaveAttribute(
      "data-status",
      "none"
    )
  })

  it("renders the purchase date in the secondary metadata strip (#1657)", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [
        commodityRes("c1", { name: "MacBook Pro", purchase_date: "2024-09-12" }),
      ])
    )
    renderList()
    const card = await screen.findByTestId("commodity-card")
    // The chip lives in the secondary slot below the title — it is
    // structurally inside the same card as (and a sibling of) the
    // currency. Asserting both render inside the card is the closest
    // we can get to "below the title" without coupling to layout
    // class names.
    const dateChip = within(card).getByTestId("commodity-card-purchase-date")
    expect(dateChip).toBeInTheDocument()
    // The warranty pill should sit in the top-right cluster — *not*
    // the same node that hosts the purchase date.
    expect(within(card).getByTestId("commodity-card-warranty")).toBeInTheDocument()
    expect(dateChip).not.toContainElement(within(card).getByTestId("commodity-card-warranty"))
  })

  it("toggling the row checkbox does not trigger navigation (#1657)", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "Item" })])
    )
    // Mount a sentinel under /commodities/:id so any rogue navigation
    // surfaces as the sentinel testid. The interactive Checkbox sits
    // ABOVE the absolute overlay <Link> by being explicitly marked
    // `pointer-events-auto` — clicking it must not bubble to the
    // overlay or change the URL.
    setAccessToken("good-token")
    function NavSentinel() {
      const location = useLocation()
      return <span data-testid="nav-sentinel-path">{location.pathname}</span>
    }
    renderWithProviders({
      initialPath: `/g/${SLUG}/commodities`,
      routes: (
        <>
          <Route
            path="/g/:groupSlug/commodities"
            element={
              <GroupProvider>
                <ConfirmProvider>
                  <CommoditiesListPage />
                </ConfirmProvider>
              </GroupProvider>
            }
          />
          <Route path="/g/:groupSlug/commodities/:id" element={<NavSentinel />} />
        </>
      ),
    })
    const card = await screen.findByTestId("commodity-card")
    await user.click(within(card).getByTestId("commodity-select"))
    // Bulk action bar appears (proof the click registered on the
    // checkbox) and we're still on the list, not the sentinel.
    expect(await screen.findByTestId("commodities-bulk-bar")).toBeInTheDocument()
    expect(screen.queryByTestId("nav-sentinel-path")).not.toBeInTheDocument()
  })

  it("navigates to /commodities/:id with state.background on a bare card click (#1546)", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [
        commodityRes("c1", {
          name: "MacBook Pro",
          short_name: "Laptop",
          current_price: 1900,
          original_price: 2400,
          tags: ["work"],
        }),
      ])
    )
    // Mount the list under its real path, plus a sentinel route at
    // /commodities/:id so the navigation lands somewhere we can
    // inspect. The sentinel reads useLocation and emits the
    // pathname + the captured `state.background.pathname` so the
    // test can assert both the URL flip and the modal-routes
    // backdrop wiring without spinning up the full <AppRoutes>.
    setAccessToken("good-token")
    function NavSentinel() {
      const location = useLocation()
      const background = (location.state as { background?: { pathname: string } } | null)
        ?.background
      return (
        <div>
          <span data-testid="nav-sentinel-path">{location.pathname}</span>
          <span data-testid="nav-sentinel-search">{location.search}</span>
          <span data-testid="nav-sentinel-background">{background?.pathname ?? ""}</span>
        </div>
      )
    }
    renderWithProviders({
      initialPath: `/g/${SLUG}/commodities?q=mac`,
      routes: (
        <>
          <Route
            path="/g/:groupSlug/commodities"
            element={
              <GroupProvider>
                <ConfirmProvider>
                  <CommoditiesListPage />
                </ConfirmProvider>
              </GroupProvider>
            }
          />
          <Route path="/g/:groupSlug/commodities/:id" element={<NavSentinel />} />
        </>
      ),
    })
    const card = await screen.findByTestId("commodity-card")
    await user.click(within(card).getByTestId("commodity-card-link"))
    expect(await screen.findByTestId("nav-sentinel-path")).toHaveTextContent(
      `/g/${SLUG}/commodities/c1`
    )
    // The list URL is stamped on `state.background` so the modal
    // routes tree in app/router.tsx can render the list backdrop
    // behind the sheet.
    expect(screen.getByTestId("nav-sentinel-background")).toHaveTextContent(
      `/g/${SLUG}/commodities`
    )
    // The item carries the list it came from, so it can walk it and lead
    // back to it (#2795).
    expect(screen.getByTestId("nav-sentinel-search")).toHaveTextContent(
      `?from=${encodeURIComponent(`/g/${SLUG}/commodities?q=mac`)}`
    )
  })

  it("keeps an item opened right after the list loads open behind the search box", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "MacBook Pro" })])
    )
    setAccessToken("good-token")
    // A remount brings the list back from the query cache at once, so the
    // card can be clicked inside the search box's 300ms debounce, as a fast
    // user (or a fast browser in e2e) does after a page load.
    function RemountableList() {
      const [mount, setMount] = useState(0)
      return (
        <>
          <button type="button" onClick={() => setMount((n) => n + 1)}>
            remount
          </button>
          <CommoditiesListPage key={mount} />
        </>
      )
    }
    function ItemSentinel() {
      return <span data-testid="nav-sentinel-path">{useLocation().pathname}</span>
    }
    // As in app/router.tsx: the list stays mounted behind the item while
    // `state.background` points at it, so its effects keep running.
    function ModalRoutes() {
      const location = useLocation()
      const background = (location.state as { background?: Location } | null)?.background
      return (
        <>
          <Routes location={background ?? location}>
            <Route
              path="/g/:groupSlug/commodities"
              element={
                <GroupProvider>
                  <ConfirmProvider>
                    <RemountableList />
                  </ConfirmProvider>
                </GroupProvider>
              }
            />
            <Route path="/g/:groupSlug/commodities/:id" element={<ItemSentinel />} />
          </Routes>
          {background ? (
            <Routes>
              <Route path="/g/:groupSlug/commodities/:id" element={<ItemSentinel />} />
            </Routes>
          ) : null}
        </>
      )
    }
    renderWithProviders({
      initialPath: `/g/${SLUG}/commodities?q=mac`,
      routes: <Route path="*" element={<ModalRoutes />} />,
    })
    await screen.findByTestId("commodity-card")
    await new Promise((resolve) => setTimeout(resolve, 350))
    await user.click(screen.getByRole("button", { name: "remount" }))
    const card = await screen.findByTestId("commodity-card")
    await user.click(within(card).getByTestId("commodity-card-link"))
    expect(await screen.findByTestId("nav-sentinel-path")).toHaveTextContent(
      `/g/${SLUG}/commodities/c1`
    )
    await new Promise((resolve) => setTimeout(resolve, 450))
    expect(screen.getByTestId("nav-sentinel-path")).toHaveTextContent(`/g/${SLUG}/commodities/c1`)
  })

  it("says where the search text matched when it is not the name (#2800)", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...tagHandlers.list(SLUG, [{ id: "t1", slug: "pt", label: "Power tools", color: "blue" }]),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), () =>
        HttpResponse.json({
          data: [
            commodityRes("c1", { name: "Drill", serial_number: "SN-123" }),
            commodityRes("c2", { name: "Saw", tags: ["pt"] }),
            commodityRes("c3", { name: "Power sander" }),
          ],
          meta: {
            commodities: 3,
            matches: {
              c1: [{ field: "serial_number", value: "SN-123" }],
              c2: [{ field: "tags", value: "pt" }],
              c3: [{ field: "name", value: "Power sander" }],
            },
          },
        })
      )
    )
    renderList(`/g/${SLUG}/commodities?q=po`)
    await waitFor(() => expect(screen.getAllByTestId("commodity-card").length).toBe(3))
    const [drill, saw, sander] = screen.getAllByTestId("commodity-card")
    expect(within(drill).getByTestId("commodity-search-match")).toHaveTextContent(
      "Serial number: SN-123"
    )
    // A tag match shows the tag's label, not its slug.
    expect(await within(saw).findByText("Tag: Power tools")).toBeInTheDocument()
    // The name is the card title already; no hint.
    expect(within(sander).queryByTestId("commodity-search-match")).toBeNull()
  })

  it("sends the tag filter from the URL and keeps it on other filter changes", async () => {
    const user = userEvent.setup()
    const queries: string[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const url = new URL(request.url)
        if (url.searchParams.get("per_page") !== "1") queries.push(url.search)
        return HttpResponse.json({ data: [commodityRes("c1", { name: "Item" })] })
      })
    )
    renderList(`/g/${SLUG}/commodities?tags=red,garage&tag_mode=any&tags_exclude=broken`)
    await screen.findByTestId("commodity-card")
    await waitFor(() => {
      const first = new URLSearchParams(queries[0])
      expect(first.get("tags")).toBe("garage,red")
      expect(first.get("tag_mode")).toBe("any")
      expect(first.get("tags_exclude")).toBe("broken")
    })

    await user.click(screen.getByTestId("commodities-filter-lent-out"))
    await waitFor(() => {
      const last = new URLSearchParams(queries[queries.length - 1])
      expect(last.get("lent_out")).toBe("true")
      expect(last.get("tags")).toBe("garage,red")
    })
  })

  it("filters by seller from the Seller menu and sends every picked seller (#2804)", async () => {
    const user = userEvent.setup()
    const queries: string[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...sellerHandlers.list(SLUG, [
        { id: "s1", name: "Hardware Store", item_count: 1 },
        { id: "s2", name: "Corner Market", item_count: 0 },
      ]),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const url = new URL(request.url)
        if (url.searchParams.get("per_page") !== "1") queries.push(url.search)
        return HttpResponse.json({ data: [commodityRes("c1", { name: "Item" })] })
      })
    )
    renderList(`/g/${SLUG}/commodities?seller=s1&seller=gone`)
    await screen.findByTestId("commodity-card")
    await waitFor(() =>
      expect(new URLSearchParams(queries[0]).getAll("seller_id")).toEqual(["gone", "s1"])
    )

    await user.click(screen.getByTestId("commodities-filter-seller"))
    const menu = await screen.findByRole("menu")
    expect(within(menu).getByRole("menuitemcheckbox", { name: "Hardware Store" })).toBeChecked()
    // A deleted seller's id stays listed, so the filter can be cleared.
    expect(within(menu).getByRole("menuitemcheckbox", { name: "Deleted seller" })).toBeChecked()
    await user.click(within(menu).getByRole("menuitemcheckbox", { name: "Corner Market" }))
    await waitFor(() =>
      expect(new URLSearchParams(queries[queries.length - 1]).getAll("seller_id")).toEqual([
        "gone",
        "s1",
        "s2",
      ])
    )
  })

  it("links each tag on a card to the list filtered by that tag", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...tagHandlers.list(SLUG, [{ id: "t1", slug: "garage", label: "Garage", color: "blue" }]),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "Drill", tags: ["garage"] })])
    )
    renderList()
    const card = await screen.findByTestId("commodity-card")
    const pill = await within(card).findByRole("link", { name: "Garage" })
    expect(pill).toHaveAttribute("href", `/g/${SLUG}/commodities?tags=garage`)
    expect(pill.className).toContain("text-tag-blue")
  })

  it("adds a card's tag to the current filters and goes back to the first page", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...tagHandlers.list(SLUG, [{ id: "t1", slug: "garage", label: "Garage", color: "blue" }]),
      ...commodityHandlers.list(SLUG, [
        commodityRes("c1", { name: "Drill", tags: ["red", "garage"] }),
      ])
    )
    renderList(
      `/g/${SLUG}/commodities?q=drill&status=in_use&tags=red&tags_exclude=garage&page=2&view=grid`
    )
    const card = await screen.findByTestId("commodity-card")
    const pill = await within(card).findByRole("link", { name: "Garage" })
    const href = new URL(pill.getAttribute("href") ?? "", window.location.origin)
    expect(href.pathname).toBe(`/g/${SLUG}/commodities`)
    expect(Object.fromEntries(href.searchParams)).toEqual({
      q: "drill",
      status: "in_use",
      tags: "red,garage",
      view: "grid",
    })
  })

  it("filters by tags from the Tags menu, with counts for the rest of the query", async () => {
    const user = userEvent.setup()
    const listQueries: URLSearchParams[] = []
    const countQueries: URLSearchParams[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...tagHandlers.list(SLUG, [
        { id: "t1", slug: "garage", label: "Garage", color: "blue" },
        { id: "t2", slug: "fragile", label: "Fragile", color: "red" },
      ]),
      ...commodityHandlers.tagCounts(SLUG, { tags: { garage: 3, fragile: 1 }, untagged: 5 }, (p) =>
        countQueries.push(p)
      ),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        listQueries.push(new URL(request.url).searchParams)
        return HttpResponse.json({ data: [commodityRes("c1", { name: "Item" })] })
      })
    )
    renderList(`/g/${SLUG}/commodities?q=drill&tags=fragile`)
    await screen.findByTestId("commodity-card")
    // Counts load only once the menu opens.
    expect(countQueries).toHaveLength(0)

    await user.click(screen.getByTestId("commodities-filter-tags"))
    expect(await screen.findByTestId("tag-filter-count-garage")).toHaveTextContent("3")
    expect(screen.getByTestId("commodities-filter-tags-untagged")).toHaveTextContent("5")
    // The counts keep the search and set the tag filter aside.
    expect(countQueries[0].get("q")).toBe("drill")
    expect(countQueries[0].has("tags")).toBe(false)
    expect(countQueries[0].has("page")).toBe(false)

    await user.click(screen.getByTestId("commodities-filter-tags-option-garage"))
    await waitFor(() => {
      const last = listQueries[listQueries.length - 1]
      expect(last.get("tags")).toBe("fragile,garage")
      expect(last.get("q")).toBe("drill")
    })
    // A second click excludes the tag.
    await user.click(screen.getByTestId("commodities-filter-tags-option-garage"))
    await waitFor(() => {
      const last = listQueries[listQueries.length - 1]
      expect(last.get("tags")).toBe("fragile")
      expect(last.get("tags_exclude")).toBe("garage")
    })
    await user.click(screen.getByTestId("commodities-filter-tags-mode-any"))
    await waitFor(() => expect(listQueries[listQueries.length - 1].get("tag_mode")).toBe("any"))
    // Changing the tag filter does not refetch the counts.
    expect(countQueries).toHaveLength(1)
  })

  it("keeps Any tag picked before the first tag", async () => {
    const user = userEvent.setup()
    const listQueries: URLSearchParams[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...tagHandlers.list(SLUG, [{ id: "t1", slug: "garage", label: "Garage", color: "blue" }]),
      ...commodityHandlers.tagCounts(SLUG, { tags: { garage: 3 }, untagged: 0 }),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        listQueries.push(new URL(request.url).searchParams)
        return HttpResponse.json({ data: [commodityRes("c1", { name: "Item" })] })
      })
    )
    renderList()
    await screen.findByTestId("commodity-card")
    await user.click(screen.getByTestId("commodities-filter-tags"))
    await user.click(await screen.findByTestId("commodities-filter-tags-mode-any"))
    expect(screen.getByTestId("commodities-filter-tags-mode-any")).toHaveAttribute(
      "aria-pressed",
      "true"
    )
    await user.click(screen.getByTestId("commodities-filter-tags-option-garage"))
    await waitFor(() => {
      const last = listQueries[listQueries.length - 1]
      expect(last.get("tags")).toBe("garage")
      expect(last.get("tag_mode")).toBe("any")
    })
  })

  it("drops an unreadable tag_mode or no_tags on the first edit in the Tags menu", async () => {
    const user = userEvent.setup()
    const listQueries: URLSearchParams[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...tagHandlers.list(SLUG, [{ id: "t1", slug: "garage", label: "Garage", color: "blue" }]),
      ...commodityHandlers.tagCounts(SLUG, { tags: { garage: 3 }, untagged: 0 }),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        listQueries.push(new URL(request.url).searchParams)
        return HttpResponse.json({ data: [commodityRes("c1", { name: "Item" })] })
      })
    )
    renderList(`/g/${SLUG}/commodities?tag_mode=some&no_tags=x&lent_out=maybe`)
    await screen.findByTestId("commodity-card")
    await waitFor(() => expect(listQueries[0]?.get("tag_mode")).toBe("some"))
    // Both unreadable values count as active, so the menu offers Clear.
    const trigger = screen.getByTestId("commodities-filter-tags")
    expect(within(trigger).getByText("2")).toBeInTheDocument()
    await user.click(trigger)
    await user.click(await screen.findByTestId("commodities-filter-tags-clear"))
    await waitFor(() => {
      const last = listQueries[listQueries.length - 1]
      expect(last.has("tag_mode")).toBe(false)
      expect(last.has("no_tags")).toBe(false)
      // An unreadable value outside the tag filter stays.
      expect(last.get("lent_out")).toBe("maybe")
    })
  })

  it("explains a filter the server refuses instead of a generic error", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        if (new URL(request.url).searchParams.has("status")) {
          return HttpResponse.json(
            {
              errors: [
                {
                  status: "Bad Request",
                  code: "query.invalid_parameter",
                  meta: { parameter: "status", reason: "unknown status" },
                },
              ],
            },
            { status: 400 }
          )
        }
        return HttpResponse.json({ data: [commodityRes("c1", { name: "Item" })] })
      })
    )
    renderList(`/g/${SLUG}/commodities?status=broken`)
    const alert = await screen.findByTestId("commodities-invalid-query")
    expect(alert).toHaveTextContent("(status)")
    expect(screen.queryByTestId("commodities-error")).toBeNull()

    await user.click(within(alert).getByRole("button", { name: "Clear filters" }))
    expect(await screen.findByTestId("commodity-card")).toBeInTheDocument()
  })

  it("sends an unreadable flag as written, so the server can refuse it", async () => {
    const user = userEvent.setup()
    const sent: string[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const lentOut = new URL(request.url).searchParams.get("lent_out")
        sent.push(lentOut ?? "")
        if (lentOut === "maybe") {
          return HttpResponse.json(
            {
              errors: [
                {
                  status: "Bad Request",
                  code: "query.invalid_parameter",
                  meta: { parameter: "lent_out", reason: "must be true or false" },
                },
              ],
            },
            { status: 400 }
          )
        }
        return HttpResponse.json({ data: [commodityRes("c1", { name: "Item" })] })
      })
    )
    renderList(`/g/${SLUG}/commodities?lent_out=maybe`)
    const alert = await screen.findByTestId("commodities-invalid-query")
    expect(alert).toHaveTextContent("(lent_out)")
    expect(sent).toContain("maybe")

    await user.click(within(alert).getByRole("button", { name: "Clear filters" }))
    expect(await screen.findByTestId("commodity-card")).toBeInTheDocument()
  })

  it("links inventory totals to matching filters using one-row count requests", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const params = new URL(request.url).searchParams
        const count = params.get("per_page") === "1"
        const total = count
          ? params.get("warranty_status") === "expiring"
            ? 3
            : params.get("unassigned") === "true"
              ? 6
              : 0
          : 82
        return HttpResponse.json({
          data: [commodityRes("c1", { name: "Item" })],
          meta: { commodities: total },
        })
      })
    )
    renderList(`/g/${SLUG}/commodities?page=2&view=grid`)
    const summary = await screen.findByTestId("inventory-summary")
    expect(summary).toHaveTextContent("82 items")
    expect(await within(summary).findByText("6 without a location")).toHaveAttribute(
      "href",
      `/g/${SLUG}/commodities?view=grid&unassigned=1`
    )
    expect(await within(summary).findByText("3 warranties expiring soon")).toHaveAttribute(
      "href",
      `/g/${SLUG}/commodities?view=grid&warranty=expiring`
    )
  })

  it("offers 24, 48 or 96 items per page and keeps the first item in view (#2797)", async () => {
    const user = userEvent.setup()
    const queries: URLSearchParams[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const params = new URL(request.url).searchParams
        // Track the paginated list separately from the group summary.
        if (!params.has("unassigned") && !params.has("warranty_status")) queries.push(params)
        return HttpResponse.json({
          data: [commodityRes("c1", { name: "Item" })],
          meta: { commodities: 120 },
        })
      })
    )
    renderList(`/g/${SLUG}/commodities?page=3`)
    await screen.findByTestId("commodity-card")
    expect(queries.at(-1)?.get("per_page")).toBe("24")
    expect(screen.getByTestId("commodities-page-size")).toHaveTextContent("24")

    await pickRadixSelect(user, /items per page/i, { optionLabel: /^48$/ })
    // Page 3 of 24 starts at item 49, which is on page 2 of 48.
    await waitFor(() => {
      const last = queries.at(-1)
      expect(last?.get("per_page")).toBe("48")
      expect(last?.get("page")).toBe("2")
    })
    expect(localStorage.getItem("commodities:pageSize")).toBe("48")
  })

  it("reads the page size from the URL (#2797)", async () => {
    const queries: URLSearchParams[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const params = new URL(request.url).searchParams
        // Track the paginated list separately from the group summary.
        if (!params.has("unassigned") && !params.has("warranty_status")) queries.push(params)
        return HttpResponse.json({
          data: [commodityRes("c1", { name: "Item" })],
          meta: { commodities: 200 },
        })
      })
    )
    renderList(`/g/${SLUG}/commodities?per_page=96`)
    await screen.findByTestId("commodity-card")
    expect(queries.at(-1)?.get("per_page")).toBe("96")
    expect(screen.getByTestId("commodities-page-size")).toHaveTextContent("96")
    // 200 items at 96 a page is three pages.
    expect(screen.getByTestId("commodities-pagination")).toBeInTheDocument()
  })

  it("counts pages of 24 in a link without a page size, whatever this device picked (#2797)", async () => {
    localStorage.setItem("commodities:pageSize", "48")
    const queries: URLSearchParams[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      msw.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const params = new URL(request.url).searchParams
        // Track the paginated list separately from the group summary.
        if (!params.has("unassigned") && !params.has("warranty_status")) queries.push(params)
        return HttpResponse.json({
          data: [commodityRes("c1", { name: "Item" })],
          meta: { commodities: 120 },
        })
      })
    )
    renderList(`/g/${SLUG}/commodities?page=3`)
    await screen.findByTestId("commodity-card")
    expect(queries.at(-1)?.get("per_page")).toBe("24")
    expect(queries.at(-1)?.get("page")).toBe("3")
    expect(screen.getByTestId("commodities-page-size")).toHaveTextContent("24")
  })

  it("writes the page size picked on this device into the URL items carry (#2797)", async () => {
    localStorage.setItem("commodities:pageSize", "48")
    // The list writes its URL only while it is the page itself, not the
    // backdrop of an open item, and reads that from the window.
    window.history.replaceState(null, "", `/g/${SLUG}/commodities`)
    try {
      server.use(
        ...groupHandlers.list(groupFixture),
        ...areaHandlers.list(SLUG, areaFixture),
        msw.get(apiUrl(`/g/${SLUG}/commodities`), () =>
          HttpResponse.json({
            data: [commodityRes("c1", { name: "Item" })],
            meta: { commodities: 120 },
          })
        )
      )
      renderList()
      await screen.findByTestId("commodity-card")
      await waitFor(() => {
        const href = screen.getByTestId("commodity-card-link").getAttribute("href") ?? ""
        expect(decodeURIComponent(href)).toContain(`from=/g/${SLUG}/commodities?per_page=48`)
      })
    } finally {
      window.history.replaceState(null, "", "/")
    }
  })

  it("labels each item's checkbox with the item's name (#2797)", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "Desk lamp" })])
    )
    renderList()
    await screen.findByTestId("commodity-card")
    expect(screen.getByTestId("commodity-select")).toHaveAccessibleName("Select Desk lamp")
  })

  it("hides the page size choice when every item fits on the smallest page (#2797)", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "Item" })])
    )
    renderList()
    await screen.findByTestId("commodity-card")
    expect(screen.queryByTestId("commodities-page-size")).toBeNull()
    expect(screen.queryByTestId("commodities-pagination")).toBeNull()
  })

  it("has no axe violations on the empty state", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [])
    )
    const { container } = renderList()
    await screen.findByTestId("commodities-empty")
    expect(await axe(container)).toHaveNoViolations()
  })
})

describe("<CommoditiesListPage /> as a viewer (#2886)", () => {
  // The server takes item writes from users, admins and owners only.
  beforeEach(() => {
    server.use(...memberHandlers.asRole("g1", "viewer"))
  })

  it("offers no Add item, and only Print labels for a selection", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [
        commodityRes("c1", { name: "First" }),
        commodityRes("c2", { name: "Second" }),
      ])
    )
    renderList()
    const cards = await screen.findAllByTestId("commodity-card")
    expect(screen.queryByTestId("commodities-add-button")).not.toBeInTheDocument()
    await user.click(within(cards[0]).getByTestId("commodity-select"))
    expect(await screen.findByTestId("commodities-bulk-bar")).toBeInTheDocument()
    expect(screen.getByTestId("commodities-bulk-print-labels")).toBeVisible()
    expect(screen.queryByTestId("commodities-bulk-move")).not.toBeInTheDocument()
    expect(screen.queryByTestId("commodities-bulk-edit")).not.toBeInTheDocument()
    expect(screen.queryByTestId("commodities-bulk-delete")).not.toBeInTheDocument()
  })

  it("shows the empty state without Add item", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [])
    )
    renderList()
    const empty = await screen.findByTestId("commodities-empty")
    expect(within(empty).queryByRole("button")).not.toBeInTheDocument()
    expect(screen.queryByTestId("commodities-add-button")).not.toBeInTheDocument()
  })

  it("opens no Add item dialog from a /commodities/new link", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...areaHandlers.list(SLUG, areaFixture),
      ...commodityHandlers.list(SLUG, [commodityRes("c1", { name: "First" })])
    )
    setAccessToken("good-token")
    renderWithProviders({
      withAuth: true,
      initialPath: `/g/${SLUG}/commodities/new`,
      routes: (
        <Route
          path="/g/:groupSlug/commodities/new"
          element={
            <GroupProvider>
              <ConfirmProvider>
                <WhenRoleKnown>
                  <CommoditiesListPage />
                </WhenRoleKnown>
              </ConfirmProvider>
            </GroupProvider>
          }
        />
      ),
    })
    expect(await screen.findByTestId("commodity-card")).toBeInTheDocument()
    expect(screen.queryByRole("dialog")).not.toBeInTheDocument()
  })
})
