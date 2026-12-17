import { screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { axe } from "jest-axe"
import { http, HttpResponse } from "msw"
import { Route } from "react-router-dom"
import { beforeAll, beforeEach, describe, expect, it } from "vitest"

import { GroupProvider } from "@/features/group/GroupContext"
import { ConfirmProvider } from "@/hooks/useConfirm"
import { initI18n } from "@/i18n"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import { createQueryClient } from "@/lib/query-client"
import { TagsListPage } from "@/pages/tags/TagsListPage"
import { toastSpies } from "@/test/global-mocks"
import { apiUrl, groupHandlers, memberHandlers, tagHandlers } from "@/test/handlers"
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
})

function renderPage(opts: { queryClient?: ReturnType<typeof createQueryClient> } = {}) {
  return renderWithProviders({
    withAuth: true,
    queryClient: opts.queryClient,
    initialPath: `/g/${SLUG}/tags`,
    routes: (
      <Route
        path="/g/:groupSlug/tags"
        element={
          <ConfirmProvider>
            <GroupProvider>
              <main>
                <WhenRoleKnown>
                  <TagsListPage />
                </WhenRoleKnown>
              </main>
            </GroupProvider>
          </ConfirmProvider>
        }
      />
    ),
  })
}

// The page offers write actions by the caller's role. Every test runs as
// the group's owner unless it registers another role with
// memberHandlers.asRole before rendering.
beforeEach(() => {
  server.use(...memberHandlers.asRole("g1", "owner"))
})

function seed() {
  server.use(
    ...groupHandlers.list(groupFixture),
    ...tagHandlers.stats(SLUG, {
      tags_total: 3,
      commodity_tags_total: 2,
      file_tags_total: 1,
      items_tagged: 5,
      items_untagged: 1,
      files_tagged: 3,
      files_untagged: 2,
    }),
    ...tagHandlers.list(SLUG, [
      {
        id: "t1",
        slug: "kitchen",
        label: "Kitchen",
        color: "amber",
        meta: { usage: { commodities: 2, files: 0 } },
      },
      {
        id: "t2",
        slug: "garden",
        label: "Garden",
        color: "green",
        meta: { usage: { commodities: 0, files: 0 } },
      },
    ])
  )
}

describe("<TagsListPage />", () => {
  it("renders the commodity stats bar (default view) with values from /tags/stats", async () => {
    seed()
    renderPage()
    // The top bar and the browser tab name the page.
    await waitFor(() => expect(document.title).toBe("Tags · Inventario"))
    await waitFor(() =>
      expect(screen.getByTestId("tags-stats-commodity-tags-total")).toHaveTextContent("2")
    )
    expect(screen.getByTestId("tags-stats-items-tagged")).toHaveTextContent("5")
    expect(screen.getByTestId("tags-stats-items-untagged")).toHaveTextContent("1")
    // File tiles belong to the file-tags view only.
    expect(screen.queryByTestId("tags-stats-files-tagged")).not.toBeInTheDocument()
  })

  it("renders one row per tag with the inline usage block", async () => {
    seed()
    renderPage()
    expect(await screen.findByTestId("tag-row-kitchen")).toBeVisible()
    expect(screen.getByTestId("tag-row-kitchen-usage")).toHaveTextContent("2 items")
    expect(screen.getByTestId("tag-row-garden-usage")).toHaveTextContent("0 items")
  })

  it("switches to the file-tags view via the kind toggle", async () => {
    seed()
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("tag-row-kitchen")
    // Default view is the commodity (item-tags) view.
    expect(screen.getByTestId("tags-view-commodity")).toHaveAttribute("aria-pressed", "true")
    await user.click(screen.getByTestId("tags-view-file"))
    // File view swaps the stats tiles to the file-tag set.
    expect(await screen.findByTestId("tags-stats-file-tags-total")).toBeVisible()
    expect(screen.queryByTestId("tags-stats-items-tagged")).not.toBeInTheDocument()
    expect(screen.getByTestId("tags-view-file")).toHaveAttribute("aria-pressed", "true")
  })

  it("links each tag to the list it filters, items or files by view", async () => {
    seed()
    const user = userEvent.setup()
    renderPage()
    expect(await screen.findByTestId("tag-row-kitchen-link")).toHaveAttribute(
      "href",
      `/g/${SLUG}/commodities?inactive=1&tags=kitchen`
    )
    await user.click(screen.getByTestId("tags-view-file"))
    await waitFor(() =>
      expect(screen.getByTestId("tag-row-kitchen-link")).toHaveAttribute(
        "href",
        `/g/${SLUG}/files?tags=kitchen`
      )
    )
  })

  it("uses the complete per-kind totals even when no sample items are available", async () => {
    seed()
    const label = "A".repeat(90)
    const user = userEvent.setup()
    const commodityRequests: string[] = []
    server.use(
      http.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        commodityRequests.push(request.url)
        return HttpResponse.json({ data: [] })
      }),
      http.get(apiUrl(`/g/${SLUG}/tags`), ({ request }) => {
        const params = new URL(request.url).searchParams
        const files = params.get("kind") === "file"
        const usage = files ? { files: 1, commodities: 0 } : { files: 0, commodities: 105 }
        const meta = params.get("include") === "usage" ? { usage } : undefined
        return HttpResponse.json({
          data: [{ id: "t1", slug: "rare", label, color: "amber", meta }],
        })
      })
    )
    renderPage()
    expect(await screen.findByTestId("tag-row-rare-link")).toHaveTextContent(label)
    expect(screen.getByTestId("tag-row-rare-link")).toHaveTextContent("105 items")
    expect(screen.getByRole("button", { name: `Edit tag ${label}` })).toBeVisible()
    await user.click(screen.getByTestId("tags-view-file"))
    await waitFor(() => expect(screen.getByTestId("tag-row-rare-link")).toHaveTextContent("1 file"))
    expect(screen.getByTestId("tag-row-rare-link")).toHaveAttribute(
      "href",
      `/g/${SLUG}/files?tags=rare`
    )
    expect(commodityRequests).toEqual([])
  })

  it("switches scopes and resets the page after paging through a large tag list", async () => {
    seed()
    const user = userEvent.setup()
    server.use(
      http.get(apiUrl(`/g/${SLUG}/tags`), ({ request }) => {
        const params = new URL(request.url).searchParams
        const slug = `${params.get("kind")}-${params.get("page")}`
        return HttpResponse.json({
          data: [{ id: "t1", slug, label: slug, color: "amber" }],
          meta: { total: 101 },
        })
      })
    )
    renderPage()
    await user.click(await screen.findByTestId("tags-pagination-page-2"))
    expect(await screen.findByTestId("tag-row-commodity-2")).toBeVisible()
    await user.click(screen.getByTestId("tags-view-file"))
    expect(await screen.findByTestId("tag-row-file-1")).toBeVisible()
  })

  it("offers a single create action with a scope-specific example before first use", async () => {
    seed()
    server.use(...tagHandlers.list(SLUG, []))
    renderPage()
    expect(await screen.findByTestId("tags-list-empty")).toHaveTextContent("Fragile")
    expect(screen.getAllByTestId("tags-create-button")).toHaveLength(1)
    expect(screen.queryByTestId("tags-sort")).not.toBeInTheDocument()
    expect(screen.queryByTestId("tags-search-input")).not.toBeInTheDocument()
  })

  it("preserves search controls and clears a filtered miss", async () => {
    seed()
    server.use(
      http.get(apiUrl(`/g/${SLUG}/tags`), ({ request }) => {
        const filtered = new URL(request.url).searchParams.has("q")
        return HttpResponse.json({
          data: filtered ? [] : [{ id: "t1", slug: "rare", label: "Rare", color: "amber" }],
        })
      })
    )
    const user = userEvent.setup()
    renderPage()
    await user.type(await screen.findByTestId("tags-search-input"), "absent")
    const miss = await screen.findByTestId("tags-list-empty")
    expect(miss).toHaveTextContent("absent")
    await user.click(within(miss).getByRole("button", { name: "Clear search" }))
    expect(await screen.findByTestId("tag-row-rare")).toBeVisible()
  })

  it("opens the create dialog from the CTA", async () => {
    seed()
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("tag-row-kitchen")
    await user.click(screen.getByTestId("tags-create-button"))
    expect(await screen.findByTestId("tag-form-dialog")).toBeVisible()
  })

  it("expands the inline create row when the toggle is clicked", async () => {
    seed()
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("tag-row-kitchen")
    await user.click(screen.getByTestId("tags-inline-create-toggle"))
    expect(await screen.findByTestId("tags-inline-create")).toBeVisible()
    expect(screen.getByTestId("tags-inline-create-label")).toBeVisible()
    expect(screen.getByTestId("tags-inline-create-save")).toBeVisible()
  })

  it("clears the search input when the clear button is clicked", async () => {
    seed()
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("tag-row-kitchen")
    await user.type(screen.getByTestId("tags-search-input") as HTMLInputElement, "kitchen")
    // The clear button only mounts when the input has a value — its
    // appearance proves the conditional render path; clicking it
    // exercises the setPendingSearch("") branch.
    const clear = await screen.findByTestId("tags-search-clear")
    await user.click(clear)
    // Re-query the input after the click — the URL-debounce effect can
    // re-render the page subtree, which can detach the pre-click element
    // reference even though the visible DOM still shows the new state.
    await waitFor(() => {
      const fresh = screen.getByTestId("tags-search-input") as HTMLInputElement
      expect(fresh.value).toBe("")
    })
  })

  it("rewrites the sort field/order when the sort dropdown changes", async () => {
    seed()
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("tag-row-kitchen")
    const select = screen.getByTestId("tags-sort") as HTMLSelectElement
    expect(select).toHaveAttribute("data-slot", "native-select")
    expect(select.value).toBe("label.asc")
    await user.selectOptions(select, "usage.desc")
    // The select's value tracks `${urlSort}.${urlOrder}`; after
    // `patchSort` writes to the URL via `useSearchParams`, the
    // component re-renders with the new value.
    await waitFor(() => expect(select.value).toBe("usage.desc"))
  })

  it("submits a new tag through the inline create row", async () => {
    seed()
    server.use(
      ...tagHandlers.create(SLUG, {
        id: "t3",
        slug: "office",
        label: "Office",
        color: "blue",
      })
    )
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("tag-row-kitchen")
    await user.click(screen.getByTestId("tags-inline-create-toggle"))
    const labelInput = await screen.findByTestId("tags-inline-create-label")
    await user.type(labelInput, "Office")
    await user.click(screen.getByTestId("tags-inline-create-save"))
    // POST /tags landed when the input is cleared and the picker resets
    // to the default colour — both happen inside the success branch of
    // onInlineCreate.
    await waitFor(() => {
      expect((labelInput as HTMLInputElement).value).toBe("")
    })
  })

  // The app's global toast reports a 423, so the page adds no second toast
  // with the request URL in it (#3011).
  it("shows one toast when a delete is refused during a currency migration", async () => {
    seed()
    server.use(
      http.delete(apiUrl(`/g/${SLUG}/tags/t2`), () =>
        HttpResponse.json(
          {
            errors: [
              {
                status: "Locked",
                code: "currency_migration.migration_in_progress",
                error: { msg: "a currency migration is running" },
              },
            ],
          },
          { status: 423 }
        )
      )
    )
    const user = userEvent.setup()
    renderPage({ queryClient: createQueryClient() })
    await user.click(await screen.findByTestId("tag-row-garden-delete"))
    await user.click(await screen.findByTestId("confirm-accept"))

    await waitFor(() =>
      expect(toastSpies.error).toHaveBeenCalledWith("Locked while a currency migration is running.")
    )
    expect(toastSpies.error).toHaveBeenCalledTimes(1)
  })

  it("shows the server's reason when a delete is refused", async () => {
    seed()
    server.use(
      http.delete(apiUrl(`/g/${SLUG}/tags/t2`), () =>
        HttpResponse.json(
          { errors: [{ status: "409", detail: "the tag is used by a saved view" }] },
          { status: 409 }
        )
      )
    )
    const user = userEvent.setup()
    renderPage({ queryClient: createQueryClient() })
    await user.click(await screen.findByTestId("tag-row-garden-delete"))
    await user.click(await screen.findByTestId("confirm-accept"))

    await waitFor(() =>
      expect(toastSpies.error).toHaveBeenCalledWith("the tag is used by a saved view")
    )
    expect(toastSpies.error).toHaveBeenCalledTimes(1)
  })

  it("renders the error block when /tags returns 500", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...tagHandlers.stats(SLUG, {
        tags_total: 0,
        items_tagged: 0,
        items_untagged: 0,
        files_tagged: 0,
        files_untagged: 0,
      }),
      // Override the list factory with a 500 so `tagsQuery.isError`
      // flips and the destructive alert renders in place of the list.
      http.get(`${window.location.origin}/api/v1/g/${SLUG}/tags`, () =>
        HttpResponse.json({ error: "boom" }, { status: 500 })
      )
    )
    renderPage()
    expect(await screen.findByTestId("tags-list-error")).toBeVisible()
  })

  it("is axe-clean once data has loaded", async () => {
    seed()
    const { baseElement } = renderPage()
    await screen.findByTestId("tag-row-kitchen")
    const results = await axe(baseElement)
    expect(results).toHaveNoViolations()
  })
})

describe("<TagsListPage /> as a viewer (#2886)", () => {
  // The server takes tag writes from users, admins and owners only.
  it("offers the matching list instead of a create action for an empty scope", async () => {
    const user = userEvent.setup()
    seed()
    server.use(...memberHandlers.asRole("g1", "viewer"), ...tagHandlers.list(SLUG, []))
    renderPage()
    expect(await screen.findByRole("link", { name: "Open items" })).toHaveAttribute(
      "href",
      `/g/${SLUG}/commodities`
    )
    await user.click(screen.getByTestId("tags-view-file"))
    expect(await screen.findByRole("link", { name: "Open files" })).toHaveAttribute(
      "href",
      `/g/${SLUG}/files`
    )
    expect(screen.queryByTestId("tags-create-button")).not.toBeInTheDocument()
    expect(screen.queryByTestId("tags-inline-create-toggle")).not.toBeInTheDocument()
  })

  it("offers no create, rename or delete", async () => {
    server.use(...memberHandlers.asRole("g1", "viewer"))
    seed()
    renderPage()
    expect(await screen.findByTestId("tag-row-kitchen")).toBeVisible()
    expect(screen.queryByTestId("tags-create-button")).not.toBeInTheDocument()
    expect(screen.queryByTestId("tags-inline-create-toggle")).not.toBeInTheDocument()
    expect(screen.queryByTestId("tag-row-kitchen-edit")).not.toBeInTheDocument()
    expect(screen.queryByTestId("tag-row-kitchen-delete")).not.toBeInTheDocument()
  })
})
