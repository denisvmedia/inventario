import { screen, waitFor } from "@testing-library/react"
import userEvent from "@testing-library/user-event"
import { axe } from "jest-axe"
import { Route } from "react-router-dom"
import { beforeAll, beforeEach, describe, expect, it } from "vitest"

import { GroupProvider } from "@/features/group/GroupContext"
import { ConfirmProvider } from "@/hooks/useConfirm"
import { initI18n } from "@/i18n"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests, setCurrentGroupSlug } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import { LoansListPage } from "@/pages/loans/LoansListPage"
import { groupHandlers, loanHandlers } from "@/test/handlers"
import { renderWithProviders } from "@/test/render"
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
  // Pre-arm the http client's slug slot — GroupProvider mirrors it via
  // useEffect (post-first-paint), but the first useGroupLoans fetch
  // can fire before that effect resolves; without this arming, the
  // request leaves without /g/{slug}/ and MSW returns 404.
  setCurrentGroupSlug(SLUG)
})

function renderPage(initialPath = `/g/${SLUG}/lent`) {
  return renderWithProviders({
    initialPath,
    routes: (
      <Route
        path="/g/:groupSlug/lent"
        element={
          <ConfirmProvider>
            <GroupProvider>
              <main>
                <LoansListPage />
              </main>
            </GroupProvider>
          </ConfirmProvider>
        }
      />
    ),
  })
}

describe("<LoansListPage />", () => {
  it("renders the empty state when there are no loans", async () => {
    server.use(...groupHandlers.list(groupFixture), ...loanHandlers.listGroup(SLUG, []))
    renderPage()
    // The top bar and the browser tab name the page.
    await waitFor(() => expect(document.title).toBe("Lent out · Inventario"))
    expect(await screen.findByTestId("lent-empty")).toBeInTheDocument()
    expect(screen.queryByTestId("lent-table")).toBeNull()
    expect(screen.queryByRole("tablist")).toBeNull()
    expect(screen.getByRole("link", { name: "Open items" })).toHaveAttribute(
      "href",
      `/g/${SLUG}/commodities`
    )
  })

  it("renders the table with one row per loan + commodity link", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...loanHandlers.listGroup(SLUG, [
        {
          id: "loan-1",
          commodity_id: "c1",
          borrower_name: "Alice",
          lent_at: "2026-04-01",
          due_back_at: "2026-04-15",
          returned_at: null,
          commodity: { id: "c1", name: "Cordless Drill" },
        },
        {
          id: "loan-2",
          commodity_id: "c2",
          borrower_name: "Bob",
          lent_at: "2026-03-01",
          returned_at: "2026-03-10",
          commodity: { id: "c2", name: "Camping Tent" },
        },
      ])
    )
    renderPage()
    expect(await screen.findByTestId("lent-table")).toBeInTheDocument()
    const row1 = screen.getByTestId("lent-row-loan-1")
    expect(row1).toHaveTextContent("Cordless Drill")
    expect(row1).toHaveTextContent("Alice")
    const row2 = screen.getByTestId("lent-row-loan-2")
    expect(row2).toHaveTextContent("Camping Tent")
    expect(row2).toHaveTextContent("Bob")
  })

  const history = [
    {
      id: "earlier",
      commodity_id: "c1",
      borrower_name: "Workshop",
      lent_at: "2025-01-02",
      returned_at: "2025-02-01",
    },
  ]
  it("keeps history and offers All on an empty open tab", async () => {
    server.use(...groupHandlers.list(groupFixture), ...loanHandlers.listGroup(SLUG, history))
    renderPage(`/g/${SLUG}/lent?state=open`)
    const empty = await screen.findByTestId("lent-empty")
    expect(empty).toHaveTextContent("Show all")
    await waitFor(() => expect(screen.getByTestId("lent-state-returned")).toHaveTextContent("(1)"))
    expect(screen.getByTestId("lent-state-open")).toHaveTextContent("(0)")
    await userEvent.setup().click(screen.getByRole("button", { name: "Show all" }))
    expect(await screen.findByTestId("lent-row-earlier")).toBeInTheDocument()
  })
  it("uses group totals, including records beyond the first page", async () => {
    const many = Array.from({ length: 53 }, (_, index) => ({
      ...history[0],
      id: "row" + index,
      returned_at: null,
      due_back_at:
        index === 52 ? "2025-02-01" : index === 51 ? new Date().toISOString().slice(0, 10) : null,
    }))
    server.use(
      ...groupHandlers.list(groupFixture),
      ...loanHandlers.listGroup(SLUG, [...many, ...history])
    )
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("lent-table")
    for (const [tab, count] of Object.entries({ all: 54, open: 53, overdue: 1, returned: 1 })) {
      await waitFor(() =>
        expect(screen.getByTestId("lent-state-" + tab)).toHaveTextContent(`(${count})`)
      )
    }
    await user.click(screen.getByTestId("loans-pagination-page-2"))
    expect(await screen.findByTestId("lent-row-row52")).toBeInTheDocument()
    await user.click(screen.getByTestId("lent-state-overdue"))
    await waitFor(() => expect(screen.queryByTestId("lent-row-earlier")).toBeNull())
    expect(await screen.findByTestId("lent-row-row52")).toBeInTheDocument()
    expect(screen.getByTestId("lent-state-overdue")).toHaveClass("font-bold")
  })

  it("updates the URL state when a tab is clicked", async () => {
    server.use(...groupHandlers.list(groupFixture), ...loanHandlers.listGroup(SLUG, history))
    const user = userEvent.setup()
    renderPage()
    await screen.findByTestId("lent-state-tabs")
    await user.click(screen.getByTestId("lent-state-overdue"))
    // The "overdue" tab is now selected (aria-selected=true).
    expect(screen.getByTestId("lent-state-overdue")).toHaveAttribute("aria-selected", "true")
  })

  it("preselects the tab matching ?state=open", async () => {
    server.use(...groupHandlers.list(groupFixture), ...loanHandlers.listGroup(SLUG, history))
    renderPage(`/g/${SLUG}/lent?state=open`)
    await screen.findByTestId("lent-state-tabs")
    expect(screen.getByTestId("lent-state-open")).toHaveAttribute("aria-selected", "true")
  })

  it("pages past the first 50 loans and resets the page on a state switch", async () => {
    const user = userEvent.setup()
    // 60 loans: two pages of the 50-per-page list.
    const many = Array.from({ length: 60 }, (_, i) => ({
      id: `loan-${i}`,
      commodity_id: `c${i}`,
      borrower_name: `Borrower ${i}`,
      lent_at: "2026-04-01",
      due_back_at: "2026-04-15",
      returned_at: null,
      commodity: { id: `c${i}`, name: `Item ${i}` },
    }))
    server.use(...groupHandlers.list(groupFixture), ...loanHandlers.listGroup(SLUG, many))
    renderPage()
    expect(await screen.findByTestId("lent-row-loan-0")).toBeInTheDocument()
    expect(screen.queryByTestId("lent-row-loan-50")).toBeNull()

    await user.click(screen.getByTestId("loans-pagination-page-2"))
    expect(await screen.findByTestId("lent-row-loan-50")).toBeInTheDocument()
    expect(screen.queryByTestId("lent-row-loan-0")).toBeNull()

    // A state switch reshuffles the set, so it goes back to page one — page 2
    // of the old filter is not a meaningful position in the new one.
    await user.click(screen.getByTestId("lent-state-open"))
    expect(await screen.findByTestId("lent-row-loan-0")).toBeInTheDocument()
  })

  it("hides the pager when everything fits on one page", async () => {
    server.use(
      ...groupHandlers.list(groupFixture),
      ...loanHandlers.listGroup(SLUG, [
        {
          id: "loan-1",
          commodity_id: "c1",
          borrower_name: "Alice",
          lent_at: "2026-04-01",
          returned_at: null,
          commodity: { id: "c1", name: "Cordless Drill" },
        },
      ])
    )
    renderPage()
    await screen.findByTestId("lent-row-loan-1")
    expect(screen.queryByTestId("loans-pagination")).toBeNull()
  })

  it("is axe-clean once data has loaded", async () => {
    server.use(...groupHandlers.list(groupFixture), ...loanHandlers.listGroup(SLUG, []))
    const { baseElement } = renderPage()
    await screen.findByTestId("lent-empty")
    const results = await axe(baseElement)
    expect(results).toHaveNoViolations()
  })
})
