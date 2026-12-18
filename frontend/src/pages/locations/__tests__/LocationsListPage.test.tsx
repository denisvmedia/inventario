import { beforeEach, describe, expect, it } from "vitest"
import { Route, useLocation, useNavigate } from "react-router-dom"
import { screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { axe } from "jest-axe"
import { http, HttpResponse } from "msw"

import { LocationsListPage } from "@/pages/locations/LocationsListPage"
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
  locationHandlers,
  memberHandlers,
} from "@/test/handlers"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import type { Schema } from "@/types"

const SLUG = "household"
const groupFixture: Schema<"models.LocationGroup">[] = [
  { id: "g1", slug: SLUG, name: "Household", group_currency: "USD" },
]

function locationResource(
  id: string,
  attrs: { name: string; address?: string; icon?: string; description?: string }
) {
  return { id, type: "locations", attributes: { ...attrs, id } }
}

function areaResource(id: string, attrs: { name: string; location_id: string; icon?: string }) {
  return { id, type: "areas", attributes: { ...attrs, id } }
}

// Navigates within the route, so the page stays mounted, and shows the
// current query string.
function UrlControls() {
  const navigate = useNavigate()
  const location = useLocation()
  return (
    <>
      <output data-testid="url-search">{location.search}</output>
      <button type="button" onClick={() => void navigate(`/g/${SLUG}/locations`)}>
        no q
      </button>
      <button type="button" onClick={() => void navigate(`/g/${SLUG}/locations?q=boat`)}>
        q boat
      </button>
    </>
  )
}

function renderList(initialPath = `/g/${SLUG}/locations`) {
  setAccessToken("good-token")
  return renderWithProviders({
    withAuth: true,
    initialPath,
    routes: (
      <Route
        path="/g/:groupSlug/locations"
        element={
          <ConfirmProvider>
            <GroupProvider>
              <WhenRoleKnown>
                <LocationsListPage />
              </WhenRoleKnown>
              <UrlControls />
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
  server.use(...memberHandlers.asRole("g1", "owner"))
})

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
})

describe("<LocationsListPage />", () => {
  it("renders heading + empty state for a group with no locations", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, []),
      ...areaHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, [])
    )
    renderList()
    await waitFor(() => {
      expect(screen.queryByTestId("locations-empty")).toBeInTheDocument()
    })
  })

  it("renders each location as a click-through tile with stat chips", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, [
        locationResource("loc1", { name: "Main House", address: "12 Elm St" }),
        locationResource("loc2", { name: "Garage" }),
      ]),
      ...areaHandlers.list(SLUG, [
        areaResource("a1", { name: "Kitchen", location_id: "loc1" }),
        areaResource("a2", { name: "Workshop", location_id: "loc2" }),
        areaResource("a3", { name: "Pantry", location_id: "loc1" }),
      ]),
      // Two items in loc1 (a1 + a3 collectively → 2), one in loc2 (a2).
      ...commodityHandlers.list(SLUG, [
        {
          id: "c1",
          type: "commodities",
          attributes: {
            id: "c1",
            name: "Espresso",
            area_id: "a1",
            status: "in_use",
            type: "white_goods",
          },
        },
        {
          id: "c2",
          type: "commodities",
          attributes: {
            id: "c2",
            name: "Mixer",
            area_id: "a3",
            status: "in_use",
            type: "white_goods",
          },
        },
        {
          id: "c3",
          type: "commodities",
          attributes: {
            id: "c3",
            name: "Drill",
            area_id: "a2",
            status: "in_use",
            type: "white_goods",
          },
        },
      ])
    )
    renderList()
    const cards = await screen.findAllByTestId("location-card")
    expect(cards).toHaveLength(2)
    const main = cards.find((c) => within(c).queryByText("Main House"))!
    expect(main).toBeDefined()
    expect(within(main).getByText("12 Elm St")).toBeInTheDocument()
    // Each card is wrapped by an absolute-positioned <Link> with the
    // location name as aria-label; the chevron + dropdown menu live on
    // top of it.
    expect(within(main).getByTestId("location-card-link")).toHaveAttribute(
      "href",
      `/g/${SLUG}/locations/loc1`
    )
    // Stat chips render via i18next plural keys.
    const mainAreas = within(main).getByTestId("location-card-stat-areas")
    expect(mainAreas).toHaveTextContent("2 areas")
    const mainItems = within(main).getByTestId("location-card-stat-items")
    expect(mainItems).toHaveTextContent("2 items")

    const garage = cards.find((c) => within(c).queryByText("Garage"))!
    expect(within(garage).getByTestId("location-card-stat-areas")).toHaveTextContent("1 area")
    expect(within(garage).getByTestId("location-card-stat-items")).toHaveTextContent("1 item")
  })

  it("renders the location's emoji avatar + description when set, preferring description over address", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, [
        locationResource("loc1", {
          name: "Main House",
          address: "12 Elm St",
          icon: "🏡",
          description: "Primary residence",
        }),
        locationResource("loc2", { name: "Garage", address: "Out back" }),
      ]),
      ...areaHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, [])
    )
    renderList()
    const cards = await screen.findAllByTestId("location-card")
    const main = cards.find((c) => within(c).queryByText("Main House"))!
    // Description wins over address in the subtitle slot when both
    // exist (the mock's muted one-liner; address only surfaces on the
    // detail page).
    expect(within(main).getByTestId("location-card-description")).toHaveTextContent(
      "Primary residence"
    )
    expect(within(main).queryByText("12 Elm St")).toBeNull()
    expect(within(main).getByTestId("location-card-icon")).toHaveTextContent("🏡")

    // Location without `icon` / `description` falls back to the address
    // for the subtitle and the generic glyph for the avatar.
    const garage = cards.find((c) => within(c).queryByText("Garage"))!
    expect(within(garage).queryByTestId("location-card-description")).toBeNull()
    expect(within(garage).getByText("Out back")).toBeInTheDocument()
  })

  it("filters by query against location and area names", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, [
        locationResource("loc1", { name: "Main House" }),
        locationResource("loc2", { name: "Garage" }),
      ]),
      ...areaHandlers.list(SLUG, [areaResource("a1", { name: "Kitchen", location_id: "loc1" })]),
      ...commodityHandlers.list(SLUG, [])
    )
    renderList()
    await waitFor(() => expect(screen.getAllByTestId("location-card")).toHaveLength(2))
    const search = screen.getByTestId("locations-search")
    const user = userEvent.setup()
    await user.type(search, "kitchen")
    // Searching by area name surfaces the parent location only.
    await waitFor(() => {
      expect(screen.getAllByTestId("location-card")).toHaveLength(1)
      expect(screen.getByText("Main House")).toBeInTheDocument()
    })
  })

  it("starts filtered by the q parameter the search page links with (#2801)", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, [
        locationResource("loc1", { name: "Main House" }),
        locationResource("loc2", { name: "Garage" }),
      ]),
      ...areaHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, [])
    )
    renderList(`/g/${SLUG}/locations?q=garage`)
    await waitFor(() => expect(screen.getAllByTestId("location-card")).toHaveLength(1))
    expect(screen.getByText("Garage")).toBeInTheDocument()
    expect(screen.getByTestId("locations-search")).toHaveValue("garage")
  })

  it("keeps the search box and q in step while the page stays mounted", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, [
        locationResource("loc1", { name: "Main House" }),
        locationResource("loc2", { name: "Garage" }),
        locationResource("loc3", { name: "Boathouse" }),
      ]),
      ...areaHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, [])
    )
    const user = userEvent.setup()
    renderList(`/g/${SLUG}/locations?q=garage`)
    const search = await screen.findByTestId("locations-search")
    await waitFor(() => expect(screen.getAllByTestId("location-card")).toHaveLength(1))

    // A link to the list without q drops the filter.
    await user.click(screen.getByRole("button", { name: "no q" }))
    await waitFor(() => expect(screen.getAllByTestId("location-card")).toHaveLength(3))
    expect(search).toHaveValue("")

    // A link with another q replaces it.
    await user.click(screen.getByRole("button", { name: "q boat" }))
    await waitFor(() => expect(screen.getAllByTestId("location-card")).toHaveLength(1))
    expect(search).toHaveValue("boat")
    expect(screen.getByText("Boathouse")).toBeInTheDocument()

    // Typing goes into the URL once it pauses, and a trailing space being
    // typed is not trimmed away from the box.
    await user.clear(search)
    await user.type(search, "main ")
    await waitFor(() => expect(screen.getByTestId("url-search")).toHaveTextContent("?q=main"))
    expect(search).toHaveValue("main ")
    expect(screen.getAllByTestId("location-card")).toHaveLength(1)

    await user.clear(search)
    await waitFor(() => expect(screen.getByTestId("url-search")).toBeEmptyDOMElement())
    expect(screen.getAllByTestId("location-card")).toHaveLength(3)
  })

  it("needs every word of q, each in the name, the address or an area name", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, [
        locationResource("loc1", { name: "Weekend Cottage", address: "Lakeside Road 7" }),
        locationResource("loc2", { name: "Boathouse", address: "Lakeside Road 9" }),
        locationResource("loc3", { name: "City flat", address: "Main street 1" }),
      ]),
      ...areaHandlers.list(SLUG, [areaResource("a1", { name: "Boat shed", location_id: "loc3" })]),
      ...commodityHandlers.list(SLUG, [])
    )
    // "cottage" is in the name and "road" in the address of one location;
    // the search page matches locations the same way.
    renderList(`/g/${SLUG}/locations?q=${encodeURIComponent("cottage road")}`)
    await waitFor(() => expect(screen.getAllByTestId("location-card")).toHaveLength(1))
    expect(screen.getByText("Weekend Cottage")).toBeInTheDocument()

    // One word still matches an area name, and a word may come from an
    // area while another comes from the address.
    const search = screen.getByTestId("locations-search")
    const user = userEvent.setup()
    await user.clear(search)
    await user.type(search, "shed main")
    await waitFor(() => expect(screen.getAllByTestId("location-card")).toHaveLength(1))
    expect(screen.getByText("City flat")).toBeInTheDocument()

    await user.clear(search)
    await user.type(search, "lakeside nowhere")
    await waitFor(() => expect(screen.queryAllByTestId("location-card")).toHaveLength(0))
  })

  it("opens the create dialog from the header CTA", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, []),
      ...areaHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, [])
    )
    renderList()
    const user = userEvent.setup()
    // Wait for the page's data fetch to settle before clicking — Radix
    // Dialog can swallow the open signal if the click lands during
    // React's first commit.
    await screen.findByTestId("locations-empty")
    await user.click(screen.getByTestId("locations-add-button"))
    expect(await screen.findByTestId("location-form-dialog")).toBeInTheDocument()
  })

  it("auto-opens the create dialog when mounted at /locations/new", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, []),
      ...areaHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, [])
    )
    setAccessToken("good-token")
    renderWithProviders({
      withAuth: true,
      initialPath: `/g/${SLUG}/locations/new`,
      routes: (
        <>
          <Route
            path="/g/:groupSlug/locations"
            element={
              <ConfirmProvider>
                <GroupProvider>
                  <LocationsListPage />
                </GroupProvider>
              </ConfirmProvider>
            }
          />
          <Route
            path="/g/:groupSlug/locations/new"
            element={
              <ConfirmProvider>
                <GroupProvider>
                  <LocationsListPage initialMode="create" />
                </GroupProvider>
              </ConfirmProvider>
            }
          />
        </>
      ),
    })
    expect(await screen.findByTestId("location-form-dialog")).toBeInTheDocument()
  })

  it("opens the AreaFormDialog from the LocationCard dropdown's Add area item", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...areaHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, [])
    )
    renderList()
    const card = await screen.findByTestId("location-card")
    const user = userEvent.setup()
    await user.click(within(card).getByTestId("location-card-menu"))
    await user.click(await screen.findByTestId("location-card-add-area"))
    expect(await screen.findByTestId("area-form-dialog")).toBeInTheDocument()
  })

  // #1654 regression: the trigger Button has to ship with three
  // contract classes that jsdom can't verify by clicking (no real
  // CSS hit testing): `cursor-pointer` (Tailwind v4 preflight
  // strips `cursor: pointer` from native <button>), and its
  // parent wrapper needs `relative z-10` so the actions cluster
  // sits above the absolute `location-card-link` overlay in CSS
  // painting order. Without these, real browsers (and Playwright)
  // route the click to the Link and navigate away. The Playwright
  // spec in `e2e/tests/locations-crud.spec.ts` is authoritative;
  // this guards the class contract so refactors don't silently
  // re-introduce the bug between e2e runs.
  it("ships the className contract that keeps the more-actions trigger clickable (#1654)", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...areaHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, [])
    )
    renderList()
    const card = await screen.findByTestId("location-card")
    const trigger = within(card).getByTestId("location-card-menu")
    expect(trigger.className).toMatch(/(?:^|\s)cursor-pointer(?:\s|$)/)
    expect(trigger.className).toMatch(/(?:^|\s)pointer-events-auto(?:\s|$)/)
    // Wrapper must be positioned + elevated so the trigger paints
    // above the overlay Link.
    const wrapper = trigger.parentElement
    expect(wrapper).not.toBeNull()
    expect(wrapper!.className).toMatch(/(?:^|\s)relative(?:\s|$)/)
    expect(wrapper!.className).toMatch(/(?:^|\s)z-10(?:\s|$)/)
  })

  it("states the server's item count in the delete dialog, not the capped page sample (#2140)", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...areaHandlers.list(SLUG, [areaResource("a1", { name: "Kitchen", location_id: "loc1" })]),
      // The page-level sample is one capped page of active rows and sees
      // nothing; the server's count for the location reports 7, all of them
      // active. The dialog must quote 7 — telling someone they are about
      // to delete 0 items when it is 7 is the bug.
      http.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const url = new URL(request.url)
        if (url.searchParams.get("location_id") === "loc1") {
          return HttpResponse.json({ data: [], meta: { commodities: 7 } })
        }
        return HttpResponse.json({ data: [] })
      })
    )
    renderList()
    const card = await screen.findByTestId("location-card")
    await user.click(within(card).getByTestId("location-card-menu"))
    await user.click(await screen.findByTestId("location-card-delete"))
    const dialog = await screen.findByTestId("delete-with-items-dialog")
    expect(
      within(dialog).getByText("This location still holds 7 items. Choose what happens to them.")
    ).toBeInTheDocument()
  })

  it("says how many of the location's items are inactive, which the stat chips leave out (#3356)", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Home" })]),
      ...areaHandlers.list(SLUG, [areaResource("a1", { name: "Kitchen", location_id: "loc1" })]),
      http.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const url = new URL(request.url)
        if (url.searchParams.get("location_id") === "loc1") {
          const includeInactive = url.searchParams.get("include_inactive") === "true"
          return HttpResponse.json({ data: [], meta: { commodities: includeInactive ? 23 : 18 } })
        }
        return HttpResponse.json({ data: [] })
      })
    )
    renderList()
    const card = await screen.findByTestId("location-card")
    await user.click(within(card).getByTestId("location-card-menu"))
    await user.click(await screen.findByTestId("location-card-delete"))
    const dialog = await screen.findByTestId("delete-with-items-dialog")
    expect(
      within(dialog).getByText(
        "This location still holds 23 items, 5 of them inactive. Choose what happens to them."
      )
    ).toBeInTheDocument()
  })

  it("confirms the delete of a location whose areas hold no items without the choice dialog (#3356)", async () => {
    const user = userEvent.setup()
    const deletes: string[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Cottage" })]),
      ...areaHandlers.list(SLUG, [areaResource("a1", { name: "Loft", location_id: "loc1" })]),
      ...commodityHandlers.list(SLUG, []),
      http.delete(apiUrl(`/g/${SLUG}/locations/loc1`), ({ request }) => {
        deletes.push(new URL(request.url).search)
        return new HttpResponse(null, { status: 204 })
      })
    )
    renderList()
    const card = await screen.findByTestId("location-card")
    await user.click(within(card).getByTestId("location-card-menu"))
    await user.click(await screen.findByTestId("location-card-delete"))
    const confirmDialog = await screen.findByTestId("confirm-dialog")
    expect(screen.queryByTestId("delete-with-items-dialog")).not.toBeInTheDocument()
    expect(
      within(confirmDialog).getByText("Its 1 area is deleted too. This cannot be undone.")
    ).toBeInTheDocument()
    await user.click(within(confirmDialog).getByTestId("confirm-accept"))
    await waitFor(() => expect(deletes).toEqual(["?strategy=unlink"]))
  })

  it("has no axe violations once data has loaded", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...areaHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, [])
    )
    const { container } = renderList()
    await waitFor(() => expect(screen.getAllByTestId("location-card")).toHaveLength(1))
    expect(await axe(container)).toHaveNoViolations()
  })
})

describe("<LocationsListPage /> by role (#2886)", () => {
  // The server takes location and area writes from admins and owners only.
  function seedOne() {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...areaHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, [])
    )
  }

  it.each(["viewer", "user"] as const)(
    "offers a %s no add location, add area or delete",
    async (role) => {
      server.use(...memberHandlers.asRole("g1", role))
      seedOne()
      renderList()
      const card = await screen.findByTestId("location-card")
      expect(within(card).getByText("Main House")).toBeVisible()
      expect(screen.queryByTestId("locations-add-button")).not.toBeInTheDocument()
      expect(within(card).queryByTestId("location-card-menu")).not.toBeInTheDocument()
    }
  )

  it("offers a viewer no create button on the empty page", async () => {
    server.use(
      ...memberHandlers.asRole("g1", "viewer"),
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.list(SLUG, []),
      ...areaHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, [])
    )
    renderList()
    expect(await screen.findByTestId("locations-empty")).toBeInTheDocument()
    expect(screen.queryByTestId("locations-empty-cta")).not.toBeInTheDocument()
  })

  it("opens no create dialog for a user who follows a /locations/new link", async () => {
    server.use(...memberHandlers.asRole("g1", "user"))
    seedOne()
    setAccessToken("good-token")
    renderWithProviders({
      withAuth: true,
      initialPath: `/g/${SLUG}/locations/new`,
      routes: (
        <Route
          path="/g/:groupSlug/locations/new"
          element={
            <ConfirmProvider>
              <GroupProvider>
                <WhenRoleKnown>
                  <LocationsListPage initialMode="create" />
                </WhenRoleKnown>
              </GroupProvider>
            </ConfirmProvider>
          }
        />
      ),
    })
    expect(await screen.findByTestId("location-card")).toBeInTheDocument()
    expect(screen.queryByTestId("location-form-dialog")).not.toBeInTheDocument()
  })
})
