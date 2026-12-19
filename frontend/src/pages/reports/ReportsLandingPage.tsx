import { useId } from "react"
import { BarChart3, ChevronRight, Shield } from "lucide-react"
import { Link } from "react-router-dom"
import { useTranslation } from "react-i18next"

import { Card } from "@/components/ui/card"
import { Page, PageHeader } from "@/components/ui/page"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { cn } from "@/lib/utils"

// The section's entry: one tile per report page. The analytics overview and
// the insurance report each live on their own route, so this page loads
// neither.
export function ReportsLandingPage() {
  const { t } = useTranslation()
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug
  const base = slug ? `/g/${encodeURIComponent(slug)}/reports` : undefined

  return (
    <Page width="wide" className="max-sm:px-0" data-testid="page-reports">
      <RouteTitle title={t("reports:landing.title")} />
      <PageHeader title={t("reports:landing.title")} subtitle={t("reports:landing.description")} />

      <div className="grid gap-4 sm:grid-cols-2" data-testid="reports-tiles">
        <ReportTile
          to={base ? `${base}/analytics` : "#"}
          icon={BarChart3}
          title={t("reports:landing.analyticsCardTitle")}
          description={t("reports:landing.analyticsCardDescription")}
          testId="reports-card-analytics"
        />
        <ReportTile
          to={base ? `${base}/insurance` : "#"}
          icon={Shield}
          title={t("reports:landing.insuranceCardTitle")}
          description={t("reports:landing.insuranceCardDescription")}
          testId="reports-card-insurance"
        />
      </div>
    </Page>
  )
}

interface ReportTileProps {
  to: string
  icon: typeof Shield
  title: string
  description: string
  testId?: string
}

// A card that opens a page. The link covers the whole card, so the card
// shows the hand cursor and a middle click opens the page in a new tab.
function ReportTile({ to, icon: Icon, title, description, testId }: ReportTileProps) {
  const interactive = to !== "#"
  const descriptionId = useId()
  return (
    <Card
      className={cn(
        "group relative gap-3 p-5 transition-all",
        interactive && "hover:-translate-y-0.5 hover:border-primary/20 hover:shadow-sm"
      )}
      data-testid={testId}
    >
      {interactive ? (
        <Link
          to={to}
          aria-label={title}
          aria-describedby={descriptionId}
          className="absolute inset-0 rounded-xl focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ring"
        />
      ) : null}
      <div className="pointer-events-none flex items-center justify-between gap-3">
        <div className="flex size-10 shrink-0 items-center justify-center rounded-lg bg-primary/10">
          <Icon className="size-5 text-primary" aria-hidden="true" />
        </div>
        <ChevronRight
          className="size-4 shrink-0 text-muted-foreground transition-colors group-hover:text-foreground"
          aria-hidden="true"
        />
      </div>
      <div className="pointer-events-none min-w-0">
        <p className="text-sm font-semibold">{title}</p>
        <p id={descriptionId} className="mt-0.5 text-sm text-muted-foreground">
          {description}
        </p>
      </div>
    </Card>
  )
}
