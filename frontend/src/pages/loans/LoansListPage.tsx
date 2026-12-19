import { useState } from "react"
import { useTranslation } from "react-i18next"
import { useSearchParams } from "react-router-dom"

import { RouteTitle } from "@/components/routing/RouteTitle"
import { Badge } from "@/components/ui/badge"
import { TrackingList, trackingFirstUse } from "@/components/common/TrackingList"
import {
  ItemCollection,
  ItemCollectionRow,
  ItemFact,
  ItemViewSkeleton,
  ItemViewToggle,
  useStoredItemView,
} from "@/components/items/ItemCollection"
import { FOLLOW_UP_VIEW_MODE_KEYS } from "@/features/commodities/viewMode"
import { Page, PageHeader } from "@/components/ui/page"
import { useGroupLoans, useLoanTotals } from "@/features/loans/hooks"
import { daysOverdue, isOpen, type ListedLoan, type LoanState } from "@/features/loans/api"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { formatDate } from "@/lib/intl"
import { Pagination, pageWithin } from "@/components/common/Pagination"

const VALID_STATES: readonly LoanState[] = ["all", "open", "overdue", "returned"]

function parseState(raw: string | null): LoanState {
  return (VALID_STATES as readonly string[]).includes(raw ?? "") ? (raw as LoanState) : "all"
}

// LoansListPage is the dedicated /lent surface — group-wide list of
// loans with a state filter (open / overdue / returned / all), in the
// photo card, compact card or list layout of the Items list. Each row
// links to the parent commodity so the user can drill into the Lend tab
// there to mark a return or update the borrower contact.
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
  const list = useGroupLoans({ state, page: requestedPage, perPage: PAGE_SIZE, covers: true })
  const { page, totalPages } = pageWithin(requestedPage, setPage, list.data?.total, PAGE_SIZE)
  const [view, setView] = useStoredItemView(FOLLOW_UP_VIEW_MODE_KEYS.loans)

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
      <PageHeader
        title={t("loans:list.title")}
        subtitle={t("loans:list.subtitle")}
        actions={
          trackingFirstUse(state, totals, list) ? null : (
            <ItemViewToggle value={view} onChange={setView} testIdPrefix="lent" />
          )
        }
      />

      <TrackingList
        kind="loans"
        slug={slug}
        state={state}
        states={VALID_STATES}
        onChange={(v) => setState(parseState(v))}
        totals={totals}
        list={list}
        loading={<ItemViewSkeleton view={view} testId="lent-loading" />}
        labels={{
          all: t("loans:list.stateAll"),
          open: t("loans:list.stateOpen"),
          overdue: t("loans:list.stateOverdue"),
          returned: t("loans:list.stateReturned"),
        }}
      >
        <ItemCollection
          view={view}
          rows={list.data?.loans ?? []}
          rowKey={({ loan }) => loan.id}
          testId="lent"
          label={t("loans:list.title")}
          itemHeader={t("loans:list.headerItem")}
          columns={[
            { id: "borrower", header: t("loans:list.headerBorrower") },
            { id: "lent", header: t("loans:list.headerLentAt") },
            { id: "due", header: t("loans:list.headerDueBackAt") },
            { id: "status", header: t("loans:list.headerStatus") },
          ]}
          renderRow={(row) => <LoanRow row={row} slug={slug} />}
        />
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

function LoanStatus({ loan }: { loan: ListedLoan["loan"] }) {
  const { t } = useTranslation(["loans"])
  const overdueDays = daysOverdue(loan)
  if (!isOpen(loan)) {
    return (
      <Badge variant="secondary">
        {t("loans:list.returnedStatus", {
          date: loan.returned_at ? formatDate(loan.returned_at as string) : "",
        })}
      </Badge>
    )
  }
  if (overdueDays > 0) {
    return (
      <Badge variant="destructive">{t("loans:list.overdueStatus", { count: overdueDays })}</Badge>
    )
  }
  return <Badge>{t("loans:list.openStatus")}</Badge>
}

function LoanRow({ row: { loan, commodity }, slug }: { row: ListedLoan; slug: string }) {
  const { t } = useTranslation(["loans", "common"])
  const lent = loan.lent_at ? formatDate(loan.lent_at as string) : ""
  const due = loan.due_back_at ? formatDate(loan.due_back_at as string) : "—"
  const borrower = (
    <>
      <span>{loan.borrower_name}</span>
      {loan.borrower_contact ? (
        <>
          {" "}
          <span className="text-muted-foreground">({loan.borrower_contact})</span>
        </>
      ) : null}
    </>
  )
  return (
    <ItemCollectionRow
      entry={{
        name: commodity?.name ?? "—",
        href: commodity
          ? `/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(commodity.id)}`
          : undefined,
        cover: commodity?.cover,
        type: commodity?.type,
        testId: `lent-row-${loan.id}`,
        details: [
          <span key="borrower" className="text-foreground">
            {borrower}
          </span>,
          lent ? (
            <ItemFact key="lent" label={t("loans:list.headerLentAt")}>
              {lent}
            </ItemFact>
          ) : null,
          <ItemFact key="due" label={t("loans:list.headerDueBackAt")}>
            {due}
          </ItemFact>,
        ],
        status: <LoanStatus loan={loan} />,
      }}
      cells={[
        borrower,
        <span key="lent" className="whitespace-nowrap text-muted-foreground">
          {lent}
        </span>,
        <span key="due" className="whitespace-nowrap text-muted-foreground">
          {due}
        </span>,
        <LoanStatus key="status" loan={loan} />,
      ]}
    />
  )
}
