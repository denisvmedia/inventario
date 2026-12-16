import { beforeEach, describe, expect, it } from "vitest"
import { http, HttpResponse } from "msw"
import { Route } from "react-router-dom"
import { screen, waitFor } from "@testing-library/react"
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

function renderDialog() {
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
        "No files match."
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
