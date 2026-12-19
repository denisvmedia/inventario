import { useState } from "react"
import { Pagination, pageWithin } from "@/components/common/Pagination"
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
import { useGroupServices, useServiceTotals } from "@/features/services/hooks"
import {
  daysOverdue,
  hasCost,
  isOpen,
  type ListedService,
  type ServiceState,
} from "@/features/services/api"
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
  const list = useGroupServices({ state, page: requestedPage, perPage: PAGE_SIZE, covers: true })
  const { page, totalPages } = pageWithin(requestedPage, setPage, list.data?.total, PAGE_SIZE)
  const [view, setView] = useStoredItemView(FOLLOW_UP_VIEW_MODE_KEYS.services)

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
      <PageHeader
        title={t("services:list.title")}
        subtitle={t("services:list.subtitle")}
        actions={
          trackingFirstUse(state, totals, list) ? null : (
            <ItemViewToggle value={view} onChange={setView} testIdPrefix="in-service" />
          )
        }
      />

      <TrackingList
        kind="services"
        slug={slug}
        state={state}
        states={VALID_STATES}
        onChange={(v) => setState(parseState(v))}
        totals={totals}
        list={list}
        loading={<ItemViewSkeleton view={view} testId="in-service-loading" />}
        labels={{
          all: t("services:list.stateAll"),
          open: t("services:list.stateOpen"),
          overdue: t("services:list.stateOverdue"),
          completed: t("services:list.stateCompleted"),
        }}
      >
        <ItemCollection
          view={view}
          rows={list.data?.services ?? []}
          rowKey={({ service }) => service.id}
          testId="in-service"
          label={t("services:list.title")}
          itemHeader={t("services:list.headerItem")}
          columns={[
            { id: "provider", header: t("services:list.headerProvider") },
            { id: "reason", header: t("services:list.headerReason") },
            { id: "sent", header: t("services:list.headerSentAt"), className: "whitespace-nowrap" },
            {
              id: "expected",
              header: t("services:list.headerExpectedReturnAt"),
              className: "whitespace-nowrap",
            },
            { id: "cost", header: t("services:list.headerCost") },
            { id: "status", header: t("services:list.headerStatus") },
          ]}
          renderRow={(row) => <ServiceRow row={row} slug={slug} />}
        />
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

function ServiceStatus({ service }: { service: ListedService["service"] }) {
  const { t } = useTranslation(["services"])
  const overdueDays = daysOverdue(service)
  if (!isOpen(service)) {
    return (
      <Badge variant="secondary">
        {t("services:list.returnedStatus", {
          date: service.returned_at ? formatDate(service.returned_at as string) : "",
        })}
      </Badge>
    )
  }
  if (overdueDays > 0) {
    return (
      <Badge variant="destructive">
        {t("services:list.overdueStatus", { count: overdueDays })}
      </Badge>
    )
  }
  return <Badge>{t("services:list.openStatus")}</Badge>
}

function ServiceRow({ row: { service, commodity }, slug }: { row: ListedService; slug: string }) {
  const { t } = useTranslation(["services"])
  const sent = service.sent_at ? formatDate(service.sent_at as string) : ""
  const expected = service.expected_return_at
    ? formatDate(service.expected_return_at as string)
    : "—"
  const cost = hasCost(service) ? `${service.cost_amount} ${service.cost_currency}` : null
  const provider = (
    <>
      <span>{service.provider_name}</span>
      {service.provider_contact ? (
        <>
          {" "}
          <span className="text-muted-foreground">({service.provider_contact})</span>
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
        testId: `in-service-row-${service.id}`,
        details: [
          <span key="provider" className="text-foreground">
            {provider}
          </span>,
          service.reason ? (
            <ItemFact key="reason" label={t("services:list.headerReason")}>
              {service.reason}
            </ItemFact>
          ) : null,
          sent ? (
            <ItemFact key="sent" label={t("services:list.headerSentAt")}>
              {sent}
            </ItemFact>
          ) : null,
          <ItemFact key="expected" label={t("services:list.headerExpectedReturnAt")}>
            {expected}
          </ItemFact>,
          cost ? (
            <ItemFact key="cost" label={t("services:list.headerCost")}>
              {cost}
            </ItemFact>
          ) : null,
        ],
        status: <ServiceStatus service={service} />,
      }}
      cells={[
        provider,
        <span key="reason" className="text-muted-foreground">
          {service.reason ? service.reason : "—"}
        </span>,
        <span key="sent" className="whitespace-nowrap text-muted-foreground">
          {sent}
        </span>,
        <span key="expected" className="whitespace-nowrap text-muted-foreground">
          {expected}
        </span>,
        <span key="cost" className="whitespace-nowrap text-muted-foreground">
          {cost ?? "—"}
        </span>,
        <ServiceStatus key="status" service={service} />,
      ]}
    />
  )
}
