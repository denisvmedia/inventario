import { beforeEach, describe, expect, it, onTestFinished, vi } from "vitest"
import { Route, useLocation } from "react-router-dom"
import { act, screen, waitFor, within } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { axe } from "jest-axe"
import i18next from "i18next"

import { http, HttpResponse } from "msw"
import { InventoryOverview } from "@/components/dashboard/InventoryOverview"
import { useSetItemDraft } from "@/features/inbox/hooks"
import { GroupProvider } from "@/features/group/GroupContext"
import { renderWithProviders } from "@/test/render"
import { WhenRoleKnown } from "@/test/role-known"
import { server } from "@/test/server"
import {
  apiUrl,
  commodityHandlers,
  groupHandlers,
  inboxHandlers,
  memberHandlers,
  savedViewHandlers,
} from "@/test/handlers"
import { setAccessToken, clearAuth } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import type { Schema } from "@/types"

const SLUG = "household"
const groupFixture: Schema<"models.LocationGroup">[] = [
  { id: "g1", slug: SLUG, name: "Household", group_currency: "USD" },
]

function commodityResource(id: string, attrs: Record<string, unknown>) {
  return { id, type: "commodities", attributes: attrs }
}

// listWithExpiring answers GET /commodities with `expiring` for the read of
// the warranties in the expiring bucket and with `items` for every other
// read. onExpiring sees the query string of that read.
function listWithExpiring(
  items: unknown[],
  expiring: unknown[],
  onExpiring?: (params: URLSearchParams) => void
) {
  return [
    http.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
      const params = new URL(request.url).searchParams
      if (params.getAll("warranty_status").includes("expiring")) {
        onExpiring?.(params)
        return HttpResponse.json({ data: expiring })
      }
      return HttpResponse.json({ data: items })
    }),
  ]
}

// Clears the draft mark the way the inbox and the item page do.
function MarkReviewed({ id }: { id: string }) {
  const setDraft = useSetItemDraft()
  return (
    <button type="button" onClick={() => setDraft.mutate({ id, draft: false })}>
      Mark reviewed
    </button>
  )
}

// Mounts the dashboard at /g/:groupSlug so GroupProvider's useParams()
// resolves the slug — the http client then rewrites /commodities ->
// /g/household/commodities and our MSW handlers match.
// The page mounts once the caller's role is known (WhenRoleKnown): the
// Add item entry is offered by role.
function renderDashboard() {
  setAccessToken("good-token")
  return renderWithProviders({
    withAuth: true,
    initialPath: `/g/${SLUG}`,
    routes: (
      <Route
        path="/g/:groupSlug"
        element={
          <GroupProvider>
            <WhenRoleKnown>
              <InventoryOverview />
            </WhenRoleKnown>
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
  // Every test runs as the group's owner unless it registers another role.
  // The item counts read as an empty group unless a test registers others.
  server.use(
    ...commodityHandlers.counts(SLUG),
    ...savedViewHandlers.none(SLUG),
    ...inboxHandlers.backend(SLUG, []).handlers,
    ...memberHandlers.asRole("g1", "owner")
  )
  localStorage.removeItem(`savedViews:suggestionsDismissed:${SLUG}`)
})

describe("<InventoryOverview />", () => {
  it("renders the heading + tagline", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()
    expect(await screen.findByRole("heading", { name: /overview/i, level: 2 })).toBeInTheDocument()
    expect(screen.getByText(/include inactive/i)).toHaveTextContent("only reviewed items in use")
  })

  it("offers a route to items without a grid of zeros for a fresh group", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()
    expect(await screen.findByTestId("analytics-empty")).toHaveTextContent("All Items")
    expect(screen.queryByTestId("dashboard-commodities-count")).toBeNull()
    expect(screen.queryByTestId("dashboard-total-value")).toBeNull()
  })

  it("renders real totals + recent additions from the API", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, [
        commodityResource("c1", { name: "MacBook Pro", registered_date: "2026-04-20" }),
        commodityResource("c2", { name: "Coffee grinder", registered_date: "2026-04-25" }),
        commodityResource("c3", { name: "Office chair", registered_date: "2026-04-10" }),
      ]),
      ...commodityHandlers.counts(SLUG, { types: { other: 3 } }),
      ...commodityHandlers.values(SLUG, { globalTotal: 4250 })
    )
    renderDashboard()
    await waitFor(() =>
      expect(screen.getByTestId("dashboard-commodities-count")).toHaveTextContent("3")
    )
    expect(screen.getByTestId("dashboard-total-value")).toHaveTextContent("$4,250")
    // Recent addition rows are sorted newest-first.
    const rows = screen.getAllByTestId("recently-added-row")
    expect(rows).toHaveLength(3)
    expect(rows[0]).toHaveTextContent("Coffee grinder")
    expect(rows[2]).toHaveTextContent("Office chair")
  })

  it("says how many items the total value leaves out", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, [
        commodityResource("c1", { name: "Grandfather clock", current_price: null }),
        commodityResource("c2", { name: "Free chair", current_price: 0 }),
      ]),
      ...commodityHandlers.counts(SLUG, { types: { other: 2 } }),
      ...commodityHandlers.values(SLUG, { globalTotal: 0, valuedCount: 1, unvaluedCount: 1 })
    )
    renderDashboard()
    await waitFor(() =>
      expect(screen.getByTestId("dashboard-commodities-count")).toHaveTextContent("2")
    )
    const card = screen.getByTestId("dashboard-total-value")
    expect(card).toHaveTextContent("$0")
    expect(card).toHaveTextContent("Excludes 1 item without a value")
  })

  it("says how many items the total sums when every item has a value", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, [
        commodityResource("i1", { name: "Chair", type: "furniture" }),
      ]),
      ...commodityHandlers.counts(SLUG, { types: { furniture: 1 } }),
      ...commodityHandlers.values(SLUG, { globalTotal: 10, valuedCount: 1, unvaluedCount: 0 })
    )
    renderDashboard()
    await waitFor(() =>
      expect(screen.getByTestId("dashboard-total-value")).toHaveTextContent(
        "Current value or purchase price of 1 item"
      )
    )
    expect(screen.getByTestId("dashboard-total-value")).not.toHaveTextContent(/Excludes/)
    expect(screen.queryByTestId("dashboard-value-note")).toBeNull()
  })

  // #3303: the item count includes drafts and inactive items, the value
  // does not. Each case says which items a number covers.
  describe("what the estimated value covers (#3303)", () => {
    async function renderWith(
      items: ReturnType<typeof commodityResource>[],
      values: Parameters<typeof commodityHandlers.values>[1]
    ) {
      server.use(
        ...groupHandlers.list(groupFixture),
        ...commodityHandlers.list(SLUG, items),
        ...commodityHandlers.counts(SLUG, { types: { other: items.length } }),
        ...commodityHandlers.values(SLUG, values)
      )
      renderDashboard()
      await waitFor(() =>
        expect(screen.getByTestId("dashboard-commodities-count")).toHaveTextContent(
          String(items.length)
        )
      )
      return screen.getByTestId("dashboard-total-value")
    }

    it("shows no number for a group with only a priced draft and links to its review", async () => {
      const card = await renderWith(
        [commodityResource("d1", { name: "Kettle", draft: true, current_price: 85 })],
        { globalTotal: 0, valuedCount: 0, draftCount: 1 }
      )
      expect(card).toHaveTextContent("Estimated total value—")
      expect(card).not.toHaveTextContent("$0")
      expect(card).toHaveTextContent("No items in use to value yet")
      const note = screen.getByTestId("dashboard-value-note")
      expect(note).toHaveAttribute("role", "note")
      expect(note).toHaveTextContent("Not in the estimated value: 1 item to review.")
      expect(screen.getByRole("link", { name: "Review items" })).toHaveAttribute(
        "href",
        `/g/${SLUG}/inbox?reason=item_draft`
      )
      expect(screen.queryByRole("link", { name: "Show items not in use" })).toBeNull()
    })

    it("sums the reviewed item and names the draft it leaves out", async () => {
      const card = await renderWith(
        [
          commodityResource("d1", { name: "Kettle", draft: true, current_price: 85 }),
          commodityResource("i1", { name: "Lamp", current_price: 18 }),
        ],
        { globalTotal: 18, valuedCount: 1, draftCount: 1 }
      )
      expect(card).toHaveTextContent("$18")
      expect(card).toHaveTextContent("Current value or purchase price of 1 item")
      expect(screen.getByTestId("dashboard-value-note")).toHaveTextContent("1 item to review")
    })

    it("names an inactive item and links to the items not in use", async () => {
      await renderWith(
        [
          commodityResource("i1", { name: "Lamp", current_price: 18 }),
          commodityResource("s1", { name: "Bike", status: "sold", current_price: 300 }),
        ],
        { globalTotal: 18, valuedCount: 1, inactiveCount: 1 }
      )
      expect(screen.getByTestId("dashboard-value-note")).toHaveTextContent(
        "Not in the estimated value: 1 item not in use."
      )
      const link = screen.getByRole("link", { name: "Show items not in use" })
      const href = new URL(link.getAttribute("href") ?? "", "http://x")
      expect(href.pathname).toBe(`/g/${SLUG}/commodities`)
      // Without "show hidden items" the list leaves drafts out, so it holds
      // exactly the items the note counts as not in use.
      expect(href.searchParams.get("inactive")).toBeNull()
      expect(href.searchParams.getAll("status")).not.toContain("in_use")
      expect(href.searchParams.getAll("status")).toContain("sold")
      expect(screen.queryByRole("link", { name: "Review items" })).toBeNull()
    })

    it("tells an unknown value apart from a zero", async () => {
      const card = await renderWith([commodityResource("g1", { name: "Gift" })], {
        globalTotal: 0,
        valuedCount: 0,
        unvaluedCount: 1,
      })
      expect(card).toHaveTextContent("Estimated total value—")
      expect(card).toHaveTextContent("No value known for the 1 item in use")
      expect(screen.queryByTestId("dashboard-value-note")).toBeNull()
    })

    it("shows a genuine zero as $0", async () => {
      const card = await renderWith([commodityResource("f1", { name: "Free chair" })], {
        globalTotal: 0,
        valuedCount: 1,
      })
      expect(card).toHaveTextContent("$0")
      expect(card).toHaveTextContent("Current value or purchase price of 1 item")
    })

    it("refreshes the total when a draft is marked as reviewed", async () => {
      let reviewed = false
      server.use(
        ...groupHandlers.list(groupFixture),
        ...commodityHandlers.list(SLUG, [
          commodityResource("d1", { name: "Kettle", draft: true, current_price: 85 }),
        ]),
        ...commodityHandlers.counts(SLUG, { types: { other: 1 } }),
        http.get(apiUrl(`/g/${SLUG}/commodities/values`), () =>
          HttpResponse.json({
            data: {
              id: "global",
              type: "values",
              attributes: reviewed
                ? { global_total: 85, valued_count: 1, draft_count: 0 }
                : { global_total: 0, valued_count: 0, draft_count: 1 },
            },
          })
        ),
        http.patch(apiUrl(`/g/${SLUG}/commodities/d1/draft`), () => {
          reviewed = true
          return HttpResponse.json({
            data: { id: "d1", type: "commodities", attributes: { name: "Kettle", draft: false } },
          })
        })
      )
      setAccessToken("good-token")
      renderWithProviders({
        withAuth: true,
        initialPath: `/g/${SLUG}`,
        routes: (
          <Route
            path="/g/:groupSlug"
            element={
              <GroupProvider>
                <WhenRoleKnown>
                  <InventoryOverview />
                  <MarkReviewed id="d1" />
                </WhenRoleKnown>
              </GroupProvider>
            }
          />
        ),
      })
      const card = await screen.findByTestId("dashboard-total-value")
      await waitFor(() => expect(card).toHaveTextContent("No items in use to value yet"))
      expect(screen.getByTestId("dashboard-value-note")).toBeInTheDocument()

      await userEvent.setup().click(screen.getByRole("button", { name: "Mark reviewed" }))
      await waitFor(() => expect(card).toHaveTextContent("$85"))
      expect(card).toHaveTextContent("Current value or purchase price of 1 item")
      expect(screen.queryByTestId("dashboard-value-note")).toBeNull()
    })
  })

  // #1581 item 6: a plain click on a Recently-Added row opens the
  // commodity detail in the slide-out sheet overlay — it navigates to the
  // detail route AND stamps the current dashboard URL onto
  // `state.background` (the signal app/router.tsx reads to render the
  // sheet over the backdrop). Mirrors the items-list row→sheet pattern.
  it("opens a Recently-Added row in the sheet overlay (navigates with state.background)", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, [
        commodityResource("c1", { name: "MacBook Pro", registered_date: "2026-04-20" }),
      ]),
      ...commodityHandlers.counts(SLUG, { types: { other: 1 } }),
      ...commodityHandlers.values(SLUG, { globalTotal: 1500 })
    )
    function NavSentinel() {
      const location = useLocation()
      const hasBackground = !!(location.state as { background?: unknown } | null)?.background
      return (
        <div>
          <span data-testid="nav-sentinel-path">{location.pathname}</span>
          <span data-testid="nav-sentinel-bg">{hasBackground ? "yes" : "no"}</span>
        </div>
      )
    }
    setAccessToken("good-token")
    renderWithProviders({
      withAuth: true,
      initialPath: `/g/${SLUG}`,
      routes: (
        <>
          <Route
            path="/g/:groupSlug"
            element={
              <GroupProvider>
                <WhenRoleKnown>
                  <InventoryOverview />
                </WhenRoleKnown>
              </GroupProvider>
            }
          />
          <Route path="/g/:groupSlug/commodities/:id" element={<NavSentinel />} />
        </>
      ),
    })
    const row = await screen.findByTestId("recently-added-row")
    const user = userEvent.setup()
    await user.click(row)
    expect(await screen.findByTestId("nav-sentinel-path")).toHaveTextContent(
      `/g/${SLUG}/commodities/c1`
    )
    expect(screen.getByTestId("nav-sentinel-bg")).toHaveTextContent("yes")
  })

  // #1684: low-denomination currencies (HUF / IDR / VND / KRW / IRR / …)
  // hit 8–9 digit totals routinely and clip the half-screen stat-card
  // cell even with cents dropped. At ≥1e7 the hero hands off to
  // `notation: "compact"` so the total reads as K/M/B instead.
  it("switches the total-value hero to K/M/B compact notation at very large totals", async () => {
    const hufGroup: Schema<"models.LocationGroup">[] = [
      { id: "g1", slug: SLUG, name: "Household", group_currency: "HUF" },
    ]
    server.use(
      ...groupHandlers.list(hufGroup),
      ...commodityHandlers.list(SLUG, [
        commodityResource("i1", { name: "Chair", type: "furniture" }),
      ]),
      ...commodityHandlers.counts(SLUG, { types: { furniture: 1 } }),
      // 100M HUF — well past the 1e7 threshold. The compact form drops
      // every grouping comma and renders "HUF 100M" instead of "HUF
      // 100,000,000" (15 chars, clips on mobile).
      ...commodityHandlers.values(SLUG, { globalTotal: 1e8 })
    )
    renderDashboard()
    // Wait for the commodities query to resolve (matches the loading
    // gate the page uses) before asserting on the value cell.
    await waitFor(() =>
      expect(screen.getByTestId("dashboard-commodities-count")).toHaveTextContent("1")
    )
    // Intl uses a non-breaking space between "HUF" and "100M" — match
    // via regex so the test isn't fragile to which whitespace
    // code-point the runtime picks.
    await waitFor(() =>
      expect(screen.getByTestId("dashboard-total-value").textContent ?? "").toMatch(/HUF\s100M/)
    )
    expect(screen.getByTestId("dashboard-total-value")).not.toHaveTextContent("100,000,000")
  })

  it("links each stat card to its drill-down (commodities or warranties tab)", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, [
        commodityResource("i1", { name: "Chair", type: "furniture" }),
      ]),
      ...commodityHandlers.counts(SLUG, { types: { furniture: 1 } }),
      ...commodityHandlers.values(SLUG, {})
    )
    renderDashboard()
    await waitFor(() =>
      expect(screen.getByTestId("dashboard-commodities-count").closest("a")).toHaveAttribute(
        "href",
        `/g/${SLUG}/commodities?inactive=1`
      )
    )
    const typeLink = await screen.findByTestId("analytics-types")
    expect(typeLink.querySelector("a")).toHaveAttribute(
      "href",
      `/g/${SLUG}/commodities?type=furniture&inactive=1`
    )
    expect(screen.getByTestId("dashboard-total-value").closest("a")).toHaveAttribute(
      "href",
      `/g/${SLUG}/commodities`
    )
    expect(screen.getByTestId("dashboard-covered-warranties").closest("a")).toHaveAttribute(
      "href",
      `/g/${SLUG}/warranties?tab=covered`
    )
    // Expired counts every expired warranty, so it opens All Items with the
    // warranty filter; the Warranties page lists only the last 90 days.
    expect(screen.getByTestId("dashboard-expired-warranties").closest("a")).toHaveAttribute(
      "href",
      `/g/${SLUG}/commodities?warranty=expired`
    )
  })

  it("renders the Warranty Health bars + counts (#1529)", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.counts(SLUG, {
        types: { other: 4 },
        warrantyStatuses: { active: 1, expiring: 1, expired: 1, none: 1 },
      }),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()
    // The card mounts during the loading-skeleton phase too, so wait
    // for one of its inner status rows (which only render once data
    // resolves) before asserting counts.
    expect(await screen.findByTestId("dashboard-warranty-health-active")).toHaveTextContent("1")
    expect(screen.getByTestId("dashboard-warranty-health-expiring")).toHaveTextContent("1")
    expect(screen.getByTestId("dashboard-warranty-health-expired")).toHaveTextContent("1")
    expect(screen.getByTestId("dashboard-warranty-health-none")).toHaveTextContent("1")
    // The rows name disjoint ranges of the end date.
    expect(screen.getByTestId("dashboard-warranty-health-active")).toHaveTextContent(
      "More than 60 days left"
    )
    expect(screen.getByTestId("dashboard-warranty-health-expiring")).toHaveTextContent(
      "Expiring soon"
    )
    expect(screen.getByTestId("dashboard-warranty-health-none")).toHaveTextContent("No end date")
  })

  it("counts a warranty that ends soon as covered today (#3288)", async () => {
    // One warranty ends within 60 days and nothing else has one: it covers
    // the item today and also ends within 60 days.
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.counts(SLUG, {
        types: { other: 3 },
        warrantyStatuses: { expiring: 1, none: 2 },
      }),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()
    const covered = await screen.findByTestId("dashboard-covered-warranties")
    await waitFor(() => expect(covered).toHaveTextContent("Covered today1"))
    expect(covered).toHaveTextContent("1 ends within 60 days")
    expect(covered.closest("a")).toHaveAttribute("href", `/g/${SLUG}/warranties?tab=covered`)
    // The distribution still counts the item once.
    expect(screen.getByTestId("dashboard-warranty-health-active")).toHaveTextContent("0")
    expect(screen.getByTestId("dashboard-warranty-health-expiring")).toHaveTextContent("1")
    expect(screen.getByTestId("dashboard-warranty-health-none")).toHaveTextContent("2")
  })

  // #3367: the whole list stops at 100 pages of 100 items, so the figures
  // are counted on the server. The list here would give other numbers, and
  // the page reads only its two five-row lists from it.
  it("shows the server's counts and reads no whole list", async () => {
    const perPage: (string | null)[] = []
    server.use(
      ...groupHandlers.list(groupFixture),
      http.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        perPage.push(new URL(request.url).searchParams.get("per_page"))
        return HttpResponse.json({
          data: [
            commodityResource("c1", {
              name: "Kettle",
              type: "white_goods",
              warranty_expires_at: "2099-01-01",
            }),
          ],
          meta: { commodities: 1 },
        })
      }),
      ...commodityHandlers.counts(SLUG, {
        types: { furniture: 7000, electronics: 5003 },
        warrantyStatuses: { active: 4000, expiring: 250, expired: 750, none: 6000 },
      }),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()
    await waitFor(() =>
      expect(screen.getByTestId("dashboard-commodities-count")).toHaveTextContent("12003")
    )
    const types = within(screen.getByTestId("analytics-types")).getAllByRole("link")
    expect(types.map((link) => link.textContent)).toEqual(["Furniture7000", "Electronics5003"])
    const covered = screen.getByTestId("dashboard-covered-warranties")
    expect(covered).toHaveTextContent("Covered today4250")
    expect(covered).toHaveTextContent("250 end within 60 days")
    expect(screen.getByTestId("dashboard-expired-warranties")).toHaveTextContent("750")
    expect(screen.getByTestId("dashboard-warranty-health-active")).toHaveTextContent("4000")
    expect(screen.getByTestId("dashboard-warranty-health-expiring")).toHaveTextContent("250")
    expect(screen.getByTestId("dashboard-warranty-health-expired")).toHaveTextContent("750")
    expect(screen.getByTestId("dashboard-warranty-health-none")).toHaveTextContent("6000")
    // Only the expiring warranties and the recent additions, five rows each.
    await waitFor(() => expect(perPage).toHaveLength(2))
    expect(perPage).toEqual(["5", "5"])
  })

  // The server buckets warranties by its UTC day: a new day reads the
  // counts again, while a focus on the same day does not.
  it("reads the counts again on a new UTC day", async () => {
    vi.useFakeTimers({ toFake: ["Date"], now: new Date("2026-03-10T23:59:00Z") })
    onTestFinished(() => {
      vi.useRealTimers()
    })
    let reads = 0
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, []),
      http.get(apiUrl(`/g/${SLUG}/commodities/counts`), () => {
        reads++
        return HttpResponse.json({
          data: {
            types: { other: 2 },
            warranty_statuses:
              reads === 1
                ? { active: 0, expiring: 1, expired: 0, none: 1 }
                : { active: 0, expiring: 0, expired: 1, none: 1 },
          },
        })
      }),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()
    const expired = await screen.findByTestId("dashboard-warranty-health-expired")
    await waitFor(() => expect(expired).toHaveTextContent("0"))
    expect(screen.getByTestId("dashboard-warranty-health-expiring")).toHaveTextContent("1")

    act(() => {
      window.dispatchEvent(new Event("focus"))
    })
    vi.setSystemTime(new Date("2026-03-11T00:00:30Z"))
    act(() => {
      window.dispatchEvent(new Event("focus"))
    })
    await waitFor(() => expect(expired).toHaveTextContent("1"))
    expect(screen.getByTestId("dashboard-warranty-health-expiring")).toHaveTextContent("0")
    expect(reads).toBe(2)
  })

  // A read that began on the previous day and is still under way at
  // midnight must not stand for the new day: the day is part of the key, so
  // the new day sends its own read.
  it("reads the counts for the new day when the first read crosses midnight", async () => {
    vi.useFakeTimers({ toFake: ["Date"], now: new Date("2026-03-10T23:59:59Z") })
    onTestFinished(() => {
      vi.useRealTimers()
    })
    let reads = 0
    let releaseFirst: () => void = () => {}
    const firstHeld = new Promise<void>((resolve) => {
      releaseFirst = resolve
    })
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, []),
      http.get(apiUrl(`/g/${SLUG}/commodities/counts`), async () => {
        reads++
        const read = reads
        if (read === 1) await firstHeld
        return HttpResponse.json({
          data: {
            types: { other: 2 },
            warranty_statuses:
              read === 1
                ? { active: 0, expiring: 1, expired: 0, none: 1 }
                : { active: 0, expiring: 0, expired: 1, none: 1 },
          },
        })
      }),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()
    await waitFor(() => expect(reads).toBe(1))
    vi.setSystemTime(new Date("2026-03-11T00:00:30Z"))
    act(() => {
      window.dispatchEvent(new Event("focus"))
    })
    releaseFirst()
    const expired = await screen.findByTestId("dashboard-warranty-health-expired")
    await waitFor(() => expect(expired).toHaveTextContent("1"))
    expect(screen.getByTestId("dashboard-warranty-health-expiring")).toHaveTextContent("0")
    expect(reads).toBe(2)
  })

  // The whole list stops after ALL_COMMODITIES_MAX_PAGES pages, so in a
  // large group it can miss the warranties that end next. The panel lists
  // what the server returns for them, sorted by end date (#3362).
  it("lists the warranties that end next from the server, not from the whole list", async () => {
    const todayPlus10 = new Date(Date.now() + 10 * 24 * 60 * 60 * 1000).toISOString().slice(0, 10)
    const todayPlus40 = new Date(Date.now() + 40 * 24 * 60 * 60 * 1000).toISOString().slice(0, 10)
    let expiringQuery: URLSearchParams | undefined
    server.use(
      ...groupHandlers.list(groupFixture),
      ...listWithExpiring(
        [commodityResource("c-active", { name: "Fridge", warranty_expires_at: "2099-01-01" })],
        [
          commodityResource("c-soon", { name: "Kettle", warranty_expires_at: todayPlus10 }),
          commodityResource("c-later", { name: "Mixer", warranty_expires_at: todayPlus40 }),
        ],
        (params) => {
          expiringQuery = params
        }
      ),
      ...commodityHandlers.counts(SLUG, { types: { white_goods: 3 } }),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()
    // findAllByTestId polls until at least one row is present, which
    // guarantees the loading skeleton has resolved into the real list.
    const rows = await screen.findAllByTestId("dashboard-expiring-warranty-row")
    expect(rows).toHaveLength(2)
    expect(rows[0]).toHaveTextContent("Kettle")
    expect(rows[1]).toHaveTextContent("Mixer")
    // The five that end next among the items All Items lists by default.
    expect(expiringQuery?.get("sort")).toBe("warranty_expires_at")
    expect(expiringQuery?.get("per_page")).toBe("5")
    expect(expiringQuery?.get("include_inactive")).toBe("false")
  })

  // Like the expiring warranties, the recent additions are read from the
  // server sorted by date, so an item added today shows in a group larger
  // than the whole list's page limit (#3362).
  it("lists the recent additions from the server, not from the whole list", async () => {
    let recentQuery: URLSearchParams | undefined
    server.use(
      ...groupHandlers.list(groupFixture),
      http.get(apiUrl(`/g/${SLUG}/commodities`), ({ request }) => {
        const params = new URL(request.url).searchParams
        if (params.get("sort") === "-registered_date") {
          recentQuery = params
          return HttpResponse.json({
            data: [
              commodityResource("c-new", { name: "Zoom lens", registered_date: "2026-05-01" }),
            ],
          })
        }
        return HttpResponse.json({
          data: [commodityResource("c-old", { name: "Armchair", registered_date: "2020-01-01" })],
        })
      }),
      ...commodityHandlers.counts(SLUG, { types: { furniture: 2 } }),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()
    const rows = await screen.findAllByTestId("recently-added-row")
    expect(rows).toHaveLength(1)
    expect(rows[0]).toHaveTextContent("Zoom lens")
    expect(recentQuery?.get("per_page")).toBe("5")
    expect(recentQuery?.get("include_inactive")).toBe("true")
  })

  it("shows the Expiring Warranties empty state when nothing is expiring", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...listWithExpiring(
        [commodityResource("c-active", { name: "Fridge", warranty_expires_at: "2099-01-01" })],
        []
      ),
      ...commodityHandlers.counts(SLUG, { types: { white_goods: 1 } }),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()
    expect(await screen.findByTestId("dashboard-expiring-warranties-empty")).toBeInTheDocument()
  })

  it("renders an error alert when an upstream query fails", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.error(SLUG, 500),
      ...commodityHandlers.valuesError(SLUG, 500)
    )
    renderDashboard()
    expect(await screen.findByTestId("dashboard-error")).toBeInTheDocument()
    // Stat cards must NOT render alongside the error — the user
    // shouldn't see "0 items" when the load failed.
    expect(screen.queryByTestId("dashboard-commodities-count")).not.toBeInTheDocument()
  })

  it("renders an error alert when the item counts fail", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, [commodityResource("c1", { name: "Kettle" })]),
      ...commodityHandlers.countsError(SLUG, 500),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()
    expect(await screen.findByTestId("dashboard-error")).toBeInTheDocument()
    expect(screen.queryByTestId("dashboard-commodities-count")).not.toBeInTheDocument()
  })

  // #1629: regression-protection for the mobile "Add new item" CTA.
  // The sibling sidebar test path covers the full integration; these
  // cases anchor the dashboard-specific visual contract so the navigate
  // target and the migration-lock treatment can't drift independently
  // of #1544 / PR #1621's design decisions.
  it("renders the mobile Add-item CTA pointing at the active group's create route", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    function NavSentinel() {
      const location = useLocation()
      return (
        <div>
          <span data-testid="nav-sentinel-path">{location.pathname}</span>
        </div>
      )
    }
    setAccessToken("good-token")
    renderWithProviders({
      withAuth: true,
      initialPath: `/g/${SLUG}`,
      routes: (
        <>
          <Route
            path="/g/:groupSlug"
            element={
              <GroupProvider>
                <WhenRoleKnown>
                  <InventoryOverview />
                </WhenRoleKnown>
              </GroupProvider>
            }
          />
          <Route path="/g/:groupSlug/commodities/new" element={<NavSentinel />} />
        </>
      ),
    })
    const cta = await screen.findByTestId("dashboard-mobile-add-item")
    // The button defers navigation to react-router (so cursor matches
    // the design-mock — see Dashboard.tsx L100-L116). aria-disabled is
    // absent in the unlocked path, and `title` stays unset.
    expect(cta).not.toHaveAttribute("aria-disabled")
    expect(cta).not.toHaveAttribute("title")
    // Click → navigates to /g/:slug/commodities/new. The sentinel
    // resolves once react-router has replaced the URL.
    const user = userEvent.setup()
    await user.click(cta)
    expect(await screen.findByTestId("nav-sentinel-path")).toHaveTextContent(
      `/g/${SLUG}/commodities/new`
    )
  })

  it("flips the mobile Add-item CTA to aria-disabled with the migration-lock title when locked", async () => {
    const lockedGroup: Schema<"models.LocationGroup">[] = [
      {
        id: "g1",
        slug: SLUG,
        name: "Household",
        group_currency: "USD",
        currency_migration_id: "mig-42",
      },
    ]
    server.use(
      ...groupHandlers.list(lockedGroup),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()
    const cta = await screen.findByTestId("dashboard-mobile-add-item")
    // useGroupMigrationLock() resolves after the /groups query lands,
    // so wait for the lock state to flip before asserting attributes.
    await waitFor(() => expect(cta).toHaveAttribute("aria-disabled", "true"))
    // i18n surfaces `errors:lockedDuringMigration` as the title.
    // Anchor on the key via `i18next.t(...)` (en bundle loaded by
    // `test/setup.ts`) so a copy-edit in the en JSON doesn't break
    // this test — only renaming or removing the key does.
    expect(cta).toHaveAttribute("title", i18next.t("errors:lockedDuringMigration"))
  })

  it("offers a viewer no Add item (#2886)", async () => {
    server.use(
      ...memberHandlers.asRole("g1", "viewer"),
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()
    expect(await screen.findByTestId("page-dashboard")).toBeInTheDocument()
    expect(screen.queryByTestId("dashboard-mobile-add-item")).not.toBeInTheDocument()
  })

  it("has no axe violations once data has loaded", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, [
        commodityResource("c1", { name: "MacBook Pro", registered_date: "2026-04-20" }),
      ]),
      ...commodityHandlers.counts(SLUG, { types: { other: 1 } }),
      ...commodityHandlers.values(SLUG, { globalTotal: 1500 })
    )
    const { container } = renderDashboard()
    await waitFor(() =>
      expect(screen.getByTestId("dashboard-commodities-count")).toHaveTextContent("1")
    )
    expect(await axe(container)).toHaveNoViolations()
  })
})

describe("<InventoryOverview /> — saved views", () => {
  it("shows each view put on the dashboard with its count and first items", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, [
        commodityResource("c1", { name: "Drill", status: "in_use" }),
        commodityResource("c2", { name: "Saw", status: "in_use" }),
      ]),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 }),
      ...savedViewHandlers.list(SLUG, [
        { id: "sv1", name: "Tools", query: "type=equipment", show_on_dashboard: true },
        { id: "sv2", name: "Hidden", query: "lent_out=true", show_on_dashboard: false },
      ]),
      // A count from another refresh than the rows: the card states the
      // rows' own total once they load.
      ...savedViewHandlers.counts(SLUG, { sv1: 12, sv2: 1 })
    )
    renderDashboard()

    const card = await screen.findByTestId("dashboard-saved-view")
    expect(card).toHaveTextContent("Tools")
    expect(screen.getAllByTestId("dashboard-saved-view")).toHaveLength(1)
    expect(await within(card).findAllByTestId("dashboard-saved-view-row")).toHaveLength(2)
    expect(within(card).getByTestId("dashboard-saved-view-count")).toHaveTextContent("2 items")
    expect(within(card).getByTestId("dashboard-saved-view-open").getAttribute("href")).toContain(
      "saved_view=sv1"
    )
    // A member with views of their own gets no suggestions.
    expect(screen.queryByTestId("dashboard-suggested-views")).not.toBeInTheDocument()
  })

  it("offers ready-made views to a member without any and adds one", async () => {
    const user = userEvent.setup()
    let sent: Record<string, unknown> | undefined
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 }),
      ...savedViewHandlers.create(SLUG, "sv1", (attrs) => {
        sent = attrs
      })
    )
    renderDashboard()

    const card = await screen.findByTestId("dashboard-suggested-views")
    await user.click(within(card).getByTestId("dashboard-suggested-view-add-expiringWarranties"))
    await waitFor(() => expect(sent).toBeDefined())
    expect(sent).toMatchObject({
      name: "Expiring warranties",
      icon: "shield",
      query: "include_inactive=false&sort=name&warranty_status=expiring",
      shared: false,
      show_in_sidebar: true,
      show_on_dashboard: true,
    })
  })

  it("keeps the suggestions away once dismissed", async () => {
    const user = userEvent.setup()
    server.use(
      ...groupHandlers.list(groupFixture),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()

    await user.click(await screen.findByTestId("dashboard-suggested-views-dismiss"))
    expect(screen.queryByTestId("dashboard-suggested-views")).not.toBeInTheDocument()
    expect(localStorage.getItem(`savedViews:suggestionsDismissed:${SLUG}`)).toBe("1")
  })
})

describe("<InventoryOverview /> in a group that hides sections (#1607)", () => {
  it("leaves out the warranty cards while the group hides warranties", async () => {
    server.use(
      ...groupHandlers.list([{ ...groupFixture[0], hidden_sections: ["warranties", "loans"] }]),
      ...commodityHandlers.list(SLUG, [
        commodityResource("c1", { name: "Kettle", warranty_expires_at: "2099-01-01" }),
      ]),
      ...commodityHandlers.counts(SLUG, { types: { white_goods: 1 } }),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()

    await waitFor(() =>
      expect(screen.getByTestId("dashboard-commodities-count")).toHaveTextContent("1")
    )
    expect(screen.getByTestId("dashboard-total-value")).toBeInTheDocument()
    expect(screen.queryByTestId("dashboard-covered-warranties")).not.toBeInTheDocument()
    expect(screen.queryByTestId("dashboard-expired-warranties")).not.toBeInTheDocument()
    expect(screen.queryByTestId("dashboard-expiring-warranties")).not.toBeInTheDocument()
    expect(screen.queryByTestId("dashboard-warranty-health")).not.toBeInTheDocument()
    expect(screen.getByText("Kettle")).toBeInTheDocument()

    // No ready-made view built on a hidden section.
    const card = await screen.findByTestId("dashboard-suggested-views")
    expect(
      within(card).queryByTestId("dashboard-suggested-view-add-expiringWarranties")
    ).not.toBeInTheDocument()
    expect(
      within(card).queryByTestId("dashboard-suggested-view-add-lentOut")
    ).not.toBeInTheDocument()
    expect(within(card).getByTestId("dashboard-suggested-view-add-untagged")).toBeInTheDocument()
  })

  it("offers the Lent out view while only warranties are hidden", async () => {
    server.use(
      ...groupHandlers.list([{ ...groupFixture[0], hidden_sections: ["warranties"] }]),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()
    const card = await screen.findByTestId("dashboard-suggested-views")
    expect(within(card).getByTestId("dashboard-suggested-view-add-lentOut")).toBeInTheDocument()
    expect(
      within(card).queryByTestId("dashboard-suggested-view-add-expiringWarranties")
    ).not.toBeInTheDocument()
  })

  it("offers the Expiring warranties view while only loans are hidden", async () => {
    server.use(
      ...groupHandlers.list([{ ...groupFixture[0], hidden_sections: ["loans"] }]),
      ...commodityHandlers.list(SLUG, []),
      ...commodityHandlers.values(SLUG, { globalTotal: 0 })
    )
    renderDashboard()
    const card = await screen.findByTestId("dashboard-suggested-views")
    expect(
      within(card).getByTestId("dashboard-suggested-view-add-expiringWarranties")
    ).toBeInTheDocument()
    expect(
      within(card).queryByTestId("dashboard-suggested-view-add-lentOut")
    ).not.toBeInTheDocument()
  })
})
