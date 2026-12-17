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
import { Card, CardContent } from "@/components/ui/card"
import { Page, PageHeader } from "@/components/ui/page"
import { Skeleton } from "@/components/ui/skeleton"
import { daysUntilDue } from "@/features/maintenance/api"
import { useGroupMaintenance } from "@/features/maintenance/hooks"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useGroupPermissions } from "@/features/group/roles"
import { formatDate } from "@/lib/intl"
import { cn } from "@/lib/utils"

const PAGE_SIZE = 100

// MaintenanceListPage is the dedicated /maintenance surface (#1368) —
// group-wide list of schedules ordered by next_due_at. Each row links
// to the parent commodity so the user can drill into the Maintenance
// tab there to mark done, edit cadence, or delete.
export function MaintenanceListPage() {
  const { t } = useTranslation(["maintenance", "common"])
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""

  const { canEditContent } = useGroupPermissions()
  const [requestedPage, setPage] = useState(1)
  const list = useGroupMaintenance({ page: requestedPage, perPage: PAGE_SIZE }, { enabled: !!slug })
  const { page, totalPages } = pageWithin(requestedPage, setPage, list.data?.total, PAGE_SIZE)
  const loading = list.isPending || list.isPlaceholderData
  const empty = list.isSuccess && !loading && list.data.total === 0
  const rows = list.data?.schedules ?? []

  return (
    <Page width="wide" className="max-sm:px-0" data-testid="page-maintenance">
      <RouteTitle title={t("maintenance:list.heading")} />
      <PageHeader
        title={t("maintenance:list.heading")}
        subtitle={empty ? undefined : t("maintenance:list.subheading")}
      />

      {loading ? (
        <div className="flex flex-col gap-2" data-testid="maintenance-loading">
          <Skeleton className="h-10" />
          <Skeleton className="h-10" />
          <Skeleton className="h-10" />
        </div>
      ) : list.isError ? (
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
        <Card className="min-w-0">
          <CardContent className="space-y-4">
            <div className="overflow-x-auto">
              <table className="w-full text-sm" data-testid="maintenance-table">
                <thead className="text-left text-xs text-muted-foreground">
                  <tr>
                    <th className="px-2 py-2 font-medium">{t("maintenance:list.commodity")}</th>
                    <th className="px-2 py-2 font-medium">{t("maintenance:list.schedule")}</th>
                    <th className="px-2 py-2 font-medium">{t("maintenance:list.nextDue")}</th>
                    <th className="px-2 py-2 font-medium">{t("maintenance:list.lastDone")}</th>
                  </tr>
                </thead>
                <tbody>
                  {rows.map(({ schedule, commodity }) => {
                    // Paused (enabled = false) schedules suppress the
                    // urgent badges — the worker also skips them on the
                    // scan side, so showing "Overdue" / "Due soon" on a
                    // row that won't fire any reminder would be a UX lie.
                    const active = !!schedule.enabled
                    const days = active ? daysUntilDue(schedule) : null
                    const overdue = active && days !== null && days < 0
                    const dueSoon = active && days !== null && days >= 0 && days <= 14
                    return (
                      <tr
                        key={schedule.id}
                        className={cn(
                          "border-t border-border",
                          overdue
                            ? "bg-destructive/5"
                            : dueSoon
                              ? "bg-status-expiring/10"
                              : undefined
                        )}
                        data-testid={`maintenance-row-${schedule.id}`}
                      >
                        <td className="px-2 py-2">
                          {commodity ? (
                            <Link
                              to={`/g/${encodeURIComponent(slug)}/commodities/${encodeURIComponent(commodity.id)}?tab=maintenance`}
                              className="font-medium wrap-anywhere hover:underline"
                            >
                              {commodity.name}
                            </Link>
                          ) : (
                            <span className="text-muted-foreground">
                              {t("maintenance:list.noCommodity")}
                            </span>
                          )}
                        </td>
                        <td className="px-2 py-2">
                          <div className="font-medium wrap-anywhere">{schedule.title}</div>
                          <div className="text-xs text-muted-foreground">
                            {t("maintenance:row.intervalLabel", {
                              defaultValue: "Every {{count}} days",
                              count: schedule.interval_days ?? 0,
                            })}
                          </div>
                        </td>
                        <td className="px-2 py-2">
                          <div>{schedule.next_due_at ? formatDate(schedule.next_due_at) : "—"}</div>
                          {overdue ? (
                            <Badge variant="destructive" className="mt-1">
                              {t("maintenance:row.overdue")}
                            </Badge>
                          ) : dueSoon ? (
                            <Badge variant="secondary" className="mt-1">
                              {t("maintenance:row.dueSoon")}
                            </Badge>
                          ) : !schedule.enabled ? (
                            <Badge variant="outline" className="mt-1">
                              {t("maintenance:row.paused")}
                            </Badge>
                          ) : null}
                        </td>
                        <td className="px-2 py-2 text-muted-foreground">
                          {schedule.last_done_at ? formatDate(schedule.last_done_at) : "—"}
                        </td>
                      </tr>
                    )
                  })}
                </tbody>
              </table>
            </div>
            {totalPages > 1 ? (
              <Pagination
                page={page}
                totalPages={totalPages}
                onChange={setPage}
                testId="maintenance-pagination"
              />
            ) : null}
          </CardContent>
        </Card>
      )}
    </Page>
  )
}
