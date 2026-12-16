import { Boxes, FileText, Plus, Search, Tag as TagIcon, X } from "lucide-react"
import { useEffect, useMemo, useState } from "react"
import { useTranslation } from "react-i18next"
import { Link, useSearchParams } from "react-router-dom"

import { GuidedEmpty } from "@/components/common/GuidedEmpty"
import { Pagination, pageWithin } from "@/components/common/Pagination"
import { RouteTitle } from "@/components/routing/RouteTitle"
import { TagFormDialog } from "@/components/tags/TagFormDialog"
import { TagInlineCreate } from "@/components/tags/TagInlineCreate"
import { TagRow } from "@/components/tags/TagRow"
import { TagsStatsBar } from "@/components/tags/TagsStatsBar"
import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Label } from "@/components/ui/label"
import { NativeSelect } from "@/components/ui/native-select"
import { Page, PageHeader } from "@/components/ui/page"
import { Separator } from "@/components/ui/separator"
import { Skeleton } from "@/components/ui/skeleton"
import { commodityTagHref } from "@/features/commodities/query"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useGroupPermissions } from "@/features/group/roles"
import {
  type CreateTagRequest,
  type TagColor,
  type TagEntity,
  type TagKind,
  type TagSortField,
  type TagSortOrder,
  type UpdateTagRequest,
} from "@/features/tags/api"
import {
  useCreateTag,
  useDeleteTag,
  useTagCatalog,
  useTagStats,
  useTags,
  useUpdateTag,
} from "@/features/tags/hooks"
import { useAppToast } from "@/hooks/useAppToast"
import { useConfirm } from "@/hooks/useConfirm"
import { toastMutationError } from "@/lib/mutation-error-toast"
import { cn } from "@/lib/utils"

// Search-input debounce keeps the page responsive on every keystroke
// while still reflecting the typed value in the URL (so refreshes /
// shareable links survive). 250ms is the same delay other "as-you-type"
// surfaces in this codebase use.
const SEARCH_DEBOUNCE_MS = 250
const PAGE_SIZE = 100

// Allowlist for ?sort= / ?order= query params — guards against a
// hand-edited URL or a stale shared link slipping an unsupported value
// through to the BE (which would 4xx) or rendering a blank `<select>`.
const VALID_SORT_FIELDS = [
  "label",
  "created_at",
  "usage",
] as const satisfies readonly TagSortField[]
const VALID_SORT_ORDERS = ["asc", "desc"] as const satisfies readonly TagSortOrder[]

// localStorage key for the last-used view kind, mirroring Files'
// `files:viewMode`. Lets the page reopen on the kind the user left on.
const VIEW_KIND_KEY = "tags:viewKind"

function parseSort(raw: string | null): TagSortField {
  return (VALID_SORT_FIELDS as readonly string[]).includes(raw ?? "")
    ? (raw as TagSortField)
    : "label"
}

function parseOrder(raw: string | null): TagSortOrder {
  return (VALID_SORT_ORDERS as readonly string[]).includes(raw ?? "")
    ? (raw as TagSortOrder)
    : "asc"
}

// The view kind drives the whole page: item-tags and file-tags are
// separate entities switched via the Files-style toggle, never merged.
// "commodity" is the default landing view.
const VALID_KINDS = ["commodity", "file"] as const satisfies readonly TagKind[]

function parseKind(raw: string | null): TagKind | null {
  return (VALID_KINDS as readonly string[]).includes(raw ?? "") ? (raw as TagKind) : null
}

interface DialogState {
  open: boolean
  mode: "create" | "edit"
  tag?: TagEntity & { id: string }
}

// The list a tag row links to: the items list filtered by an item tag, the
// files list filtered by a file tag.
function tagListHref(groupSlug: string, kind: TagKind, slug: string): string {
  if (kind === "file") {
    return `/g/${encodeURIComponent(groupSlug)}/files?${new URLSearchParams({ tags: slug })}`
  }
  return commodityTagHref(groupSlug, slug)
}

export function TagsListPage() {
  const { t } = useTranslation(["tags", "common"])
  // Viewers read this page; creating, renaming and deleting need the user
  // role, so they get it without those actions.
  const { canEditContent } = useGroupPermissions()
  const { currentGroup } = useCurrentGroup()
  const groupSlug = currentGroup?.slug ?? ""
  const toast = useAppToast()
  const confirm = useConfirm()
  const [searchParams, setSearchParams] = useSearchParams()

  const urlQuery = searchParams.get("q") ?? ""
  const urlSort = parseSort(searchParams.get("sort"))
  const urlOrder = parseOrder(searchParams.get("order"))

  // View kind: URL (?kind=) wins so refreshes / shared links survive,
  // then localStorage (per-device), then the "commodity" default —
  // exactly the resolution order FilesListPage uses for its view mode.
  const urlKind = parseKind(searchParams.get("kind"))
  const [storedKind, setStoredKind] = useState<TagKind>(() => {
    if (typeof window === "undefined") return "commodity"
    const raw = window.localStorage.getItem(VIEW_KIND_KEY)
    return raw === "commodity" || raw === "file" ? raw : "commodity"
  })
  const viewKind: TagKind = urlKind ?? storedKind

  const [requestedPage, setPage] = useState(1)
  const [pendingSearch, setPendingSearch] = useState(urlQuery)
  // Re-seed the input when the URL query changes via back/forward — this
  // is a controlled-input sync from URL state. The cascading render is
  // bounded by URL changes.
  // eslint-disable-next-line react-hooks/set-state-in-effect
  useEffect(() => setPendingSearch(urlQuery), [urlQuery])

  // Debounced URL update — write the typed search into the URL after the
  // user stops typing. The list query is keyed off the URL value (via
  // useTags below), so this also drives refetching.
  useEffect(() => {
    const trimmed = pendingSearch.trim()
    if (trimmed === urlQuery) return
    const timer = window.setTimeout(() => {
      const next = new URLSearchParams(searchParams)
      if (trimmed) {
        next.set("q", trimmed)
      } else {
        next.delete("q")
      }
      setPage(1)
      setSearchParams(next, { replace: true })
    }, SEARCH_DEBOUNCE_MS)
    return () => window.clearTimeout(timer)
  }, [pendingSearch, urlQuery, searchParams, setSearchParams])

  const listOpts = useMemo(
    () => ({
      search: urlQuery || undefined,
      sort: urlSort,
      order: urlOrder,
      includeUsage: true,
      page: requestedPage,
      perPage: PAGE_SIZE,
      kind: viewKind,
    }),
    [urlQuery, urlSort, urlOrder, viewKind, requestedPage]
  )
  const tagsQuery = useTags(listOpts)
  const { page, totalPages } = pageWithin(requestedPage, setPage, tagsQuery.data?.total, PAGE_SIZE)
  const catalog = useTagCatalog(viewKind)
  const statsQuery = useTagStats()

  const createMutation = useCreateTag()
  const updateMutation = useUpdateTag()
  const deleteMutation = useDeleteTag()

  const [dialog, setDialog] = useState<DialogState>({ open: false, mode: "create" })

  const items = useMemo(() => tagsQuery.data?.tags ?? [], [tagsQuery.data])
  const totalMatches = tagsQuery.data?.total ?? items.length
  // Do not link the previous scope's placeholder rows to this scope's list.
  const loading = tagsQuery.isPending || tagsQuery.isPlaceholderData
  const empty = tagsQuery.isSuccess && !loading && !urlQuery && totalMatches === 0

  // Check inline duplicates against the entire catalog in this scope,
  // including tags outside the current search or page.
  const existingSlugs = useMemo(
    () => new Set(catalog.isPlaceholderData ? [] : catalog.data?.map((tag) => tag.slug ?? "")),
    [catalog.data, catalog.isPlaceholderData]
  )

  function patchSort(value: string) {
    setPage(1)
    const [field, order] = value.split(".") as [TagSortField, TagSortOrder]
    const next = new URLSearchParams(searchParams)
    next.set("sort", field)
    next.set("order", order)
    setSearchParams(next, { replace: true })
  }

  function setViewKind(kind: TagKind) {
    setPage(1)
    setStoredKind(kind)
    if (typeof window !== "undefined") {
      window.localStorage.setItem(VIEW_KIND_KEY, kind)
    }
    const params = new URLSearchParams(searchParams)
    params.set("kind", kind)
    setSearchParams(params, { replace: true })
  }

  async function onInlineCreate(values: { label: string; slug: string; color: TagColor }) {
    try {
      await createMutation.mutateAsync({ ...values, kind: viewKind })
      toast.success(t("tags:form.createSuccess"))
    } catch (err) {
      toastMutationError(err, t("tags:form.createError"))
      throw err
    }
  }

  async function onCreateSubmit(values: Omit<CreateTagRequest, "kind">) {
    try {
      await createMutation.mutateAsync({ ...values, kind: viewKind })
      toast.success(t("tags:form.createSuccess"))
      setDialog({ open: false, mode: "create" })
    } catch (err) {
      toastMutationError(err, t("tags:form.createError"))
      // Re-throw so the dialog can map field-level 422 errors onto its
      // inputs (it stays open). The toast above is the summary.
      throw err
    }
  }

  async function onEditSubmit(id: string, values: UpdateTagRequest) {
    try {
      await updateMutation.mutateAsync({ id, req: values })
      toast.success(t("tags:form.updateSuccess"))
      setDialog({ open: false, mode: "create" })
    } catch (err) {
      toastMutationError(err, t("tags:form.updateError"))
      // Re-throw so the dialog can map field-level 422 errors onto its
      // inputs (it stays open). The toast above is the summary.
      throw err
    }
  }

  async function onDelete(tag: TagEntity & { id: string }, itemsCount: number, files: number) {
    const inUse = itemsCount > 0 || files > 0
    if (!inUse) {
      const ok = await confirm({
        title: t("tags:removal.confirmTitle"),
        description: t("tags:removal.confirmDescription", { label: tag.label }),
        confirmLabel: t("tags:removal.confirmAction"),
        destructive: true,
      })
      if (!ok) return
      try {
        await deleteMutation.mutateAsync({ id: tag.id })
        toast.success(t("tags:removal.deleteSuccess"))
      } catch (err) {
        toastMutationError(err, t("tags:removal.deleteError"))
      }
      return
    }

    // In-use → confirm with stripped-references warning, then force.
    const ok = await confirm({
      title: t("tags:removal.inUseTitle"),
      description: t("tags:removal.inUseDescription", {
        label: tag.label,
        items: t("tags:usage.items", { count: itemsCount }),
        files: t("tags:usage.files", { count: files }),
      }),
      confirmLabel: t("tags:removal.forceAction"),
      cancelLabel: t("tags:removal.forceCancel"),
      destructive: true,
    })
    if (!ok) return
    try {
      await deleteMutation.mutateAsync({ id: tag.id, force: true })
      toast.success(t("tags:removal.deleteSuccess"))
    } catch (err) {
      toastMutationError(err, t("tags:removal.deleteError"))
    }
  }

  const createTag = canEditContent ? (
    <Button
      type="button"
      onClick={() => setDialog({ open: true, mode: "create" })}
      data-testid="tags-create-button"
    >
      <Plus className="mr-1.5 size-4" aria-hidden="true" />
      {t("tags:create.button")}
    </Button>
  ) : null

  // tabBody is the toolbar + list payload rendered under the kind
  // switcher. The list query is keyed by viewKind, so switching kinds
  // re-fetches the right slice.
  const tabBody = empty ? (
    <GuidedEmpty
      testId="tags-list-empty"
      icon={TagIcon}
      title={
        viewKind === "file" ? t("tags:list.emptyScopeFile") : t("tags:list.emptyScopeCommodity")
      }
      description={viewKind === "file" ? t("tags:list.fileExample") : t("tags:list.itemExample")}
    >
      {createTag ?? (
        <Button size="sm" variant="outline" asChild>
          <Link
            to={`/g/${encodeURIComponent(groupSlug)}/${viewKind === "file" ? "files" : "commodities"}`}
          >
            {viewKind === "file" ? t("tags:list.openFiles") : t("tags:list.openItems")}
          </Link>
        </Button>
      )}
    </GuidedEmpty>
  ) : (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-end gap-3">
        <div className="relative min-w-0 w-full sm:flex-1">
          <Label htmlFor="tags-search-input" className="sr-only">
            {t("tags:search.label")}
          </Label>
          <Search
            className="absolute left-2.5 top-1/2 size-3.5 -translate-y-1/2 text-muted-foreground"
            aria-hidden="true"
          />
          <Input
            id="tags-search-input"
            type="search"
            value={pendingSearch}
            onChange={(e) => setPendingSearch(e.target.value)}
            placeholder={t("tags:search.placeholder")}
            // Right padding reserves space for the absolute-positioned
            // clear button when the input has a value, so typed text /
            // the caret never collide with the X glyph.
            className={cn("pl-8", pendingSearch ? "pr-8" : undefined)}
            data-testid="tags-search-input"
          />
          {pendingSearch ? (
            <button
              type="button"
              onClick={() => setPendingSearch("")}
              aria-label={t("tags:search.clear")}
              className="absolute right-2.5 top-1/2 -translate-y-1/2 text-muted-foreground hover:text-foreground transition-colors"
              data-testid="tags-search-clear"
            >
              <X aria-hidden="true" className="size-3.5" />
            </button>
          ) : null}
        </div>
        <div className="flex flex-col gap-1.5">
          <Label
            htmlFor="tags-sort-select"
            className="text-xs uppercase tracking-wide text-muted-foreground max-sm:sr-only"
          >
            {t("tags:sort.label")}
          </Label>
          <NativeSelect
            id="tags-sort-select"
            data-testid="tags-sort"
            value={`${urlSort}.${urlOrder}`}
            onChange={(e) => patchSort(e.target.value)}
          >
            <option value="label.asc">{t("tags:sort.labelAsc")}</option>
            <option value="label.desc">{t("tags:sort.labelDesc")}</option>
            <option value="usage.desc">{t("tags:sort.mostUsed")}</option>
            <option value="created_at.desc">{t("tags:sort.newest")}</option>
          </NativeSelect>
        </div>
      </div>

      {tagsQuery.isError ? (
        <div
          className="rounded-md border border-destructive/40 bg-destructive/5 p-4 text-sm text-destructive"
          role="alert"
          data-testid="tags-list-error"
        >
          {t("tags:list.loadError", {
            error: tagsQuery.error instanceof Error ? tagsQuery.error.message : "unknown",
          })}
        </div>
      ) : (
        <div
          className="rounded-xl border border-border bg-card overflow-hidden"
          data-testid="tags-list-container"
        >
          {!loading ? (
            <div className="px-4 py-3 border-b border-border flex items-center justify-between">
              <p
                className="text-xs font-semibold uppercase tracking-widest text-muted-foreground"
                data-testid="tags-list-count"
              >
                {urlQuery
                  ? t("tags:list.results", { count: totalMatches })
                  : t("tags:list.totalTags", { count: totalMatches })}
              </p>
            </div>
          ) : null}

          {loading ? (
            <div className="flex flex-col gap-2 p-4" data-testid="tags-list-loading">
              {Array.from({ length: 4 }).map((_, idx) => (
                <Skeleton key={idx} className="h-10 w-full" />
              ))}
            </div>
          ) : items.length === 0 ? (
            <div
              className="flex flex-col items-center justify-center gap-3 py-16 text-center"
              data-testid="tags-list-empty"
            >
              <TagIcon aria-hidden="true" className="size-8 text-muted-foreground/30" />
              <p className="text-sm text-muted-foreground wrap-anywhere">
                {t("tags:list.emptyFiltered", { query: urlQuery })}
              </p>
              <Button variant="outline" size="sm" onClick={() => setPendingSearch("")}>
                {t("tags:search.clear")}
              </Button>
            </div>
          ) : (
            <ul className="divide-y divide-border" data-testid="tags-list">
              {items.map(({ tag, usage }) => (
                <li key={tag.id}>
                  <TagRow
                    tag={tag}
                    kind={viewKind}
                    count={viewKind === "file" ? (usage?.files ?? 0) : (usage?.commodities ?? 0)}
                    href={tagListHref(groupSlug, viewKind, tag.slug ?? "")}
                    onEdit={
                      canEditContent
                        ? () =>
                            setDialog({
                              open: true,
                              mode: "edit",
                              tag,
                            })
                        : undefined
                    }
                    onDelete={
                      canEditContent
                        ? () => onDelete(tag, usage?.commodities ?? 0, usage?.files ?? 0)
                        : undefined
                    }
                  />
                </li>
              ))}
            </ul>
          )}

          {!loading && totalPages > 1 ? (
            <div className="overflow-x-auto py-3">
              <Pagination
                page={page}
                totalPages={totalPages}
                onChange={setPage}
                testId="tags-pagination"
              />
            </div>
          ) : null}
          {canEditContent && !loading ? (
            <>
              <Separator />
              <div className="px-4 py-3">
                <TagInlineCreate
                  key={viewKind}
                  existingSlugs={existingSlugs}
                  onCreate={onInlineCreate}
                  isPending={createMutation.isPending}
                />
              </div>
            </>
          ) : null}
        </div>
      )}
    </div>
  )

  return (
    <Page width="wide" className="gap-4 max-sm:px-0" data-testid="page-tags">
      <RouteTitle title={t("tags:title")} />
      <PageHeader title={t("tags:title")} actions={!empty && !loading ? createTag : undefined} />
      {empty ? null : (
        <>
          <p className="text-sm text-muted-foreground">{t("tags:list.browse")}</p>
          <TagsStatsBar
            stats={statsQuery.isPlaceholderData ? undefined : statsQuery.data}
            kind={viewKind}
            loading={statsQuery.isLoading}
          />
        </>
      )}

      {/* Item-tags and file-tags are separate entities, switched with a
          Files-style icon+label toggle (active = secondary, inactive =
          ghost). There is no combined "All" view. */}
      <div
        className="flex flex-wrap items-center gap-1"
        role="group"
        aria-label={t("tags:views.label")}
        data-testid="tags-view-switcher"
      >
        <Button
          type="button"
          variant={viewKind === "commodity" ? "secondary" : "ghost"}
          size="sm"
          onClick={() => setViewKind("commodity")}
          aria-pressed={viewKind === "commodity"}
          data-testid="tags-view-commodity"
        >
          <Boxes className="hidden size-4 sm:block" aria-hidden="true" />
          {t("tags:views.commodity")}
        </Button>
        <Button
          type="button"
          variant={viewKind === "file" ? "secondary" : "ghost"}
          size="sm"
          onClick={() => setViewKind("file")}
          aria-pressed={viewKind === "file"}
          data-testid="tags-view-file"
        >
          <FileText className="hidden size-4 sm:block" aria-hidden="true" />
          {t("tags:views.file")}
        </Button>
      </div>

      {tabBody}

      <TagFormDialog
        open={canEditContent && dialog.open}
        onOpenChange={(open) =>
          setDialog((prev) => (open ? prev : { open: false, mode: "create" }))
        }
        mode={dialog.mode}
        initialValues={dialog.tag}
        isPending={createMutation.isPending || updateMutation.isPending}
        onSubmit={async (values) => {
          if (dialog.mode === "edit" && dialog.tag) {
            await onEditSubmit(dialog.tag.id, {
              label: values.label,
              slug: values.slug,
              color: values.color as TagColor,
            })
          } else {
            await onCreateSubmit(values)
          }
        }}
      />
    </Page>
  )
}
