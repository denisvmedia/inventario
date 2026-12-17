import { screen, waitFor } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { axe } from "jest-axe"
import { delay, http, HttpResponse } from "msw"
import { Route } from "react-router-dom"
import { beforeAll, beforeEach, describe, expect, it } from "vitest"

import { GroupProvider } from "@/features/group/GroupContext"
import { ConfirmProvider } from "@/hooks/useConfirm"
import { initI18n } from "@/i18n"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import { ExportsListPage } from "@/pages/exports/ExportsListPage"
import { apiUrl, exportHandlers, groupHandlers, memberHandlers } from "@/test/handlers"
import { WhenRoleKnown } from "@/test/role-known"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"

const SLUG = "household"

beforeAll(async () => {
  await initI18n({ lng: "en" })
})

beforeEach(() => {
  server.use(...memberHandlers.asRole("g1", "owner"))
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
  setAccessToken("good-token")
})

function renderPage(initialPath = `/g/${SLUG}/exports`) {
  return renderWithProviders({
    withAuth: true,
    initialPath,
    routes: (
      <Route
        path="/g/:groupSlug/exports"
        element={
          <ConfirmProvider>
            <GroupProvider>
              <main>
                <WhenRoleKnown>
                  <ExportsListPage />
                </WhenRoleKnown>
              </main>
            </GroupProvider>
          </ConfirmProvider>
        }
      />
    ),
  })
}

function seed(items = [exportHandlers.exportFixture()]) {
  server.use(
    ...groupHandlers.list([{ id: "g1", slug: SLUG, name: "Household" }]),
    ...exportHandlers.list(SLUG, items)
  )
}

describe("<ExportsListPage />", () => {
  it("renders the empty state when there are no exports", async () => {
    seed([])
    renderPage()
    // The top bar and the browser tab name the page.
    await waitFor(() => expect(document.title).toBe("Backup & Restore · Inventario"))
    expect(await screen.findByTestId("exports-list-empty")).toHaveTextContent("New export")
    expect(screen.getByTestId("exports-create-button")).toBeVisible()
    expect(screen.queryByTestId("exports-section-count")).toBeNull()
  })

  it.each(["viewer", "user"] as const)(
    "gives a %s a way back without offering writes",
    async (role) => {
      seed([])
      server.use(...memberHandlers.asRole("g1", role))
      renderPage()
      expect(await screen.findByTestId("exports-list-empty")).toHaveTextContent("owner")
      expect(screen.getByRole("link")).toHaveAttribute("href", `/g/${SLUG}/commodities`)
      expect(screen.queryByTestId("exports-create-button")).toBeNull()
      expect(screen.queryByTestId("exports-import-button")).toBeNull()
    }
  )

  it("leaves the subtitle out until the group has loaded", async () => {
    // The groups request never answers, so the page renders without a
    // group. It must not read "Backups of “”".
    server.use(
      http.get(apiUrl("/groups"), () => delay("infinite")),
      ...exportHandlers.list(SLUG, [])
    )
    renderWithProviders({
      withAuth: true,
      initialPath: `/g/${SLUG}/exports`,
      routes: (
        <Route
          path="/g/:groupSlug/exports"
          element={
            <ConfirmProvider>
              <GroupProvider>
                <ExportsListPage />
              </GroupProvider>
            </ConfirmProvider>
          }
        />
      ),
    })
    expect(await screen.findByTestId("exports-page-title")).toBeVisible()
    expect(screen.queryByText(/^Backups of/)).not.toBeInTheDocument()
  })

  it("renders one row per export with status badge and counts", async () => {
    seed([
      exportHandlers.exportFixture({ id: "e1", description: "Weekly snapshot" }),
      exportHandlers.exportFixture({ id: "e2", status: "in_progress" }),
    ])
    renderPage()
    expect(await screen.findByTestId("export-row-e1")).toBeVisible()
    expect(screen.getByTestId("export-row-e1")).toHaveTextContent("Weekly snapshot")
    // The page names the group its backups belong to, and each row its scope.
    expect(screen.getByText(/^Backups of “Household”\./)).toBeVisible()
    expect(screen.getByTestId("export-row-e1")).toHaveTextContent("Full group backup")
    // Live indicator surfaces when any export is non-terminal.
    expect(screen.getByTestId("exports-live-indicator")).toBeVisible()
    expect(screen.getByTestId("status-completed")).toBeVisible()
    expect(screen.getByTestId("status-in_progress")).toBeVisible()
  })

  it("respects the show-deleted toggle by passing include_deleted=true", async () => {
    let captured: URL | null = null
    server.use(
      ...groupHandlers.list([{ id: "g1", slug: SLUG, name: "Household" }]),
      http.get(`${window.location.origin}/api/v1/g/${SLUG}/exports`, ({ request }) => {
        captured = new URL(request.url)
        return HttpResponse.json({ data: [], meta: { exports: 0 } })
      })
    )
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("exports-list-empty")
    await user.click(screen.getByTestId("exports-show-deleted"))
    await waitFor(() => expect(captured!.searchParams.get("include_deleted")).toBe("true"))
  })

  it("is axe-clean once data has loaded", async () => {
    seed([exportHandlers.exportFixture({ id: "e1" })])
    const { baseElement } = renderPage()
    await screen.findByTestId("export-row-e1")
    const results = await axe(baseElement)
    expect(results).toHaveNoViolations()
  })
})
