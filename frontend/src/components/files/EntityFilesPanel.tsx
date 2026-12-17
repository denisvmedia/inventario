import { useState } from "react"
import { useTranslation } from "react-i18next"
import { useLocation, useNavigate } from "react-router-dom"
import { Link2, Plus, Upload } from "lucide-react"

import { AttachExistingFileDialog } from "@/components/files/AttachExistingFileDialog"
import type { FileCardCoverState } from "@/components/files/FileCard"
import { FileCollection } from "@/components/files/FileCollection"
import { galleryImages } from "@/features/files/gallery"
import { FileDetailSheet } from "@/components/files/FileDetailSheet"
import { FileViewToggle } from "@/components/files/FileViewToggle"
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card"
import {
  DropdownMenu,
  DropdownMenuTrigger,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuLabel,
} from "@/components/ui/dropdown-menu"
import { Skeleton } from "@/components/ui/skeleton"
import { useFiles } from "@/features/files/hooks"
import { fileReviewHref } from "@/features/files/listContext"
import { useFilesViewMode } from "@/features/files/useFilesViewMode"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { listContextFromLocation } from "@/lib/list-context"
import { Pagination, pageWithin } from "@/components/common/Pagination"

// Files panel for entity-detail pages (commodity / location / area).
// Renders files attached to the given linked entity via the unified
// `GET /files?linked_entity_type=…&linked_entity_id=…` endpoint
// introduced for #1411 AC #4 (area linkage added under #1531 item 1).
//
// Files render through the shared `FileCollection` (FileCard grid /
// FileListRow list) with a grid/list toggle, consistent with the global
// Files page and the commodity Files tab (#1966).
//
// Clicking a card opens the same right-side FileDetailSheet the /files page
// uses, but *in place* — driven by local state instead of navigating to
// `/files/:id` — so the user keeps the entity-detail context (metadata +
// inline preview, with expand-to-fullscreen from there). Image siblings are
// passed through so the fullscreen viewer's gallery cycles this entity's
// photos.
//
// Only offer upload when the caller can open its entity-bound dialog.
// The detail page also hosts the page-level drag-drop catcher.
export interface EntityFilesPanelProps {
  linkedEntityType: "commodity" | "location" | "area"
  linkedEntityId: string
  // Shown in the "Attach an existing file" dialog title.
  entityName?: string
  pageSize?: number
  onAttachClick?: () => void
  // May the caller change and delete files (features/group/roles.ts)? The
  // file detail sheet offers Edit and Delete only when true.
  canEdit: boolean
  // Cover-photo wiring (issue #1451 option B). `coverState` flags which
  // file is the resolved cover today (explicit override or first-photo
  // auto-pick); `onSetCover` is the mutation entry-point — it must
  // return synchronously, callers wrap their mutation with optimistic
  // cache updates. Both must be supplied to render the star button on
  // each photo.
  coverState?: FileCardCoverState
  onSetCover?: (fileId: string | null) => void
  coverBusy?: boolean
}

const DEFAULT_PAGE_SIZE = 24

export function EntityFilesPanel({
  linkedEntityType,
  linkedEntityId,
  entityName,
  pageSize = DEFAULT_PAGE_SIZE,
  onAttachClick,
  canEdit,
  coverState,
  onSetCover,
  coverBusy,
}: EntityFilesPanelProps) {
  const { t } = useTranslation()
  const navigate = useNavigate()
  const location = useLocation()
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug ?? ""
  // Grid/list toggle, shared with the commodity Files tab via the same
  // localStorage key (entity-detail surfaces default to grid).
  const [viewMode, setViewMode] = useFilesViewMode("files:entityViewMode", "grid")
  // The file whose detail sheet is open, kept locally so opening it never
  // leaves the entity-detail page (#1963 follow-up).
  const [selectedId, setSelectedId] = useState<string | null>(null)
  const [attachExistingOpen, setAttachExistingOpen] = useState(false)

  // The header shows the true total, so every file it counts has to be
  // reachable — the panel renders one page and the pager walks the rest
  // (#2467).
  const [requestedPage, setPage] = useState(1)

  const filesQuery = useFiles(
    {
      linkedEntityType,
      linkedEntityId,
      page: requestedPage,
      perPage: pageSize,
    },
    { enabled: !!linkedEntityId && !!slug }
  )

  const files = filesQuery.data?.files ?? []
  const total = filesQuery.data?.total ?? 0
  const upload = canEdit ? onAttachClick : undefined
  const existing = () => setAttachExistingOpen(true)
  const uploadLabel = t("files:entityPanel.attach")
  const existingLabel = t("files:entityPanel.attachExisting")
  const { page, totalPages } = pageWithin(requestedPage, setPage, filesQuery.data?.total, pageSize)

  // This entity's photos, in grid order, for the fullscreen viewer's gallery.
  const imageSiblings = galleryImages(files)

  return (
    <Card data-testid="entity-files-panel">
      <CardHeader className="flex flex-row flex-wrap items-center justify-between gap-3">
        <div className="min-w-0">
          <CardTitle className="text-base">{t("files:entityPanel.title")}</CardTitle>
          {total > 0 ? (
            <CardDescription>
              {t("files:entityPanel.description", { count: total })}
            </CardDescription>
          ) : null}
        </div>
        {files.length > 0 && !filesQuery.isError ? (
          <FileViewToggle
            value={viewMode}
            onChange={setViewMode}
            testIdPrefix="entity-files-panel-view"
          />
        ) : null}
        {files.length > 0 && upload && !filesQuery.isError ? (
          <div className="flex min-w-0 flex-wrap gap-2 max-sm:[&_button]:h-auto max-sm:[&_button]:min-h-9 max-sm:[&_button]:max-w-full max-sm:[&_button]:whitespace-normal">
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={upload}
              data-testid="entity-files-panel-attach"
            >
              <Upload aria-hidden="true" />
              {uploadLabel}
            </Button>
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={existing}
              data-testid="entity-files-panel-attach-existing"
            >
              <Link2 aria-hidden="true" />
              {existingLabel}
            </Button>
          </div>
        ) : null}
      </CardHeader>
      <CardContent>
        {filesQuery.isError ? (
          <Alert variant="destructive" data-testid="entity-files-panel-error">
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
            className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3"
            data-testid="entity-files-panel-loading"
          >
            {Array.from({ length: 3 }).map((_, i) => (
              <Skeleton key={i} className="aspect-[4/3] w-full" />
            ))}
          </div>
        ) : files.length === 0 ? (
          <div className="space-y-3" data-testid="entity-files-panel-empty">
            <p className="text-sm text-muted-foreground">
              {linkedEntityType === "location"
                ? t("files:entityPanel.emptyLocation")
                : linkedEntityType === "area"
                  ? t("files:entityPanel.emptyArea")
                  : t("commodities:detail.filesTab.emptyAll")}
            </p>
            {upload ? (
              <DropdownMenu>
                <DropdownMenuTrigger asChild>
                  <Button type="button" data-testid="entity-files-panel-add">
                    <Plus aria-hidden="true" />
                    {t("files:entityPanel.add")}
                  </Button>
                </DropdownMenuTrigger>
                <DropdownMenuContent align="start" className="w-72 max-w-[90vw]">
                  {entityName ? (
                    <DropdownMenuLabel className="wrap-anywhere">{entityName}</DropdownMenuLabel>
                  ) : null}
                  <DropdownMenuItem
                    onSelect={upload}
                    data-testid="entity-files-panel-attach"
                    className="min-h-10"
                  >
                    <Upload aria-hidden="true" />
                    {uploadLabel}
                  </DropdownMenuItem>
                  <DropdownMenuItem
                    onSelect={existing}
                    data-testid="entity-files-panel-attach-existing"
                    className="items-start"
                  >
                    <Link2 aria-hidden="true" className="mt-0.5" />
                    <span>
                      {existingLabel}
                      <span className="block text-xs text-muted-foreground in-data-[highlighted]:text-current">
                        {t("files:attachExisting.description")}
                      </span>
                    </span>
                  </DropdownMenuItem>
                </DropdownMenuContent>
              </DropdownMenu>
            ) : null}
          </div>
        ) : (
          <FileCollection
            items={files}
            viewMode={viewMode}
            onOpen={(id) => setSelectedId(id)}
            coverState={coverState}
            onSetCover={onSetCover}
            coverBusy={coverBusy}
            idPrefix="entity-files-panel"
            gridClassName="grid gap-4 sm:grid-cols-2 lg:grid-cols-3"
          />
        )}
        {totalPages > 1 ? (
          <div className="pt-4">
            <Pagination
              page={page}
              totalPages={totalPages}
              onChange={setPage}
              testId="entity-files-panel-pagination"
            />
          </div>
        ) : null}
      </CardContent>
      <FileDetailSheet
        fileId={selectedId}
        open={!!selectedId}
        onOpenChange={(next) => {
          if (!next) setSelectedId(null)
        }}
        // The review page returns here when the user is done.
        onEdit={(id) => navigate(fileReviewHref(slug, id, listContextFromLocation(location)))}
        canEdit={canEdit}
        imageSiblings={imageSiblings}
        onSelectSibling={(id) => setSelectedId(id)}
      />
      {upload ? (
        <AttachExistingFileDialog
          open={attachExistingOpen}
          onOpenChange={setAttachExistingOpen}
          onUpload={upload}
          entity={{ type: linkedEntityType, id: linkedEntityId, name: entityName }}
        />
      ) : null}
    </Card>
  )
}
