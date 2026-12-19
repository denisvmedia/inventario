import { screen, waitFor } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { http, HttpResponse } from "msw"
import { Route } from "react-router-dom"
import { beforeAll, beforeEach, describe, expect, it } from "vitest"

import { GroupProvider } from "@/features/group/GroupContext"
import { ConfirmProvider } from "@/hooks/useConfirm"
import { initI18n } from "@/i18n"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests, setCurrentGroupSlug } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import { MaintenanceListPage } from "@/pages/maintenance/MaintenanceListPage"
import { apiUrl, groupHandlers, maintenanceHandlers, memberHandlers } from "@/test/handlers"
import { coverPayload, expectRowInEveryView } from "@/test/itemViews"
import { renderWithProviders } from "@/test/render"
import { WhenRoleKnown } from "@/test/role-known"
import { server } from "@/test/server"
import type { Schema } from "@/types"

const SLUG = "household"
const groupFixture: Schema<"models.LocationGroup">[] = [
  { id: "g1", slug: SLUG, name: "Household", group_currency: "USD" },
]

beforeAll(async () => {
  await initI18n({ lng: "en" })
})

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
  setAccessToken("good-token")
  setCurrentGroupSlug(SLUG)
  server.use(...memberHandlers.asRole("g1", "owner"))
})

function renderPage(initialPath = `/g/${SLUG}/maintenance`) {
  return renderWithProviders({
    initialPath,
    withAuth: true,
    routes: (
      <Route
        path="/g/:groupSlug/maintenance"
        element={
          <ConfirmProvider>
            <GroupProvider>
              <main>
                <WhenRoleKnown>
                  <MaintenanceListPage />
                </WhenRoleKnown>
              </main>
            </GroupProvider>
          </ConfirmProvider>
        }
      />
    ),
  })
}

describe("<MaintenanceListPage />", () => {
  it("renders the empty state when there are no schedules", async () => {
    server.use(...groupHandlers.list(groupFixture), ...maintenanceHandlers.listGroup(SLUG, []))
    renderPage()
    // The top bar and the browser tab name the page.
    await waitFor(() => expect(document.title).toBe("Maintenance · Inventario"))
    expect(await screen.findByTestId("maintenance-empty")).toBeInTheDocument()
    expect(screen.getByTestId("maintenance-empty")).toHaveTextContent("choose Maintenance")
    expect(screen.getByRole("link", { name: "Open items" })).toHaveAttribute(
      "href",
      `/g/${SLUG}/commodities`
    )
    expect(screen.queryByTestId("maintenance-table")).toBeNull()
  })

  it("renders one row per schedule + commodity link", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...maintenanceHandlers.listGroup(SLUG, [
        {
          id: "ms-1",
          commodity_id: "c1",
          title: "Replace water filter",
          interval_days: 180,
          next_due_at: "2027-01-01",
          enabled: true,
          commodity: { id: "c1", name: "Fridge" },
        },
      ])
    )
    renderPage()
    const row = await screen.findByTestId("maintenance-row-ms-1")
    expect(row).toBeInTheDocument()
    // Commodity name surfaces as a link to the per-commodity detail
    // with the maintenance tab pre-selected.
    const link = row.querySelector("a")
    expect(link).toBeTruthy()
    expect(link?.getAttribute("href")).toContain("/commodities/c1")
    expect(link?.getAttribute("href")).toContain("tab=maintenance")
  })

  it("shows each schedule with its photo, cadence, dates and badge in every layout", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...maintenanceHandlers.listGroup(SLUG, [
        {
          id: "ms-1",
          commodity_id: "c1",
          title: "Replace water filter",
          interval_days: 180,
          next_due_at: "2020-01-01",
          last_done_at: "2019-07-05",
          enabled: true,
          commodity: { id: "c1", name: "Fridge", type: "white_goods", cover: coverPayload("c1") },
        },
      ])
    )
    const user = userEvent.setup()
    renderPage()
    await expectRowInEveryView(user, {
      prefix: "maintenance",
      rowTestId: "maintenance-row-ms-1",
      coverId: "c1",
      texts: ["Fridge", "Replace water filter", "Every 180 days", "Overdue"],
      storageKey: "maintenance:viewMode",
    })
  })

  it("explains who can add schedules to a viewer", async () => {
    server.use(
      ...memberHandlers.asRole("g1", "viewer"),
      ...groupHandlers.list(groupFixture),
      ...maintenanceHandlers.listGroup(SLUG, [])
    )
    renderPage()
    expect(await screen.findByTestId("maintenance-empty")).toHaveTextContent("Members who can edit")
    expect(screen.getByRole("link", { name: "Open items" })).toBeVisible()
  })

  it("keeps later pages of paused schedules reachable even when nothing is due", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      http.get(apiUrl(`/g/${SLUG}/maintenance`), ({ request }) => {
        const page = new URL(request.url).searchParams.get("page")
        return HttpResponse.json({
          data: [
            {
              id: `ms-${page}`,
              commodity_id: "c1",
              title: "Replace filter",
              interval_days: 90,
              enabled: false,
            },
          ],
          meta: { total: 101 },
        })
      })
    )
    const user = userEvent.setup()
    renderPage()
    await user.click(await screen.findByTestId("maintenance-pagination-page-2"))
    expect(await screen.findByTestId("maintenance-row-ms-2")).toHaveTextContent("Paused")
    expect(screen.queryByTestId("maintenance-empty")).not.toBeInTheDocument()
  })

  it("flags overdue schedules with the Overdue badge", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...maintenanceHandlers.listGroup(SLUG, [
        {
          id: "ms-2",
          commodity_id: "c2",
          title: "Descale espresso",
          interval_days: 60,
          // 2000-01-01 — guaranteed in the past.
          next_due_at: "2000-01-01",
          enabled: true,
          commodity: { id: "c2", name: "Espresso machine" },
        },
      ])
    )
    renderPage()
    const row = await screen.findByTestId("maintenance-row-ms-2")
    expect(row).toBeInTheDocument()
    // The overdue badge text comes from maintenance:row.overdue.
    expect(row.textContent ?? "").toMatch(/Overdue/i)
  })
})
