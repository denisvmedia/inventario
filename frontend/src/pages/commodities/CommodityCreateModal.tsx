import { useEffect, useRef, useState } from "react"
import { useTranslation } from "react-i18next"
import { useNavigate, useSearchParams } from "react-router-dom"

import { CommodityFormDialog } from "@/components/items/CommodityFormDialog"
import { pageHeading } from "@/components/ui/dialog-focus"
import { useAreas } from "@/features/areas/hooks"
import type { CreateCommodityRequest } from "@/features/commodities/api"
import { useSubmitNewItem, type DraftRef } from "@/features/drafts/hooks"
import { useOptionalAuth } from "@/features/auth/AuthContext"
import { addItemSlot } from "@/features/commodities/draft"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useGroupPermissions } from "@/features/group/roles"
import { useLocations } from "@/features/locations/hooks"
import { useAppToast } from "@/hooks/useAppToast"

// Radix Dialog's close animation (`data-[state=closed]:fade-out-0
// data-[state=closed]:zoom-out-95 duration-200` from ui/dialog.tsx)
// runs while `open` is false but before the content unmounts. The
// modal-overlay route is mounted only as long as React renders us,
// so calling `navigate(-1)` synchronously inside `onOpenChange(false)`
// would tear the DOM down before Radix could play the animation —
// the user sees the dialog disappear instantly. We defer the route
// pop until the animation has finished, matching the duration in the
// Dialog primitive.
const DIALOG_CLOSE_ANIMATION_MS = 200

// CommodityCreateModalRoute mounts the create dialog as a standalone
// modal-overlay route at /g/:slug/commodities/new (#1546 modal-routes
// pattern). The router renders this only when the navigation that
// pushed us here carried `state.background` — i.e. the user clicked
// the sidebar Add-item / Dashboard mobile CTA from any other page.
// In that case the main <Routes> tree resolves against `background`
// (the page they were on) and stays mounted as the backdrop, while
// this component renders just the dialog on top.
//
// Direct deep-links to /commodities/new (refresh, "open in new tab",
// shared URL) carry no `background`; the router falls back to mounting
// CommoditiesListPage which then opens the same dialog as a side
// effect (see CommoditiesListPage's `isCreateRoute` block). Both
// surfaces share `CommodityFormDialog`.
export function CommodityCreateModalRoute() {
  const { t } = useTranslation()
  const navigate = useNavigate()
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug
  const userId = useOptionalAuth()?.user?.id
  // The entry points (sidebar, Dashboard) are offered only to a role that
  // adds items; a viewer who still lands here, through history, gets no
  // form, as on the list page's /commodities/new.
  const canWrite = useGroupPermissions().canEditContent
  const areas = useAreas()
  const locationsQuery = useLocations()
  const create = useSubmitNewItem()
  const toast = useAppToast()
  // ?draft=<id> opens a server draft to finish it (#2812).
  const [searchParams] = useSearchParams()
  const resumeDraftId = searchParams.get("draft")
  // Local `open` drives the Radix close animation: flipping to false
  // starts the `data-state=closed` transition, then the setTimeout
  // pops the route once the transition has played. Initial value is
  // true so the open animation runs on mount.
  const [open, setOpen] = useState(true)
  // Hold the pending close-animation timer so a second close (rapid
  // double-click on Cancel, programmatic re-trigger, etc) replaces
  // the prior one instead of stacking — and so unmount before the
  // delay elapses cancels the deferred navigate. Without this, a
  // late `navigate(-1)` could fire after the user has already moved
  // somewhere else.
  const navigateTimerRef = useRef<number | null>(null)
  // A request that ends after the modal unmounted (browser Back while Add
  // item runs) must not move the user from wherever they went.
  const mountedRef = useRef(false)
  function clearNavigateTimer() {
    if (navigateTimerRef.current !== null) {
      window.clearTimeout(navigateTimerRef.current)
      navigateTimerRef.current = null
    }
  }
  function scheduleNavigate(fn: () => void) {
    clearNavigateTimer()
    if (!mountedRef.current) return
    navigateTimerRef.current = window.setTimeout(() => {
      navigateTimerRef.current = null
      fn()
    }, DIALOG_CLOSE_ANIMATION_MS)
  }
  useEffect(() => {
    mountedRef.current = true
    return () => {
      mountedRef.current = false
      clearNavigateTimer()
    }
  }, [])

  function close() {
    setOpen(false)
    // Pop back to whatever page the user came from. The modal-overlay
    // tree only mounts when `state.background` is present, so there
    // is always a previous entry to return to. `navigate(-1)` keeps
    // the URL exactly as the user had it (filters, query strings)
    // without us guessing the target.
    scheduleNavigate(() => navigate(-1))
  }

  async function handleSubmit(values: CreateCommodityRequest, draft?: DraftRef) {
    const created = await create.submit(values, draft)
    toast.success(t("commodities:toast.created"))
    // The dialog uploaded the Files step's attachments to the draft
    // before handing it over (#1626), so the item has them already.
    if (slug && created?.id) {
      // Animate the dialog out before the route changes — matches the
      // close-without-submit path. `replace: true` so the back button
      // doesn't return to the (now stale) /commodities/new entry.
      // Rebind `slug` / `created.id` into closure-stable locals so TS
      // narrowing survives into the setTimeout callback.
      const targetSlug = slug
      const targetId = created.id
      setOpen(false)
      // The item page puts the focus on the new item's name (#3302).
      scheduleNavigate(() =>
        navigate(
          `/g/${encodeURIComponent(targetSlug)}/commodities/${encodeURIComponent(targetId)}`,
          { replace: true, state: { focusName: true } }
        )
      )
    } else {
      close()
    }
    return created
  }

  return (
    <CommodityFormDialog
      key={resumeDraftId ?? "new"}
      open={canWrite && open}
      onOpenChange={(o) => {
        if (!o) close()
      }}
      mode="create"
      areas={areas.data ?? []}
      locations={locationsQuery.data ?? []}
      defaultCurrency={currentGroup?.group_currency ?? "USD"}
      onSubmit={handleSubmit}
      isPending={create.isPending}
      draftKey={slug && userId ? addItemSlot(userId, slug) : undefined}
      serverDrafts
      resumeDraftId={resumeDraftId}
      // The sidebar's or the Dashboard's Add item gets the focus back when
      // the dialog closes. One that went away with the page under the
      // dialog, or with the phone's sidebar, leaves it to the page heading.
      returnFocusFallback={pageHeading}
    />
  )
}
