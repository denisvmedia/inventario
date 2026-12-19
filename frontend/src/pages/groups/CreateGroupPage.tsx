import { useTranslation } from "react-i18next"
import { useNavigate } from "react-router-dom"
import { ArrowLeft, Building2 } from "lucide-react"

import { Page, PageHeader } from "@/components/ui/page"
import { CreateGroupForm } from "@/components/groups/CreateGroupForm"
import { RouteTitle } from "@/components/routing/RouteTitle"

export function CreateGroupPage() {
  const { t } = useTranslation()
  const navigate = useNavigate()
  return (
    <>
      <RouteTitle title={t("groups:create.title")} />
      <Page width="narrow" className="gap-8" data-testid="create-group-page">
        <PageHeader
          size="detail"
          title={t("groups:create.title")}
          subtitle={t("groups:create.subtitle")}
          icon={
            <span className="flex size-10 items-center justify-center rounded-lg bg-primary/10">
              <Building2 className="size-5 text-primary" aria-hidden="true" />
            </span>
          }
          /*
            "Back" returns to wherever the user came from rather than
            hard-coding /no-group: this page is reachable both from
            onboarding (zero groups) and from the GroupSelector (creating
            an additional group), and either label/destination would be
            wrong half the time.
          */
          backLink={
            <button
              type="button"
              onClick={() => navigate(-1)}
              data-testid="create-group-back"
              // Back goes to the previous page, so it shows the hand of a
              // link; history has no address to put in an href.
              className="inline-flex cursor-pointer items-center gap-1.5 text-muted-foreground hover:text-foreground transition-colors"
            >
              <ArrowLeft className="size-4" aria-hidden="true" />
              {t("common:actions.back")}
            </button>
          }
        />

        <CreateGroupForm
          mode="page"
          onCancel={() => navigate(-1)}
          onCreated={({ slug }) => navigate(`/g/${encodeURIComponent(slug)}`)}
        />
      </Page>
    </>
  )
}
