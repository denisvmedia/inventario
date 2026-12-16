import { useState } from "react"
import { useTranslation } from "react-i18next"
import { useNavigate } from "react-router-dom"
import { ArrowRight, Building2, Package, Plus, ShieldCheck, TrendingUp } from "lucide-react"

import { Button } from "@/components/ui/button"
import { CreateGroupForm } from "@/components/groups/CreateGroupForm"
import { StatTeaserCard } from "@/components/StatTeaserCard"
import { useLogout } from "@/features/auth/hooks"
import { RouteTitle } from "@/components/routing/RouteTitle"

// NoGroupPage — onboarding landing for an authenticated user with zero
// groups. Lives inside the Shell layout (it sits under the protected
// subtree in the router) so the user gets the sidebar/topbar even before
// they belong to a group. Pending-invite listing is tracked separately —
// the invite-list endpoint isn't on this slice (#1413), so the design
// mock's "or accept an invite" block is intentionally not rendered yet.
//
// The inline create-group flow (#1261 contract) keeps the user on
// /no-group rather than punting them to a separate /groups/new page so
// onboarding is a single screen. On success we navigate DIRECTLY to
// /g/<new-slug> using the created group's slug — bypassing the
// "navigate('/') → RootRedirect → Navigate to /g/<slug>" chain that
// raced firefox + webkit (the e2e harness caught a state where the user
// settled at /no-group?g=<slug> instead of /g/<slug>; chromium escaped
// it via different scheduler ordering, firefox + webkit didn't). Direct
// navigation collapses the redirect into a single commit, which is
// what every browser observes consistently.
export function NoGroupPage() {
  const { t } = useTranslation()
  const navigate = useNavigate()
  const logoutMutation = useLogout()
  const [formOpen, setFormOpen] = useState(false)

  return (
    <>
      <RouteTitle title={t("stubs:noGroup")} />
      <div
        className="flex flex-1 flex-col items-center justify-center py-12 px-2"
        data-testid="no-group-view"
      >
        <div className="w-full max-w-md space-y-8">
          <div className="text-center space-y-3">
            <div className="flex justify-center">
              <div className="relative flex items-center justify-center size-20">
                <div aria-hidden="true" className="absolute size-20 rounded-full bg-muted/60" />
                <div aria-hidden="true" className="absolute size-14 rounded-full bg-muted" />
                <Building2
                  className="relative size-8 text-muted-foreground/60"
                  aria-hidden="true"
                />
              </div>
            </div>
            <h1 className="text-2xl font-semibold tracking-tight">{t("auth:noGroup.title")}</h1>
            <p className="text-sm text-muted-foreground leading-relaxed">
              {t("auth:noGroup.description")}
            </p>
          </div>

          {/* Illustrative stats strip — fixed example numbers, not a live
              query. The pattern is borrowed from the reference auth panel
              (#1390) so a brand-new user sees what "tracked inventory"
              actually looks like instead of an empty surface; the caption
              below frames the numbers as typical rather than implying they
              are theirs. Two-column on the narrowest viewports so the
              currency cell doesn't squeeze the icon-rail into the value;
              three-column from `sm:` up. */}
          <div className="space-y-2" data-testid="no-group-teaser">
            <div className="grid grid-cols-2 gap-2 sm:grid-cols-3 sm:gap-3">
              <StatTeaserCard
                label={t("auth:noGroup.teaser.itemsLabel")}
                value={t("auth:noGroup.teaser.itemsValue")}
                icon={Package}
                testId="no-group-teaser-items"
              />
              <StatTeaserCard
                label={t("auth:noGroup.teaser.warrantiesLabel")}
                value={t("auth:noGroup.teaser.warrantiesValue")}
                icon={ShieldCheck}
                testId="no-group-teaser-warranties"
              />
              <StatTeaserCard
                label={t("auth:noGroup.teaser.estValueLabel")}
                value={t("auth:noGroup.teaser.estValueValue")}
                icon={TrendingUp}
                testId="no-group-teaser-value"
                className="col-span-2 sm:col-span-1"
              />
            </div>
            <p className="text-center text-xs text-muted-foreground">
              {t("auth:noGroup.teaser.caption")}
            </p>
          </div>

          <div className="rounded-xl border border-border bg-card p-5 space-y-3">
            <div className="flex items-center gap-3">
              <div className="flex size-10 items-center justify-center rounded-lg bg-primary/10 shrink-0">
                <Plus className="size-5 text-primary" aria-hidden="true" />
              </div>
              <div>
                <p className="font-semibold text-sm">{t("auth:noGroup.createGroup")}</p>
                <p className="text-xs text-muted-foreground">
                  {t("auth:noGroup.createGroupDescription")}
                </p>
              </div>
            </div>

            {!formOpen ? (
              <Button
                type="button"
                className="w-full gap-2"
                onClick={() => setFormOpen(true)}
                data-testid="no-group-create-button"
              >
                {t("auth:noGroup.createGroupCta")}
                <ArrowRight className="size-4" />
              </Button>
            ) : (
              <CreateGroupForm
                mode="welcome"
                onCancel={() => setFormOpen(false)}
                onCreated={({ slug }) => navigate(`/g/${encodeURIComponent(slug)}`)}
              />
            )}
          </div>

          <div className="text-center">
            <Button
              variant="ghost"
              size="sm"
              type="button"
              disabled={logoutMutation.isPending}
              onClick={() => logoutMutation.mutate()}
              data-testid="no-group-signout"
            >
              {t("auth:noGroup.signOut")}
            </Button>
          </div>
        </div>
      </div>
    </>
  )
}
