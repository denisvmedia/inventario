import { useState } from "react"
import { useTranslation } from "react-i18next"
import { useNavigate } from "react-router-dom"
import { ArrowRight, Building2, Mail, Plus } from "lucide-react"

import { Button } from "@/components/ui/button"
import { CreateGroupForm } from "@/components/groups/CreateGroupForm"
import { Separator } from "@/components/ui/separator"
import { useLogout } from "@/features/auth/hooks"
import { RouteTitle } from "@/components/routing/RouteTitle"

// NoGroupPage — onboarding landing for an authenticated user with zero
// groups. Lives inside the Shell layout (it sits under the protected
// subtree in the router) so the user gets the sidebar/topbar even before
// they belong to a group. No endpoint lists a user's pending invites
// (#1413), so the design mock's "or accept an invite" block explains how
// to open an invitation link instead of listing invites. The page shows
// no figures: a new user has none, and example numbers read as theirs
// (#3296).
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
                <ArrowRight className="size-4" aria-hidden="true" />
              </Button>
            ) : (
              <CreateGroupForm
                mode="welcome"
                onCancel={() => setFormOpen(false)}
                onCreated={({ slug }) => navigate(`/g/${encodeURIComponent(slug)}`)}
              />
            )}
          </div>

          {/* The mock lists pending invites here. There is no endpoint
              that lists a user's invites, so the block says how to use the
              link instead; /invite/:token stays reachable without a group. */}
          <div className="space-y-3" data-testid="no-group-invite">
            <div className="relative">
              <Separator />
              <span className="absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2 whitespace-nowrap bg-background px-2 text-xs text-muted-foreground">
                {t("auth:noGroup.inviteDivider")}
              </span>
            </div>
            <div className="flex items-center gap-3 rounded-xl border border-border bg-card p-4">
              <div className="flex size-9 shrink-0 items-center justify-center rounded-lg bg-muted">
                <Mail className="size-4 text-muted-foreground" aria-hidden="true" />
              </div>
              <p className="min-w-0 text-xs text-muted-foreground">
                {t("auth:noGroup.inviteHint")}
              </p>
            </div>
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
