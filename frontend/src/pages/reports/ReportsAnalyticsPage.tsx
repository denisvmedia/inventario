import { lazy, Suspense } from "react"
import { ArrowLeft } from "lucide-react"
import { Link } from "react-router-dom"
import { useTranslation } from "react-i18next"

import { Page, PageHeader } from "@/components/ui/page"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { useCurrentGroup } from "@/features/group/GroupContext"

// The overview is its own chunk, so the header and the way back render
// while its charts load.
const Overview = lazy(() =>
  import("@/components/dashboard/InventoryOverview").then((m) => ({ default: m.InventoryOverview }))
)

export function ReportsAnalyticsPage() {
  const { t } = useTranslation()
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug
  const backHref = slug ? `/g/${encodeURIComponent(slug)}/reports` : "#"

  return (
    <Page width="wide" className="max-sm:px-0" data-testid="page-reports-analytics">
      <RouteTitle title={t("reports:analytics.title")} />
      <PageHeader
        title={t("reports:analytics.title")}
        backLink={
          <Link
            to={backHref}
            className="inline-flex items-center gap-1.5 text-muted-foreground transition-colors hover:text-foreground"
            data-testid="reports-analytics-back"
          >
            <ArrowLeft className="size-4" aria-hidden="true" />
            {t("reports:analytics.back")}
          </Link>
        }
      />
      <Suspense fallback={null}>
        <Overview key={slug} />
      </Suspense>
    </Page>
  )
}
