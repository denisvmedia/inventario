import { useState } from "react"
import { useTranslation } from "react-i18next"
import { Link, useSearchParams } from "react-router-dom"

import { RouteTitle } from "@/components/routing/RouteTitle"
import { Badge } from "@/components/ui/badge"
import { TrackingList } from "@/components/common/TrackingList"
import { Page, PageHeader } from "@/components/ui/page"
import { useGroupLoans, useLoanTotals } from "@/features/loans/hooks"
import { daysOverdue, isOpen, type LoanState } from "@/features/loans/api"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { formatDate } from "@/lib/intl"
import { Pagination, pageWithin } from "@/components/common/Pagination"

const VALID_STATES: readonly LoanState[] = ["all", "open", "overdue", "returned"]

function parseState(raw: string | null): LoanState {
  return (VALID_STATES as readonly string[]).includes(raw ?? "") ? (raw as LoanState) : "all"
}

// LoansListPage is the dedicated /lent surface — group-wide list of
// loans with a state filter (open / overdue / returned / all). Each
// row links to the parent commodity so the user can drill into the
// Lend tab there to mark a return or update the borrower contact.
const PAGE_SIZE = 50

export function LoansListPage() {
  const { t } = useTranslation(["loans", "common"])
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  const [searchParams, setSearchParams] = useSearchParams()
  const state = parseState(searchParams.get("state"))

  // One page of PAGE_SIZE, with meta.total driving the pager that reaches the
  // rest (#2467).
  const [requestedPage, setPage] = useState(1)
  const totals = useLoanTotals({ history: true })
  const list = useGroupLoans({ state, page: requestedPage, perPage: PAGE_SIZE })
  const { page, totalPages } = pageWithin(requestedPage, setPage, list.data?.total, PAGE_SIZE)

  function setState(next: LoanState) {
    const params = new URLSearchParams(searchParams)
    if (next === "all") {
      params.delete("state")
    } else {
      params.set("state", next)
    }
    setSearchParams(params, { replace: true })
    // A new filter starts at the top: page 7 of the old set is not a
    // meaningful position in the new one.
    setPage(1)
  }

  return (
    <Page width="wide" className="max-sm:px-0" data-testid="page-lent">
      <RouteTitle title={t("loans:list.title")} />
      <PageHeader title={t("loans:list.title")} subtitle={t("loans:list.subtitle")} />

      <TrackingList
        kind="loans"
        slug={slug}
        state={state}
        states={VALID_STATES}
        onChange={(v) => setState(parseState(v))}
        totals={totals}
        list={list}
        labels={{
          all: t("loans:list.stateAll"),
          open: t("loans:list.stateOpen"),
          overdue: t("loans:list.stateOverdue"),
          returned: t("loans:list.stateReturned"),
        }}
      >
        <div className="overflow-x-auto">
          <table className="w-full text-sm" data-testid="lent-table">
            <thead className="text-left text-xs text-muted-foreground">
              <tr>
                <th className="px-2 py-2 font-medium">{t("loans:list.headerItem")}</th>
                <th className="px-2 py-2 font-medium">{t("loans:list.headerBorrower")}</th>
                <th className="px-2 py-2 font-medium">{t("loans:list.headerLentAt")}</th>
                <th className="px-2 py-2 font-medium">{t("loans:list.headerDueBackAt")}</th>
                <th className="px-2 py-2 font-medium">{t("loans:list.headerStatus")}</th>
              </tr>
            </thead>
            <tbody>
              {(list.data?.loans ?? []).map(({ loan, commodity }) => {
                const overdueDays = daysOverdue(loan)
                const open = isOpen(loan)
                return (
                  <tr
                    key={loan.id}
                    className="border-t border-border"
                    data-testid={`lent-row-${loan.id}`}
                  >
                    <td className="px-2 py-2">
                      {commodity ? (
                        <Link
                          to={`/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(commodity.id)}`}
                          className="font-medium hover:underline"
                        >
                          {commodity.name}
                        </Link>
                      ) : (
                        <span className="text-muted-foreground">—</span>
                      )}
                    </td>
                    <td className="px-2 py-2">
                      <span>{loan.borrower_name}</span>
                      {loan.borrower_contact ? (
                        <span className="ml-1 text-muted-foreground">
                          ({loan.borrower_contact})
                        </span>
                      ) : null}
                    </td>
                    <td className="px-2 py-2 text-muted-foreground">
                      {loan.lent_at ? formatDate(loan.lent_at as string) : ""}
                    </td>
                    <td className="px-2 py-2 text-muted-foreground">
                      {loan.due_back_at ? formatDate(loan.due_back_at as string) : "—"}
                    </td>
                    <td className="px-2 py-2">
                      {!open ? (
                        <Badge variant="secondary">
                          {t("loans:list.returnedStatus", {
                            date: loan.returned_at ? formatDate(loan.returned_at as string) : "",
                          })}
                        </Badge>
                      ) : overdueDays > 0 ? (
                        <Badge variant="destructive">
                          {t("loans:list.overdueStatus", { count: overdueDays })}
                        </Badge>
                      ) : (
                        <Badge>{t("loans:list.openStatus")}</Badge>
                      )}
                    </td>
                  </tr>
                )
              })}
            </tbody>
          </table>
        </div>
        {totalPages > 1 ? (
          <div className="pt-4">
            <Pagination
              page={page}
              totalPages={totalPages}
              onChange={setPage}
              testId="loans-pagination"
            />
          </div>
        ) : null}
      </TrackingList>
    </Page>
  )
}
