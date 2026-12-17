import { beforeEach, describe, expect, it, vi } from "vitest"
import { QueryClient } from "@tanstack/react-query"
import { Route, useLocation } from "react-router-dom"
import { screen, waitFor } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { axe } from "jest-axe"

import { CommodityFilesTab } from "@/components/files/CommodityFilesTab"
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

interface RenderOptions {
  onAttachClick?: () => void
  queryClient?: QueryClient
  // The query string of the item page the tab sits on.
  search?: string
  onSetCover?: (fileId: string | null) => void
  // A role that cannot change files: no onAttachClick, canEdit false.
  readOnly?: boolean
}

function SearchProbe() {
  return <span data-testid="search-probe">{useLocation().search}</span>
}

function renderTab(opts: RenderOptions = {}) {
  setAccessToken("good-token")
  const onAttachClick = opts.readOnly ? undefined : (opts.onAttachClick ?? vi.fn())
  return renderWithProviders({
    queryClient: opts.queryClient,
    initialPath: `/g/${SLUG}/commodities/${COMMODITY}${opts.search ?? ""}`,
    routes: (
      <Route
        path="/g/:groupSlug/commodities/:id"
        element={
          <GroupProvider>
            <ConfirmProvider>
              <CommodityFilesTab
                commodityId={COMMODITY}
                onAttachClick={onAttachClick}
                coverState={opts.onSetCover ? {} : undefined}
                onSetCover={opts.onSetCover}
                canEdit={!opts.readOnly}
              />
              <SearchProbe />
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
  // The grid/list toggle persists to localStorage (`files:entityViewMode`);
  // clear it so each test starts from the default (grid) regardless of
  // what a previous test toggled.
  window.localStorage.clear()
})

const photoFixture = {
  id: "f-photo",
  title: "Front view",
  path: "front",
  ext: ".jpg",
  mime_type: "image/jpeg",
  category: "images",
  type: "image",
  links: [{ entity_type: "commodity", entity_id: COMMODITY }],
  size_bytes: 1024 * 200,
  tags: [],
  created_at: "2026-04-01T10:00:00Z",
}

const invoiceFixture = {
  id: "f-invoice",
  title: "Receipt",
  path: "receipt",
  ext: ".pdf",
  mime_type: "application/pdf",
  // #1622: invoice files live in `documents` and carry the conventional
  // `invoice` tag — the Invoices chip filters by that tag, not by category.
  category: "documents",
  type: "document",
  links: [{ entity_type: "commodity", entity_id: COMMODITY }],
  size_bytes: 1024 * 64,
  tags: ["tax", "invoice"],
  created_at: "2026-04-02T10:00:00Z",
}

const documentFixture = {
  id: "f-document",
  title: "Manual",
  path: "manual",
  ext: ".pdf",
  mime_type: "application/pdf",
  category: "documents",
  type: "document",
  links: [{ entity_type: "commodity", entity_id: COMMODITY }],
  size_bytes: 1024 * 1024,
  tags: ["warranty"],
  created_at: "2026-04-03T10:00:00Z",
}

type Fixture = { id: string; attributes: Record<string, unknown> }

// The chip counts come from the category-counts endpoint and the list is a
// page, so a render needs both handlers. Both read the same fixture, which is
// what lets a test catch a count that disagrees with the list under it.
function seed(items: Fixture[], listMeta: Record<string, unknown> = {}) {
  return [
    ...groupHandlers.list(groupFixture),
    ...fileHandlers.list(SLUG, items, listMeta),
    ...fileHandlers.countsFromFiles(SLUG, items),
  ]
}

describe("<CommodityFilesTab />", () => {
  it("renders the chip-bar with server counts and filters by chip", async () => {
    const user = userEvent.setup()
    server.use(
      ...seed([
        { id: photoFixture.id, attributes: photoFixture },
        { id: invoiceFixture.id, attributes: invoiceFixture },
        { id: documentFixture.id, attributes: documentFixture },
      ])
    )
    renderTab()
    // Wait for the count badge to populate — the chip-bar renders
    // unconditionally, but the count > 0 branch is what proves the files
    // query resolved against the seeded fixture (and therefore GroupContext
    // + slug rewrite have settled).
    await screen.findByTestId("commodity-files-chip-all-count")
    // Total = 3. Images = 1 (photo). Documents = 2 — the invoice file lives
    // in `documents` (post-#1622) plus the manual. The Invoices chip counts
    // by tag, so it picks up only the invoice-tagged row; documents and
    // invoices intentionally overlap.
    expect(screen.getByTestId("commodity-files-chip-all-count")).toHaveTextContent("3")
    expect(screen.getByTestId("commodity-files-chip-images-count")).toHaveTextContent("1")
    expect(screen.getByTestId("commodity-files-chip-invoices-count")).toHaveTextContent("1")
    expect(screen.getByTestId("commodity-files-chip-documents-count")).toHaveTextContent("2")
    // Default chip = All, default view = grid — every file renders uniformly
    // as a FileCard (no more photo-grid / non-photo-list split, #1966).
    expect(screen.getByTestId(`file-card-${photoFixture.id}`)).toBeInTheDocument()
    expect(screen.getByTestId(`file-card-${invoiceFixture.id}`)).toBeInTheDocument()
    expect(screen.getByTestId(`file-card-${documentFixture.id}`)).toBeInTheDocument()
    // Switch to Invoices — only the invoice-tagged card stays.
    await user.click(screen.getByTestId("commodity-files-chip-invoices"))
    expect(screen.getByTestId(`file-card-${invoiceFixture.id}`)).toBeInTheDocument()
    expect(screen.queryByTestId(`file-card-${documentFixture.id}`)).toBeNull()
    expect(screen.queryByTestId(`file-card-${photoFixture.id}`)).toBeNull()
  })

  it("keeps the chip in the item page's URL, beside the tab", async () => {
    const user = userEvent.setup()
    server.use(
      ...seed([
        { id: photoFixture.id, attributes: photoFixture },
        { id: documentFixture.id, attributes: documentFixture },
      ])
    )
    renderTab({ search: "?tab=files&files=documents" })
    expect(await screen.findByTestId(`file-card-${documentFixture.id}`)).toBeInTheDocument()
    expect(screen.getByTestId("commodity-files-chip-documents")).toHaveAttribute(
      "aria-selected",
      "true"
    )
    expect(screen.queryByTestId(`file-card-${photoFixture.id}`)).toBeNull()

    await user.click(screen.getByTestId("commodity-files-chip-images"))
    expect(screen.getByTestId("search-probe")).toHaveTextContent("?tab=files&files=images")
    expect(await screen.findByTestId(`file-card-${photoFixture.id}`)).toBeInTheDocument()

    await user.click(screen.getByTestId("commodity-files-chip-all"))
    expect(screen.getByTestId("search-probe").textContent).toBe("?tab=files")
  })

  it("shows the cover star only on the files the item takes as its cover", async () => {
    const own = {
      ...photoFixture,
      links: [{ entity_type: "commodity", entity_id: COMMODITY, meta: "images" }],
    }
    // First attached to another item as a photo, so its category is images,
    // then linked to this one as a document.
    const borrowed = {
      ...photoFixture,
      id: "f-borrowed",
      title: "Shelf",
      links: [
        { entity_type: "commodity", entity_id: "com-2", meta: "images" },
        { entity_type: "commodity", entity_id: COMMODITY, meta: "documents" },
      ],
    }
    server.use(
      ...seed([
        { id: own.id, attributes: own },
        { id: borrowed.id, attributes: borrowed },
      ])
    )
    renderTab({ onSetCover: vi.fn() })
    expect(await screen.findByTestId(`file-card-${borrowed.id}`)).toBeInTheDocument()
    expect(screen.getByTestId(`file-card-cover-${own.id}`)).toBeInTheDocument()
    expect(screen.queryByTestId(`file-card-cover-${borrowed.id}`)).toBeNull()
  })

  it("gives a viewer examples without upload controls or empty filters", async () => {
    server.use(...seed([]))
    renderTab({ readOnly: true })
    expect(await screen.findByTestId("commodity-files-empty")).toHaveTextContent(
      "receipt or manual"
    )
    expect(screen.queryByTestId("commodity-files-upload-zone")).toBeNull()
    expect(screen.queryByTestId("commodity-files-chip-bar")).toBeNull()
  })

  it("switches the upload-zone copy by active chip", async () => {
    const user = userEvent.setup()
    server.use(...seed([{ id: invoiceFixture.id, attributes: invoiceFixture }]))
    renderTab()
    const zone = await screen.findByTestId("commodity-files-upload-zone")
    expect(zone).toHaveTextContent(/Drop files or/i)
    await user.click(screen.getByTestId("commodity-files-chip-images"))
    expect(screen.getByTestId("commodity-files-upload-zone")).toHaveTextContent(/Drop images or/i)
    await user.click(screen.getByTestId("commodity-files-chip-invoices"))
    expect(screen.getByTestId("commodity-files-upload-zone")).toHaveTextContent(/Drop invoices or/i)
    await user.click(screen.getByTestId("commodity-files-chip-documents"))
    expect(screen.getByTestId("commodity-files-upload-zone")).toHaveTextContent(
      /Drop documents or/i
    )
  })

  it("fires onAttachClick when the upload zone is activated", async () => {
    const user = userEvent.setup()
    const onAttachClick = vi.fn()
    server.use(...seed([]))
    renderTab({ onAttachClick })
    const zone = await screen.findByTestId("commodity-files-upload-zone")
    await user.click(zone)
    expect(onAttachClick).toHaveBeenCalledTimes(1)
  })

  it("opens the attach-an-existing-file dialog beside the upload zone", async () => {
    const user = userEvent.setup()
    const onAttachClick = vi.fn()
    server.use(...seed([]))
    renderTab({ onAttachClick })
    await user.click(await screen.findByTestId("commodity-files-attach-existing"))
    expect(await screen.findByTestId("attach-existing-dialog")).toBeInTheDocument()
    expect(onAttachClick).not.toHaveBeenCalled()
  })

  it("renders files as a FileCard grid by default", async () => {
    server.use(...seed([{ id: photoFixture.id, attributes: photoFixture }]))
    renderTab()
    expect(await screen.findByTestId(`file-card-${photoFixture.id}`)).toBeInTheDocument()
    expect(screen.getByTestId("commodity-files-grid")).toBeInTheDocument()
    expect(screen.queryByTestId("commodity-files-list")).toBeNull()
  })

  it("toggles between grid and list view", async () => {
    const user = userEvent.setup()
    server.use(...seed([{ id: documentFixture.id, attributes: documentFixture }]))
    renderTab()
    // Default = grid → FileCard.
    expect(await screen.findByTestId(`file-card-${documentFixture.id}`)).toBeInTheDocument()
    // Switch to list → FileListRow rows, consistent with the main Files page.
    await user.click(screen.getByTestId("commodity-files-view-list"))
    expect(await screen.findByTestId("commodity-files-list")).toBeInTheDocument()
    expect(screen.getByTestId(`file-row-${documentFixture.id}`)).toBeInTheDocument()
    expect(screen.queryByTestId(`file-card-${documentFixture.id}`)).toBeNull()
    // Switch back to grid.
    await user.click(screen.getByTestId("commodity-files-view-grid"))
    expect(await screen.findByTestId(`file-card-${documentFixture.id}`)).toBeInTheDocument()
  })

  it("renders the chip-aware empty state when no files match the active chip", async () => {
    const user = userEvent.setup()
    server.use(...seed([{ id: invoiceFixture.id, attributes: invoiceFixture }]))
    renderTab()
    // Default = All chip; the invoice card is visible.
    await screen.findByTestId(`file-card-${invoiceFixture.id}`)
    // Switching to Photos shows the empty-state copy specific to the chip —
    // "No images yet…" rather than the generic copy.
    await user.click(screen.getByTestId("commodity-files-chip-images"))
    const empty = await screen.findByTestId("commodity-files-empty")
    expect(empty).toHaveTextContent(/No images yet/i)
    await user.click(screen.getByRole("button", { name: "Show all files" }))
    expect(await screen.findByTestId(`file-card-${invoiceFixture.id}`)).toBeVisible()
  })

  it("opens the right-side FileDetailSheet in place (not fullscreen) when a file is activated (#1966)", async () => {
    const user = userEvent.setup()
    server.use(
      ...seed([{ id: photoFixture.id, attributes: photoFixture }], {
        signed_urls: { [photoFixture.id]: { url: "https://files.example.com/photo/raw" } },
      }),
      // The side panel fetches the file detail when opened.
      ...fileHandlers.detail(
        SLUG,
        photoFixture.id,
        { ...photoFixture },
        { url: "https://files.example.com/photo/raw" }
      )
    )
    renderTab()
    const openBtn = await screen.findByTestId(`file-card-open-${photoFixture.id}`)
    await user.click(openBtn)
    // Clicking a file opens the shared right-side FileDetailSheet *in place*
    // (the user stays on the commodity detail page) — consistent with the
    // Files page and the location/area panel, and NOT the fullscreen
    // image/PDF viewer (#1966).
    expect(await screen.findByTestId("file-detail-sheet")).toBeInTheDocument()
    expect(screen.queryByTestId("file-image-viewer")).toBeNull()
    expect(screen.queryByTestId("file-preview-dialog-pdf")).toBeNull()
  })

  it("offers a role that cannot change files no upload, attach or Edit and Delete (#2886)", async () => {
    const user = userEvent.setup()
    server.use(
      ...seed([{ id: invoiceFixture.id, attributes: invoiceFixture }]),
      ...fileHandlers.detail(SLUG, invoiceFixture.id, { ...invoiceFixture })
    )
    renderTab({ readOnly: true })
    await user.click(await screen.findByTestId(`file-card-open-${invoiceFixture.id}`))
    expect(await screen.findByTestId("file-detail-filename")).toHaveTextContent("receipt.pdf")
    expect(screen.queryByTestId("commodity-files-upload-zone")).not.toBeInTheDocument()
    expect(screen.queryByTestId("commodity-files-attach-existing")).not.toBeInTheDocument()
    expect(screen.queryByTestId("file-detail-edit")).not.toBeInTheDocument()
    expect(screen.queryByTestId("file-detail-delete")).not.toBeInTheDocument()
  })

  it("surfaces an error alert when the list endpoint 500s", async () => {
    // The first matching handler wins, so the 500 goes ahead of the list
    // handler seed() registers.
    server.use(...fileHandlers.error(SLUG, 500), ...seed([]))
    renderTab()
    expect(await screen.findByTestId("commodity-files-error")).toBeInTheDocument()
  })

  it("pages past the first 24 files and starts a chip switch at page one", async () => {
    const user = userEvent.setup()
    // 30 documents and 30 images: two pages each, and three pages under the
    // All chip.
    const docs: Fixture[] = Array.from({ length: 30 }, (_, i) => ({
      id: `f-${i}`,
      attributes: {
        ...documentFixture,
        id: `f-${i}`,
        title: `Manual ${i}`,
        path: `manual-${i}`,
        tags: [],
      },
    }))
    const images: Fixture[] = Array.from({ length: 30 }, (_, i) => ({
      id: `i-${i}`,
      attributes: {
        ...photoFixture,
        id: `i-${i}`,
        title: `Photo ${i}`,
        path: `photo-${i}`,
      },
    }))
    server.use(...seed([...docs, ...images]))
    renderTab()
    expect(await screen.findByTestId("file-card-f-0")).toBeInTheDocument()
    expect(screen.queryByTestId("file-card-f-24")).toBeNull()

    await user.click(screen.getByTestId("commodity-files-pagination-page-2"))
    expect(await screen.findByTestId("file-card-f-24")).toBeInTheDocument()
    expect(screen.queryByTestId("file-card-f-0")).toBeNull()

    // The images chip has two pages of its own, so page 2 would still be in
    // range — only a reset puts the user at the first image.
    await user.click(screen.getByTestId("commodity-files-chip-images"))
    expect(await screen.findByTestId("file-card-i-0")).toBeInTheDocument()
    expect(screen.queryByTestId("file-card-i-24")).toBeNull()
  })

  it("folds back to a page that exists when the last one empties out", async () => {
    const user = userEvent.setup()
    // 25 documents: page 2 holds exactly one file, so deleting it leaves the
    // requested page past the end.
    const many: Fixture[] = Array.from({ length: 25 }, (_, i) => ({
      id: `f-${i}`,
      attributes: {
        ...documentFixture,
        id: `f-${i}`,
        title: `Manual ${i}`,
        path: `manual-${i}`,
        tags: [],
      },
    }))
    // The handler closes over this array, so shrinking it in place is what a
    // delete looks like from the component's side.
    server.use(...seed(many))
    const queryClient = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    renderTab({ queryClient })
    await screen.findByTestId("file-card-f-0")
    await user.click(screen.getByTestId("commodity-files-pagination-page-2"))
    expect(await screen.findByTestId("file-card-f-24")).toBeInTheDocument()

    many.pop()
    await queryClient.invalidateQueries()

    // Page 2 no longer exists. Without the fold the component would sit on an
    // empty page 2 with the pager hidden — nothing on screen and no way back.
    expect(await screen.findByTestId("file-card-f-0")).toBeInTheDocument()
    expect(screen.queryByTestId("commodity-files-empty")).toBeNull()
    // The page-1 query was invalidated too, so its cached total catches up a
    // beat later and the now-single page drops the control.
    await waitFor(() => expect(screen.queryByTestId("commodity-files-pagination")).toBeNull())
  })

  it("counts only this commodity's files, not the group's", async () => {
    // A second commodity's files share the group. The chips sit above this
    // commodity's list, so a count that includes the neighbour is a number
    // the list underneath cannot account for.
    const mine: Fixture[] = [
      { id: photoFixture.id, attributes: photoFixture },
      { id: documentFixture.id, attributes: documentFixture },
    ]
    const theirs: Fixture[] = Array.from({ length: 7 }, (_, i) => ({
      id: `other-${i}`,
      attributes: {
        ...photoFixture,
        id: `other-${i}`,
        title: `Neighbour ${i}`,
        path: `neighbour-${i}`,
        links: [{ entity_type: "commodity", entity_id: "com-2" }],
      },
    }))
    server.use(...seed([...mine, ...theirs]))
    renderTab()
    await screen.findByTestId("commodity-files-chip-all-count")
    expect(screen.getByTestId("commodity-files-chip-all-count")).toHaveTextContent("2")
    expect(screen.getByTestId("commodity-files-chip-images-count")).toHaveTextContent("1")
    expect(screen.queryByTestId("file-card-other-0")).toBeNull()
  })

  it("hides the pager when everything fits on one page", async () => {
    server.use(...seed([{ id: photoFixture.id, attributes: photoFixture }]))
    renderTab()
    await screen.findByTestId(`file-card-${photoFixture.id}`)
    expect(screen.queryByTestId("commodity-files-pagination")).toBeNull()
  })

  it("is axe-clean in the populated state", async () => {
    server.use(
      ...seed([
        { id: photoFixture.id, attributes: photoFixture },
        { id: invoiceFixture.id, attributes: invoiceFixture },
      ])
    )
    const { container } = renderTab()
    await screen.findByTestId(`file-card-${photoFixture.id}`)
    expect(await axe(container)).toHaveNoViolations()
  })
})
