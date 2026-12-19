import { useState } from "react"
import { beforeEach, describe, expect, it, vi } from "vitest"
import { http, HttpResponse } from "msw"
import { Route } from "react-router-dom"
import { fireEvent, screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"

import { FileDetailSheet } from "@/components/files/FileDetailSheet"
import { GroupProvider } from "@/features/group/GroupContext"
import { ConfirmProvider } from "@/hooks/useConfirm"
import { animateSlot } from "@/test/radix"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"
import { apiUrl, fileHandlers, groupHandlers } from "@/test/handlers"
import { setAccessToken, clearAuth } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import type { Schema } from "@/types"

const SLUG = "household"
const groupFixture: Schema<"models.LocationGroup">[] = [
  { id: "g1", slug: SLUG, name: "Household", group_currency: "USD" },
]

function renderSheet(
  fileId: string | null = "f1",
  onEdit = vi.fn(),
  canEdit = true,
  onOpenChange = vi.fn()
) {
  setAccessToken("good-token")
  return renderWithProviders({
    initialPath: `/g/${SLUG}/files`,
    routes: (
      <Route
        path="/g/:groupSlug/files"
        element={
          <GroupProvider>
            <ConfirmProvider>
              <FileDetailSheet
                fileId={fileId}
                open={!!fileId}
                onOpenChange={onOpenChange}
                onEdit={onEdit}
                canEdit={canEdit}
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

describe("<FileDetailSheet />", () => {
  it("renders the metadata block once the file resolves", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.detail(
        SLUG,
        "f1",
        {
          id: "f1",
          title: "Receipt",
          // #1622: invoice files live in `documents` and carry the
          // conventional `invoice` tag.
          category: "documents",
          type: "document",
          path: "rec",
          ext: ".pdf",
          mime_type: "application/pdf",
          tags: ["q4", "invoice"],
          links: [
            {
              id: "l1",
              entity_type: "commodity",
              entity_id: "c1",
              entity_name: "Camera",
              meta: "documents",
            },
          ],
          created_at: "2026-04-30T10:00:00Z",
        },
        { url: "https://cdn.example/rec.pdf" }
      )
    )
    renderSheet("f1")
    await waitFor(() =>
      expect(screen.getByTestId("file-detail-filename")).toHaveTextContent("rec.pdf")
    )
    expect(screen.getByTestId("file-detail-category")).toHaveTextContent("documents")
    // Tag pill rendered.
    expect(screen.getByText("q4")).toBeInTheDocument()
    expect(screen.getByTestId("file-link-commodity-c1")).toHaveTextContent("Camera")
  })

  describe("Linked to", () => {
    const receipt = {
      id: "f1",
      title: "Receipt",
      category: "documents",
      type: "document",
      path: "rec",
      ext: ".pdf",
      mime_type: "application/pdf",
      links: [
        {
          id: "l1",
          entity_type: "commodity",
          entity_id: "c1",
          entity_name: "Camera",
          meta: "documents",
        },
        {
          id: "l2",
          entity_type: "commodity",
          entity_id: "c2",
          entity_name: "Lens",
          meta: "documents",
        },
        {
          id: "l3",
          entity_type: "location",
          entity_id: "loc1",
          entity_name: "Home",
          meta: "files",
        },
        { id: "lx", entity_type: "export", entity_id: "e1", meta: "xml-1.0" },
      ],
    }

    it("lists every item, location and area the file is attached to, each linking to its page", async () => {
      server.use(...groupHandlers.list(groupFixture), ...fileHandlers.detail(SLUG, "f1", receipt))
      renderSheet("f1")
      const list = await screen.findByTestId("file-links")
      expect(list.querySelectorAll("li")).toHaveLength(3)
      expect(screen.getByRole("link", { name: "Lens" })).toHaveAttribute(
        "href",
        `/g/${SLUG}/commodities/c2`
      )
      expect(screen.getByRole("link", { name: "Home" })).toHaveAttribute(
        "href",
        `/g/${SLUG}/locations/loc1`
      )
    })

    it("offers no Edit, Delete or Remove attachment to a role that cannot change files (#2886)", async () => {
      server.use(...groupHandlers.list(groupFixture), ...fileHandlers.detail(SLUG, "f1", receipt))
      renderSheet("f1", vi.fn(), false)
      const list = await screen.findByTestId("file-links")
      expect(within(list).getByRole("link", { name: "Lens" })).toBeInTheDocument()
      expect(within(list).queryByRole("button")).not.toBeInTheDocument()
      expect(screen.queryByTestId("file-detail-edit")).not.toBeInTheDocument()
      expect(screen.queryByTestId("file-detail-delete")).not.toBeInTheDocument()
    })

    it("says so when the file is attached to nothing", async () => {
      server.use(
        ...groupHandlers.list(groupFixture),
        ...fileHandlers.detail(SLUG, "f1", { ...receipt, links: [] })
      )
      renderSheet("f1")
      expect(await screen.findByTestId("file-links-standalone")).toBeInTheDocument()
    })

    it("keeps the file sheet open when Escape lands as the confirmation receives focus", async () => {
      const user = userEvent.setup()
      const onOpenChange = vi.fn()
      server.use(...groupHandlers.list(groupFixture), ...fileHandlers.detail(SLUG, "f1", receipt))
      renderSheet("f1", vi.fn(), true, onOpenChange)
      const remove = await screen.findByRole("button", { name: /remove attachment to lens/i })
      const escapeOnFocus = (event: FocusEvent) => {
        const target = event.target
        if (target instanceof Element && target.closest('[data-testid="detach-dialog"]')) {
          target.dispatchEvent(
            new KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true })
          )
        }
      }
      document.addEventListener("focusin", escapeOnFocus)
      try {
        await user.click(remove)
      } finally {
        document.removeEventListener("focusin", escapeOnFocus)
      }
      expect(onOpenChange).not.toHaveBeenCalled()
      expect(screen.queryByTestId("detach-dialog")).not.toBeInTheDocument()
      expect(remove).toBeEnabled()
      await user.keyboard("{Escape}")
      expect(onOpenChange).toHaveBeenCalledWith(false)
    })

    it("names the file and target, allows dismissal and detaches only on confirmation", async () => {
      const user = userEvent.setup()
      let detached = 0
      let deleted = false
      server.use(
        ...groupHandlers.list(groupFixture),
        ...fileHandlers.detail(SLUG, "f1", receipt),
        ...fileHandlers.detach(
          SLUG,
          "f1",
          "l2",
          { ...receipt, links: receipt.links.filter((l) => l.id !== "l2") },
          () => detached++
        ),
        http.delete(apiUrl(`/g/${SLUG}/files/f1`), () => {
          deleted = true
          return new HttpResponse(null, { status: 204 })
        })
      )
      renderSheet("f1")
      const remove = await screen.findByRole("button", { name: /remove attachment to lens/i })
      await user.click(remove)
      const dialog = await screen.findByTestId("detach-dialog")
      expect(dialog).toHaveTextContent("Receipt (rec.pdf)")
      expect(dialog).toHaveTextContent("Lens")
      expect(dialog).toHaveTextContent(/stays in Files and on every other object/)
      await user.keyboard("{Escape}")
      expect(screen.queryByTestId("detach-dialog")).not.toBeInTheDocument()
      await user.click(remove)
      await user.click(screen.getByRole("button", { name: "Cancel" }))
      expect(detached).toBe(0)
      await user.click(remove)
      await user.dblClick(screen.getByTestId("detach-confirm"))
      await waitFor(() => expect(detached).toBe(1))
      expect(deleted).toBe(false)
      expect(screen.queryByTestId("detach-dialog")).not.toBeInTheDocument()
    })

    it.each([
      ["location", "files"],
      ["area", "images"],
      ["commodity", "documents"],
      ["draft", "documents"],
    ])("restores the only link to a %s in its original bucket", async (entityType, meta) => {
      const user = userEvent.setup()
      const link = {
        id: "only",
        entity_id: "target",
        entity_name: "Test",
        entity_type: entityType,
        meta,
      }
      const linked = { ...receipt, links: [link] }
      let linkedNow = true
      const attached = vi.fn()
      server.use(
        ...groupHandlers.list(groupFixture),
        http.get(apiUrl(`/g/${SLUG}/files/f1`), () =>
          HttpResponse.json({
            id: "f1",
            attributes: linkedNow ? linked : { ...linked, links: [] },
          })
        ),
        ...fileHandlers.detach(SLUG, "f1", "only", { ...linked, links: [] }, () => {
          linkedNow = false
        }),
        ...fileHandlers.attach(SLUG, "f1", {
          attributes: linked,
          onBody: (attrs) => {
            linkedNow = true
            attached(attrs)
          },
        })
      )
      renderSheet()
      await user.click(await screen.findByTestId(`file-link-remove-${entityType}-target`))
      await user.click(screen.getByTestId("detach-confirm"))
      expect(await screen.findByTestId("file-links-standalone")).toBeInTheDocument()
      await user.dblClick(await screen.findByRole("button", { name: /reattach to .*Test/i }))
      await screen.findByTestId(`file-link-${entityType}-target`)
      expect(attached).toHaveBeenCalledExactlyOnceWith({
        entity_type: entityType,
        entity_id: "target",
        meta,
      })
      expect(screen.queryByRole("button", { name: /reattach to/i })).not.toBeInTheDocument()
    })

    it("warns before clearing a cover and restores just the photo, preserving any new cover", async () => {
      const user = userEvent.setup()
      const photo = {
        ...receipt,
        category: "images",
        type: "image",
        links: [{ ...receipt.links[0], meta: "images" }],
      }
      const updateItem = vi.fn()
      const reattached = vi.fn()
      const itemUrl = apiUrl(`/g/${SLUG}/commodities/c1`)
      server.use(
        ...groupHandlers.list(groupFixture),
        ...fileHandlers.detail(SLUG, "f1", photo),
        http.get(itemUrl, () =>
          HttpResponse.json({ data: { id: "c1", attributes: { cover_file_id: "f1" } } })
        ),
        http.put(itemUrl, () => {
          updateItem()
          return HttpResponse.json({})
        }),
        http.patch(itemUrl, () => {
          updateItem()
          return HttpResponse.json({})
        }),
        ...fileHandlers.detach(SLUG, "f1", "l1", { ...photo, links: [] }),
        ...fileHandlers.attach(SLUG, "f1", { attributes: photo, onBody: reattached })
      )
      renderSheet()
      await user.click(await screen.findByTestId("file-link-remove-commodity-c1"))
      expect(await screen.findByText(/this photo is the cover/i)).toBeInTheDocument()
      await user.click(screen.getByTestId("detach-confirm"))
      const restore = await screen.findByRole("button", { name: /reattach to camera/i })
      expect(screen.getByText(/use the star/i)).toBeInTheDocument()
      await user.click(restore)
      await waitFor(() =>
        expect(reattached).toHaveBeenCalledExactlyOnceWith({
          entity_type: "commodity",
          entity_id: "c1",
          meta: "images",
        })
      )
      expect(updateItem).not.toHaveBeenCalled()
    })

    it.each([403, 500])(
      "keeps the link and does not refresh on detach error %i",
      async (status) => {
        const user = userEvent.setup()
        const read = vi.fn()
        const attempt = vi.fn()
        const url = apiUrl(`/g/${SLUG}/files/f1`)
        server.use(
          ...groupHandlers.list(groupFixture),
          http.get(url, () => {
            read()
            return HttpResponse.json({ id: "f1", attributes: receipt })
          }),
          http.delete(`${url}/links/l2`, () => {
            attempt()
            return HttpResponse.json({}, { status })
          })
        )
        renderSheet()
        await user.click(await screen.findByTestId("file-link-remove-commodity-c2"))
        const prior = read.mock.calls.length
        await user.click(screen.getByTestId("detach-confirm"))
        await waitFor(() => expect(attempt).toHaveBeenCalledOnce())
        await waitFor(() =>
          expect(screen.getByTestId("file-link-remove-commodity-c2")).toBeEnabled()
        )
        expect(read).toHaveBeenCalledTimes(prior)
        expect(screen.queryByRole("button", { name: /reattach to/i })).not.toBeInTheDocument()
      }
    )

    it("names every attachment in the delete confirmation", async () => {
      const user = userEvent.setup()
      server.use(...groupHandlers.list(groupFixture), ...fileHandlers.detail(SLUG, "f1", receipt))
      renderSheet("f1")
      await user.click(await screen.findByTestId("file-detail-delete"))
      const dialog = await screen.findByTestId("confirm-dialog")
      expect(dialog).toHaveTextContent("Camera, Lens, Home")
      expect(dialog).toHaveTextContent(/remove that attachment instead/i)
    })

    it("names an open draft as a draft, in the list and in the delete confirmation", async () => {
      const user = userEvent.setup()
      const photo = {
        ...receipt,
        links: [
          {
            id: "ld",
            entity_type: "draft",
            entity_id: "d1",
            entity_name: "Half-done drill",
            meta: "images",
          },
          { id: "lu", entity_type: "draft", entity_id: "d2", meta: "images" },
        ],
      }
      server.use(...groupHandlers.list(groupFixture), ...fileHandlers.detail(SLUG, "f1", photo))
      renderSheet("f1")
      expect(await screen.findByRole("link", { name: "Draft: Half-done drill" })).toHaveAttribute(
        "href",
        `/g/${SLUG}/commodities/new?draft=d1`
      )
      // A draft without a name reads as its kind.
      expect(screen.getByRole("link", { name: "Draft" })).toHaveAttribute(
        "href",
        `/g/${SLUG}/commodities/new?draft=d2`
      )
      await user.click(screen.getByTestId("file-detail-delete"))
      expect(await screen.findByTestId("confirm-dialog")).toHaveTextContent(
        "Draft: Half-done drill, Draft"
      )
    })
  })

  it("renders non-previewable files through the Sheet, not a separate dialog (#1962)", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.detail(
        SLUG,
        "f1",
        {
          id: "f1",
          title: "Archive",
          category: "other",
          type: "archive",
          path: "stuff",
          ext: ".zip",
          mime_type: "application/zip",
          size_bytes: 1024,
          created_at: "2026-04-30T10:00:00Z",
        },
        { url: "https://cdn.example/stuff.zip" }
      )
    )
    renderSheet("f1")
    // The body shows the "cannot preview, download to view" card once the
    // file resolves — wait on it so the assertions don't race the fetch.
    expect(await screen.findByTestId("file-detail-no-preview")).toBeInTheDocument()
    // Same right-side Sheet as image/PDF — the legacy centered dialog is gone.
    expect(screen.getByTestId("file-detail-sheet")).toBeInTheDocument()
    expect(screen.queryByTestId("file-preview-other-dialog")).not.toBeInTheDocument()
    // … and the full Sheet metadata + action row are present.
    expect(screen.getByTestId("file-detail-filename")).toHaveTextContent("stuff.zip")
    expect(screen.getByTestId("file-detail-edit")).toBeInTheDocument()
    expect(screen.getByTestId("file-detail-download")).toHaveAttribute(
      "href",
      "https://cdn.example/stuff.zip"
    )
  })

  it("keeps the file on the panel while it slides out", async () => {
    const exit = animateSlot("sheet-content")
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.detail(
        SLUG,
        "f1",
        {
          id: "f1",
          title: "Archive",
          category: "other",
          type: "archive",
          path: "stuff",
          ext: ".zip",
          mime_type: "application/zip",
        },
        { url: "https://cdn.example/stuff.zip" }
      )
    )
    // The callers clear the file as they close the panel.
    function Closable() {
      const [fileId, setFileId] = useState<string | null>("f1")
      return (
        <FileDetailSheet
          fileId={fileId}
          open={!!fileId}
          onOpenChange={(next) => {
            if (!next) setFileId(null)
          }}
          onEdit={vi.fn()}
          canEdit
        />
      )
    }
    setAccessToken("good-token")
    renderWithProviders({
      initialPath: `/g/${SLUG}/files`,
      routes: (
        <Route
          path="/g/:groupSlug/files"
          element={
            <GroupProvider>
              <ConfirmProvider>
                <Closable />
              </ConfirmProvider>
            </GroupProvider>
          }
        />
      ),
    })
    const panel = await screen.findByTestId("file-detail-sheet")
    expect(await within(panel).findByTestId("file-detail-filename")).toHaveTextContent("stuff.zip")
    await userEvent.setup().keyboard("{Escape}")
    expect(panel).toHaveAttribute("data-state", "closed")
    expect(within(panel).getByTestId("file-detail-filename")).toHaveTextContent("stuff.zip")
    expect(within(panel).getByText("Archive")).toBeInTheDocument()
    expect(within(panel).getByTestId("file-detail-download")).toBeInTheDocument()

    exit.finish(panel)
    await waitFor(() => expect(screen.queryByTestId("file-detail-sheet")).toBeNull())
  })

  it("delete button renders enabled on the Sheet for non-previewable files", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.detail(SLUG, "f1", {
        id: "f1",
        title: "X",
        category: "other",
        type: "other",
        path: "x",
        ext: "",
        mime_type: "application/octet-stream",
      })
    )
    renderSheet("f1")
    await waitFor(() => expect(screen.getByTestId("file-detail-delete")).toBeInTheDocument())
    expect(screen.getByTestId("file-detail-delete")).not.toBeDisabled()
    // The footer's delete is the red outline trigger; the solid red button
    // is the confirmation's (#2914).
    expect(screen.getByTestId("file-detail-delete")).toHaveAttribute("data-variant", "outline")
    expect(screen.getByTestId("file-detail-delete")).toHaveClass(
      "text-destructive",
      "hover:bg-destructive/10",
      "hover:text-destructive"
    )
  })

  it("renders the dash fallback when path is an empty string (regression #1483)", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.detail(SLUG, "f1", {
        id: "f1",
        title: "Receipt",
        category: "documents",
        type: "document",
        path: "",
        ext: ".pdf",
        mime_type: "application/pdf",
      })
    )
    renderSheet("f1")
    await waitFor(() => expect(screen.getByTestId("file-detail-filename")).toHaveTextContent("—"))
  })

  it("renders the dash fallback when path is undefined", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.detail(SLUG, "f1", {
        id: "f1",
        title: "Receipt",
        category: "documents",
        type: "document",
        mime_type: "application/pdf",
      })
    )
    renderSheet("f1")
    await waitFor(() => expect(screen.getByTestId("file-detail-filename")).toHaveTextContent("—"))
  })

  it("renders the bare path when ext is missing", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.detail(SLUG, "f1", {
        id: "f1",
        title: "Note",
        category: "documents",
        type: "document",
        path: "notes-2026",
        mime_type: "application/pdf",
      })
    )
    renderSheet("f1")
    await waitFor(() =>
      expect(screen.getByTestId("file-detail-filename")).toHaveTextContent("notes-2026")
    )
  })

  it("clicking Delete opens the confirm prompt (non-previewable file)", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.detail(SLUG, "f1", {
        id: "f1",
        title: "Archive",
        category: "other",
        type: "archive",
        path: "stuff",
        ext: ".zip",
        mime_type: "application/zip",
      })
    )
    renderSheet("f1")
    const deleteBtn = await screen.findByTestId("file-detail-delete")
    await user.click(deleteBtn)
    expect(await screen.findByTestId("confirm-dialog")).toBeInTheDocument()
    expect(screen.getByTestId("confirm-accept")).toBeInTheDocument()
  })

  it("clicking Edit calls onEdit with the file id", async () => {
    const user = userEvent.setup()
    const onEdit = vi.fn()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.detail(SLUG, "f1", {
        id: "f1",
        title: "X",
        category: "documents",
        type: "document",
        path: "x",
        ext: ".pdf",
        mime_type: "application/pdf",
      })
    )
    renderSheet("f1", onEdit)
    await waitFor(() => expect(screen.getByTestId("file-detail-edit")).toBeInTheDocument())
    await user.click(screen.getByTestId("file-detail-edit"))
    expect(onEdit).toHaveBeenCalledWith("f1")
  })

  it("wires a fullscreen affordance on the inline PDF preview (#1963)", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.detail(
        SLUG,
        "f1",
        {
          id: "f1",
          title: "Manual",
          category: "documents",
          type: "document",
          path: "manual",
          ext: ".pdf",
          mime_type: "application/pdf",
        },
        { url: "https://cdn.example/manual.pdf" }
      )
    )
    renderSheet("f1")
    // The inline PdfViewer's toolbar surfaces the fullscreen button because
    // FileDetailSheet passes onRequestFullscreen…
    expect(await screen.findByTestId("pdf-viewer-fullscreen")).toBeInTheDocument()
    // …and the fullscreen PDF dialog stays closed until it's used.
    expect(screen.queryByTestId("file-detail-pdf-fullscreen")).not.toBeInTheDocument()
  })

  it("'Open in new tab' targets the inline URL while Download keeps the attachment URL (#1962)", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.detail(
        SLUG,
        "f1",
        {
          id: "f1",
          title: "Receipt",
          category: "documents",
          type: "document",
          path: "rec",
          ext: ".pdf",
          mime_type: "application/pdf",
        },
        {
          url: "https://cdn.example/rec.pdf?disposition=attachment",
          inline_url: "https://cdn.example/rec.pdf?disposition=inline",
        }
      )
    )
    renderSheet("f1")
    const open = await screen.findByTestId("file-detail-open")
    expect(open).toHaveAttribute("href", "https://cdn.example/rec.pdf?disposition=inline")
    expect(open).toHaveAttribute("target", "_blank")
    const download = screen.getByTestId("file-detail-download")
    expect(download).toHaveAttribute("href", "https://cdn.example/rec.pdf?disposition=attachment")
    expect(download).toHaveAttribute("download")
  })

  it("omits Open when there is no inline URL", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.detail(
        SLUG,
        "f1",
        {
          id: "f1",
          title: "Receipt",
          category: "documents",
          type: "document",
          path: "rec",
          ext: ".pdf",
          mime_type: "application/pdf",
        },
        { url: "https://cdn.example/rec.pdf" }
      )
    )
    renderSheet("f1")
    expect(await screen.findByTestId("file-detail-download")).toHaveAttribute(
      "href",
      "https://cdn.example/rec.pdf"
    )
    expect(screen.queryByTestId("file-detail-open")).toBeNull()
  })

  it("removes Open when a signed image cannot be displayed", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.detail(
        SLUG,
        "f1",
        { id: "f1", mime_type: "image/png" },
        { url: "/download", inline_url: "/inline" }
      )
    )
    renderSheet()
    fireEvent.error(await screen.findByTestId("file-preview-image"))
    expect(screen.getByTestId("file-detail-no-preview")).toBeVisible()
    expect(screen.queryByTestId("file-detail-open")).toBeNull()
    expect(screen.getByTestId("file-detail-download")).toHaveAttribute("href", "/download")
  })

  it.each(["image/svg+xml", "image/png"])(
    "offers Download only for %s without a usable inline preview",
    async (mime) => {
      server.use(
        ...groupHandlers.list(groupFixture),
        ...fileHandlers.detail(
          SLUG,
          "f1",
          { id: "f1", mime_type: mime },
          { url: "/download", inline_url: mime === "image/svg+xml" ? "/inline" : undefined }
        )
      )
      renderSheet()
      expect(await screen.findByTestId("file-detail-no-preview")).toBeVisible()
      expect(screen.queryByTestId("file-detail-open")).toBeNull()
      expect(screen.getByTestId("file-detail-download")).toHaveAttribute("href", "/download")
    }
  )

  it.each(["image/jpeg", "image/png"])(
    "opens the inline %s in the sheet, viewer and new tab",
    async (mime) => {
      const user = userEvent.setup()
      server.use(
        ...groupHandlers.list(groupFixture),
        ...fileHandlers.detail(
          SLUG,
          "f1",
          {
            id: "f1",
            title: "Living room",
            category: "images",
            type: "image",
            path: "photo-livingroom",
            ext: ".jpg",
            mime_type: mime,
          },
          {
            url: "https://cdn.example/photo-livingroom.jpg",
            inline_url: "https://cdn.example/inline",
          }
        )
      )
      renderSheet("f1")
      const trigger = await screen.findByTestId("file-preview-image-trigger")
      expect(screen.getByTestId("file-preview-image")).toHaveAttribute(
        "src",
        "https://cdn.example/inline"
      )
      expect(screen.getByTestId("file-detail-open")).toHaveAttribute(
        "href",
        "https://cdn.example/inline"
      )
      expect(screen.queryByTestId("file-image-viewer")).not.toBeInTheDocument()
      await user.click(trigger)
      // The viewer (a stacked Radix Dialog) portals to document.body so it
      // paints above the Sheet; screen queries the whole document, so it's
      // found here.
      expect(await screen.findByTestId("file-image-viewer")).toBeInTheDocument()
      expect(screen.getByTestId("image-viewer-img")).toHaveAttribute(
        "src",
        "https://cdn.example/inline"
      )
      expect(screen.getByTestId("image-viewer-open")).toHaveAttribute(
        "href",
        "https://cdn.example/inline"
      )
      expect(screen.getByTestId("image-viewer-download")).toHaveAttribute(
        "href",
        "https://cdn.example/photo-livingroom.jpg"
      )
    }
  )
})
