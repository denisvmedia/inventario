import { beforeAll, beforeEach, describe, expect, it, onTestFinished, vi } from "vitest"
import { Route } from "react-router-dom"
import { act, screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { http, HttpResponse } from "msw"

import { WarrantiesListPage } from "@/pages/warranties/WarrantiesListPage"
import { GroupProvider } from "@/features/group/GroupContext"
import { initI18n } from "@/i18n"
import { coverPayload, expectRowInEveryView } from "@/test/itemViews"
import { renderWithProviders } from "@/test/render"
import { server } from "@/test/server"
import { apiUrl, commodityHandlers, groupHandlers } from "@/test/handlers"
import { setAccessToken, clearAuth } from "@/lib/auth-storage"
import { __resetGroupContextForTests, setCurrentGroupSlug } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import type { Schema } from "@/types"

const SLUG = "household"
const groupFixture: Schema<"models.LocationGroup">[] = [
  { id: "g1", slug: SLUG, name: "Household", group_currency: "USD" },
]

function commodityRes(id: string, attrs: Record<string, unknown>) {
  return {
    id,
    type: "commodities",
    attributes: { id, count: 1, status: "in_use", type: "other", area_id: "a1", ...attrs },
  }
}

// The UTC day offset days from now, as YYYY-MM-DD.
function isoDaysFromNow(offset: number) {
  return new Date(Date.now() + offset * 24 * 60 * 60 * 1000).toISOString().slice(0, 10)
}

function renderPage(initialPath = `/g/${SLUG}/warranties`) {
  setAccessToken("good-token")
  return renderWithProviders({
    initialPath,
    routes: (
      <Route
        path="/g/:groupSlug/warranties"
        element={
          <GroupProvider>
            <main>
              <WarrantiesListPage />
            </main>
          </GroupProvider>
        }
      />
    ),
  })
}

beforeAll(async () => {
  await initI18n({ lng: "en" })
})

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
  // Pre-arm the slug slot — useCommodities can fire before
  // GroupProvider's useEffect mirrors `currentGroup.slug` into the
  // http client, and without arming the request would 404.
  setCurrentGroupSlug(SLUG)
})

describe("<WarrantiesListPage />", () => {
  it("guides an empty group to items without a grid of zero metrics", async () => {
    server.use(...groupHandlers.list(groupFixture), ...commodityHandlers.listByQuery(SLUG, []))
    renderPage()
    expect(await screen.findByTestId("warranties-empty")).toBeInTheDocument()
    // The top bar and the browser tab name the page.
    expect(document.title).toBe("Warranties · Inventario")
    expect(screen.queryByTestId("warranties-list")).toBeNull()
    expect(screen.queryByTestId("warranties-summary")).toBeNull()
    expect(screen.queryByRole("tablist")).toBeNull()
    expect(screen.getByRole("link", { name: "Open items" })).toHaveAttribute(
      "href",
      `/g/${SLUG}/commodities`
    )
  })

  it("renders one row per commodity bucketed into the default tab + summary counts", async () => {
    // 2099-01-01 → covered, more than 60 days; <today>+30d → covered and
    // ending soon; <today>-30d → expired; no date → none.
    const todayPlus30 = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString().slice(0, 10)
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.listByQuery(SLUG, [
        commodityRes("c-active", { name: "Fridge", warranty_expires_at: "2099-01-01" }),
        commodityRes("c-expiring", { name: "Kettle", warranty_expires_at: todayPlus30 }),
        commodityRes("c-expired", { name: "Toaster", warranty_expires_at: isoDaysFromNow(-30) }),
        commodityRes("c-none", { name: "Lamp" }),
      ])
    )
    renderPage()
    await waitFor(() => expect(screen.getByTestId("warranties-list")).toBeInTheDocument())
    // Only the Expiring soon list is on screen (default tab).
    expect(screen.getByTestId("warranties-row-c-expiring")).toHaveTextContent("Kettle")
    expect(screen.queryByTestId("warranties-row-c-active")).toBeNull()
    expect(screen.queryByTestId("warranties-row-c-expired")).toBeNull()
    // The summary is disjoint: covered + expired + no end date = 4 items
    // when no warranty expired more than 90 days ago, and covered says how
    // many of its warranties end soon.
    const covered = screen.getByTestId("warranties-summary-covered")
    expect(within(covered).getByText("2")).toBeInTheDocument()
    expect(covered).toHaveTextContent("Covered today")
    expect(screen.getByTestId("warranties-summary-covered-expiring")).toHaveTextContent(
      "1 ends within 60 days"
    )
    expect(
      within(screen.getByTestId("warranties-summary-expired")).getByText("1")
    ).toBeInTheDocument()
    expect(within(screen.getByTestId("warranties-summary-none")).getByText("1")).toBeInTheDocument()
    expect(screen.queryByTestId("warranties-summary-expiring")).toBeNull()
    // Per-tab counters: covered lists both covered rows.
    expect(screen.getByTestId("warranties-tab-expiring-count")).toHaveTextContent("1")
    expect(screen.getByTestId("warranties-tab-covered-count")).toHaveTextContent("2")
    expect(screen.getByTestId("warranties-tab-expired-count")).toHaveTextContent("1")
    expect(screen.getByTestId("warranties-summary-expired")).toHaveTextContent(
      "Expired in the last 90 days"
    )
  })

  it("lists every warranty that covers an item today in the Covered tab", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.listByQuery(SLUG, [
        commodityRes("c-active", { name: "Fridge", warranty_expires_at: "2099-01-01" }),
      ])
    )
    const user = userEvent.setup()
    renderPage()
    // Expiring soon is the default, so the row only shows after the user
    // switches tabs.
    await screen.findByTestId("warranties-empty")
    expect(screen.getByTestId("warranties-empty")).toHaveTextContent(
      "No warranties end within the next 60 days."
    )
    await user.click(screen.getByTestId("warranties-tab-covered"))
    expect(screen.getByTestId("warranties-tab-covered")).toHaveAttribute("aria-selected", "true")
    expect(await screen.findByTestId("warranties-row-c-active")).toHaveTextContent("Fridge")
  })

  // The server breaks a tie on the end date by id; the tab reads such rows
  // by name, and Expired lists them in reverse with its latest-first order.
  it("lists warranties that end on the same day by name", async () => {
    const soon = new Date(Date.now() + 10 * 24 * 60 * 60 * 1000).toISOString().slice(0, 10)
    const lapsed = new Date(Date.now() - 10 * 24 * 60 * 60 * 1000).toISOString().slice(0, 10)
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.listByQuery(SLUG, [
        commodityRes("a1", { name: "Zebra lamp", warranty_expires_at: soon }),
        commodityRes("a2", { name: "Armchair", warranty_expires_at: soon }),
        commodityRes("b1", { name: "Zebra kettle", warranty_expires_at: lapsed }),
        commodityRes("b2", { name: "Anvil", warranty_expires_at: lapsed }),
      ])
    )
    const user = userEvent.setup()
    renderPage()
    await waitFor(() =>
      expect(screen.getAllByTestId(/^warranties-row-/).map((r) => r.dataset.testid)).toEqual([
        "warranties-row-a2",
        "warranties-row-a1",
      ])
    )
    await user.click(screen.getByTestId("warranties-tab-expired"))
    await waitFor(() =>
      expect(screen.getAllByTestId(/^warranties-row-/).map((r) => r.dataset.testid)).toEqual([
        "warranties-row-b1",
        "warranties-row-b2",
      ])
    )
  })

  it("shows each warranty with its photo, status icon, end date and days left in every layout", async () => {
    const todayPlus30 = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString().slice(0, 10)
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.listByQuery(SLUG, [
        {
          ...commodityRes("c-kettle", {
            name: "Kettle",
            short_name: "KT-2",
            warranty_expires_at: todayPlus30,
          }),
          cover: coverPayload("c-kettle"),
        },
      ])
    )
    const user = userEvent.setup()
    renderPage()
    // The photo card's link reads its facts and status as its description.
    const card = within(await screen.findByTestId("warranties-row-c-kettle"))
    expect(card.getByRole("link", { name: "Kettle" })).toHaveAccessibleDescription(
      /KT-2.*30 days left/
    )
    await expectRowInEveryView(user, {
      prefix: "warranties",
      rowTestId: "warranties-row-c-kettle",
      coverId: "c-kettle",
      texts: ["Kettle", "KT-2", "30 days left"],
      storageKey: "warranties:viewMode",
    })
    const row = screen.getByTestId("warranties-row-c-kettle")
    // The table shows the short name under the name, in the item's cell.
    expect(within(row).getAllByRole("cell")[0]).toHaveTextContent("KettleKT-2")
    expect(within(row).getByRole("img", { name: /expiring soon/i })).toBeInTheDocument()
    expect(within(row).getByRole("link", { name: "Kettle" })).toHaveAttribute(
      "href",
      `/g/${SLUG}/commodities/c-kettle?tab=warranty`
    )
  })

  it("preselects the tab matching ?tab=expired", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.listByQuery(SLUG, [commodityRes("c1", { name: "Vacuum" })])
    )
    renderPage(`/g/${SLUG}/warranties?tab=expired`)
    await screen.findByTestId("warranties-empty")
    expect(screen.getByTestId("warranties-tab-expired")).toHaveAttribute("aria-selected", "true")
  })

  it("opens an old ?tab=active link on the Covered tab", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.listByQuery(SLUG, [commodityRes("c1", { name: "Vacuum" })])
    )
    renderPage(`/g/${SLUG}/warranties?tab=active`)
    await screen.findByTestId("warranties-empty")
    expect(screen.getByTestId("warranties-tab-covered")).toHaveAttribute("aria-selected", "true")
    expect(screen.getByTestId("warranties-empty")).toHaveTextContent(
      "No item is under warranty today."
    )
  })

  // #3288: today, tomorrow, the 60-day threshold and the day after it are
  // covered; yesterday is expired; no date is none. Covered keeps the
  // rows that end soon in their own tone and orders them by end date.
  // Only the items All Items lists by default count: a sold item and an
  // item to review are left out. The clock is fixed late in the UTC day,
  // where a local-time slip would show.
  it("buckets today, tomorrow, the threshold, expired and absent dates", async () => {
    vi.useFakeTimers({ toFake: ["Date"], now: new Date("2026-03-10T23:30:00Z") })
    onTestFinished(() => {
      vi.useRealTimers()
    })
    const day = 24 * 60 * 60 * 1000
    const iso = (offset: number) => new Date(Date.now() + offset * day).toISOString().slice(0, 10)
    expect(iso(0)).toBe("2026-03-10")
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.listByQuery(SLUG, [
        commodityRes("c-sold", { name: "Sold", status: "sold", warranty_expires_at: iso(10) }),
        commodityRes("c-draft", { name: "To review", draft: true, warranty_expires_at: iso(10) }),
        commodityRes("c-61", { name: "Day 61", warranty_expires_at: iso(61) }),
        commodityRes("c-60", { name: "Day 60", warranty_expires_at: iso(60) }),
        commodityRes("c-1", { name: "Tomorrow", warranty_expires_at: iso(1) }),
        commodityRes("c-0", { name: "Today", warranty_expires_at: iso(0) }),
        commodityRes("c-long-ago", { name: "Last month", warranty_expires_at: iso(-40) }),
        commodityRes("c-past", { name: "Yesterday", warranty_expires_at: iso(-1) }),
        commodityRes("c-none", { name: "No date" }),
      ])
    )
    const user = userEvent.setup()
    renderPage(`/g/${SLUG}/warranties?tab=covered`)
    const list = await screen.findByTestId("warranties-list")
    const ids = within(list)
      .getAllByRole("link")
      .map((a) => a.closest("[data-testid^='warranties-row-']")?.getAttribute("data-testid"))
    expect(ids).toEqual([
      "warranties-row-c-0",
      "warranties-row-c-1",
      "warranties-row-c-60",
      "warranties-row-c-61",
    ])
    expect(screen.getByTestId("warranties-row-c-0")).toHaveTextContent("0 days left")
    expect(within(screen.getByTestId("warranties-summary-covered")).getByText("4")).toBeVisible()
    expect(screen.getByTestId("warranties-summary-covered-expiring")).toHaveTextContent(
      "3 end within 60 days"
    )
    expect(within(screen.getByTestId("warranties-summary-expired")).getByText("2")).toBeVisible()
    expect(within(screen.getByTestId("warranties-summary-none")).getByText("1")).toBeVisible()

    await user.click(screen.getByTestId("warranties-tab-expiring"))
    const soon = within(await screen.findByTestId("warranties-list"))
      .getAllByRole("link")
      .map((a) => a.closest("[data-testid^='warranties-row-']")?.getAttribute("data-testid"))
    expect(soon).toEqual(["warranties-row-c-0", "warranties-row-c-1", "warranties-row-c-60"])

    // Expired lists the most recently lapsed first.
    await user.click(screen.getByTestId("warranties-tab-expired"))
    expect(await screen.findByTestId("warranties-row-c-past")).toHaveTextContent("1 day ago")
    const expired = within(screen.getByTestId("warranties-list"))
      .getAllByRole("link")
      .map((a) => a.closest("[data-testid^='warranties-row-']")?.getAttribute("data-testid"))
    expect(expired).toEqual(["warranties-row-c-past", "warranties-row-c-long-ago"])
    await user.click(screen.getByTestId("warranties-tab-none"))
    expect(await screen.findByTestId("warranties-row-c-none")).toHaveTextContent("No date")
  })

  // #3371: a read of the whole list stops after 100 pages of 100 items. In
  // name order 25,000 items come before the first warranty that ends soon,
  // so the page has to count and list each tab from the server with the
  // tab's filter.
  it(
    "counts and lists every item of a group past the whole-list ceiling",
    { timeout: 60_000 },
    async () => {
      const day = 24 * 60 * 60 * 1000
      const iso = (offset: number) => new Date(Date.now() + offset * day).toISOString().slice(0, 10)
      const many = (id: string, count: number, attrs: Record<string, unknown>) => ({
        ...commodityRes(id, attrs),
        count,
      })
      const requests: URLSearchParams[] = []
      server.use(
        ...groupHandlers.list(groupFixture),
        ...commodityHandlers.listByQuery(
          SLUG,
          [
            many("adapter", 9_000, { name: "Adapter" }),
            many("blender", 6_000, { name: "Blender", warranty_expires_at: iso(-30) }),
            many("camera", 10_000, { name: "Camera", warranty_expires_at: "2099-01-01" }),
            many("drill", 2_000, { name: "Drill", status: "sold", warranty_expires_at: iso(10) }),
            many("washer", 2_000, { name: "Washer", warranty_expires_at: "2098-01-01" }),
            commodityRes("z-kettle", { name: "Zinc kettle", warranty_expires_at: iso(10) }),
            commodityRes("z-lamp", { name: "Zinc lamp", warranty_expires_at: iso(30) }),
            commodityRes("z-radio", { name: "Zinc radio", warranty_expires_at: iso(5) }),
            commodityRes("z-toaster", { name: "Zinc toaster", warranty_expires_at: iso(-60) }),
          ],
          (params) => requests.push(params)
        )
      )
      renderPage()
      // A whole-list read takes 100 requests; wait for it so that a page
      // reading that way fails on its figures rather than on the clock.
      await waitFor(() => expect(screen.queryByTestId("warranties-loading")).toBeNull(), {
        timeout: 30_000,
      })
      // Covered: 10,000 + 2,000 + 3; the 2,000 sold items count nowhere.
      expect(
        await within(screen.getByTestId("warranties-summary-covered")).findByText("12003")
      ).toBeVisible()
      expect(
        within(screen.getByTestId("warranties-list"))
          .getAllByRole("link")
          .map((a) => a.closest("[data-testid^='warranties-row-']")?.getAttribute("data-testid"))
      ).toEqual(["warranties-row-z-radio", "warranties-row-z-kettle", "warranties-row-z-lamp"])
      expect(screen.getByTestId("warranties-summary-covered-expiring")).toHaveTextContent(
        "3 end within 60 days"
      )
      expect(
        within(screen.getByTestId("warranties-summary-expired")).getByText("6001")
      ).toBeVisible()
      expect(within(screen.getByTestId("warranties-summary-none")).getByText("9000")).toBeVisible()
      expect(screen.getByTestId("warranties-tab-covered-count")).toHaveTextContent("12003")
      expect(screen.getByTestId("warranties-tab-expiring-count")).toHaveTextContent("3")
      expect(screen.getByTestId("warranties-tab-expired-count")).toHaveTextContent("6001")
      // Only one-row reads go without a warranty filter.
      const unfiltered = requests.filter((p) => p.getAll("warranty_status").length === 0)
      expect(unfiltered.map((p) => p.get("per_page"))).toEqual(unfiltered.map(() => "1"))
    }
  )

  it("shows the error when a count cannot be read and reads it again on retry", async () => {
    let failExpired = true
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.listByQuery(SLUG, [
        commodityRes("c-expiring", {
          name: "Kettle",
          warranty_expires_at: new Date(Date.now() + 10 * 24 * 60 * 60 * 1000)
            .toISOString()
            .slice(0, 10),
        }),
        commodityRes("c-expired", { name: "Toaster", warranty_expires_at: isoDaysFromNow(-30) }),
      ])
    )
    server.use(
      http.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const params = new URL(request.url).searchParams
        if (failExpired && params.get("warranty_status") === "expired") {
          failExpired = false
          return HttpResponse.json({ errors: [{ status: "500" }] }, { status: 500 })
        }
        return undefined
      })
    )
    const user = userEvent.setup()
    renderPage()
    expect(await screen.findByTestId("warranties-error")).toBeInTheDocument()
    expect(within(screen.getByTestId("warranties-summary-expired")).getByText("—")).toBeVisible()
    await user.click(screen.getByRole("button", { name: "Try again" }))
    expect(await screen.findByTestId("warranties-row-c-expiring")).toHaveTextContent("Kettle")
    expect(within(screen.getByTestId("warranties-summary-expired")).getByText("1")).toBeVisible()
  })

  // The Expired tab and its counts hold the warranties that expired at most
  // 90 days ago. An older one is left out of both, and a quiet line at the
  // end of the tab counts it and opens All Items, which lists every expired
  // warranty.
  it("lists and counts only the warranties that expired in the last 90 days", async () => {
    const requests: URLSearchParams[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.listByQuery(
        SLUG,
        [
          commodityRes("c-30", { name: "Kettle", warranty_expires_at: isoDaysFromNow(-30) }),
          commodityRes("c-120", { name: "Toaster", warranty_expires_at: isoDaysFromNow(-120) }),
          // Not counted anywhere: sold, and an item to review.
          commodityRes("c-sold", {
            name: "Sold",
            status: "sold",
            warranty_expires_at: isoDaysFromNow(-200),
          }),
          commodityRes("c-draft", {
            name: "To review",
            draft: true,
            warranty_expires_at: isoDaysFromNow(-200),
          }),
        ],
        (params) => requests.push(params)
      )
    )
    const user = userEvent.setup()
    renderPage()
    expect(
      await within(screen.getByTestId("warranties-summary-expired")).findByText("1")
    ).toBeVisible()
    expect(screen.getByTestId("warranties-tab-expired-count")).toHaveTextContent("1")
    // The line belongs to the Expired tab only, and so does its count.
    expect(screen.queryByTestId("warranties-expired-older")).toBeNull()
    expect(requests.some((p) => p.has("warranty_expires_before"))).toBe(false)

    await user.click(screen.getByTestId("warranties-tab-expired"))
    expect(await screen.findByTestId("warranties-row-c-30")).toHaveTextContent("30 days ago")
    expect(screen.queryByTestId("warranties-row-c-120")).toBeNull()
    const older = await screen.findByTestId("warranties-expired-older")
    expect(older).toHaveTextContent(
      "1 more warranty expired more than 90 days ago. See all expired warranties in All Items"
    )
    expect(
      within(older).getByRole("link", { name: "See all expired warranties in All Items" })
    ).toHaveAttribute("href", `/g/${SLUG}/commodities?warranty=expired`)
  })

  // Late in the UTC day, as the server buckets: the warranty that ended 90
  // days ago is in the window, the one that ended 91 days ago is not.
  it("keeps the 90th day in the Expired window and leaves out the 91st", async () => {
    vi.useFakeTimers({ toFake: ["Date"], now: new Date("2026-03-10T23:30:00Z") })
    onTestFinished(() => {
      vi.useRealTimers()
    })
    const requests: URLSearchParams[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.listByQuery(
        SLUG,
        [
          commodityRes("c-90", { name: "Day 90", warranty_expires_at: "2025-12-10" }),
          commodityRes("c-91", { name: "Day 91", warranty_expires_at: "2025-12-09" }),
        ],
        (params) => requests.push(params)
      )
    )
    renderPage(`/g/${SLUG}/warranties?tab=expired`)
    expect(await screen.findByTestId("warranties-row-c-90")).toHaveTextContent("90 days ago")
    expect(screen.queryByTestId("warranties-row-c-91")).toBeNull()
    expect(
      await within(screen.getByTestId("warranties-summary-expired")).findByText("1")
    ).toBeVisible()
    expect(screen.getByTestId("warranties-tab-expired-count")).toHaveTextContent("1")
    expect(await screen.findByTestId("warranties-expired-older")).toHaveTextContent(
      "1 more warranty expired more than 90 days ago."
    )
    // The window and the older count meet at the same day.
    const expiredReads = requests.filter((p) => p.get("warranty_status") === "expired")
    expect(expiredReads.map((p) => p.get("warranty_expires_from"))).toContain("2025-12-10")
    expect(expiredReads.map((p) => p.get("warranty_expires_before"))).toContain("2025-12-10")
  })

  // The older count only adds the line: when it cannot be read, the tab
  // keeps its rows and leaves the line out.
  it("keeps the Expired rows and leaves out the line when the older count fails", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.listByQuery(SLUG, [
        commodityRes("c-30", { name: "Kettle", warranty_expires_at: isoDaysFromNow(-30) }),
        commodityRes("c-120", { name: "Toaster", warranty_expires_at: isoDaysFromNow(-120) }),
      ])
    )
    let olderReads = 0
    server.use(
      http.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        if (!new URL(request.url).searchParams.has("warranty_expires_before")) return undefined
        olderReads++
        return HttpResponse.json({ errors: [{ status: "500" }] }, { status: 500 })
      })
    )
    renderPage(`/g/${SLUG}/warranties?tab=expired`)
    expect(await screen.findByTestId("warranties-row-c-30")).toHaveTextContent("Kettle")
    await waitFor(() => expect(olderReads).toBeGreaterThan(0))
    expect(
      await within(screen.getByTestId("warranties-summary-expired")).findByText("1")
    ).toBeVisible()
    expect(screen.queryByTestId("warranties-error")).toBeNull()
    expect(screen.queryByTestId("warranties-expired-older")).toBeNull()
    expect(screen.getByTestId("warranties-row-c-30")).toBeVisible()
  })

  // The window follows the UTC day, as the warranty statuses do: at UTC
  // midnight the warranty that ended 90 days ago becomes 91 days old and
  // moves from the list to the line.
  it("moves the Expired window at UTC midnight", async () => {
    vi.useFakeTimers({ toFake: ["Date"], now: new Date("2026-03-10T23:59:59Z") })
    onTestFinished(() => {
      vi.useRealTimers()
    })
    const requests: URLSearchParams[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.listByQuery(
        SLUG,
        [commodityRes("c-90", { name: "Day 90", warranty_expires_at: "2025-12-10" })],
        (params) => requests.push(params)
      )
    )
    renderPage(`/g/${SLUG}/warranties?tab=expired`)
    expect(await screen.findByTestId("warranties-row-c-90")).toHaveTextContent("Day 90")
    expect(requests.map((p) => p.get("warranty_expires_from"))).toContain("2025-12-10")

    vi.setSystemTime(new Date("2026-03-11T00:00:01Z"))
    act(() => {
      window.dispatchEvent(new Event("focus"))
    })
    await waitFor(() =>
      expect(requests.map((p) => p.get("warranty_expires_from"))).toContain("2025-12-11")
    )
    expect(await screen.findByTestId("warranties-expired-older")).toHaveTextContent(
      "1 more warranty expired more than 90 days ago."
    )
    expect(screen.queryByTestId("warranties-row-c-90")).toBeNull()
  })

  it("keeps the line in the Expired tab's empty state when only older warranties exist", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.listByQuery(SLUG, [
        commodityRes("c-200", { name: "Toaster", warranty_expires_at: isoDaysFromNow(-200) }),
        commodityRes("c-400", { name: "Radio", warranty_expires_at: isoDaysFromNow(-400) }),
      ])
    )
    renderPage(`/g/${SLUG}/warranties?tab=expired`)
    const empty = await screen.findByTestId("warranties-empty")
    expect(empty).toHaveTextContent("No warranty expired in the last 90 days.")
    expect(await within(empty).findByTestId("warranties-expired-older")).toHaveTextContent(
      "2 more warranties expired more than 90 days ago."
    )
    expect(
      within(empty).getByRole("link", { name: "See all expired warranties in All Items" })
    ).toHaveAttribute("href", `/g/${SLUG}/commodities?warranty=expired`)
    expect(within(screen.getByTestId("warranties-summary-expired")).getByText("0")).toBeVisible()
    expect(screen.queryByTestId("warranties-tab-expired-count")).toBeNull()
  })
})
