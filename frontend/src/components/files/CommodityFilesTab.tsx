import { useMemo, useState } from "react"
import { useTranslation } from "react-i18next"
import { useLocation, useNavigate, useSearchParams } from "react-router-dom"
import {
  File as FileIcon,
  FileText,
  Image as ImageIcon,
  Link2,
  Paperclip,
  Receipt,
  Upload,
} from "lucide-react"

import { AttachExistingFileDialog } from "@/components/files/AttachExistingFileDialog"
import { FileCollection } from "@/components/files/FileCollection"
import { FileDetailSheet } from "@/components/files/FileDetailSheet"
import { FileViewToggle } from "@/components/files/FileViewToggle"
import { LinkedDocuments } from "@/components/files/LinkedDocuments"
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Button } from "@/components/ui/button"
import { Skeleton } from "@/components/ui/skeleton"
import { useFileCategoryCounts, useFiles } from "@/features/files/hooks"
import { fileReviewHref } from "@/features/files/listContext"
import { useFilesViewMode } from "@/features/files/useFilesViewMode"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useHoldItem } from "@/hooks/useItemHold"
import { listContextFromLocation } from "@/lib/list-context"
import { cn } from "@/lib/utils"
import { Pagination, pageWithin } from "@/components/common/Pagination"

// CommodityFilesTab is the Commodity-detail Files tab. It keeps the
// segmented chip-bar (All / Images / Invoices / Documents / Other) and
// the contextual upload zone from the design mock
// (`design-mocks/src/components/ItemDetail.tsx`), but renders the
// chip-filtered set through the shared `FileCollection` (FileCard grid /
// FileListRow list) with a grid/list toggle — so a file looks and
// behaves the same here as on the global Files page and the
// location/area panel (#1966). The previous bespoke split (a square
// PhotoGrid for images + a separate NonPhotoList for documents shown at
// once) is gone.
//
// Clicking a file opens the same right-side `FileDetailSheet` the global
// Files page and the location/area `EntityFilesPanel` use, but *in place*
// — driven by local state instead of navigating to `/files/:id` — so the
// user keeps the commodity-detail context (metadata + inline preview, with
// expand-to-fullscreen from there). Image siblings are passed through so
// the fullscreen viewer's gallery cycles this commodity's photos. Delete /
// download / edit all happen from inside the sheet.
//
// Chip IDs map 1:1 to the BE `FileCategory` enum, with one synthetic
// `invoices` chip retained for UX continuity (post-#1622 the `invoices`
// FileCategory is gone, but a per-commodity "show me invoices" affordance
// is still load-bearing — the chip now filters by the `invoice` tag
// instead of the dropped category value).
type FilesTabCategory = "all" | "images" | "invoices" | "documents" | "other"

/**
 * The chip in the item page's URL, beside `?tab=`, so it stays as chosen
 * while the page walks a list. Absent for All.
 */
export const FILES_CHIP_PARAM = "files"

interface ChipDef {
  id: FilesTabCategory
  // i18n key under `commodities:detail.filesTab.chip`; passed to t().
  labelKey: "all" | "images" | "invoices" | "documents" | "other"
  // Lucide icon component. Rendered inside the chip + the empty state.
  icon: typeof Paperclip
  // i18n key under `commodities:detail.filesTab` for the empty-state copy
  // when the chip's bucket is empty.
  emptyKey: "emptyAll" | "emptyImages" | "emptyInvoices" | "emptyDocuments" | "emptyOther"
  // i18n key under `commodities:detail.filesTab` for the upload-zone copy
  // when this chip is active.
  dropKey: "dropFiles" | "dropImages" | "dropInvoices" | "dropDocuments"
}

const CHIPS: ChipDef[] = [
  { id: "all", labelKey: "all", icon: Paperclip, emptyKey: "emptyAll", dropKey: "dropFiles" },
  {
    id: "images",
    labelKey: "images",
    icon: ImageIcon,
    emptyKey: "emptyImages",
    dropKey: "dropImages",
  },
  {
    id: "invoices",
    labelKey: "invoices",
    icon: Receipt,
    emptyKey: "emptyInvoices",
    dropKey: "dropInvoices",
  },
  {
    id: "documents",
    labelKey: "documents",
    icon: FileText,
    emptyKey: "emptyDocuments",
    dropKey: "dropDocuments",
  },
  {
    // Inventario's `models.FileCategory` enum has an `other` bucket
    // alongside images / invoices / documents. The mock omits it but we
    // surface it here so files that don't fit the three primary chips
    // remain reachable from a dedicated tab — the upload zone falls back
    // to the generic dropFiles copy because there is no "drop
    // other-files" affordance worth distinguishing.
    id: "other",
    labelKey: "other",
    icon: FileIcon,
    emptyKey: "emptyOther",
    dropKey: "dropFiles",
  },
]

function parseChip(raw: string | null): FilesTabCategory {
  return CHIPS.find((chip) => chip.id === raw)?.id ?? "all"
}

// Per-page cap for the underlying `useFiles({ linkedEntity… })` query. The
// pager reaches everything past it (#2467); a page this size keeps the common
// commodity to a single round trip.
const PAGE_SIZE = 24

export interface CommodityFilesTabProps {
  commodityId: string
  // Shown in the "Attach an existing file" dialog title.
  commodityName?: string
  // Opens the page-level UploadFilesDialog with the commodity
  // preselected. The page also exposes a drag-drop overlay that opens the
  // same dialog with files preloaded — see `CommodityDetailPage`'s
  // `useFileDropZone` wiring. Without it the tab is read-only: no upload
  // zone and no "Attach an existing file".
  onAttachClick?: () => void
  // May the caller change and delete files (features/group/roles.ts)? The
  // file detail sheet offers Edit and Delete only when true.
  canEdit: boolean
  // Cover-photo wiring (issue #1451 option B) — forwarded to FileCard's
  // per-photo star button (grid view, image cards only). When omitted,
  // the star is hidden.
  coverState?: { current?: string; auto?: string }
  onSetCover?: (fileId: string | null) => void
  // True while the cover mutation is inflight — disables the star to
  // prevent double-clicks from racing the optimistic cache update.
  coverBusy?: boolean
}

export function CommodityFilesTab({
  commodityId,
  commodityName,
  onAttachClick,
  canEdit,
  coverState,
  onSetCover,
  coverBusy = false,
}: CommodityFilesTabProps) {
  const { t } = useTranslation()
  const navigate = useNavigate()
  const location = useLocation()
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""

  const [searchParams, setSearchParams] = useSearchParams()
  const activeChip = parseChip(searchParams.get(FILES_CHIP_PARAM))
  const setActiveChip = (next: FilesTabCategory) => {
    setSearchParams(
      (prev) => {
        const params = new URLSearchParams(prev)
        if (next === "all") params.delete(FILES_CHIP_PARAM)
        else params.set(FILES_CHIP_PARAM, next)
        return params
      },
      { replace: true }
    )
    // A new chip starts at the top: page 3 of the old bucket is not a
    // meaningful position in the new one.
    setPage(1)
  }
  // Grid/list toggle, shared with the location/area panel via the same
  // localStorage key (entity-detail surfaces default to grid).
  const [viewMode, setViewMode] = useFilesViewMode("files:entityViewMode", "grid")
  // The file whose detail sheet is open, kept locally so opening it never
  // leaves the commodity detail page (mirrors EntityFilesPanel, #1963).
  const [selectedId, setSelectedId] = useState<string | null>(null)
  const [attachExistingOpen, setAttachExistingOpen] = useState(false)
  // The attach dialog renders only with onAttachClick, which the page drops
  // for a role that may not write; the hold follows the dialog.
  useHoldItem((onAttachClick !== undefined && attachExistingOpen) || selectedId !== null)

  // The list is one page of the active chip's filter, resolved server-side;
  // the chip counts come from the category-counts endpoint, so a commodity
  // with more files than a page still shows totals it can reach (#2467).
  // The badge query in `CommodityDetailPage` uses perPage=1 to fetch only
  // meta.total and lives in a different cache slot on purpose.
  const linkedTo = { linkedEntityType: "commodity", linkedEntityId: commodityId } as const
  const [requestedPage, setPage] = useState(1)
  const filesQuery = useFiles(
    {
      ...linkedTo,
      page: requestedPage,
      perPage: PAGE_SIZE,
      ...chipFilter(activeChip),
    },
    { enabled: !!commodityId && !!slug }
  )
  const countsQuery = useFileCategoryCounts(linkedTo, { enabled: !!commodityId && !!slug })
  // The invoices chip is a tag-based view, not a category, so the counts
  // endpoint cannot answer it — one more page-of-one for its total.
  const invoiceCountQuery = useFiles(
    { ...linkedTo, tags: ["invoice"], perPage: 1 },
    { enabled: !!commodityId && !!slug }
  )
  // Stable reference for downstream useMemo deps — a `?? []` fallback
  // would mint a fresh array each render and bust the memos every time.
  const files = useMemo(() => filesQuery.data?.files ?? [], [filesQuery.data?.files])

  const counts = useMemo<Record<FilesTabCategory, number>>(
    () => ({
      all: countsQuery.data?.all ?? 0,
      images: countsQuery.data?.images ?? 0,
      documents: countsQuery.data?.documents ?? 0,
      other: countsQuery.data?.other ?? 0,
      invoices: invoiceCountQuery.data?.total ?? 0,
    }),
    [countsQuery.data, invoiceCountQuery.data]
  )
  const { page, totalPages } = pageWithin(requestedPage, setPage, filesQuery.data?.total, PAGE_SIZE)

  const activeChipDef = CHIPS.find((c) => c.id === activeChip) ?? CHIPS[0]
  const ActiveEmptyIcon = activeChipDef.icon
  const firstUse =
    filesQuery.isSuccess &&
    !filesQuery.isPlaceholderData &&
    filesQuery.data.total === 0 &&
    activeChip === "all"

  return (
    <>
      <div className="flex flex-col gap-3" data-testid="commodity-detail-files">
        {/* Chip bar — `flex items-center gap-1 rounded-lg bg-muted/50 p-1`
          segmented control lifted from the mock. Each chip renders an
          icon + (responsive) label + count badge. */}
        {!firstUse ? (
          <div
            role="tablist"
            aria-label={t("commodities:detail.tabs.files")}
            className="flex items-center gap-1 rounded-lg bg-muted/50 p-1"
            data-testid="commodity-files-chip-bar"
          >
            {CHIPS.map((chip, index) => {
              const Icon = chip.icon
              const count = counts[chip.id] ?? 0
              const selected = activeChip === chip.id
              return (
                <button
                  key={chip.id}
                  type="button"
                  role="tab"
                  aria-selected={selected}
                  tabIndex={selected ? 0 : -1}
                  onClick={() => setActiveChip(chip.id)}
                  onKeyDown={(event) => {
                    const next = {
                      ArrowLeft: (index + CHIPS.length - 1) % CHIPS.length,
                      ArrowRight: (index + 1) % CHIPS.length,
                      Home: 0,
                      End: CHIPS.length - 1,
                    }[event.key]
                    if (next === undefined) return
                    event.preventDefault()
                    event.currentTarget.parentElement
                      ?.querySelectorAll<HTMLButtonElement>('[role="tab"]')
                      [next]?.focus()
                    setActiveChip(CHIPS[next].id)
                  }}
                  className={cn(
                    "flex flex-1 items-center justify-center gap-1.5 rounded-md px-2 py-1.5 text-xs font-medium transition-all",
                    "focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring",
                    selected
                      ? "bg-background text-foreground shadow-sm"
                      : "text-muted-foreground hover:text-foreground"
                  )}
                  data-testid={`commodity-files-chip-${chip.id}`}
                  data-state={selected ? "active" : "inactive"}
                >
                  <Icon className="size-3" aria-hidden="true" />
                  <span className="sr-only sm:not-sr-only">
                    {t(`commodities:detail.filesTab.chip.${chip.labelKey}`)}
                  </span>
                  {count > 0 ? (
                    <span
                      className={cn(
                        "flex size-4 items-center justify-center rounded-full text-[10px] font-semibold",
                        selected ? "bg-muted text-foreground" : "bg-muted/60 text-muted-foreground"
                      )}
                      data-testid={`commodity-files-chip-${chip.id}-count`}
                    >
                      {count}
                    </span>
                  ) : null}
                </button>
              )
            })}
          </div>
        ) : null}

        {/* Upload zone — dashed-border CTA. Click opens the upload dialog
          via the parent. Drop is owned by the page-level `<DropOverlay>`
          wired in CommodityDetailPage so a second drop catcher here would
          just fight that one. Beside it, "Attach an existing file" links a
          file the group already holds (#2806). */}
        {canEdit && onAttachClick ? (
          <div className="flex flex-col gap-2 sm:flex-row">
            <button
              type="button"
              onClick={onAttachClick}
              className={cn(
                "flex w-full items-center gap-3 rounded-lg border-2 border-dashed border-border bg-transparent px-4 py-3 text-left transition-colors",
                "hover:border-primary/40 hover:bg-muted/30",
                "focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
              )}
              data-testid="commodity-files-upload-zone"
            >
              <Upload className="size-4 shrink-0 text-muted-foreground" aria-hidden="true" />
              <span className="flex-1 text-sm text-muted-foreground">
                {t(`commodities:detail.filesTab.${activeChipDef.dropKey}`)}{" "}
                <span className="font-medium text-foreground">
                  {t("commodities:detail.filesTab.browse")}
                </span>
              </span>
            </button>
            <Button
              type="button"
              variant="outline"
              onClick={() => setAttachExistingOpen(true)}
              className="h-auto gap-1.5 py-3"
              data-testid="commodity-files-attach-existing"
            >
              <Link2 className="size-4" aria-hidden="true" />
              {t("files:attachExisting.title", { defaultValue: "Attach an existing file" })}
            </Button>
          </div>
        ) : null}

        {filesQuery.isError ? (
          <Alert variant="destructive" data-testid="commodity-files-error">
            <AlertTitle>{t("files:entityPanel.errorTitle")}</AlertTitle>
            <AlertDescription>
              {t("files:entityPanel.errorDescription")}
              <Button
                variant="outline"
                size="sm"
                onClick={() => void filesQuery.refetch()}
                disabled={filesQuery.isFetching}
              >
                {t("common:serverError.retry")}
              </Button>
            </AlertDescription>
          </Alert>
        ) : filesQuery.isPending || filesQuery.isPlaceholderData ? (
          <div
            className={cn(
              viewMode === "grid"
                ? "grid grid-cols-1 gap-3 sm:grid-cols-2 md:grid-cols-3 lg:grid-cols-4"
                : "space-y-1"
            )}
            data-testid="commodity-files-loading"
            aria-busy="true"
          >
            {Array.from({ length: 4 }).map((_, i) => (
              <Skeleton
                key={i}
                className={viewMode === "grid" ? "aspect-[4/3] w-full" : "h-12 w-full"}
              />
            ))}
          </div>
        ) : files.length === 0 ? (
          <div
            className="flex items-start gap-2 rounded-lg bg-muted/40 p-3"
            data-testid="commodity-files-empty"
          >
            <ActiveEmptyIcon
              className="mt-1 size-4 shrink-0 text-muted-foreground"
              aria-hidden="true"
            />
            <p className="text-sm leading-relaxed text-muted-foreground">
              {t(`commodities:detail.filesTab.${activeChipDef.emptyKey}`)}{" "}
              {activeChip !== "all" ? (
                <Button
                  type="button"
                  className="h-auto p-0"
                  variant="link"
                  onClick={() => setActiveChip("all")}
                >
                  {t("files:empty.showAll")}
                </Button>
              ) : null}
            </p>
          </div>
        ) : (
          <div className="flex flex-col gap-3">
            <div className="flex justify-end">
              <FileViewToggle
                value={viewMode}
                onChange={setViewMode}
                testIdPrefix="commodity-files-view"
              />
            </div>
            <FileCollection
              items={files}
              viewMode={viewMode}
              onOpen={(id) => setSelectedId(id)}
              coverState={coverState && { ...coverState, itemId: commodityId }}
              onSetCover={onSetCover}
              coverBusy={coverBusy}
              idPrefix="commodity-files"
            />
            {totalPages > 1 ? (
              <Pagination
                page={page}
                totalPages={totalPages}
                onChange={setPage}
                testId="commodity-files-pagination"
              />
            ) : null}
          </div>
        )}
      </div>
      <LinkedDocuments key={commodityId} commodityId={commodityId} slug={slug} canEdit={canEdit} />
      <FileDetailSheet
        fileId={selectedId}
        open={!!selectedId}
        onOpenChange={(next) => {
          if (!next) setSelectedId(null)
        }}
        // The review page returns here when the user is done.
        onEdit={(id) => navigate(fileReviewHref(slug, id, listContextFromLocation(location)))}
        canEdit={canEdit}
        commodityId={commodityId}
        onSelectSibling={(id) => setSelectedId(id)}
      />
      {canEdit && onAttachClick ? (
        <AttachExistingFileDialog
          open={attachExistingOpen}
          onOpenChange={setAttachExistingOpen}
          onUpload={onAttachClick}
          entity={{ type: "commodity", id: commodityId, name: commodityName }}
        />
      ) : null}
    </>
  )
}

// chipFilter turns a chip into the server-side filter it stands for. The
// invoices chip is a tag-based view rather than a category — the FileCategory
// enum dropped that value in #1622 — so it filters on the tag instead.
function chipFilter(chip: FilesTabCategory) {
  if (chip === "all") return {}
  if (chip === "invoices") return { tags: ["invoice"] }
  return { category: chip }
}
