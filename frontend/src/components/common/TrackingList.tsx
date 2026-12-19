import type { ReactNode } from "react"
import { useTranslation } from "react-i18next"
import { Link } from "react-router-dom"
import { HandCoins, Wrench } from "lucide-react"

import { Button } from "@/components/ui/button"
import { Card, CardContent } from "@/components/ui/card"
import { Skeleton } from "@/components/ui/skeleton"
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs"
import { GuidedEmpty } from "@/components/common/GuidedEmpty"
import { ListLoadError } from "@/components/common/ListLoadError"
import { useGroupPermissions } from "@/features/group/roles"
import { commodityListHref } from "@/features/commodities/query"
import { cn } from "@/lib/utils"

interface TrackingProps<State extends string> {
  kind: "loans" | "services"
  slug: string
  state: State
  onChange: (value: string) => void
  states: readonly State[]
  labels: Record<State, string>
  totals: Record<State, number | undefined> & {
    all?: number
    allError: boolean
    retryAll: () => void
  }
  list: { data?: { total: number }; isPending: boolean; isError: boolean; refetch: () => void }
  // Placeholders while the rows load, in the shape of the page's layout.
  loading?: ReactNode
  // The rows of the open tab. They draw their own frame; the error and
  // the empty tab sit in a card.
  children: ReactNode
}

// Whether the group has no record of the kind at all, so the page shows
// the first-use guide in place of the tabs.
export function trackingFirstUse<State extends string>(
  state: State,
  totals: { all?: number },
  list: { data?: { total: number }; isError: boolean }
): boolean {
  const all = state === "all" ? list.data?.total : totals.all
  return all === 0 && list.data?.total === 0 && !list.isError
}

// Overdue is a subset of Open. Each tab uses the corresponding server
// total, never the number of records on the current page.
export function TrackingList<State extends string>({
  kind,
  slug,
  state,
  onChange,
  states,
  labels,
  totals,
  list,
  loading: rowsLoading,
  children,
}: TrackingProps<State>) {
  const { t } = useTranslation(["common", "loans", "services"])
  const { canEditContent } = useGroupPermissions()
  const loans = kind === "loans"
  const id = loans ? "lent" : "in-service"
  const all = state === "all" ? list.data?.total : totals.all
  const loading = rowsLoading ?? (
    <div className="flex flex-col gap-2" data-testid={`${id}-loading`}>
      <Skeleton className="h-10" />
      <Skeleton className="h-10" />
      <Skeleton className="h-10" />
    </div>
  )
  const needsHistory = state !== "all" && list.data?.total === 0 && all === undefined
  const error = (
    <ListLoadError
      testId={`${kind}-error`}
      onRetry={() => {
        void list.refetch()
        if (totals.allError) void totals.retryAll()
      }}
    />
  )
  if (needsHistory && totals.allError) return error
  if (all === undefined && !list.data?.total) return list.isError ? error : loading
  if (trackingFirstUse(state, totals, list)) {
    return (
      <GuidedEmpty
        testId={`${id}-empty`}
        icon={loans ? HandCoins : Wrench}
        title={loans ? t("loans:list.firstTitle") : t("services:list.firstTitle")}
        description={
          canEditContent
            ? loans
              ? t("loans:list.firstGuide")
              : t("services:list.firstGuide")
            : loans
              ? t("loans:list.firstViewer")
              : t("services:list.firstViewer")
        }
      >
        <Button asChild size="sm">
          <Link to={commodityListHref(slug, {})}>{t("common:tracking.openItems")}</Link>
        </Button>
      </GuidedEmpty>
    )
  }

  return (
    <Tabs value={state} onValueChange={onChange} className="min-w-0 gap-4">
      <TabsList
        variant="line"
        data-testid={`${id}-state-tabs`}
        aria-label={loans ? t("loans:list.title") : t("services:list.title")}
        className="h-auto! w-full flex-wrap justify-start border-b border-border"
      >
        {states.map((s) => {
          const count = state === s && !list.isError ? (list.data?.total ?? totals[s]) : totals[s]
          const overdue = s === "overdue" && !!count
          return (
            <TabsTrigger
              key={s}
              value={s}
              data-testid={`${id}-state-${s}`}
              className={cn("min-h-9 flex-none px-3", overdue && "font-bold")}
            >
              {labels[s]}
              {count !== undefined ? (
                <span className={cn("tabular-nums", overdue && "text-destructive")}>({count})</span>
              ) : null}
            </TabsTrigger>
          )
        })}
      </TabsList>
      <TabsContent value={state} className="min-w-0">
        {list.isError ? (
          <Card>
            <CardContent className="min-w-0">{error}</CardContent>
          </Card>
        ) : list.isPending || needsHistory ? (
          loading
        ) : list.data?.total === 0 ? (
          <Card>
            <CardContent className="min-w-0">
              <div className="space-y-2 text-center" data-testid={`${id}-empty`}>
                <p className="text-sm text-muted-foreground">
                  {state === "overdue"
                    ? t("common:tracking.noneOverdue")
                    : state === "open"
                      ? loans
                        ? t("loans:list.firstTitle")
                        : t("services:list.firstTitle")
                      : loans
                        ? t("loans:list.empty")
                        : t("services:list.empty")}
                </p>
                <Button size="sm" variant="outline" type="button" onClick={() => onChange("all")}>
                  {t("common:tracking.showAll")}
                </Button>
              </div>
            </CardContent>
          </Card>
        ) : (
          children
        )}
      </TabsContent>
    </Tabs>
  )
}
