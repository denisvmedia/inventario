import { screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { axe } from "jest-axe"
import { http, HttpResponse } from "msw"
import { Outlet, Route } from "react-router-dom"
import { beforeAll, beforeEach, describe, expect, it } from "vitest"

import { GroupProvider } from "@/features/group/GroupContext"
import { initI18n } from "@/i18n"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import { ExportNewPage } from "@/pages/exports/ExportNewPage"
import { exportHandlers, groupHandlers } from "@/test/handlers"
import { apiUrl } from "@/test/handlers"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"

const SLUG = "household"

beforeAll(async () => {
  await initI18n({ lng: "en" })
})

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
  setAccessToken("good-token")
  server.use(...groupHandlers.list([{ id: "g1", slug: SLUG, name: "Household" }]))
})

function renderPage() {
  // Wrap in a parent <Route> that mounts <GroupProvider> once so both
  // /exports/new and the detail page (the wizard's success target) share
  // the same provider — otherwise navigate() to the detail route would
  // unmount and remount the provider, invalidating the URL slug.
  return renderWithProviders({
    initialPath: `/g/${SLUG}/exports/new`,
    routes: (
      <Route
        path="/g/:groupSlug"
        element={
          <GroupProvider>
            <main>
              <Outlet />
            </main>
          </GroupProvider>
        }
      >
        <Route path="exports/new" element={<ExportNewPage />} />
        <Route
          path="exports/:id"
          element={<div data-testid="stub-export-detail">stub-detail</div>}
        />
      </Route>
    ),
  })
}

describe("<ExportNewPage />", () => {
  it("renders step 1 with the scope radios", async () => {
    renderPage()
    expect(await screen.findByTestId("wizard-step-1-content")).toBeVisible()
    expect(screen.getByTestId("wizard-scope-full_database")).toBeVisible()
    expect(screen.getByTestId("wizard-scope-selected_items")).toBeVisible()
  })

  it("names the group and says what a full group backup holds", async () => {
    renderPage()
    await screen.findByTestId("wizard-step-1-content")
    expect(screen.getByText(/^Back up “Household”\./)).toBeVisible()
    expect(screen.getByTestId("wizard-scope-legend")).toHaveTextContent(
      "What to back up from “Household”"
    )
    expect(screen.getByTestId("wizard-scope-full_database")).toHaveTextContent("Full group backup")
    expect(screen.queryByText(/Full database/)).toBeNull()
    expect(screen.queryByTestId("wizard-include-file-data")).toBeNull()
    const contents = screen.getByTestId("wizard-contents")
    expect(contents).toHaveTextContent("drafts of new items")
    expect(screen.getByTestId("wizard-contents-files")).toHaveTextContent(
      "including standalone files"
    )
    expect(screen.getByTestId("wizard-contents-excluded")).toHaveTextContent(
      "Not included: anything in the Trash, item history, saved views and your other groups."
    )
    const link = screen.getByTestId("wizard-contents-link")
    expect(link).toHaveAttribute(
      "href",
      "https://denisvmedia.github.io/inventario/edge/backup-and-restore/#what-a-backup-includes"
    )
    expect(link).toHaveAttribute("target", "_blank")
  })

  it("says a picked location brings its areas and items, without standalone files or drafts", async () => {
    server.use(
      http.get(apiUrl(`/g/${SLUG}/locations`), () =>
        HttpResponse.json({ data: [], meta: { locations: 0 } })
      )
    )
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("wizard-step-1-content")
    await user.click(screen.getByTestId("wizard-scope-selected_items"))
    expect(screen.getByTestId("wizard-contents")).toHaveAttribute("data-scope", "selected_items")
    expect(screen.getByTestId("wizard-contents")).toHaveTextContent(
      "The locations you pick with all their areas and items"
    )
    expect(screen.getByTestId("wizard-contents-files")).toHaveTextContent(
      "attached to the picked locations and to their areas and items. Standalone files and drafts are not included."
    )
  })

  it("confirms the group, the scope and the exclusions before Create export", async () => {
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("wizard-step-1-content")
    await user.click(screen.getByTestId("wizard-next"))
    await screen.findByTestId("wizard-step-2-content")

    expect(screen.getByTestId("wizard-summary-group")).toHaveTextContent("Household")
    expect(screen.getByTestId("wizard-summary-type")).toHaveTextContent("Full group backup")
    expect(screen.getByTestId("wizard-summary-files")).toHaveTextContent(
      "All files, including standalone files"
    )
    expect(screen.getByTestId("wizard-summary-drafts")).toHaveTextContent("Included")
    expect(screen.getByTestId("wizard-summary-excluded")).toHaveTextContent(
      "Trash, item history, saved views, other groups"
    )
    expect(screen.getByTestId("wizard-description-hint")).toHaveTextContent(
      /“Backup · Household · Full group backup · \d{4}-\d{2}-\d{2} \d{2}:\d{2} UTC”/
    )
    expect(screen.getByTestId("wizard-summary-link")).toBeVisible()
  })

  it("walks through both steps, submits, and navigates to the detail page", async () => {
    let captured: unknown = null
    server.use(
      http.post(apiUrl(`/g/${SLUG}/exports`), async ({ request }) => {
        captured = await request.json()
        return HttpResponse.json(
          {
            data: {
              id: "e1",
              type: "exports",
              attributes: {
                type: "full_database",
                status: "completed",
                file_size: 0,
                description: "",
                include_file_data: true,
                created_date: "2026-05-01T10:00:00Z",
                completed_date: "2026-05-01T10:00:30Z",
              },
            },
          },
          { status: 201 }
        )
      }),
      ...exportHandlers.detail(
        SLUG,
        exportHandlers.exportFixture({ id: "e1", status: "completed" })
      )
    )
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("wizard-step-1-content")

    await user.click(screen.getByTestId("wizard-next"))
    expect(await screen.findByTestId("wizard-step-2-content")).toBeVisible()

    await user.click(screen.getByTestId("wizard-submit"))
    // The wizard navigates to the detail page on success — that's the
    // canonical "watch this export" surface (status badge polling,
    // download/restore CTAs, restore history).
    await waitFor(() => expect(screen.getByTestId("stub-export-detail")).toBeVisible())
    expect(captured).toMatchObject({
      data: {
        type: "exports",
        attributes: { type: "full_database", description: "" },
      },
    })
  })

  it("blocks the next button when selected_items is picked but empty", async () => {
    server.use(
      http.get(apiUrl(`/g/${SLUG}/locations`), () =>
        HttpResponse.json({ data: [], meta: { locations: 0 } })
      )
    )
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("wizard-step-1-content")
    await user.click(screen.getByTestId("wizard-scope-selected_items"))
    await user.click(screen.getByTestId("wizard-next"))
    expect(await screen.findByTestId("selected-items-picker-error")).toBeVisible()
  })

  it("keeps the description the user typed", async () => {
    let captured: unknown = null
    server.use(
      http.post(apiUrl(`/g/${SLUG}/exports`), async ({ request }) => {
        captured = await request.json()
        return HttpResponse.json(
          { data: { id: "e2", type: "exports", attributes: { type: "full_database" } } },
          { status: 201 }
        )
      })
    )
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("wizard-step-1-content")
    await user.click(screen.getByTestId("wizard-next"))
    await user.type(await screen.findByTestId("wizard-description"), "Before the move")
    await user.click(screen.getByTestId("wizard-submit"))
    await waitFor(() => expect(screen.getByTestId("stub-export-detail")).toBeVisible())
    expect(captured).toMatchObject({
      data: { attributes: { description: "Before the move" } },
    })
  })

  it("names the step list and marks the step shown as the current one (#3398)", async () => {
    renderPage()
    await screen.findByTestId("wizard-step-1-content")
    const list = screen.getByRole("list", { name: "Export steps" })
    const [first, second] = within(list).getAllByRole("listitem")
    expect(first).toHaveAttribute("aria-current", "step")
    expect(first).toHaveTextContent("Step 1 of 2 — What to export")
    expect(second).not.toHaveAttribute("aria-current")
    expect(second).toHaveTextContent("Step 2 of 2 — Confirm")
    // The page opens with the focus left alone.
    expect(first).not.toHaveFocus()
  })

  it("moves the focus to the new step's entry on Next and Back (#3398)", async () => {
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("wizard-step-1-content")
    const list = screen.getByRole("list", { name: "Export steps" })

    await user.click(screen.getByTestId("wizard-next"))
    await screen.findByTestId("wizard-step-2-content")
    const [first, second] = within(list).getAllByRole("listitem")
    expect(second).toHaveAttribute("aria-current", "step")
    expect(second).toHaveFocus()
    expect(first).not.toHaveAttribute("aria-current")

    await user.click(screen.getByTestId("wizard-back"))
    await screen.findByTestId("wizard-step-1-content")
    expect(first).toHaveAttribute("aria-current", "step")
    expect(first).toHaveFocus()
    expect(second).not.toHaveAttribute("tabindex")
  })

  it("leaves the focus on Next when step 1 refuses to go on", async () => {
    server.use(
      http.get(apiUrl(`/g/${SLUG}/locations`), () =>
        HttpResponse.json({ data: [], meta: { locations: 0 } })
      )
    )
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("wizard-step-1-content")
    await user.click(screen.getByTestId("wizard-scope-selected_items"))
    await user.click(screen.getByTestId("wizard-next"))
    await screen.findByTestId("selected-items-picker-error")
    expect(screen.getByTestId("wizard-next")).toHaveFocus()
  })

  it("is axe-clean on step 2", async () => {
    const user = userEvent.setup()
    const { baseElement } = renderPage()
    await screen.findByTestId("wizard-step-1-content")
    await user.click(screen.getByTestId("wizard-next"))
    await screen.findByTestId("wizard-step-2-content")
    const results = await axe(baseElement)
    expect(results).toHaveNoViolations()
  })

  it("is axe-clean on step 1", async () => {
    const { baseElement } = renderPage()
    await screen.findByTestId("wizard-step-1-content")
    const results = await axe(baseElement)
    expect(results).toHaveNoViolations()
  })
})
