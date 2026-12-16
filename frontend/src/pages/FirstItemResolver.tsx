import { useCallback, useEffect, useRef, useState } from "react"
import { useTranslation } from "react-i18next"
import { Navigate, useNavigate } from "react-router-dom"
import { AlertTriangle, Building2, Loader2 } from "lucide-react"

import { CreateGroupForm } from "@/components/groups/CreateGroupForm"
import { FirstItemPriceReview, type ReviewedPrices } from "@/components/items/FirstItemPriceReview"
import { Button } from "@/components/ui/button"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { createCommodity } from "@/features/commodities/api"
import { clearDraft, readDraft, toRequest, uploadPendingFiles } from "@/features/commodities/draft"
import {
  clearPendingFirstItem,
  firstItemPriceReview,
  peekPendingFirstItem,
  type PriceReview,
} from "@/features/auth/firstItemHandoff"
import { useGroups } from "@/features/group/hooks"
import type { LocationGroup } from "@/features/group/api"
import { clearPendingFiles, loadPendingFiles } from "@/lib/pending-files-store"
import { setCurrentGroupSlug } from "@/lib/group-context"

// Keep the marker, draft and files through group setup and price review,
// including a page reload or failed submit. Clear them only on success
// or when a stale marker points to a missing draft.
type Phase =
  | "resolving"
  | "creating"
  | "picking"
  | "submitting"
  | "error"
  | { group: LocationGroup; review: PriceReview }

export function FirstItemResolver() {
  const { t } = useTranslation()
  const navigate = useNavigate()
  const { data: groups, isLoading: groupsLoading, isError: groupsError, refetch } = useGroups()
  const [pending] = useState(peekPendingFirstItem)
  const target = useRef<{ group: LocationGroup; prices?: ReviewedPrices } | null>(null)
  const [phase, setPhase] = useState<Phase>("resolving")
  // Guards the replay so it fires exactly once even though `groups`
  // settling re-renders the component. A ref (read/written only inside the
  // effect, never during render) is the right tool — it doesn't need to
  // trigger a re-render.
  const startedRef = useRef(false)

  const replay = useCallback(
    async (group: LocationGroup, prices?: ReviewedPrices) => {
      if (!pending) return
      target.current = null
      if (!group.slug || !group.group_currency) {
        // Never guess the group currency or build a slug-less POST URL.
        // Retry refetches the group before it uses any prices.
        setPhase("error")
        return
      }
      target.current = { group, prices }
      setPhase("submitting")
      // Pin the slug on the http client so createCommodity's "/commodities"
      // POST rewrites to "/g/{slug}/commodities".
      setCurrentGroupSlug(group.slug)
      try {
        const draft = readDraft(pending.draftKey)
        // Stale marker: the draft was cleared between sessions (site-data
        // wipe). Nothing to replay — clear leftovers and fall through.
        if (!draft || !draft.name) {
          clearDraft(pending.draftKey)
          void clearPendingFiles(pending.draftKey)
          clearPendingFirstItem()
          navigate("/", { replace: true })
          return
        }
        const groupCurrency = group.group_currency
        const request = toRequest(
          // readDraft returns Partial<CommodityFormInput>; the dialog only
          // ever persists a full input, so the cast is safe. A genuinely
          // partial draft still produces a request — the BE validates it
          // and any 422 surfaces via the catch below (data preserved). A
          // draft saved before the form had a brand and a model lacks
          // them, so they default to empty.
          { brand: "", model: "", ...draft, ...prices } as Parameters<typeof toRequest>[0],
          groupCurrency
        )
        if (!prices) {
          const review = firstItemPriceReview(request, pending.valueCurrency, groupCurrency)
          if (review) {
            setPhase({ group, review })
            return
          }
        }
        const created = await createCommodity(request)
        // The generated Commodity type marks `id` optional; createCommodity
        // sets it from data.id, but guard so a malformed response is treated
        // as a recoverable failure (data preserved) rather than building a
        // broken "/commodities/undefined" URL.
        const createdId = created.id
        if (!createdId) {
          setPhase("error")
          return
        }
        // Upload + link the staged files. Per-file failures are tolerated
        // (the commodity already exists) — we log them but don't abort the
        // success path, as the item form does for an item it edits.
        const files = await loadPendingFiles(pending.draftKey)
        if (files.length > 0) {
          await uploadPendingFiles(files, createdId, (entry, err) => {
            console.error("first-item file attach failed", entry.file.name, err)
          })
        }
        // Success — only now is it safe to drop the stash.
        clearDraft(pending.draftKey)
        void clearPendingFiles(pending.draftKey)
        clearPendingFirstItem()
        navigate(
          `/g/${encodeURIComponent(group.slug)}/commodities/${encodeURIComponent(createdId)}`,
          { replace: true }
        )
      } catch (err) {
        setPhase("error")
        console.error("first-item replay failed", err)
      }
    },
    [pending, navigate]
  )

  const resolveGroup = useCallback(
    (available: LocationGroup[] | undefined) => {
      if (!available) setPhase("error")
      else if (available.length === 0) setPhase("creating")
      else if (available.length > 1) setPhase("picking")
      else void replay(available[0])
    },
    [replay]
  )

  // The create mutation refetches groups before onCreated runs. Resolve
  // only once, or that refetch would save the same item a second time.
  useEffect(() => {
    if (!pending || startedRef.current || groupsLoading) return
    startedRef.current = true
    resolveGroup(groupsError ? undefined : groups)
  }, [pending, groups, groupsLoading, groupsError, resolveGroup])

  // No marker — nothing to do. Render a redirect (not a side effect) so
  // it commits synchronously without a flash.
  if (!pending) {
    return <Navigate to="/" replace />
  }

  if (phase === "creating") {
    return (
      <ResolverShell>
        <RouteTitle title={t("groups:create.title")} />
        <div className="space-y-4">
          <div className="space-y-1.5 text-center">
            <h1 className="text-xl font-semibold tracking-tight">{t("groups:create.title")}</h1>
            <p className="text-sm text-muted-foreground">{t("landing:resolver.createHelp")}</p>
          </div>
          <CreateGroupForm
            mode="first-item"
            initialName={t("landing:resolver.defaultGroupName")}
            initialCurrency={pending.currency}
            onCreated={(group) => void replay(group)}
          />
        </div>
      </ResolverShell>
    )
  }

  if (typeof phase === "object") {
    return (
      <ResolverShell>
        <RouteTitle title={t("landing:resolver.title")} />
        <FirstItemPriceReview
          review={phase.review}
          onConfirm={(prices) => void replay(phase.group, prices)}
        />
      </ResolverShell>
    )
  }

  if (phase === "picking" && groups) {
    return (
      <ResolverShell>
        <RouteTitle title={t("landing:resolver.title")} />
        <div className="space-y-4" data-testid="first-item-resolver-picker">
          <div className="space-y-1.5 text-center">
            <h1 className="text-xl font-semibold tracking-tight">
              {t("landing:resolver.pickGroupTitle")}
            </h1>
            <p className="text-sm text-muted-foreground">
              {t("landing:resolver.pickGroupSubtitle")}
            </p>
          </div>
          <div className="space-y-2">
            {groups.map((g) => (
              <button
                key={g.id}
                type="button"
                onClick={() => void replay(g)}
                data-testid="first-item-resolver-group"
                className="flex w-full items-center gap-3 rounded-lg border border-border bg-card px-4 py-3 text-left transition-colors hover:border-primary/40 hover:bg-muted/30"
              >
                <div className="flex size-8 items-center justify-center rounded-lg bg-muted">
                  <Building2 className="size-4 text-muted-foreground" aria-hidden="true" />
                </div>
                <span className="text-sm font-medium">{g.name}</span>
              </button>
            ))}
          </div>
        </div>
      </ResolverShell>
    )
  }

  if (phase === "error") {
    return (
      <ResolverShell>
        <RouteTitle title={t("landing:resolver.title")} />
        <div className="space-y-4 text-center" data-testid="first-item-resolver-error">
          <div className="flex justify-center">
            <div className="flex size-12 items-center justify-center rounded-full bg-destructive/10">
              <AlertTriangle className="size-6 text-destructive" aria-hidden="true" />
            </div>
          </div>
          <div className="space-y-1.5">
            <h1 className="text-xl font-semibold tracking-tight">
              {t("landing:resolver.errorTitle")}
            </h1>
            <p className="text-sm text-muted-foreground">{t("landing:resolver.errorGeneric")}</p>
          </div>
          <div className="flex justify-center gap-2">
            <Button
              type="button"
              variant="outline"
              onClick={() => navigate("/", { replace: true })}
              data-testid="first-item-resolver-skip"
            >
              {t("landing:resolver.skip")}
            </Button>
            <Button
              type="button"
              onClick={() => {
                // Reuse a group we just created even when its refetch
                // failed. Retrying an item must never create a second group.
                if (target.current) {
                  void replay(target.current.group, target.current.prices)
                  return
                }
                setPhase("resolving")
                void refetch().then(({ data, isError }) => resolveGroup(isError ? undefined : data))
              }}
              data-testid="first-item-resolver-retry"
            >
              {t("landing:resolver.retry")}
            </Button>
          </div>
        </div>
      </ResolverShell>
    )
  }

  // resolving / submitting — minimal spinner.
  return (
    <ResolverShell>
      <RouteTitle title={t("landing:resolver.title")} />
      <div
        className="flex flex-col items-center gap-4 text-center"
        data-testid="first-item-resolver-loading"
      >
        <Loader2 className="size-8 animate-spin text-muted-foreground" aria-hidden="true" />
        <p className="text-sm text-muted-foreground">{t("landing:resolver.settingUp")}</p>
      </div>
    </ResolverShell>
  )
}

// ResolverShell centers the resolver's transient surfaces. The resolver
// renders inside the authenticated Shell (group-exempt route), so this is
// just a centered content block, not a full-screen takeover.
function ResolverShell({ children }: { children: React.ReactNode }) {
  return (
    <div className="flex flex-1 flex-col items-center justify-center px-6 py-16">
      <div className="w-full max-w-md">{children}</div>
    </div>
  )
}
