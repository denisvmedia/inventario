import { useState } from "react"
import { Pagination, pageWithin } from "@/components/common/Pagination"
import { useTranslation } from "react-i18next"
import { Link, useSearchParams } from "react-router-dom"

import { RouteTitle } from "@/components/routing/RouteTitle"
import { Badge } from "@/components/ui/badge"
import { TrackingList } from "@/components/common/TrackingList"
import { Page, PageHeader } from "@/components/ui/page"
import { useGroupServices, useServiceTotals } from "@/features/services/hooks"
import { daysOverdue, hasCost, isOpen, type ServiceState } from "@/features/services/api"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { formatDate } from "@/lib/intl"

const VALID_STATES: readonly ServiceState[] = ["all", "open", "overdue", "completed"]

function parseState(raw: string | null): ServiceState {
  return (VALID_STATES as readonly string[]).includes(raw ?? "") ? (raw as ServiceState) : "all"
}

const PAGE_SIZE = 50

export function ServicesListPage() {
  const { t } = useTranslation(["services", "common"])
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  const [searchParams, setSearchParams] = useSearchParams()
  const state = parseState(searchParams.get("state"))

  const [requestedPage, setPage] = useState(1)
  const totals = useServiceTotals({ history: true })
  const list = useGroupServices({ state, page: requestedPage, perPage: PAGE_SIZE })
  const { page, totalPages } = pageWithin(requestedPage, setPage, list.data?.total, PAGE_SIZE)

  function setState(next: ServiceState) {
    const params = new URLSearchParams(searchParams)
    if (next === "all") {
      params.delete("state")
    } else {
      params.set("state", next)
    }
    setSearchParams(params, { replace: true })
    setPage(1)
  }

  return (
    <Page width="wide" className="max-sm:px-0" data-testid="page-in-service">
      <RouteTitle title={t("services:list.title")} />
      <PageHeader title={t("services:list.title")} subtitle={t("services:list.subtitle")} />

      <TrackingList
        kind="services"
        slug={slug}
        state={state}
        states={VALID_STATES}
        onChange={(v) => setState(parseState(v))}
        totals={totals}
        list={list}
        labels={{
          all: t("services:list.stateAll"),
          open: t("services:list.stateOpen"),
          overdue: t("services:list.stateOverdue"),
          completed: t("services:list.stateCompleted"),
        }}
      >
        <div className="overflow-x-auto">
          <table className="w-full text-sm" data-testid="in-service-table">
            <thead className="whitespace-nowrap text-left text-xs text-muted-foreground">
              <tr>
                <th className="px-2 py-2 font-medium">{t("services:list.headerItem")}</th>
                <th className="px-2 py-2 font-medium">{t("services:list.headerProvider")}</th>
                <th className="px-2 py-2 font-medium">{t("services:list.headerReason")}</th>
                <th className="px-2 py-2 font-medium">{t("services:list.headerSentAt")}</th>
                <th className="px-2 py-2 font-medium">
                  {t("services:list.headerExpectedReturnAt")}
                </th>
                <th className="px-2 py-2 font-medium">{t("services:list.headerCost")}</th>
                <th className="px-2 py-2 font-medium">{t("services:list.headerStatus")}</th>
              </tr>
            </thead>
            <tbody>
              {(list.data?.services ?? []).map(({ service, commodity }) => {
                const overdueDays = daysOverdue(service)
                const open = isOpen(service)
                return (
                  <tr
                    key={service.id}
                    className="border-t border-border"
                    data-testid={`in-service-row-${service.id}`}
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
                      <span>{service.provider_name}</span>
                      {service.provider_contact ? (
                        <span className="ml-1 text-muted-foreground">
                          ({service.provider_contact})
                        </span>
                      ) : null}
                    </td>
                    <td className="px-2 py-2 text-muted-foreground">
                      {service.reason ? service.reason : "—"}
                    </td>
                    <td className="whitespace-nowrap px-2 py-2 text-muted-foreground">
                      {service.sent_at ? formatDate(service.sent_at as string) : ""}
                    </td>
                    <td className="whitespace-nowrap px-2 py-2 text-muted-foreground">
                      {service.expected_return_at
                        ? formatDate(service.expected_return_at as string)
                        : "—"}
                    </td>
                    <td className="whitespace-nowrap px-2 py-2 text-muted-foreground">
                      {hasCost(service) ? (
                        <>
                          {service.cost_amount} {service.cost_currency}
                        </>
                      ) : (
                        "—"
                      )}
                    </td>
                    <td className="px-2 py-2">
                      {!open ? (
                        <Badge variant="secondary">
                          {t("services:list.returnedStatus", {
                            date: service.returned_at
                              ? formatDate(service.returned_at as string)
                              : "",
                          })}
                        </Badge>
                      ) : overdueDays > 0 ? (
                        <Badge variant="destructive">
                          {t("services:list.overdueStatus", { count: overdueDays })}
                        </Badge>
                      ) : (
                        <Badge>{t("services:list.openStatus")}</Badge>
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
              testId="services-pagination"
            />
          </div>
        ) : null}
      </TrackingList>
    </Page>
  )
}
