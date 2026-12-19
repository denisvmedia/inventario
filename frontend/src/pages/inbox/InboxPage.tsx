import { useEffect, type ReactNode } from "react"
import { useTranslation } from "react-i18next"
import { Link, useLocation, useNavigate, useSearchParams } from "react-router-dom"
import { useQueryClient } from "@tanstack/react-query"
import {
  CalendarX,
  ChevronRight,
  CircleCheck,
  CircleAlert,
  DollarSign,
  FilePen,
  ImageOff,
  Inbox,
  ListChecks,
  MapPinOff,
  Paperclip,
  ScanText,
  Tag,
  Trash2,
  type LucideIcon,
} from "lucide-react"

import { ListLoadError } from "@/components/common/ListLoadError"
import { DocumentSource } from "@/components/items/DocumentSource"
import { StateBadge } from "@/components/items/IntakeCard"
import { Pagination } from "@/components/common/Pagination"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { Badge } from "@/components/ui/badge"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import { Page, PageHeader } from "@/components/ui/page"
import { Skeleton } from "@/components/ui/skeleton"
import {
  ItemCollection,
  ItemCollectionRow,
  ItemViewSkeleton,
  ItemViewToggle,
  useStoredItemView,
} from "@/components/items/ItemCollection"
import type { CommodityCover } from "@/features/commodities/api"
import { FOLLOW_UP_VIEW_MODE_KEYS, type ItemViewMode } from "@/features/commodities/viewMode"
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs"
import { commodityKeys } from "@/features/commodities/keys"
import { commodityHref } from "@/features/commodities/listContext"
import {
  commodityListHref,
  commodityQueryFromApiQuery,
  unreadApiQueryParam,
} from "@/features/commodities/query"
import { useDiscardDraft } from "@/features/drafts/hooks"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useGroupPermissions } from "@/features/group/roles"
import {
  INBOX_REASONS,
  listInbox,
  setCommodityDraft,
  type InboxCounts,
  type InboxEntry,
  type InboxReason,
} from "@/features/inbox/api"
import { useInbox, useInboxChecks, useInboxCount, useSetItemDraft } from "@/features/inbox/hooks"
import { inboxKeys } from "@/features/inbox/keys"
import {
  INBOX_PAGE_SIZE,
  inboxReviewContext,
  inboxReviewOptions,
  reviewPageForAllOffset,
} from "@/features/inbox/listContext"
import { reviewRefusal } from "@/features/inbox/reviewRefusal"
import { useDeleteIntakeSession } from "@/features/intake/hooks"
import { useIntakeSummaryText } from "@/features/intake/summary"
import { useAppToast } from "@/hooks/useAppToast"
import { useConfirm } from "@/hooks/useConfirm"
import { useLocationGuard } from "@/hooks/useLocationGuard"
import { formatRelative } from "@/lib/intl"
import type { ListContext } from "@/lib/list-context"
import { parseServerError } from "@/lib/server-error"
import { cn } from "@/lib/utils"

type ReasonFilter = "all" | InboxReason
const REASON_FILTERS: readonly ReasonFilter[] = ["all", ...INBOX_REASONS]

function parseReason(raw: string | null): ReasonFilter {
  return (REASON_FILTERS as readonly string[]).includes(raw ?? "") ? (raw as ReasonFilter) : "all"
}

function parsePage(raw: string | null): number {
  const n = Number(raw)
  return Number.isInteger(n) && n > 1 ? n : 1
}

type TFn = ReturnType<typeof useTranslation>["t"]

// InboxPage is `/g/:slug/inbox` (#2794): the group's unfinished work in one
// list. Each entry is one record with every reason it is listed for, and
// offers the step that clears it. The server merges the sources and counts
// each record once; the tabs filter by reason on the server too, so their
// counts stay right on every page.
//
// Missing details (no location, photo, purchase price or date, no tags) are
// not unfinished work, so they stay out of the list and its count. The
// section under the list links to the item filters that show them.
export function InboxPage() {
  const { t } = useTranslation(["inbox", "common"])
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  const [searchParams, setSearchParams] = useSearchParams()
  const reason = parseReason(searchParams.get("reason"))
  const page = parsePage(searchParams.get("page"))
  const inbox = useInbox({
    reason: reason === "all" ? undefined : reason,
    page,
    perPage: INBOX_PAGE_SIZE,
    covers: true,
  })
  // Members who may edit content; nobody while the role is still loading.
  const canWrite = useGroupPermissions().canEditContent
  // Every page carries the counts of the whole inbox, so the tabs read
  // them from the page on screen. While the page of a newly selected tab
  // loads there is none, so the tabs keep the sidebar's count.
  const count = useInboxCount()
  const counts = inbox.data?.counts ?? count.data
  // An empty inbox has nothing to lay out, so it shows no layout toggle, as
  // the other follow-up pages before their first record. An empty tab of a
  // non-empty inbox keeps it.
  const inboxEmpty = counts?.total === 0
  const [view, setView] = useStoredItemView(FOLLOW_UP_VIEW_MODE_KEYS.inbox)

  function setReason(next: string) {
    const params = new URLSearchParams(searchParams)
    if (next === "all") params.delete("reason")
    else params.set("reason", next)
    params.delete("page")
    setSearchParams(params, { replace: true })
  }

  function pageParams(next: number) {
    const params = new URLSearchParams(searchParams)
    if (next <= 1) params.delete("page")
    else params.set("page", String(next))
    return params
  }

  function setPage(next: number) {
    setSearchParams(pageParams(next), { replace: true })
  }

  function pageHref(next: number) {
    return `?${pageParams(next).toString()}`
  }

  return (
    <Page width="wide" className="max-sm:px-0" data-testid="page-inbox">
      <RouteTitle title={t("inbox:title")} />
      <PageHeader
        title={t("inbox:title")}
        subtitle={t("inbox:subtitle")}
        subtitleClassName="max-w-prose"
        actions={
          <>
            {inboxEmpty ? null : (
              <ItemViewToggle value={view} onChange={setView} testIdPrefix="inbox" />
            )}
            {canWrite && (counts?.reasons.item_draft ?? 0) > 0 ? (
              <ReviewWalkButton slug={slug} />
            ) : null}
          </>
        }
      />

      <Tabs value={reason} onValueChange={setReason} data-testid="inbox-tabs">
        <TabsList variant="line" className="h-auto! w-full flex-wrap justify-start">
          {REASON_FILTERS.map((r) => (
            <TabsTrigger
              className="min-h-9 flex-none"
              key={r}
              value={r}
              data-testid={`inbox-tab-${r}`}
            >
              {tabLabel(t, r, countFor(counts, r))}
            </TabsTrigger>
          ))}
        </TabsList>
        {REASON_FILTERS.map((r) => (
          <TabsContent key={r} value={r} className="mt-4">
            <InboxList
              view={view}
              slug={slug}
              reason={r}
              page={page}
              onPage={setPage}
              pageHref={pageHref}
              onShowAll={() => setReason("all")}
              inbox={inbox}
              canWrite={canWrite}
            />
          </TabsContent>
        ))}
      </Tabs>

      <MissingDetails slug={slug} />
    </Page>
  )
}

// Opens the first item to review over the inbox. Its page walks the Items to
// review list: Mark as reviewed or Skip moves to the next item, so the list
// can be cleared without coming back here after each one.
function ReviewWalkButton({ slug }: { slug: string }) {
  const { t } = useTranslation(["inbox"])
  const navigate = useNavigate()
  const location = useLocation()
  const qc = useQueryClient()
  const toast = useAppToast()
  const guardLocation = useLocationGuard()

  async function start() {
    const opts = inboxReviewOptions(1)
    // Opens nothing when the user left the inbox while the list loaded.
    const stillHere = guardLocation()
    try {
      const first = await qc.fetchQuery({
        queryKey: inboxKeys.list(slug, opts),
        queryFn: ({ signal }) => listInbox(opts, signal),
      })
      const id = first.entries[0]?.id
      if (!id || !stillHere()) return
      navigate(commodityHref(slug, id, inboxReviewContext(slug)), {
        state: { background: location },
      })
    } catch (err) {
      toast.error(parseServerError(err, t("inbox:walk.failed")))
    }
  }

  return (
    // Opens the first item, so it shows the hand of a link; it stays a
    // button because the first item is only known after a request.
    <Button
      type="button"
      onClick={() => void start()}
      className="cursor-pointer"
      data-testid="inbox-review-walk"
    >
      <ListChecks className="size-4" aria-hidden="true" />
      {t("inbox:walk.start")}
    </Button>
  )
}

function countFor(counts: InboxCounts | undefined, r: ReasonFilter): number | null {
  if (!counts) return null
  return r === "all" ? counts.total : (counts.reasons[r] ?? 0)
}

function tabLabel(t: TFn, r: ReasonFilter, n: number | null): string {
  switch (r) {
    case "draft":
      return n === null ? t("inbox:tabs.draft") : t("inbox:tabs.draftCount", { n })
    case "item_draft":
      return n === null ? t("inbox:tabs.itemDraft") : t("inbox:tabs.itemDraftCount", { n })
    case "intake":
      return n === null ? t("inbox:tabs.intake") : t("inbox:tabs.intakeCount", { n })
    default:
      return n === null ? t("inbox:tabs.all") : t("inbox:tabs.allCount", { n })
  }
}

interface InboxListProps {
  view: ItemViewMode
  slug: string
  reason: ReasonFilter
  page: number
  onPage: (page: number) => void
  pageHref: (page: number) => string
  onShowAll: () => void
  inbox: ReturnType<typeof useInbox>
  canWrite: boolean
}

function InboxList({
  view,
  slug,
  reason,
  page,
  onPage,
  pageHref,
  onShowAll,
  inbox,
  canWrite,
}: InboxListProps) {
  const { t } = useTranslation(["inbox"])
  const total = inbox.data?.total ?? 0
  const totalPages = Math.max(1, Math.ceil(total / INBOX_PAGE_SIZE))
  // An item opened from a row walks the Items to review list from the page
  // that holds it (features/inbox/listContext.ts).
  const reviewPage = (index: number) =>
    reason === "item_draft"
      ? page
      : reviewPageForAllOffset(
          (page - 1) * INBOX_PAGE_SIZE + index,
          inbox.data?.counts.reasons ?? {}
        )

  // Clearing the last entries of the last page leaves the page past the
  // end; step back to the page that now ends the list.
  useEffect(() => {
    if (inbox.data && !inbox.isPlaceholderData && page > totalPages) onPage(totalPages)
  }, [inbox.data, inbox.isPlaceholderData, page, totalPages, onPage])

  if (inbox.isPending) return <ItemViewSkeleton view={view} testId="inbox-loading" />
  if (inbox.isError) {
    return <ListLoadError testId="inbox-error" onRetry={() => void inbox.refetch()} />
  }
  const entries = inbox.data?.entries ?? []
  if (entries.length === 0) {
    return (
      <div className="flex flex-col items-center gap-2 py-12 text-center" data-testid="inbox-empty">
        <CircleCheck className="size-8 text-muted-foreground/30" aria-hidden="true" />
        <p className="text-sm font-medium">
          {reason === "all" ? t("inbox:empty.title") : t("inbox:empty.filteredTitle")}
        </p>
        {reason === "all" ? (
          <>
            <p className="max-w-prose text-sm text-muted-foreground">
              {t("inbox:empty.description")}
            </p>
            <Button asChild size="sm" variant="outline">
              <Link to={`/g/${encodeURIComponent(slug)}/commodities`}>
                {t("common:tracking.openItems")}
              </Link>
            </Button>
          </>
        ) : (
          <Button type="button" size="sm" variant="outline" onClick={onShowAll}>
            {t("common:tracking.showAll")}
          </Button>
        )}
      </div>
    )
  }
  return (
    <div className="flex flex-col gap-4">
      <ItemCollection
        view={view}
        rows={entries.map((entry, index) => ({ entry, index }))}
        rowKey={({ entry }) => `${entry.kind}-${entry.id}`}
        testId="inbox"
        label={t("inbox:title")}
        itemHeader={t("inbox:column.item")}
        columns={[
          { id: "reason", header: t("inbox:column.reason") },
          { id: "details", header: t("inbox:column.details") },
        ]}
        actions
        renderRow={({ entry, index }) => (
          <InboxRow
            entry={entry}
            slug={slug}
            canWrite={canWrite}
            reviewContext={
              inbox.isPlaceholderData ? null : inboxReviewContext(slug, reviewPage(index))
            }
          />
        )}
      />
      {totalPages > 1 ? (
        <Pagination
          page={page}
          totalPages={totalPages}
          hrefFor={pageHref}
          testId="inbox-pagination"
        />
      ) : null}
    </div>
  )
}

interface RowProps {
  entry: InboxEntry
  slug: string
  canWrite: boolean
  // The list an item opened from the row walks; null while the rows shown
  // are the previous page's, kept on screen while the requested one loads,
  // since the page they would name is not theirs.
  reviewContext: ListContext | null
}

function InboxRow(props: RowProps) {
  switch (props.entry.kind) {
    case "draft":
      return <DraftRow {...props} />
    case "commodity":
      return <ItemRow {...props} />
    case "intake_session":
      return <IntakeRow {...props} />
    default:
      // A kind a newer server added: shown with its reasons, without an
      // action this client does not know.
      return (
        <RowShell
          icon={CircleAlert}
          name={props.entry.title}
          reasons={props.entry.reasons}
          testId={`inbox-row-${props.entry.kind}-${props.entry.id}`}
        />
      )
  }
}

function reasonLabel(t: TFn, reason: string): string {
  switch (reason) {
    case "draft":
      return t("inbox:reason.draft")
    case "item_draft":
      return t("inbox:reason.itemDraft")
    case "intake":
      return t("inbox:reason.intake")
    default:
      return t("inbox:reason.other")
  }
}

interface RowShellProps {
  // What the record is: an item's photo or item type icon, or the icon of
  // a record that is not an item yet.
  icon?: LucideIcon
  cover?: CommodityCover
  type?: string
  name: string
  title?: ReactNode
  href?: string
  linkState?: unknown
  linkTestId?: string
  // Badges shown before the reasons.
  badges?: ReactNode
  reasons: string[]
  meta?: ReactNode
  actions?: ReactNode
  testId: string
}

// One inbox row: what the record is, why it is listed, and the action, in
// the layout picked for the inbox.
function RowShell({ reasons, badges, meta, ...rest }: RowShellProps) {
  const { t } = useTranslation(["inbox"])
  const status = (
    <span className="flex flex-wrap items-center gap-1">
      {badges}
      {reasons.map((r) => (
        <Badge key={r} variant="secondary" data-testid="inbox-reason">
          {reasonLabel(t, r)}
        </Badge>
      ))}
    </span>
  )
  const details = meta ? (
    <span className="inline-flex flex-wrap items-center gap-x-2 gap-y-1">{meta}</span>
  ) : null
  return (
    <ItemCollectionRow
      entry={{ ...rest, details: [details], status }}
      cells={[
        status,
        <span key="details" className="text-xs text-muted-foreground">
          {details}
        </span>,
      ]}
    />
  )
}

// A server draft of a new item (#2812): continue it in the item dialog over
// the inbox, or discard it.
function DraftRow({ entry, slug, canWrite }: RowProps) {
  const { t } = useTranslation(["inbox", "commodities"])
  const navigate = useNavigate()
  const location = useLocation()
  const toast = useAppToast()
  const confirm = useConfirm()
  const discard = useDiscardDraft()
  const title = entry.title || t("commodities:drafts.untitled")
  const saved = entry.updatedAt ? formatRelative(entry.updatedAt) : ""

  function resume() {
    navigate(
      `/g/${encodeURIComponent(slug)}/commodities/new?draft=${encodeURIComponent(entry.id)}`,
      { state: { background: location } }
    )
  }

  async function handleDiscard() {
    const ok = await confirm({
      title: t("commodities:drafts.discardTitle", { title }),
      description: t("commodities:drafts.discardDescription"),
      confirmLabel: t("commodities:drafts.discard"),
      destructive: true,
    })
    if (!ok) return
    try {
      await discard.mutateAsync(entry.id)
      toast.success(t("commodities:drafts.discarded", { title }))
    } catch (err) {
      toast.error(parseServerError(err, t("commodities:drafts.discardFailed")))
    }
  }

  return (
    <RowShell
      icon={FilePen}
      testId={`inbox-row-draft-${entry.id}`}
      name={title}
      title={<span className={cn(!entry.title && "italic text-muted-foreground")}>{title}</span>}
      reasons={entry.reasons}
      meta={
        <>
          {entry.source ? (
            <DocumentSource source={entry.source} testId={`inbox-source-${entry.id}`} />
          ) : null}
          {saved ? <span>{t("commodities:drafts.savedAgo", { when: saved })}</span> : null}
          {entry.fileCount > 0 ? (
            <span className="inline-flex items-center gap-1">
              <Paperclip className="size-3" aria-hidden="true" />
              {t("commodities:drafts.fileCount", { count: entry.fileCount })}
            </span>
          ) : null}
        </>
      }
      actions={
        canWrite ? (
          <>
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={resume}
              aria-label={t("inbox:continueLabel", { title })}
              data-testid={`inbox-resume-${entry.id}`}
            >
              {t("commodities:drafts.resume")}
            </Button>
            <Button
              type="button"
              variant="ghost"
              size="icon"
              className="size-8 text-muted-foreground hover:bg-destructive/10 hover:text-destructive dark:hover:bg-destructive/10 dark:hover:text-destructive"
              onClick={() => void handleDiscard()}
              disabled={discard.isPending}
              aria-label={t("commodities:drafts.discardLabel", { title })}
              data-testid={`inbox-discard-${entry.id}`}
            >
              <Trash2 className="size-4" aria-hidden="true" />
            </Button>
          </>
        ) : null
      }
    />
  )
}

// An item marked as draft: its details were saved without the checks a
// reviewed item passes. The title opens the item to look it over; "Mark as
// reviewed" clears the mark, which the server accepts only when the item
// passes those checks. Unknown purchase data passes (#2813), so a reviewed
// item does not come back for it.
function ItemRow({ entry, slug, canWrite, reviewContext }: RowProps) {
  const { t } = useTranslation(["inbox"])
  const location = useLocation()
  const navigate = useNavigate()
  const toast = useAppToast()
  const qc = useQueryClient()
  const setDraft = useSetItemDraft()
  const href = commodityHref(slug, entry.id, reviewContext)
  const title = entry.title

  function openItem() {
    navigate(href, { state: { background: location } })
  }

  async function markReviewed() {
    try {
      await setDraft.mutateAsync({ id: entry.id, draft: false })
    } catch (err) {
      const action = { label: t("inbox:openItem"), onClick: openItem }
      const problems = reviewRefusal(t, err)
      if (problems) toast.error(t("inbox:reviewFailed"), { description: problems, action })
      else toast.error(parseServerError(err, t("inbox:reviewFailed")), { action })
      return
    }
    toast.success(t("inbox:reviewed", { title }), {
      // The row is gone by the time the toast is clicked, so the undo
      // calls the API itself rather than through this row's mutation.
      action: {
        label: t("inbox:undo"),
        onClick: () => {
          setCommodityDraft(entry.id, true).then(
            () => void qc.invalidateQueries({ queryKey: commodityKeys.group(slug) }),
            (err: unknown) => toast.error(parseServerError(err, t("inbox:undoFailed")))
          )
        },
      },
    })
  }

  return (
    <RowShell
      cover={entry.cover}
      type={entry.itemType}
      testId={`inbox-row-commodity-${entry.id}`}
      name={title}
      href={href}
      linkState={{ background: location }}
      linkTestId={`inbox-open-${entry.id}`}
      reasons={entry.reasons}
      meta={<span>{t("inbox:itemDraftHint")}</span>}
      actions={
        canWrite ? (
          <Button
            type="button"
            variant="outline"
            size="sm"
            onClick={() => void markReviewed()}
            disabled={setDraft.isPending}
            aria-label={t("inbox:markReviewedLabel", { title })}
            data-testid={`inbox-review-${entry.id}`}
          >
            {t("inbox:markReviewed")}
          </Button>
        ) : null
      }
    />
  )
}

// A batch of files (#2810) that is not finished: a file waits for its scan
// or could not be scanned, or a product waits for a decision or its draft.
// Review opens the batch, where each of these is cleared; a batch that is
// not being scanned can be removed here, which keeps the drafts made from it.
function IntakeRow({ entry, slug, canWrite }: RowProps) {
  const { t } = useTranslation(["inbox", "commodities"])
  const toast = useAppToast()
  const confirm = useConfirm()
  const summaryText = useIntakeSummaryText()
  const remove = useDeleteIntakeSession()
  const state = entry.intake?.state ?? "processing"
  const title = t("inbox:intakeTitle", { count: entry.fileCount })
  const added = entry.updatedAt ? formatRelative(entry.updatedAt) : ""
  const summary = entry.intake ? summaryText(entry.intake.summary) : ""
  const action =
    state === "review" && canWrite ? t("commodities:intake.review") : t("commodities:intake.open")

  async function handleRemove() {
    const ok = await confirm({
      title: t("commodities:intake.removeTitle"),
      description: t("commodities:intake.removeDescription"),
      confirmLabel: t("commodities:intake.remove"),
      destructive: true,
    })
    if (!ok) return
    try {
      await remove.mutateAsync(entry.id)
      toast.success(t("commodities:intake.removed"))
    } catch (err) {
      toast.error(parseServerError(err, t("commodities:intake.removeFailed")))
    }
  }

  return (
    <RowShell
      icon={ScanText}
      testId={`inbox-row-intake_session-${entry.id}`}
      name={title}
      badges={<StateBadge state={state} />}
      reasons={entry.reasons}
      meta={
        <span data-testid={`inbox-intake-summary-${entry.id}`}>
          {[added ? t("commodities:intake.addedAgo", { when: added }) : "", summary]
            .filter(Boolean)
            .join(" · ")}
        </span>
      }
      actions={
        <>
          <Button asChild variant="outline" size="sm">
            <Link
              to={`/g/${encodeURIComponent(slug)}/intake/${encodeURIComponent(entry.id)}`}
              aria-label={t("inbox:intakeActionLabel", { action, title })}
              data-testid={`inbox-intake-open-${entry.id}`}
            >
              {action}
            </Link>
          </Button>
          {canWrite && state !== "processing" ? (
            <Button
              type="button"
              variant="ghost"
              size="icon"
              className="size-8 text-muted-foreground hover:bg-destructive/10 hover:text-destructive dark:hover:bg-destructive/10 dark:hover:text-destructive"
              onClick={() => void handleRemove()}
              disabled={remove.isPending}
              aria-label={t("commodities:intake.removeLabel")}
              data-testid={`inbox-intake-remove-${entry.id}`}
            >
              <Trash2 className="size-4" aria-hidden="true" />
            </Button>
          ) : null}
        </>
      }
    />
  )
}

// The checks this client shows, in display order, with their icon and label.
// A check a newer server added is left out.
const MISSING_CHECKS: { key: string; icon: LucideIcon; label: (t: TFn) => string }[] = [
  { key: "no_location", icon: MapPinOff, label: (t) => t("inbox:missing.noLocation") },
  { key: "no_photo", icon: ImageOff, label: (t) => t("inbox:missing.noPhoto") },
  {
    key: "no_purchase_price",
    icon: DollarSign,
    label: (t) => t("inbox:missing.noPurchasePrice"),
  },
  { key: "no_purchase_date", icon: CalendarX, label: (t) => t("inbox:missing.noPurchaseDate") },
  { key: "untagged", icon: Tag, label: (t) => t("inbox:missing.untagged") },
]

// Optional checks on item details. A missing location, photo, price, date
// or tag is not unfinished work, so these open the items list with the
// matching filter instead of adding to the inbox. The server sends each
// check's item query and the total the list reports for it, so the count
// next to a link is the number of items the link shows.
function MissingDetails({ slug }: { slug: string }) {
  const { t } = useTranslation(["inbox"])
  const checks = useInboxChecks()
  if (!slug) return null
  const byKey = new Map(
    (checks.data ?? [])
      .filter((c) => c.count > 0 && unreadApiQueryParam(c.query) === undefined)
      .map((c) => [c.key, c])
  )
  if (checks.isSuccess && !MISSING_CHECKS.some(({ key }) => byKey.has(key))) return null
  return (
    <Card className="gap-3 py-4" data-testid="inbox-missing">
      <CardHeader className="px-4">
        <CardTitle className="flex items-center gap-2 text-base">
          <Inbox className="size-4 text-muted-foreground" aria-hidden="true" />
          {t("inbox:missing.title")}
        </CardTitle>
        <CardDescription>{t("inbox:missing.description")}</CardDescription>
      </CardHeader>
      <CardContent className="px-4">
        {checks.isError ? (
          <ListLoadError testId="inbox-missing-error" onRetry={() => void checks.refetch()} />
        ) : (
          <ul className="divide-y divide-border">
            {MISSING_CHECKS.map(({ key, icon: Icon, label }) => {
              const check = byKey.get(key)
              const testId = `inbox-missing-${key.replaceAll("_", "-")}`
              if (checks.isPending) {
                return (
                  <li key={key} className="py-2">
                    <Skeleton className="h-5" />
                  </li>
                )
              }
              // A check the server did not send, or whose query this
              // client would read differently, gets no link.
              if (!check) return null
              return (
                <li key={key}>
                  <Link
                    to={commodityListHref(slug, commodityQueryFromApiQuery(check.query))}
                    className="flex items-center gap-3 py-2 text-sm hover:text-primary"
                    data-testid={testId}
                  >
                    <Icon className="size-4 text-muted-foreground" aria-hidden="true" />
                    <span className="flex-1">{label(t)}</span>
                    <Badge
                      variant="secondary"
                      className="tabular-nums"
                      data-testid={`${testId}-count`}
                    >
                      {check.count}
                    </Badge>
                    <ChevronRight className="size-4 text-muted-foreground" aria-hidden="true" />
                  </Link>
                </li>
              )
            })}
          </ul>
        )}
      </CardContent>
    </Card>
  )
}
