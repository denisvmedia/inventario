import { QueryClient, QueryClientProvider } from "@tanstack/react-query"
import { act, renderHook, waitFor } from "@testing-library/react"
import { http, HttpResponse } from "msw"
import { type ReactNode } from "react"
import { MemoryRouter, Route, Routes } from "react-router-dom"
import { beforeEach, describe, expect, it } from "vitest"

import { commodityKeys } from "@/features/commodities/keys"
import { GroupProvider, useCurrentGroup } from "@/features/group/GroupContext"
import {
  useDeleteLoan,
  useGroupLoans,
  useLoanTotals,
  useReturnLoan,
  useStartLoan,
} from "@/features/loans/hooks"
import { savedViewKeys } from "@/features/saved-views/keys"
import { clearAuth, setAccessToken } from "@/lib/auth-storage"
import { __resetGroupContextForTests } from "@/lib/group-context"
import { __resetHttpForTests } from "@/lib/http"
import { apiUrl, groupHandlers, loanHandlers } from "@/test/handlers"
import { server } from "@/test/server"

const SLUG = "household"
const LOAN = {
  id: "loan-1",
  commodity_id: "c1",
  borrower_name: "Neighbor",
  lent_at: "2026-01-01",
}

function makeWrapper(client: QueryClient) {
  return function Wrapper({ children }: { children: ReactNode }) {
    return (
      <QueryClientProvider client={client}>
        <MemoryRouter initialEntries={[`/g/${SLUG}`]}>
          <Routes>
            <Route
              path="/g/:groupSlug"
              element={<GroupProvider>{children as React.ReactElement}</GroupProvider>}
            />
          </Routes>
        </MemoryRouter>
      </QueryClientProvider>
    )
  }
}

beforeEach(() => {
  clearAuth()
  __resetGroupContextForTests()
  __resetHttpForTests()
  setAccessToken("good-token")
  server.use(
    ...groupHandlers.list([{ id: "g1", slug: SLUG, name: "Household" }]),
    ...loanHandlers.startLoan(SLUG, "c1", LOAN),
    ...loanHandlers.returnLoan(SLUG, "c1", "loan-1", { ...LOAN, returned_at: "2026-02-01" }),
    ...loanHandlers.deleteLoan(SLUG, "c1", "loan-1")
  )
})

// Which items the lent_out filter selects changes when a loan starts, ends or
// is deleted, so each of those mutations marks the saved view counts and the
// item lists stale: a dashboard card shows both, and they must agree.
describe("features/loans/hooks", () => {
  it.each([
    {
      name: "starting a loan",
      run: (r: ReturnType<typeof useHooks>) =>
        r.start.mutateAsync({
          commodity_id: "c1",
          borrower_name: "Neighbor",
          lent_at: "2026-01-01",
        }),
    },
    {
      name: "returning a loan",
      run: (r: ReturnType<typeof useHooks>) =>
        r.ret.mutateAsync({ commodityID: "c1", loanID: "loan-1" }),
    },
    {
      name: "deleting a loan",
      run: (r: ReturnType<typeof useHooks>) =>
        r.del.mutateAsync({ commodityID: "c1", loanID: "loan-1" }),
    },
  ])("$name invalidates the saved view counts and the item lists", async ({ run }) => {
    const client = new QueryClient({
      defaultOptions: { queries: { retry: false }, mutations: { retry: false } },
    })
    const keys = [
      savedViewKeys.counts(SLUG),
      commodityKeys.list(SLUG, { lentOut: true, page: 1, perPage: 5 }),
      commodityKeys.allList(SLUG, { lentOut: true }),
      commodityKeys.tagCounts(SLUG, { lentOut: true }),
    ]
    for (const key of keys) client.setQueryData(key, {})
    const { result } = renderHook(useHooks, { wrapper: makeWrapper(client) })
    await waitFor(() => expect(result.current.group?.slug).toBe(SLUG))
    for (const key of keys) expect(client.getQueryState(key)?.isInvalidated).toBe(false)

    await act(async () => {
      await run(result.current)
    })

    for (const key of keys) expect(client.getQueryState(key)?.isInvalidated).toBe(true)
  })
})

// The sidebar reads the loan totals on every page. Covers cost a photo read
// and a signed URL per item, so only the Lent out page asks for them.
describe("loan list requests", () => {
  function recordRequests() {
    const urls: URL[] = []
    server.use(
      http.get(apiUrl(`/g/${SLUG}/loans`), ({ request }) => {
        urls.push(new URL(request.url))
        return HttpResponse.json({ data: [], meta: { loans: 0, total: 0 } })
      })
    )
    return urls
  }

  it("leaves covers off for the totals", async () => {
    const urls = recordRequests()
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    const { result } = renderHook(() => useLoanTotals(), { wrapper: makeWrapper(client) })
    await waitFor(() => expect(result.current.overdue).toBe(0))
    expect(urls).toHaveLength(2)
    for (const url of urls) expect(url.searchParams.has("include")).toBe(false)
  })

  it("asks for covers when the list does", async () => {
    const urls = recordRequests()
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    const { result } = renderHook(() => useGroupLoans({ state: "open", covers: true }), {
      wrapper: makeWrapper(client),
    })
    await waitFor(() => expect(result.current.isSuccess).toBe(true))
    expect(urls.map((url) => url.searchParams.get("include"))).toEqual(["covers"])
  })
})

function useHooks() {
  const { currentGroup } = useCurrentGroup()
  return {
    group: currentGroup,
    start: useStartLoan(),
    ret: useReturnLoan(),
    del: useDeleteLoan(),
  }
}
