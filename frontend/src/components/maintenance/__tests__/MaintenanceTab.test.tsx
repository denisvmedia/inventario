import { screen } from "@testing-library/react"
import { http, HttpResponse } from "msw"
import { Route } from "react-router-dom"
import { beforeAll, beforeEach, describe, expect, it } from "vitest"

import { MaintenanceTab } from "@/components/maintenance/MaintenanceTab"
import { GroupProvider } from "@/features/group/GroupContext"
import { ConfirmProvider } from "@/hooks/useConfirm"
import { initI18n } from "@/i18n"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests, setCurrentGroupSlug } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import { apiUrl, groupHandlers, maintenanceHandlers } from "@/test/handlers"
import { renderWithProviders } from "@/test/render"
import { WhenGroupLoaded } from "@/test/group-loaded"
import { server } from "@/test/server"
import type { Schema } from "@/types"

const SLUG = "household"
const COMMODITY_ID = "commodity-1"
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
})

function renderTab({
  commodityCount,
  canEdit = true,
  canStart = true,
}: { commodityCount?: number; canEdit?: boolean; canStart?: boolean } = {}) {
  return renderWithProviders({
    initialPath: `/g/${SLUG}/commodities/${COMMODITY_ID}`,
    routes: (
      <Route
        path="/g/:groupSlug/commodities/:id"
        element={
          <ConfirmProvider>
            <GroupProvider>
              <main>
                <WhenGroupLoaded>
                  <MaintenanceTab
                    commodityId={COMMODITY_ID}
                    commodityCount={commodityCount}
                    canEdit={canEdit}
                    canStart={canStart}
                  />
                </WhenGroupLoaded>
              </main>
            </GroupProvider>
          </ConfirmProvider>
        }
      />
    ),
  })
}

describe("<MaintenanceTab />", () => {
  it("renders the empty state when no schedules exist", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...maintenanceHandlers.listForCommodity(SLUG, COMMODITY_ID, [])
    )
    renderTab()
    expect(await screen.findByTestId("maintenance-add")).toBeInTheDocument()
    expect(await screen.findByText(/No maintenance schedules yet/i)).toBeInTheDocument()
  })

  it.each([
    { canEdit: false, canStart: true, explanation: "A member who can edit" },
    { canEdit: true, canStart: false, explanation: "hidden Maintenance" },
  ])(
    "explains why schedules cannot be started for $explanation",
    async ({ canEdit, canStart, explanation }) => {
      server.use(
        ...groupHandlers.list(groupFixture),
        ...maintenanceHandlers.listForCommodity(SLUG, COMMODITY_ID, [])
      )
      renderTab({ canEdit, canStart })
      expect(await screen.findByTestId("maintenance-tab-empty")).toHaveTextContent(explanation)
      expect(screen.queryByTestId("maintenance-add")).not.toBeInTheDocument()
    }
  )

  it("offers retry instead of a first schedule when loading fails", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      http.get(
        apiUrl(`/g/${SLUG}/commodities/${COMMODITY_ID}/maintenance`),
        () => new HttpResponse(null, { status: 500 })
      )
    )
    renderTab()
    expect(await screen.findByTestId("maintenance-tab-error")).toBeVisible()
    expect(screen.queryByTestId("maintenance-tab-empty")).not.toBeInTheDocument()
    expect(screen.queryByTestId("maintenance-add")).not.toBeInTheDocument()
  })

  it("renders a row with the per-schedule Mark Done CTA", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...maintenanceHandlers.listForCommodity(SLUG, COMMODITY_ID, [
        {
          id: "ms-1",
          commodity_id: COMMODITY_ID,
          title: "Descale espresso machine",
          interval_days: 60,
          next_due_at: "2027-01-01",
          enabled: true,
        },
      ])
    )
    renderTab()
    expect(await screen.findByTestId("maintenance-list")).toBeInTheDocument()
    expect(screen.getByTestId("schedule-ms-1-done")).toBeInTheDocument()
    expect(screen.getByTestId("schedule-ms-1-next-due")).toBeInTheDocument()
    // Delete is the red ghost trigger of a row, labeled like its neighbors (#2914).
    const deleteTrigger = screen.getByTestId("schedule-ms-1-delete")
    expect(deleteTrigger).toHaveAttribute("data-variant", "ghost")
    expect(deleteTrigger).toHaveTextContent("Delete")
    expect(deleteTrigger).toHaveClass(
      "text-destructive",
      "hover:bg-destructive/10",
      "hover:text-destructive"
    )
  })

  it("renders the bundle hint instead of the form for count > 1 rows", async () => {
    server.use(...groupHandlers.list(groupFixture))
    renderTab({ commodityCount: 5 })
    expect(
      await screen.findByText(/can't be set on a bundle/i, { selector: "*" })
    ).toBeInTheDocument()
    expect(screen.queryByTestId("maintenance-add")).toBeNull()
  })
})

// #3038: the server refuses maintenance writes to a viewer, so the tab shows
// the schedules with no action on them; a paused one still says so.
describe("<MaintenanceTab /> for a role that cannot change the item", () => {
  it("shows the schedule and its state with nothing that changes it", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...maintenanceHandlers.listForCommodity(SLUG, COMMODITY_ID, [
        {
          id: "ms-1",
          commodity_id: COMMODITY_ID,
          title: "Descale espresso machine",
          interval_days: 60,
          next_due_at: "2027-01-01",
          enabled: false,
        },
      ])
    )
    renderTab({ canEdit: false })
    expect(await screen.findByTestId("maintenance-list")).toHaveTextContent(
      "Descale espresso machine"
    )
    expect(screen.getByText("Paused")).toBeInTheDocument()
    expect(screen.getByTestId("schedule-ms-1-next-due")).toBeInTheDocument()
    expect(screen.queryByTestId("maintenance-add")).not.toBeInTheDocument()
    expect(screen.queryByRole("switch", { name: "Enabled" })).not.toBeInTheDocument()
    expect(screen.queryByTestId("schedule-ms-1-done")).not.toBeInTheDocument()
    expect(screen.queryByRole("button", { name: "Edit" })).not.toBeInTheDocument()
    expect(screen.queryByTestId("schedule-ms-1-delete")).not.toBeInTheDocument()
  })
})
