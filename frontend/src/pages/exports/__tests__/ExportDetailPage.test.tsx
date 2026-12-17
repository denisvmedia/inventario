import { screen } from "@testing-library/react"
import { axe } from "jest-axe"
import { Route } from "react-router-dom"
import { beforeAll, beforeEach, describe, expect, it } from "vitest"

import { GroupProvider } from "@/features/group/GroupContext"
import { ConfirmProvider } from "@/hooks/useConfirm"
import { initI18n } from "@/i18n"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import { ExportDetailPage } from "@/pages/exports/ExportDetailPage"
import { exportHandlers, groupHandlers } from "@/test/handlers"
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

function renderPage(id: string) {
  return renderWithProviders({
    initialPath: `/g/${SLUG}/exports/${id}`,
    routes: (
      <Route
        path="/g/:groupSlug/exports/:id"
        element={
          <ConfirmProvider>
            <GroupProvider>
              <main>
                <ExportDetailPage />
              </main>
            </GroupProvider>
          </ConfirmProvider>
        }
      />
    ),
  })
}

describe("<ExportDetailPage />", () => {
  it("renders metadata, counts, and an empty restore history", async () => {
    server.use(
      ...exportHandlers.detail(
        SLUG,
        exportHandlers.exportFixture({
          id: "e1",
          description: "Weekly snapshot",
          file_count: 3,
          location_count: 2,
        })
      ),
      ...exportHandlers.listRestores(SLUG, "e1", [])
    )
    renderPage("e1")
    await screen.findByTestId("page-export-detail")
    expect(screen.getByText("Weekly snapshot")).toBeVisible()
    expect(screen.getByTestId("export-detail-counts")).toHaveTextContent("3")
    expect(await screen.findByTestId("restores-empty")).toBeVisible()
  })

  it("names the group and the scope of a full group backup", async () => {
    server.use(
      ...exportHandlers.detail(
        SLUG,
        exportHandlers.exportFixture({ id: "e1", binary_data_size: 2048 })
      ),
      ...exportHandlers.listRestores(SLUG, "e1", [])
    )
    renderPage("e1")
    await screen.findByTestId("page-export-detail")
    expect(screen.getByTestId("export-detail-group")).toHaveTextContent("Household")
    expect(screen.getByTestId("export-detail-scope")).toHaveTextContent("Full group backup")
    expect(screen.getByTestId("export-detail-file-contents")).toHaveTextContent("Included")
    expect(screen.getByTestId("export-detail-scope-note")).toHaveTextContent(
      "including standalone files and drafts"
    )
    expect(screen.getByTestId("export-detail-scope-link")).toHaveAttribute(
      "href",
      "https://denisvmedia.github.io/inventario/edge/backup-and-restore/#what-a-backup-includes"
    )
  })

  it("reports the file contents the archive holds, not the attachments flag", async () => {
    // A backup made with include_file_data off still holds every file: the
    // .inb exporter ignores the flag, and binary_data_size says so.
    server.use(
      ...exportHandlers.detail(
        SLUG,
        exportHandlers.exportFixture({
          id: "e1",
          include_file_data: false,
          binary_data_size: 4096,
          description: "Backup · Full database · 2026-05-13 10:42 UTC",
        })
      ),
      ...exportHandlers.listRestores(SLUG, "e1", [])
    )
    renderPage("e1")
    await screen.findByTestId("page-export-detail")
    expect(screen.getByTestId("export-detail-file-contents")).toHaveTextContent("Included")
    // An older default description stays as it was written.
    expect(screen.getByText("Backup · Full database · 2026-05-13 10:42 UTC")).toBeVisible()
  })

  it("says a selection leaves out standalone files and drafts", async () => {
    server.use(
      ...exportHandlers.detail(
        SLUG,
        exportHandlers.exportFixture({
          id: "e1",
          type: "selected_items",
          binary_data_size: 0,
          selected_items: [{ id: "c1", type: "commodity", name: "Lamp" }],
        })
      ),
      ...exportHandlers.listRestores(SLUG, "e1", [])
    )
    renderPage("e1")
    await screen.findByTestId("page-export-detail")
    expect(screen.getByTestId("export-detail-scope")).toHaveTextContent("1 selected item")
    expect(screen.getByTestId("export-detail-file-contents")).toHaveTextContent("No files")
    expect(screen.getByTestId("export-detail-scope-note")).toHaveTextContent(
      "Standalone files and drafts are not included."
    )
  })

  it("renders the import banner when the export was imported", async () => {
    server.use(
      ...exportHandlers.detail(
        SLUG,
        exportHandlers.exportFixture({
          id: "e1",
          imported: true,
          type: "imported",
        })
      ),
      ...exportHandlers.listRestores(SLUG, "e1", [])
    )
    renderPage("e1")
    expect(await screen.findByTestId("export-detail-imported-banner")).toBeVisible()
    expect(screen.queryByTestId("export-detail-scope-note")).toBeNull()
  })

  it("is axe-clean", async () => {
    server.use(
      ...exportHandlers.detail(SLUG, exportHandlers.exportFixture({ id: "e1" })),
      ...exportHandlers.listRestores(SLUG, "e1", [])
    )
    const { baseElement } = renderPage("e1")
    await screen.findByTestId("page-export-detail")
    const results = await axe(baseElement)
    expect(results).toHaveNoViolations()
  })
})
