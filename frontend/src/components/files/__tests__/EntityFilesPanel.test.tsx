import { beforeEach, describe, expect, it, vi } from "vitest"
import { Route } from "react-router-dom"
import { screen, waitFor } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { axe } from "jest-axe"

import { EntityFilesPanel } from "@/components/files/EntityFilesPanel"
import { GroupProvider } from "@/features/group/GroupContext"
import { ConfirmProvider } from "@/hooks/useConfirm"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"
import { fileHandlers, groupHandlers } from "@/test/handlers"
import { setAccessToken, clearAuth } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import type { Schema } from "@/types"

const SLUG = "household"
const COMMODITY = "com-1"

const groupFixture: Schema<"models.LocationGroup">[] = [
  { id: "g1", slug: SLUG, name: "Household", group_currency: "USD" },
]

function renderPanel(
  linkedEntityType: "commodity" | "location" | "area" = "commodity",
  options: { onAttachClick?: () => void; canEdit?: boolean } = {}
) {
  setAccessToken("good-token")
  return renderWithProviders({
    initialPath: `/g/${SLUG}/commodities/${COMMODITY}`,
    routes: (
      <Route
        path="/g/:groupSlug/commodities/:id"
        element={
          <GroupProvider>
            <ConfirmProvider>
              <EntityFilesPanel
                linkedEntityType={linkedEntityType}
                linkedEntityId={COMMODITY}
                entityName="Studio"
                onAttachClick={options.onAttachClick}
                canEdit={options.canEdit ?? true}
              />
            </ConfirmProvider>
          </GroupProvider>
        }
      />
    ),
  })
}

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
})

describe("<EntityFilesPanel />", () => {
  it("renders the empty state when no files are linked", async () => {
    server.use(...groupHandlers.list(groupFixture), ...fileHandlers.list(SLUG, []))
    renderPanel()
    await waitFor(() => expect(screen.getByTestId("entity-files-panel-empty")).toBeInTheDocument())
    expect(screen.queryByTestId("entity-files-panel-grid")).not.toBeInTheDocument()
  })

  it("renders a grid with one card per file", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.list(SLUG, [
        {
          id: "f-1",
          attributes: {
            id: "f-1",
            title: "Receipt",
            path: "receipt-1",
            ext: ".pdf",
            mime_type: "application/pdf",
            category: "documents",
            type: "document",
            links: [{ entity_type: "commodity", entity_id: COMMODITY }],
            tags: ["tax"],
            created_at: "2026-04-01T10:00:00Z",
          },
        },
        {
          id: "f-2",
          attributes: {
            id: "f-2",
            title: "Photo",
            path: "photo-1",
            ext: ".jpg",
            mime_type: "image/jpeg",
            category: "images",
            type: "image",
            links: [{ entity_type: "commodity", entity_id: COMMODITY }],
            tags: [],
            created_at: "2026-04-02T10:00:00Z",
          },
        },
      ])
    )
    renderPanel()
    await waitFor(() => expect(screen.getByTestId("entity-files-panel-grid")).toBeInTheDocument())
    expect(screen.getByTestId("file-card-f-1")).toBeInTheDocument()
    expect(screen.getByTestId("file-card-f-2")).toBeInTheDocument()
    // Read-only: no checkbox should be rendered when onToggleSelect is omitted.
    expect(screen.queryByTestId("file-card-checkbox-f-1")).not.toBeInTheDocument()
  })

  it("surfaces an error alert when the list endpoint 500s", async () => {
    server.use(...groupHandlers.list(groupFixture), ...fileHandlers.error(SLUG, 500))
    renderPanel()
    await waitFor(() => expect(screen.getByTestId("entity-files-panel-error")).toBeInTheDocument())
  })

  it("hides the Attach files button when onAttachClick is not provided", async () => {
    server.use(...groupHandlers.list(groupFixture), ...fileHandlers.list(SLUG, []))
    renderPanel()
    await waitFor(() => expect(screen.getByTestId("entity-files-panel-empty")).toBeInTheDocument())
    expect(screen.queryByTestId("entity-files-panel-attach")).not.toBeInTheDocument()
    expect(screen.queryByTestId("entity-files-panel-attach-existing")).not.toBeInTheDocument()
  })

  it("opens the attach-an-existing-file dialog next to the upload button", async () => {
    const user = userEvent.setup()
    server.use(...groupHandlers.list(groupFixture), ...fileHandlers.list(SLUG, []))
    renderPanel("location", { onAttachClick: vi.fn() })
    const trigger = await screen.findByRole("button", { name: "Add files" })
    expect(screen.getByTestId("entity-files-panel-empty")).toHaveTextContent("lease")
    expect(screen.queryByTestId("entity-files-panel-attach-existing")).toBeNull()
    await user.click(trigger)
    await user.click(await screen.findByRole("menuitem", { name: /Choose from Files.*link/i }))
    expect(await screen.findByTestId("attach-existing-dialog")).toHaveTextContent("Studio")
    await user.keyboard("{Escape}")
    expect(await screen.findByRole("button", { name: "Add files" })).toBeVisible()
  })

  it("offers an upload from the empty area menu", async () => {
    const user = userEvent.setup()
    const onAttachClick = vi.fn()
    server.use(...groupHandlers.list(groupFixture), ...fileHandlers.list(SLUG, []))
    renderPanel("area", { onAttachClick })
    await user.click(await screen.findByRole("button", { name: "Add files" }))
    expect(screen.getByTestId("entity-files-panel-empty")).toHaveTextContent("repair receipt")
    const btn = await screen.findByTestId("entity-files-panel-attach")
    await user.click(btn)
    expect(onAttachClick).toHaveBeenCalledTimes(1)
  })

  it("keeps the subject-specific guidance for a viewer without offering writes", async () => {
    server.use(...groupHandlers.list(groupFixture), ...fileHandlers.list(SLUG, []))
    renderPanel("area", { onAttachClick: vi.fn(), canEdit: false })
    expect(await screen.findByTestId("entity-files-panel-empty")).toHaveTextContent("room photo")
    expect(screen.queryByTestId("entity-files-panel-add")).toBeNull()
  })

  it("opens a clicked file in the side detail panel in place, not routing away (#1963)", async () => {
    const user = userEvent.setup()
    const imageFile = {
      title: "Living room",
      path: "living-room",
      ext: ".jpg",
      mime_type: "image/jpeg",
      category: "images" as const,
      type: "image",
      links: [{ entity_type: "location", entity_id: COMMODITY }],
      created_at: "2026-04-02T10:00:00Z",
    }
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.list(SLUG, [{ id: "f-img", attributes: imageFile }], {
        signed_urls: { "f-img": { url: "https://cdn.example/living-room.jpg" } },
      }),
      // The side panel fetches the file detail when opened.
      ...fileHandlers.detail(
        SLUG,
        "f-img",
        { id: "f-img", ...imageFile },
        { url: "https://cdn.example/living-room.jpg" }
      )
    )
    renderPanel("location")
    const trigger = await screen.findByTestId("file-card-open-f-img")
    await user.click(trigger)
    // The right-side detail Sheet opens in place (no immediate fullscreen, no
    // navigation to /files/:id).
    expect(await screen.findByTestId("file-detail-sheet")).toBeInTheDocument()
    expect(screen.queryByTestId("file-image-viewer")).not.toBeInTheDocument()
  })

  it("offers no Edit or Delete in the file sheet to a role that cannot change files (#2886)", async () => {
    const user = userEvent.setup()
    const manual = {
      title: "Manual",
      path: "manual",
      ext: ".pdf",
      mime_type: "application/pdf",
      category: "documents" as const,
      type: "document",
      links: [{ entity_type: "location", entity_id: COMMODITY }],
    }
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.list(SLUG, [{ id: "f-doc", attributes: manual }]),
      ...fileHandlers.detail(SLUG, "f-doc", { id: "f-doc", ...manual })
    )
    renderPanel("location", { canEdit: false })
    await user.click(await screen.findByTestId("file-card-open-f-doc"))
    expect(await screen.findByTestId("file-detail-filename")).toHaveTextContent("manual.pdf")
    expect(screen.queryByTestId("file-detail-edit")).not.toBeInTheDocument()
    expect(screen.queryByTestId("file-detail-delete")).not.toBeInTheDocument()
  })

  it("pages past the first 24 files", async () => {
    const user = userEvent.setup()
    // 30 files: two pages at the default page size of 24.
    const many = Array.from({ length: 30 }, (_, i) => ({
      id: `f-${i}`,
      attributes: {
        id: `f-${i}`,
        title: `Doc ${i}`,
        path: `doc-${i}`,
        ext: ".pdf",
        mime_type: "application/pdf",
        category: "documents",
        type: "document",
        links: [{ entity_type: "commodity", entity_id: COMMODITY }],
        size_bytes: 2048,
        tags: [],
        created_at: "2026-04-01T10:00:00Z",
      },
    }))
    server.use(...groupHandlers.list(groupFixture), ...fileHandlers.list(SLUG, many))
    renderPanel()
    expect(await screen.findByTestId("file-card-f-0")).toBeInTheDocument()
    expect(screen.queryByTestId("file-card-f-24")).toBeNull()

    await user.click(screen.getByTestId("entity-files-panel-pagination-page-2"))
    expect(await screen.findByTestId("file-card-f-24")).toBeInTheDocument()
    expect(screen.queryByTestId("file-card-f-0")).toBeNull()
  })

  it("hides the pager when everything fits on one page", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.list(SLUG, [
        {
          id: "f-one",
          attributes: {
            id: "f-one",
            title: "Only",
            path: "only",
            ext: ".pdf",
            mime_type: "application/pdf",
            category: "documents",
            type: "document",
            links: [{ entity_type: "commodity", entity_id: COMMODITY }],
            size_bytes: 2048,
            tags: [],
            created_at: "2026-04-01T10:00:00Z",
          },
        },
      ])
    )
    renderPanel()
    await screen.findByTestId("file-card-f-one")
    expect(screen.queryByTestId("entity-files-panel-pagination")).toBeNull()
  })

  it("is axe-clean in the populated state", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.list(SLUG, [
        {
          id: "f-1",
          attributes: {
            id: "f-1",
            title: "Receipt",
            path: "receipt-1",
            ext: ".pdf",
            mime_type: "application/pdf",
            category: "documents",
            type: "document",
            links: [{ entity_type: "commodity", entity_id: COMMODITY }],
            tags: [],
            created_at: "2026-04-01T10:00:00Z",
          },
        },
      ])
    )
    const { container } = renderPanel()
    await waitFor(() => expect(screen.getByTestId("entity-files-panel-grid")).toBeInTheDocument())
    const results = await axe(container)
    expect(results.violations).toEqual([])
  })
})
