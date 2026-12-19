import { CalendarClock } from "lucide-react"
import { useState } from "react"
import { useTranslation } from "react-i18next"
import { Link } from "react-router-dom"

import { GuidedEmpty } from "@/components/common/GuidedEmpty"
import { Pagination, pageWithin } from "@/components/common/Pagination"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { Badge } from "@/components/ui/badge"
import { ListLoadError } from "@/components/common/ListLoadError"
import { Button } from "@/components/ui/button"
import { Page, PageHeader } from "@/components/ui/page"
import {
  ItemCollection,
  ItemCollectionRow,
  ItemFact,
  ItemViewToggle,
  useStoredItemView,
} from "@/components/items/ItemCollection"
import { FOLLOW_UP_VIEW_MODE_KEYS } from "@/features/commodities/viewMode"
import { daysUntilDue, type ListedMaintenanceSchedule } from "@/features/maintenance/api"
import { useGroupMaintenance } from "@/features/maintenance/hooks"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useGroupPermissions } from "@/features/group/roles"
import { formatDate } from "@/lib/intl"

const PAGE_SIZE = 100

// MaintenanceListPage is the dedicated /maintenance surface (#1368) —
// group-wide list of schedules ordered by next_due_at, in the photo card,
// compact card or list layout of the Items list. Each row links
// to the parent commodity so the user can drill into the Maintenance
// tab there to mark done, edit cadence, or delete.
export function MaintenanceListPage() {
  const { t } = useTranslation(["maintenance", "common"])
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""

  const { canEditContent } = useGroupPermissions()
  const [requestedPage, setPage] = useState(1)
  const list = useGroupMaintenance(
    { page: requestedPage, perPage: PAGE_SIZE, covers: true },
    { enabled: !!slug }
  )
  const { page, totalPages } = pageWithin(requestedPage, setPage, list.data?.total, PAGE_SIZE)
  const loading = list.isPending || list.isPlaceholderData
  const empty = list.isSuccess && !loading && list.data.total === 0
  const rows = list.data?.schedules ?? []
  const [view, setView] = useStoredItemView(FOLLOW_UP_VIEW_MODE_KEYS.maintenance)

  return (
    <Page width="wide" className="max-sm:px-0" data-testid="page-maintenance">
      <RouteTitle title={t("maintenance:list.heading")} />
      <PageHeader
        title={t("maintenance:list.heading")}
        subtitle={empty ? undefined : t("maintenance:list.subheading")}
        actions={
          empty ? null : (
            <ItemViewToggle value={view} onChange={setView} testIdPrefix="maintenance" />
          )
        }
      />

      {list.isError && !loading ? (
        <ListLoadError testId="maintenance-error" onRetry={() => void list.refetch()} />
      ) : empty ? (
        <GuidedEmpty
          icon={CalendarClock}
          title={t("maintenance:list.empty")}
          description={
            canEditContent ? t("maintenance:list.firstSchedule") : t("maintenance:list.readOnly")
          }
          testId="maintenance-empty"
        >
          <Button asChild size="sm">
            <Link to={`/g/${encodeURIComponent(slug)}/commodities`}>
              {t("maintenance:list.openItems")}
            </Link>
          </Button>
        </GuidedEmpty>
      ) : (
        <>
          <ItemCollection
            view={view}
            rows={rows}
            rowKey={({ schedule }) => schedule.id}
            testId="maintenance"
            label={t("maintenance:list.heading")}
            loading={loading}
            itemHeader={t("maintenance:list.commodity")}
            columns={[
              { id: "schedule", header: t("maintenance:list.schedule") },
              { id: "next", header: t("maintenance:list.nextDue") },
              { id: "last", header: t("maintenance:list.lastDone") },
            ]}
            renderRow={(row) => <ScheduleRow row={row} slug={slug} />}
          />
          {!loading && totalPages > 1 ? (
            <Pagination
              page={page}
              totalPages={totalPages}
              onChange={setPage}
              testId="maintenance-pagination"
            />
          ) : null}
        </>
      )}
    </Page>
  )
}

function ScheduleRow({
  row: { schedule, commodity },
  slug,
}: {
  row: ListedMaintenanceSchedule
  slug: string
}) {
  const { t } = useTranslation(["maintenance"])
  // Paused (enabled = false) schedules suppress the urgent badges — the
  // worker also skips them on the scan side, so showing "Overdue" / "Due
  // soon" on a row that won't fire any reminder would be a UX lie.
  const active = !!schedule.enabled
  const days = active ? daysUntilDue(schedule) : null
  const overdue = active && days !== null && days < 0
  const dueSoon = active && days !== null && days >= 0 && days <= 14
  const next = schedule.next_due_at ? formatDate(schedule.next_due_at) : "—"
  const last = schedule.last_done_at ? formatDate(schedule.last_done_at) : "—"
  const interval = t("maintenance:row.intervalLabel", {
    defaultValue: "Every {{count}} days",
    count: schedule.interval_days ?? 0,
  })
  const badge = overdue ? (
    <Badge variant="destructive">{t("maintenance:row.overdue")}</Badge>
  ) : dueSoon ? (
    <Badge variant="secondary">{t("maintenance:row.dueSoon")}</Badge>
  ) : !schedule.enabled ? (
    <Badge variant="outline">{t("maintenance:row.paused")}</Badge>
  ) : null
  return (
    <ItemCollectionRow
      entry={{
        name: commodity?.name ?? t("maintenance:list.noCommodity"),
        href: commodity
          ? `/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(commodity.id)}?tab=maintenance`
          : undefined,
        cover: commodity?.cover,
        type: commodity?.type,
        testId: `maintenance-row-${schedule.id}`,
        rowClassName: overdue ? "bg-destructive/5" : dueSoon ? "bg-status-expiring/10" : undefined,
        details: [
          <span key="title" className="text-foreground">
            {schedule.title}
          </span>,
          interval,
          <ItemFact key="next" label={t("maintenance:list.nextDue")}>
            {next}
          </ItemFact>,
          <ItemFact key="last" label={t("maintenance:list.lastDone")}>
            {last}
          </ItemFact>,
        ],
        status: badge,
      }}
      cells={[
        <div key="schedule">
          <div className="font-medium wrap-anywhere">{schedule.title}</div>
          <div className="text-xs text-muted-foreground">{interval}</div>
        </div>,
        <div key="next">
          <div>{next}</div>
          {badge ? <div className="mt-1">{badge}</div> : null}
        </div>,
        <span key="last" className="text-muted-foreground">
          {last}
        </span>,
      ]}
    />
  )
}
