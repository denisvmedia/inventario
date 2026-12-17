import { beforeEach, describe, expect, it } from "vitest"
import { Route } from "react-router-dom"
import { screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { http, HttpResponse } from "msw"
import type { QueryClient } from "@tanstack/react-query"

import { LocationDetailPage } from "@/pages/locations/LocationDetailPage"
import { GroupProvider } from "@/features/group/GroupContext"
import { ConfirmProvider } from "@/hooks/useConfirm"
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
  tagHandlers,
} from "@/test/handlers"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import { createQueryClient } from "@/lib/query-client"
import { toastSpies } from "@/test/global-mocks"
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

interface CommodityAttrs {
  name: string
  area_id: string
  status?: string
  type?: string
  warranty_expires_at?: string
}

function commodityResource(id: string, attrs: CommodityAttrs) {
  return { id, type: "commodities", attributes: { ...attrs, id } }
}

function renderDetail(
  initialPath: string,
  props: { initialMode?: "edit" } = {},
  queryClient?: QueryClient
) {
  setAccessToken("good-token")
  return renderWithProviders({
    withAuth: true,
    initialPath,
    queryClient,
    routes: (
      <Route
        path="/g/:groupSlug/locations/:id"
        element={
          <ConfirmProvider>
            <GroupProvider>
              <WhenRoleKnown>
                <LocationDetailPage {...props} />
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
  server.use(...memberHandlers.asRole("g1", "owner"))
})

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
})

describe("<LocationDetailPage />", () => {
  it("renders the breadcrumb + metadata + area tile grid with per-area item counts", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.detail(
        SLUG,
        "loc1",
        locationResource("loc1", {
          name: "Main House",
          address: "12 Elm St",
        })
      ),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...areaHandlers.list(SLUG, [
        areaResource("a1", { name: "Kitchen", location_id: "loc1" }),
        areaResource("a2", { name: "Workshop", location_id: "loc1" }),
        areaResource("a3", { name: "Other-Group", location_id: "loc-other" }),
      ]),
      ...commodityHandlers.list(SLUG, [
        commodityResource("c1", { name: "Espresso", area_id: "a1", status: "in_use" }),
        commodityResource("c2", { name: "Toaster", area_id: "a1", status: "in_use" }),
        commodityResource("c3", { name: "Drill", area_id: "a2", status: "in_use" }),
      ])
    )
    renderDetail(`/g/${SLUG}/locations/loc1`)
    await waitFor(() =>
      expect(screen.getByRole("heading", { name: "Main House" })).toBeInTheDocument()
    )
    expect(screen.getByText("12 Elm St")).toBeInTheDocument()
    // Breadcrumb shows Locations / Main House.
    const crumbs = screen.getByTestId("location-detail-breadcrumb")
    expect(within(crumbs).getByTestId("breadcrumb-locations")).toHaveAttribute(
      "href",
      `/g/${SLUG}/locations`
    )
    expect(within(crumbs).getByTestId("breadcrumb-current")).toHaveTextContent("Main House")
    // Only the two areas whose location_id === loc1 are surfaced.
    const tiles = await screen.findAllByTestId("location-detail-area")
    expect(tiles).toHaveLength(2)
    const kitchen = tiles.find((t) => within(t).queryByText("Kitchen"))!
    expect(within(kitchen).getByText("2 items")).toBeInTheDocument()
    const workshop = tiles.find((t) => within(t).queryByText("Workshop"))!
    expect(within(workshop).getByText("1 item")).toBeInTheDocument()
    // Delete is the red outline trigger of a detail surface (#2914).
    const deleteTrigger = screen.getByTestId("location-detail-delete")
    expect(deleteTrigger).toHaveAttribute("data-variant", "outline")
    expect(deleteTrigger).toHaveClass(
      "text-destructive",
      "hover:bg-destructive/10",
      "hover:text-destructive"
    )
  })

  it("surfaces the warranty-expiring pill when an area carries expiring items", async () => {
    const soon = new Date()
    soon.setDate(soon.getDate() + 30)
    const expiresAt = soon.toISOString().slice(0, 10)
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...areaHandlers.list(SLUG, [areaResource("a1", { name: "Kitchen", location_id: "loc1" })]),
      ...commodityHandlers.list(SLUG, [
        commodityResource("c1", {
          name: "Espresso",
          area_id: "a1",
          status: "in_use",
          warranty_expires_at: expiresAt,
        }),
        commodityResource("c2", { name: "Toaster", area_id: "a1", status: "in_use" }),
      ])
    )
    renderDetail(`/g/${SLUG}/locations/loc1`)
    const tile = await screen.findByTestId("location-detail-area")
    expect(within(tile).getByTestId("location-detail-area-expiring")).toHaveTextContent(
      "1 warranty expiring"
    )
  })

  it("renders the location's emoji icon + description and the area tile's emoji avatar when set", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.detail(
        SLUG,
        "loc1",
        locationResource("loc1", {
          name: "Main House",
          address: "12 Elm St",
          icon: "🏡",
          description: "Primary residence",
        })
      ),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...areaHandlers.list(SLUG, [
        areaResource("a1", { name: "Kitchen", location_id: "loc1", icon: "🍳" }),
      ]),
      ...commodityHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/locations/loc1`)
    await waitFor(() =>
      expect(screen.getByRole("heading", { name: /Main House/ })).toBeInTheDocument()
    )
    expect(screen.getByTestId("location-detail-icon")).toHaveTextContent("🏡")
    expect(screen.getByTestId("location-detail-description")).toHaveTextContent("Primary residence")
    const tile = await screen.findByTestId("location-detail-area")
    expect(within(tile).getByTestId("location-detail-area-icon")).toHaveTextContent("🍳")
  })

  it("auto-opens the edit dialog when initialMode='edit'", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Garage" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Garage" })]),
      ...areaHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/locations/loc1`, { initialMode: "edit" })
    expect(await screen.findByTestId("location-form-dialog")).toBeInTheDocument()
  })

  it("renders the empty-areas card when the location has no areas", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.detail(SLUG, "loc2", locationResource("loc2", { name: "Cottage" })),
      ...locationHandlers.list(SLUG, [locationResource("loc2", { name: "Cottage" })]),
      ...areaHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/locations/loc2`)
    await waitFor(() =>
      expect(screen.getByRole("heading", { name: "Cottage" })).toBeInTheDocument()
    )
    expect(screen.getByTestId("location-detail-areas-empty")).toBeInTheDocument()
  })

  function serveEmptyLocation(deleteResponse: () => Response) {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.detail(SLUG, "loc2", locationResource("loc2", { name: "Cottage" })),
      ...locationHandlers.list(SLUG, [locationResource("loc2", { name: "Cottage" })]),
      ...areaHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, []),
      ...fileHandlers.list(SLUG, []),
      // The file sheet loads the file tag catalog. Without it the request
      // fails as a network error, whose toast would race the one asserted.
      ...tagHandlers.list(SLUG, []),
      http.delete(apiUrl(`/g/${SLUG}/locations/loc2`), deleteResponse)
    )
  }

  async function deleteCottage(user: ReturnType<typeof userEvent.setup>) {
    await user.click(await screen.findByTestId("location-detail-delete"))
    await waitFor(() => expect(document.body).toHaveAttribute("data-scroll-locked"))
    const buttons = screen.getAllByRole("button", { name: /^Delete$/i })
    await user.click(buttons[buttons.length - 1])
  }

  it("shows the server's reason when the delete is refused", async () => {
    const user = userEvent.setup()
    serveEmptyLocation(() =>
      HttpResponse.json(
        { errors: [{ status: "Conflict", detail: "the location is in use by a saved view" }] },
        { status: 409 }
      )
    )
    renderDetail(`/g/${SLUG}/locations/loc2`)
    await deleteCottage(user)
    await waitFor(() =>
      expect(toastSpies.error).toHaveBeenCalledWith("the location is in use by a saved view")
    )
    expect(toastSpies.error).toHaveBeenCalledTimes(1)
  })

  it("shows one toast when the delete fails on the server", async () => {
    const user = userEvent.setup()
    serveEmptyLocation(() =>
      HttpResponse.json({ errors: [{ status: "Internal Server Error" }] }, { status: 500 })
    )
    // The app's client, so the global 5xx toast runs as it does in the app.
    renderDetail(`/g/${SLUG}/locations/loc2`, {}, createQueryClient())
    await deleteCottage(user)
    await waitFor(() =>
      expect(toastSpies.error).toHaveBeenCalledWith("Server error. Please try again later.")
    )
    expect(toastSpies.error).toHaveBeenCalledTimes(1)
  })

  it("opens the upload dialog with the location name in the title from the EntityFilesPanel Attach button (#1448)", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Garage" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Garage" })]),
      ...areaHandlers.list(SLUG, []),
      ...fileHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/locations/loc1`)
    await user.click(await screen.findByTestId("entity-files-panel-add"))
    const attach = await screen.findByTestId("entity-files-panel-attach")
    await user.click(attach)
    expect(
      await screen.findByRole("heading", { name: /attach files to garage/i })
    ).toBeInTheDocument()
  })

  it("surfaces the BE detail when the edit PUT 422s and keeps the alert across the onSettled refetch (#1662)", async () => {
    const user = userEvent.setup()
    let putCount = 0
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...areaHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, []),
      // BE returns a JSON:API 422 with a real `detail`; the dialog
      // must surface that string and keep it visible after the
      // post-mutation refetch lands (the previous race wiped it via
      // the dialog's reset-on-`location`-prop-change effect).
      http.put(apiUrl(`/g/${SLUG}/locations/loc1`), () => {
        putCount += 1
        return HttpResponse.json(
          { errors: [{ status: "422", detail: "Name already taken" }] },
          { status: 422 }
        )
      })
    )
    renderDetail(`/g/${SLUG}/locations/loc1`, { initialMode: "edit" })
    await screen.findByTestId("location-form-dialog")
    // The dialog mounts with empty form defaults; `name` is required
    // by the zod schema, so clicking submit before the location
    // query lands would be stopped by RHF validation and never issue
    // the PUT (Copilot review on #1666). Wait for the prefill to
    // land before driving the submit.
    const nameInput = await screen.findByTestId("location-name-input")
    await waitFor(() => expect(nameInput).toHaveValue("Main House"))
    const submit = screen.getByTestId("location-form-submit")
    await user.click(submit)
    const alert = await screen.findByTestId("location-form-server-error")
    expect(alert).toHaveTextContent("Name already taken")
    // First-submit must already toast/inline-render. Second submit
    // must also surface — the alert sticks across re-renders.
    await user.click(submit)
    await waitFor(() => expect(putCount).toBe(2))
    expect(screen.getByTestId("location-form-server-error")).toHaveTextContent("Name already taken")
  })

  it("sends `data.id` on the edit PUT envelope so the BE id-match check passes (#1662)", async () => {
    const user = userEvent.setup()
    let observedDataId: unknown = undefined
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...areaHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, []),
      http.put(apiUrl(`/g/${SLUG}/locations/loc1`), async ({ request }) => {
        const body = (await request.json()) as { data?: { id?: string } }
        observedDataId = body.data?.id
        return HttpResponse.json({
          data: locationResource("loc1", { name: "Renamed" }),
        })
      })
    )
    renderDetail(`/g/${SLUG}/locations/loc1`, { initialMode: "edit" })
    await screen.findByTestId("location-form-dialog")
    const nameInput = await screen.findByTestId("location-name-input")
    // Wait for the prefill so user.clear / user.type aren't racing
    // the location-query-resolves prefill effect (which would
    // otherwise clobber "Renamed" with "Main House" mid-typing).
    await waitFor(() => expect(nameInput).toHaveValue("Main House"))
    await user.clear(nameInput)
    await user.type(nameInput, "Renamed")
    await user.click(screen.getByTestId("location-form-submit"))
    await waitFor(() => expect(observedDataId).toBe("loc1"))
  })

  it("opens the cascade/unlink dialog for an area that looks empty in the page sample but holds inactive items (#2137)", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...areaHandlers.list(SLUG, [areaResource("a1", { name: "Kitchen", location_id: "loc1" })]),
      ...fileHandlers.list(SLUG, []),
      // The page-level sample fetches active items only and would see
      // Kitchen as empty; the delete gate must instead consult the
      // accurate count (area_id + include_inactive=true), which reports
      // one inactive item — so the strategy dialog opens rather than a
      // bare delete the BE would 422. A single param-aware handler serves
      // both calls.
      http.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const url = new URL(request.url)
        const includeInactive = url.searchParams.get("include_inactive") === "true"
        const areaId = url.searchParams.get("area_id")
        if (includeInactive && areaId === "a1") {
          return HttpResponse.json({
            data: [commodityResource("c1", { name: "Old Blender", area_id: "a1", status: "sold" })],
          })
        }
        return HttpResponse.json({ data: [] })
      })
    )
    renderDetail(`/g/${SLUG}/locations/loc1`)
    const tile = await screen.findByTestId("location-detail-area")
    await user.click(within(tile).getByTestId("location-detail-area-menu"))
    await user.click(await screen.findByTestId("location-detail-area-delete"))
    const dialog = await screen.findByTestId("delete-with-items-dialog")
    expect(within(dialog).getByText('Delete area "Kitchen"?')).toBeInTheDocument()
    // The copy reflects the server's count (inactive items included) of 1,
    // not the empty page sample, and says the item is inactive.
    expect(within(dialog).getByText(/still holds 1 inactive item\b/i)).toBeInTheDocument()
  })

  // #3356: the choice dialog is for a location whose areas hold items. One
  // whose areas are all empty gets the plain confirmation, which names the
  // areas the delete removes, and the delete carries the unlink strategy
  // the server needs for a location with areas.
  it("confirms the delete of a location whose areas hold no items without the choice dialog", async () => {
    const user = userEvent.setup()
    const deletes: string[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...areaHandlers.list(SLUG, [
        areaResource("a1", { name: "Kitchen", location_id: "loc1" }),
        areaResource("a2", { name: "Workshop", location_id: "loc1" }),
      ]),
      ...commodityHandlers.list(SLUG, []),
      ...fileHandlers.list(SLUG, []),
      ...tagHandlers.list(SLUG, []),
      http.delete(apiUrl(`/g/${SLUG}/locations/loc1`), ({ request }) => {
        deletes.push(new URL(request.url).search)
        return new HttpResponse(null, { status: 204 })
      })
    )
    renderDetail(`/g/${SLUG}/locations/loc1`)
    await screen.findAllByTestId("location-detail-area")
    await user.click(screen.getByTestId("location-detail-delete"))
    const confirmDialog = await screen.findByTestId("confirm-dialog")
    expect(screen.queryByTestId("delete-with-items-dialog")).not.toBeInTheDocument()
    expect(
      within(confirmDialog).getByText("Its 2 areas are deleted too. This cannot be undone.")
    ).toBeInTheDocument()
    await user.click(within(confirmDialog).getByTestId("confirm-accept"))
    await waitFor(() => expect(deletes).toEqual(["?strategy=unlink"]))
  })

  // #3356: the area tiles count active items only; the delete takes the
  // inactive ones too. The dialog states the server's count and how many of
  // the items are inactive.
  it("states how many of the location's items are inactive when the tiles leave them out", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Home" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Home" })]),
      ...areaHandlers.list(SLUG, [areaResource("a1", { name: "Kitchen", location_id: "loc1" })]),
      ...fileHandlers.list(SLUG, []),
      http.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const url = new URL(request.url)
        const includeInactive = url.searchParams.get("include_inactive") === "true"
        if (url.searchParams.get("location_id") === "loc1") {
          return HttpResponse.json({ data: [], meta: { commodities: includeInactive ? 23 : 18 } })
        }
        // The page sample behind the tiles: active items only.
        return HttpResponse.json({
          data: [
            commodityResource("c1", { name: "Espresso", area_id: "a1", status: "in_use" }),
            commodityResource("c2", { name: "Toaster", area_id: "a1", status: "in_use" }),
          ],
        })
      })
    )
    renderDetail(`/g/${SLUG}/locations/loc1`)
    const tile = await screen.findByTestId("location-detail-area")
    expect(within(tile).getByText("2 items")).toBeInTheDocument()
    await user.click(screen.getByTestId("location-detail-delete"))
    const dialog = await screen.findByTestId("delete-with-items-dialog")
    expect(
      within(dialog).getByText(
        "This location still holds 23 items, 5 of them inactive. Choose what happens to them."
      )
    ).toBeInTheDocument()
  })

  it("shows the drop overlay while files are dragged over the location detail page (#1448)", async () => {
    const { fireEvent } = await import("@testing-library/react")
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Garage" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Garage" })]),
      ...areaHandlers.list(SLUG, []),
      // EntityFilesPanel mounts unconditionally on the location
      // detail page once location.data resolves. Without this stub
      // its background GET /files would hit MSW's onUnhandledFrame:
      // "error" hook (set in src/test/setup.ts) and surface as a
      // post-test warning even if the assertions complete first.
      ...fileHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, [])
    )
    renderDetail(`/g/${SLUG}/locations/loc1`)
    const page = await screen.findByTestId("page-location-detail")
    const init = {
      bubbles: true,
      cancelable: true,
      dataTransfer: { types: ["Files"], files: [], dropEffect: "none" },
    }
    fireEvent.dragEnter(page, init)
    expect(await screen.findByTestId("entity-drop-overlay")).toBeInTheDocument()
    fireEvent.dragLeave(page, init)
    await waitFor(() => expect(screen.queryByTestId("entity-drop-overlay")).not.toBeInTheDocument())
  })
})

describe("<LocationDetailPage /> in a group that hides warranties (#1607)", () => {
  it("leaves out the warranty-expiring pill", async () => {
    const soon = new Date()
    soon.setDate(soon.getDate() + 30)
    server.use(
      ...groupHandlers.list([{ ...groupFixture[0], hidden_sections: ["warranties"] }]),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Main House" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Main House" })]),
      ...areaHandlers.list(SLUG, [areaResource("a1", { name: "Kitchen", location_id: "loc1" })]),
      ...commodityHandlers.list(SLUG, [
        commodityResource("c1", {
          name: "Espresso",
          area_id: "a1",
          status: "in_use",
          warranty_expires_at: soon.toISOString().slice(0, 10),
        }),
      ])
    )
    renderDetail(`/g/${SLUG}/locations/loc1`)
    const tile = await screen.findByTestId("location-detail-area")
    await waitFor(() => expect(within(tile).getByText("1 item")).toBeInTheDocument())
    expect(within(tile).queryByTestId("location-detail-area-expiring")).not.toBeInTheDocument()
  })
})

describe("<LocationDetailPage /> by role (#2886)", () => {
  // The server takes location and area writes from admins and owners, and
  // file writes from users too.
  function seedGarage() {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...locationHandlers.detail(SLUG, "loc1", locationResource("loc1", { name: "Garage" })),
      ...locationHandlers.list(SLUG, [locationResource("loc1", { name: "Garage" })]),
      ...areaHandlers.list(SLUG, [areaResource("a1", { name: "Shelf", location_id: "loc1" })]),
      ...fileHandlers.list(SLUG, []),
      ...commodityHandlers.list(SLUG, [])
    )
  }

  function expectNoLocationWrites(tile: HTMLElement) {
    expect(screen.queryByTestId("location-detail-edit")).not.toBeInTheDocument()
    expect(screen.queryByTestId("location-detail-delete")).not.toBeInTheDocument()
    expect(screen.queryByTestId("location-detail-add-area")).not.toBeInTheDocument()
    expect(within(tile).queryByTestId("location-detail-area-menu")).not.toBeInTheDocument()
  }

  it("offers a viewer no edit, delete, add area or attach", async () => {
    server.use(...memberHandlers.asRole("g1", "viewer"))
    seedGarage()
    renderDetail(`/g/${SLUG}/locations/loc1`)
    const tile = await screen.findByTestId("location-detail-area")
    expectNoLocationWrites(tile)
    expect(await screen.findByText(/no files attached/i)).toBeInTheDocument()
    expect(screen.queryByTestId("entity-files-panel-add")).not.toBeInTheDocument()
    expect(screen.queryByTestId("entity-files-panel-attach")).not.toBeInTheDocument()
  })

  it("offers a user the files but not the location's edit, delete or areas", async () => {
    server.use(...memberHandlers.asRole("g1", "user"))
    seedGarage()
    renderDetail(`/g/${SLUG}/locations/loc1`)
    const tile = await screen.findByTestId("location-detail-area")
    expect(await screen.findByTestId("entity-files-panel-add")).toBeVisible()
    expectNoLocationWrites(tile)
  })

  it("opens no edit dialog for a user who follows an edit link", async () => {
    server.use(...memberHandlers.asRole("g1", "user"))
    seedGarage()
    renderDetail(`/g/${SLUG}/locations/loc1`, { initialMode: "edit" })
    expect(await screen.findByTestId("location-detail-area")).toBeInTheDocument()
    expect(screen.queryByTestId("location-form-dialog")).not.toBeInTheDocument()
  })
})
