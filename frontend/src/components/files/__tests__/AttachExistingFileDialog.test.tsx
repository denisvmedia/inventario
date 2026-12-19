import { beforeEach, describe, expect, it, vi } from "vitest"
import { http, HttpResponse } from "msw"
import { onlineManager } from "@tanstack/react-query"
import { Route } from "react-router-dom"
import { act, fireEvent, screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"

import { AttachExistingFileDialog } from "@/components/files/AttachExistingFileDialog"
import { GroupProvider } from "@/features/group/GroupContext"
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

const files = [
  {
    id: "receipt",
    attributes: {
      title: "Store receipt",
      category: "documents",
      links: [{ id: "l1", entity_type: "commodity", entity_id: "tv", entity_name: "TV" }],
    },
  },
  {
    id: "manual",
    attributes: {
      title: "Soundbar manual",
      category: "documents",
      links: [{ id: "l2", entity_type: "commodity", entity_id: "soundbar" }],
    },
  },
  { id: "loose", attributes: { title: "Loose scan", category: "other", links: [] } },
]

function renderDialog(onUpload = vi.fn()) {
  setAccessToken("good-token")
  return renderWithProviders({
    initialPath: `/g/${SLUG}/commodities/soundbar`,
    routes: (
      <Route
        path="/g/:groupSlug/commodities/:id"
        element={
          <GroupProvider>
            <AttachExistingFileDialog
              open
              onUpload={onUpload}
              onOpenChange={() => {}}
              entity={{ type: "commodity", id: "soundbar", name: "Soundbar" }}
            />
          </GroupProvider>
        }
      />
    ),
  })
}

function makeFiles(count: number) {
  return Array.from({ length: count }, (_, i) => ({
    id: String(i + 1),
    attributes: { title: `Receipt ${i + 1}`, path: `Store ${i + 1}`, ext: ".pdf", links: [] },
  }))
}

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
})

describe("<AttachExistingFileDialog />", () => {
  it("lists the group's files and marks the ones already attached here", async () => {
    server.use(...groupHandlers.list(groupFixture), ...fileHandlers.list(SLUG, files))
    renderDialog()
    expect(
      await screen.findByRole("heading", { name: /attach an existing file to soundbar/i })
    ).toBeInTheDocument()
    const receiptRow = await screen.findByTestId("attach-existing-row-receipt")
    expect(receiptRow).toHaveTextContent("TV")
    // Without a name the row falls back to the kind of entity.
    expect(screen.getByTestId("attach-existing-row-manual")).toHaveTextContent("Item")
    expect(screen.getByTestId("attach-existing-attach-receipt")).toBeEnabled()
    // Already attached to this item: no Attach button.
    expect(screen.queryByTestId("attach-existing-attach-manual")).not.toBeInTheDocument()
    expect(screen.getByTestId("attach-existing-row-manual")).toHaveTextContent("Attached")
    expect(screen.getByTestId("attach-existing-row-loose")).toHaveTextContent(
      "Not attached to anything"
    )
  })

  it("attaches the chosen file to the entity", async () => {
    const bodies: Array<Record<string, unknown>> = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.list(SLUG, files),
      ...fileHandlers.attach(SLUG, "receipt", { onBody: (attrs) => bodies.push(attrs) })
    )
    const user = userEvent.setup()
    renderDialog()
    await user.click(await screen.findByTestId("attach-existing-attach-receipt"))
    await waitFor(() => expect(bodies).toHaveLength(1))
    // No meta: the BE puts the file in the entity's default bucket.
    expect(bodies[0]).toEqual({ entity_type: "commodity", entity_id: "soundbar" })
  })

  it("previews a specific file by keyboard without linking it and preserves selection across layouts", async () => {
    const link = vi.fn()
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.list(
        SLUG,
        ["1", "2"].map((id) => ({
          id,
          attributes: {
            title: "Receipt",
            path: "receipt-" + id,
            ext: ".png",
            mime_type: "image/png",
            size_bytes: 128,
          },
        })),
        {
          signed_urls: {
            "2": { url: "/download", inline_url: "/image", thumbnails: { medium: "/thumbnail" } },
          },
        }
      ),
      ...fileHandlers.attach(SLUG, "2", { onBody: link })
    )
    renderDialog()
    const open = await screen.findByRole("button", { name: /preview receipt · receipt-2.png/i })
    const thumb = open.querySelector("img")!
    expect(thumb).toHaveAttribute("src", "/thumbnail")
    fireEvent.error(thumb)
    expect(open.querySelector("img")).toBeNull()
    open.focus()
    await user.keyboard(" ")
    expect(await screen.findByRole("img", { name: "receipt-2.png" })).toHaveAttribute(
      "src",
      "/image"
    )
    await user.click(screen.getByTestId("attach-existing-expand"))
    await user.keyboard("{Escape}")
    expect(screen.getByTestId("attach-existing-preview")).toHaveTextContent("Soundbar")
    await user.keyboard("{Escape}")
    await waitFor(() => expect(open).toHaveFocus())
    await user.click(screen.getByTestId("attach-existing-view-list"))
    expect(screen.getByTestId("attach-existing-row-2")).toHaveAttribute("aria-current", "true")
    open.focus()
    await user.keyboard("{Enter}")
    const preview = await screen.findByTestId("attach-existing-preview")
    await user.click(within(preview).getByRole("button", { name: "Close" }))
    await waitFor(() => expect(open).toHaveFocus())
    expect(link).not.toHaveBeenCalled()
  })

  it("attaches from the preview and shows the refreshed link", async () => {
    const bodies: Array<Record<string, unknown>> = []
    let attached = false
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.attach(SLUG, "photo", {
        onBody: (attrs) => {
          bodies.push(attrs)
          attached = true
        },
      }),
      http.get(apiUrl(`/g/${SLUG}/files`), () => {
        const links = attached ? [{ entity_type: "commodity", entity_id: "soundbar" }] : []
        return HttpResponse.json({
          data: [{ id: "photo", path: "photo", ext: ".png", mime_type: "image/png", links }],
          // Every list request signs new URLs.
          meta: {
            total: 1,
            signed_urls: { photo: { url: "/download", inline_url: `/image?v=${bodies.length}` } },
          },
        })
      })
    )
    const user = userEvent.setup()
    renderDialog()
    await user.click(await screen.findByTestId("attach-existing-preview-photo"))
    const preview = await screen.findByTestId("attach-existing-preview")
    const action = within(preview).getByTestId("attach-existing-preview-attach")
    await user.click(action)
    const status = await within(preview).findByTestId("attach-existing-preview-attached")
    expect(bodies).toEqual([{ entity_type: "commodity", entity_id: "soundbar" }])
    expect(status).toHaveTextContent("Attached")
    expect(status).toHaveFocus()
    expect(within(preview).queryByTestId("attach-existing-preview-attach")).toBeNull()
    // The preview keeps the image it opened with.
    expect(within(preview).getByRole("img", { name: "photo.png" })).toHaveAttribute(
      "src",
      "/image?v=0"
    )
    expect(screen.queryByTestId("attach-existing-attach-photo")).toBeNull()
    expect(screen.getByTestId("attach-existing-row-photo")).toHaveTextContent("Attached")
  })

  it("starts the preview on Fullscreen so Enter does not attach", async () => {
    const link = vi.fn()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.list(
        SLUG,
        [{ id: "photo", attributes: { path: "photo", ext: ".png", mime_type: "image/png" } }],
        { signed_urls: { photo: { url: "/download", inline_url: "/image" } } }
      ),
      ...fileHandlers.attach(SLUG, "photo", { onBody: link })
    )
    const user = userEvent.setup()
    renderDialog()
    ;(await screen.findByTestId("attach-existing-preview-photo")).focus()
    await user.keyboard("{Enter}")
    const preview = await screen.findByTestId("attach-existing-preview")
    const expand = within(preview).getByTestId("attach-existing-expand")
    await waitFor(() => expect(expand).toHaveFocus())
    expect(within(preview).getByTestId("attach-existing-preview-attach")).not.toHaveFocus()
    await user.keyboard("{Enter}")
    expect(expand).toHaveTextContent("Exit fullscreen")
    expect(within(preview).getByTestId("attach-existing-preview-attach")).toBeEnabled()
    expect(link).not.toHaveBeenCalled()
  })

  it("shows Attached in the preview of a file attached here", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.list(
        SLUG,
        [
          {
            id: "photo",
            attributes: {
              path: "photo",
              ext: ".png",
              mime_type: "image/png",
              links: [{ id: "l1", entity_type: "commodity", entity_id: "soundbar" }],
            },
          },
        ],
        { signed_urls: { photo: { url: "/download", inline_url: "/image" } } }
      )
    )
    const user = userEvent.setup()
    renderDialog()
    await user.click(await screen.findByTestId("attach-existing-preview-photo"))
    const preview = await screen.findByTestId("attach-existing-preview")
    expect(within(preview).getByTestId("attach-existing-preview-attached")).toHaveTextContent(
      "Attached"
    )
    expect(within(preview).queryByTestId("attach-existing-preview-attach")).toBeNull()
  })

  it("disables the preview's Attach while attaching and stays open when the file leaves the page", async () => {
    let attached = false
    let release!: () => void
    const answered = new Promise<void>((resolve) => {
      release = resolve
    })
    const photo = { id: "photo", path: "photo", ext: ".png", mime_type: "image/png" }
    server.use(
      ...groupHandlers.list(groupFixture),
      http.post(apiUrl(`/g/${SLUG}/files/photo/links`), async () => {
        await answered
        attached = true
        return HttpResponse.json(
          {
            id: "photo",
            attributes: { links: [{ id: "l1", entity_type: "commodity", entity_id: "soundbar" }] },
          },
          { status: 201 }
        )
      }),
      // Attached files rank after the others: the photo moves to page 2.
      http.get(apiUrl(`/g/${SLUG}/files`), () =>
        HttpResponse.json({
          data: attached ? [{ id: "other", title: "Other" }] : [photo],
          meta: {
            total: attached ? 21 : 1,
            signed_urls: { photo: { url: "/download", inline_url: "/image" } },
          },
        })
      )
    )
    const user = userEvent.setup()
    renderDialog()
    await user.click(await screen.findByTestId("attach-existing-preview-photo"))
    const preview = await screen.findByTestId("attach-existing-preview")
    const action = within(preview).getByTestId("attach-existing-preview-attach")
    await user.click(action)
    await waitFor(() => expect(action).toBeDisabled())
    release()
    expect(await within(preview).findByTestId("attach-existing-preview-attached")).toHaveFocus()
    expect(await screen.findByTestId("attach-existing-row-other")).toBeInTheDocument()
    expect(screen.getByTestId("attach-existing-preview")).toHaveTextContent("photo.png")
    await user.keyboard("{Escape}")
    await waitFor(() => expect(screen.getByTestId("attach-existing-results")).toHaveFocus())
  })

  it("leaves the focus on the preview when the file was clicked during the attach", async () => {
    let attached = false
    let release!: () => void
    const answered = new Promise<void>((resolve) => {
      release = resolve
    })
    server.use(
      ...groupHandlers.list(groupFixture),
      http.post(apiUrl(`/g/${SLUG}/files/photo/links`), async () => {
        await answered
        attached = true
        return HttpResponse.json({ id: "photo", attributes: {} }, { status: 201 })
      }),
      http.get(apiUrl(`/g/${SLUG}/files`), () =>
        HttpResponse.json({
          data: [
            {
              id: "photo",
              path: "photo",
              ext: ".png",
              mime_type: "image/png",
              links: attached ? [{ entity_type: "commodity", entity_id: "soundbar" }] : [],
            },
          ],
          meta: { total: 1, signed_urls: { photo: { url: "/download", inline_url: "/image" } } },
        })
      )
    )
    const user = userEvent.setup()
    renderDialog()
    await user.click(await screen.findByTestId("attach-existing-preview-photo"))
    const preview = await screen.findByTestId("attach-existing-preview")
    await user.click(within(preview).getByTestId("attach-existing-preview-attach"))
    // A click on the file itself focuses the dialog.
    await user.click(within(preview).getByRole("img", { name: "photo.png" }))
    expect(preview).toHaveFocus()
    release()
    expect(await within(preview).findByTestId("attach-existing-preview-attached")).not.toHaveFocus()
    expect(preview).toHaveFocus()
  })

  it("shows a retry on a broken preview while retaining a readable filename", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.list(
        SLUG,
        [
          {
            id: "scan",
            attributes: { path: "scan", ext: ".tiff", mime_type: "image/tiff", category: "images" },
          },
          {
            id: "photo",
            attributes: { path: "photo", ext: ".jpg", mime_type: "image/jpeg", category: "images" },
          },
        ],
        { signed_urls: { photo: { url: "/download", inline_url: "/image" } } }
      ),
      ...fileHandlers.detail(
        SLUG,
        "photo",
        { path: "photo", ext: ".jpg", mime_type: "image/jpeg", category: "images" },
        { url: "/download", inline_url: "/image?signed=2" }
      )
    )
    renderDialog()
    expect(await screen.findByTestId("attach-existing-row-scan")).toHaveTextContent("No preview")
    expect(screen.queryByTestId("attach-existing-preview-scan")).toBeNull()
    await user.click(screen.getByTestId("attach-existing-preview-photo"))
    fireEvent.error(await screen.findByRole("img", { name: "photo.jpg" }))
    const preview = screen.getByTestId("attach-existing-preview")
    expect(preview).toHaveTextContent("photo.jpg")
    await user.click(within(preview).getByRole("button", { name: "Try again" }))
    expect(await within(preview).findByRole("img", { name: "photo.jpg" })).toHaveAttribute(
      "src",
      "/image?signed=2"
    )
  })

  it("retries a file that left the page by asking for it by ID", async () => {
    let attached = false
    const photo = { id: "photo", path: "photo", ext: ".png", mime_type: "image/png" }
    const links = [{ id: "l1", entity_type: "commodity", entity_id: "soundbar" }]
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.attach(SLUG, "photo", {
        onBody: () => {
          attached = true
        },
      }),
      // Attached files rank after the others: the photo moves to page 2.
      http.get(apiUrl(`/g/${SLUG}/files`), () =>
        HttpResponse.json({
          data: attached ? [{ id: "other", title: "Other" }] : [photo],
          meta: {
            total: attached ? 21 : 1,
            signed_urls: { photo: { url: "/download", inline_url: "/image" } },
          },
        })
      ),
      ...fileHandlers.detail(
        SLUG,
        "photo",
        { ...photo, links },
        { url: "/download", inline_url: "/image?signed=2" }
      )
    )
    const user = userEvent.setup()
    renderDialog()
    await user.click(await screen.findByTestId("attach-existing-preview-photo"))
    const preview = await screen.findByTestId("attach-existing-preview")
    await user.click(within(preview).getByTestId("attach-existing-preview-attach"))
    await within(preview).findByTestId("attach-existing-preview-attached")
    await screen.findByTestId("attach-existing-row-other")
    fireEvent.error(within(preview).getByRole("img", { name: "photo.png" }))
    await user.click(within(preview).getByRole("button", { name: "Try again" }))
    expect(await within(preview).findByRole("img", { name: "photo.png" })).toHaveAttribute(
      "src",
      "/image?signed=2"
    )
    expect(within(preview).getByTestId("attach-existing-preview-attached")).toBeInTheDocument()
  })

  it("keeps Try again disabled while an attach runs", async () => {
    let release!: () => void
    const answered = new Promise<void>((resolve) => {
      release = resolve
    })
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.list(
        SLUG,
        [{ id: "photo", attributes: { path: "photo", ext: ".png", mime_type: "image/png" } }],
        { signed_urls: { photo: { url: "/download", inline_url: "/image" } } }
      ),
      http.post(apiUrl(`/g/${SLUG}/files/photo/links`), async () => {
        await answered
        return HttpResponse.json({ id: "photo", attributes: {} }, { status: 201 })
      })
    )
    const user = userEvent.setup()
    renderDialog()
    await user.click(await screen.findByTestId("attach-existing-preview-photo"))
    const preview = await screen.findByTestId("attach-existing-preview")
    await user.click(within(preview).getByTestId("attach-existing-preview-attach"))
    fireEvent.error(within(preview).getByRole("img", { name: "photo.png" }))
    const retry = within(preview).getByRole("button", { name: "Try again" })
    expect(retry).toBeDisabled()
    release()
    await waitFor(() => expect(retry).toBeEnabled())
  })

  it("shows a link added elsewhere after Try again while the row is on the page", async () => {
    let linked = false
    let lists = 0
    const photo = { id: "photo", path: "photo", ext: ".png", mime_type: "image/png" }
    const links = () =>
      linked ? [{ id: "l1", entity_type: "commodity", entity_id: "soundbar" }] : []
    server.use(
      ...groupHandlers.list(groupFixture),
      // Every list request signs new URLs.
      http.get(apiUrl(`/g/${SLUG}/files`), () => {
        lists += 1
        return HttpResponse.json({
          data: [{ ...photo, links: links() }],
          meta: {
            total: 1,
            signed_urls: { photo: { url: "/download", inline_url: `/image?list=${lists}` } },
          },
        })
      }),
      http.get(apiUrl(`/g/${SLUG}/files/photo`), () =>
        HttpResponse.json({
          id: "photo",
          type: "files",
          attributes: { ...photo, links: links() },
          meta: { signed_urls: { photo: { url: "/download", inline_url: "/image?signed=2" } } },
        })
      )
    )
    const user = userEvent.setup()
    renderDialog()
    await user.click(await screen.findByTestId("attach-existing-preview-photo"))
    const preview = await screen.findByTestId("attach-existing-preview")
    expect(within(preview).getByTestId("attach-existing-preview-attach")).toBeInTheDocument()
    // Someone else attaches the file to the item meanwhile.
    linked = true
    fireEvent.error(within(preview).getByRole("img", { name: "photo.png" }))
    await user.click(within(preview).getByRole("button", { name: "Try again" }))
    expect(await within(preview).findByTestId("attach-existing-preview-attached")).toBeVisible()
    expect(within(preview).queryByTestId("attach-existing-preview-attach")).toBeNull()
    expect(screen.getByTestId("attach-existing-row-photo")).toHaveTextContent("Attached")
    // The preview keeps the URL its retry signed, not the list's newer one.
    expect(lists).toBe(2)
    expect(within(preview).getByRole("img", { name: "photo.png" })).toHaveAttribute(
      "src",
      "/image?signed=2"
    )
  })

  it("disables Attach on the card and in the preview while offline", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.list(
        SLUG,
        [{ id: "photo", attributes: { path: "photo", ext: ".png", mime_type: "image/png" } }],
        { signed_urls: { photo: { url: "/download", inline_url: "/image" } } }
      )
    )
    const user = userEvent.setup()
    renderDialog()
    const card = await screen.findByTestId("attach-existing-attach-photo")
    expect(card).toBeEnabled()
    try {
      act(() => onlineManager.setOnline(false))
      expect(card).toBeDisabled()
      await user.click(screen.getByTestId("attach-existing-preview-photo"))
      const preview = await screen.findByTestId("attach-existing-preview")
      expect(within(preview).getByTestId("attach-existing-preview-attach")).toBeDisabled()
    } finally {
      act(() => onlineManager.setOnline(true))
    }
    await waitFor(() => expect(screen.getByTestId("attach-existing-preview-attach")).toBeEnabled())
    expect(card).toBeEnabled()
  })

  it("keeps the preview and its retried file when the page fails to load again", async () => {
    let lists = 0
    let attached = false
    const photo = { id: "photo", path: "photo", ext: ".png", mime_type: "image/png" }
    const links = () =>
      attached ? [{ id: "l1", entity_type: "commodity", entity_id: "soundbar" }] : []
    server.use(
      ...groupHandlers.list(groupFixture),
      // Only the first page request succeeds.
      http.get(apiUrl(`/g/${SLUG}/files`), () => {
        lists += 1
        if (lists > 1) return new HttpResponse(null, { status: 500 })
        return HttpResponse.json({
          data: [{ ...photo, links: [] }],
          meta: { total: 1, signed_urls: { photo: { url: "/download", inline_url: "/image" } } },
        })
      }),
      http.get(apiUrl(`/g/${SLUG}/files/photo`), () =>
        HttpResponse.json({
          id: "photo",
          type: "files",
          attributes: { ...photo, links: links() },
          meta: { signed_urls: { photo: { url: "/download", inline_url: "/image?signed=2" } } },
        })
      ),
      ...fileHandlers.attach(SLUG, "photo", {
        onBody: () => {
          attached = true
        },
      })
    )
    const user = userEvent.setup()
    renderDialog()
    await user.click(await screen.findByTestId("attach-existing-preview-photo"))
    const preview = await screen.findByTestId("attach-existing-preview")
    fireEvent.error(within(preview).getByRole("img", { name: "photo.png" }))
    await user.click(within(preview).getByRole("button", { name: "Try again" }))
    // The page shows its own error and retry behind the preview.
    expect(await screen.findByText("Couldn’t load files.")).toBeInTheDocument()
    expect(lists).toBe(2)
    expect(screen.getByTestId("attach-existing-preview")).toBe(preview)
    expect(within(preview).getByRole("img", { name: "photo.png" })).toHaveAttribute(
      "src",
      "/image?signed=2"
    )
    // An attach still shows its result while the page keeps failing.
    await user.click(within(preview).getByTestId("attach-existing-preview-attach"))
    expect(await within(preview).findByTestId("attach-existing-preview-attached")).toBeVisible()
    expect(lists).toBe(3)
  })

  it("drops a retry answer once its preview has closed or another has opened", async () => {
    const gates: Array<() => void> = []
    let answered = 0
    const image = (id: string) => ({
      id,
      attributes: { path: id, ext: ".png", mime_type: "image/png" },
    })
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.list(SLUG, [image("photo"), image("other")], {
        signed_urls: {
          photo: { url: "/download", inline_url: "/photo" },
          other: { url: "/download", inline_url: "/other" },
        },
      }),
      http.get(apiUrl(`/g/${SLUG}/files/photo`), async () => {
        await new Promise<void>((resolve) => gates.push(resolve))
        answered += 1
        return HttpResponse.json({
          id: "photo",
          type: "files",
          attributes: image("photo").attributes,
          meta: { signed_urls: { photo: { url: "/download", inline_url: "/photo?signed=2" } } },
        })
      })
    )
    const user = userEvent.setup()
    renderDialog()
    async function show(id: string) {
      await user.click(await screen.findByTestId(`attach-existing-preview-${id}`))
      return screen.findByTestId("attach-existing-preview")
    }
    async function retryAndClose(count: number) {
      const preview = await show("photo")
      fireEvent.error(within(preview).getByRole("img", { name: "photo.png" }))
      await user.click(within(preview).getByRole("button", { name: "Try again" }))
      await waitFor(() => expect(gates).toHaveLength(count))
      await user.click(within(preview).getByRole("button", { name: "Close" }))
      expect(screen.queryByTestId("attach-existing-preview")).toBeNull()
    }
    async function answer(count: number) {
      gates[count - 1]()
      await waitFor(() => expect(answered).toBe(count))
      await act(() => new Promise((resolve) => setTimeout(resolve, 20)))
    }

    await retryAndClose(1)
    await answer(1)
    expect(screen.queryByTestId("attach-existing-preview")).toBeNull()

    await retryAndClose(2)
    await show("other")
    await answer(2)
    const preview = screen.getByTestId("attach-existing-preview")
    expect(preview).toHaveTextContent("other.png")
    expect(preview).not.toHaveTextContent("photo.png")
  })

  it("offers a direct upload for an empty library", async () => {
    const user = userEvent.setup()
    const upload = vi.fn()
    server.use(...groupHandlers.list(groupFixture), ...fileHandlers.list(SLUG, []))
    renderDialog(upload)
    await user.click(await screen.findByTestId("attach-existing-upload"))
    expect(upload).toHaveBeenCalledOnce()
  })

  it("clears a miss without offering upload or an unsupported preview", async () => {
    const user = userEvent.setup()
    server.use(...groupHandlers.list(groupFixture), ...fileHandlers.list(SLUG, files))
    renderDialog()
    expect(await screen.findByTestId("attach-existing-row-loose")).toHaveTextContent("No preview")
    await user.type(screen.getByTestId("attach-existing-search"), "no matches")
    await screen.findByText("No files match.")
    expect(screen.queryByTestId("attach-existing-upload")).not.toBeInTheDocument()
    await user.click(screen.getByRole("button", { name: "Clear search" }))
    expect(await screen.findByTestId("attach-existing-row-loose")).toBeInTheDocument()
  })

  it("searches the group's files", async () => {
    server.use(...groupHandlers.list(groupFixture), ...fileHandlers.list(SLUG, files))
    const user = userEvent.setup()
    renderDialog()
    await screen.findByTestId("attach-existing-row-receipt")
    await user.type(screen.getByTestId("attach-existing-search"), "loose")
    await waitFor(() =>
      expect(screen.queryByTestId("attach-existing-row-receipt")).not.toBeInTheDocument()
    )
    expect(await screen.findByTestId("attach-existing-row-loose")).toBeInTheDocument()
  })

  it.each([0, 20, 21, 41, 161])("can reach the end of %i files by keyboard", async (count) => {
    server.use(...groupHandlers.list(groupFixture), ...fileHandlers.list(SLUG, makeFiles(count)))
    const user = userEvent.setup()
    renderDialog()
    if (count === 0) {
      expect(await screen.findByTestId("attach-existing-empty")).toHaveTextContent(
        "Files library is empty"
      )
    } else {
      expect(await screen.findByTestId("attach-existing-row-1")).toHaveTextContent("Store 1.pdf")
      if (count > 20) {
        const last = Math.ceil(count / 20)
        const page = screen.getByTestId(`attach-existing-pagination-page-${last}`)
        page.focus()
        await user.keyboard("{Enter}")
        expect(await screen.findByTestId(`attach-existing-row-${count}`)).toBeInTheDocument()
        expect(screen.getByRole("button", { name: "Next page" })).toBeDisabled()
        expect(screen.getByTestId(`attach-existing-pagination-page-${last}`)).toHaveAttribute(
          "aria-current",
          "page"
        )
      }
      expect(screen.getByRole("status")).toHaveTextContent(`${count} of ${count} End of results.`)
    }
    if (count <= 20)
      expect(screen.queryByTestId("attach-existing-pagination")).not.toBeInTheDocument()
  })

  it("resets the page immediately while typing and pages the new results", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.list(SLUG, [...makeFiles(41), ...files])
    )
    const user = userEvent.setup()
    renderDialog()
    await user.click(await screen.findByTestId("attach-existing-pagination-page-3"))
    await screen.findByTestId("attach-existing-attach-41")
    await user.type(screen.getByTestId("attach-existing-search"), "receipt")
    expect(screen.queryByTestId("attach-existing-attach-41")).not.toBeInTheDocument()
    expect(await screen.findByText("1–20 of 42")).toBeInTheDocument()
    await user.click(screen.getByRole("button", { name: "Next page" }))
    expect(await screen.findByText("21–40 of 42")).toBeInTheDocument()
    expect(screen.getByTestId("attach-existing-row-21")).toBeInTheDocument()
    expect(screen.queryByTestId("attach-existing-row-20")).not.toBeInTheDocument()
  })

  it("blocks reattaching a cached browse result while the link refreshes", async () => {
    let attached = false
    let release!: () => void
    const refreshed = new Promise<void>((resolve) => {
      release = resolve
    })
    server.use(
      ...groupHandlers.list(groupFixture),
      ...fileHandlers.attach(SLUG, "receipt", {
        onBody: () => {
          attached = true
        },
      }),
      http.get(apiUrl(`/g/${SLUG}/files`), async ({ request }) => {
        if (attached && !new URL(request.url).searchParams.has("search")) await refreshed
        const links = attached ? [{ entity_type: "commodity", entity_id: "soundbar" }] : []
        return HttpResponse.json({
          data: [{ id: "receipt", title: "Store receipt", links }],
          meta: { total: 1 },
        })
      })
    )
    const user = userEvent.setup()
    renderDialog()
    const input = screen.getByTestId("attach-existing-search")
    const action = "attach-existing-attach-receipt"
    await screen.findByTestId(action)
    await user.type(input, "receipt")
    await user.click(await screen.findByTestId(action))
    await screen.findByText("Attached")
    await user.clear(input)
    try {
      expect(await screen.findByTestId(action)).toBeDisabled()
    } finally {
      release()
    }
    expect(await screen.findByText("Attached")).toBeInTheDocument()
    expect(screen.queryByTestId(action)).not.toBeInTheDocument()
  })

  it("retries the failed page without offering stale actions", async () => {
    let failed = false
    server.use(
      ...groupHandlers.list(groupFixture),
      http.get(apiUrl(`/g/${SLUG}/files`), ({ request }) => {
        const params = new URL(request.url).searchParams
        if (params.get("picker") !== "true") return HttpResponse.json({ data: [] })
        const second = params.get("page") === "2"
        if (second && !failed) {
          failed = true
          return new HttpResponse(null, { status: 500 })
        }
        return HttpResponse.json({ data: [{ id: second ? "last" : "first" }], meta: { total: 21 } })
      })
    )
    const user = userEvent.setup()
    renderDialog()
    await user.click(await screen.findByRole("button", { name: "Next page" }))
    expect(await screen.findByText("Couldn’t load files.")).toBeInTheDocument()
    expect(screen.queryByTestId("attach-existing-attach-first")).not.toBeInTheDocument()
    await user.click(screen.getByRole("button", { name: "Try again" }))
    expect(await screen.findByTestId("attach-existing-row-last")).toBeInTheDocument()
  })
})
