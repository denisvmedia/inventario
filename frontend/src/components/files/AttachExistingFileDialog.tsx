import { useEffect, useRef, useState } from "react"
import { useTranslation } from "react-i18next"
import { Search, Upload } from "lucide-react"

import { Pagination, pageWithin } from "@/components/common/Pagination"
import { FileViewToggle } from "@/components/files/FileViewToggle"
import { PickerFile } from "@/components/files/PickerFile"
import { PickerPreview } from "@/components/files/PickerPreview"
import { Button } from "@/components/ui/button"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog"
import { Input } from "@/components/ui/input"
import { Skeleton } from "@/components/ui/skeleton"
import { getFile, type ListedFile, type FileLinkEntityType } from "@/features/files/api"
import { useAttachFile, useFiles } from "@/features/files/hooks"
import type { FilesViewMode } from "@/features/files/useFilesViewMode"
import { useAppToast } from "@/hooks/useAppToast"
import { useDebouncedValue } from "@/hooks/useDebouncedValue"
import { useOnline } from "@/hooks/useOnline"

const PAGE_SIZE = 20

export interface AttachExistingFileDialogProps {
  open: boolean
  onOpenChange: (open: boolean) => void
  onUpload?: () => void
  entity: { type: FileLinkEntityType; id: string; name?: string }
}

// AttachExistingFileDialog lets the user attach a file the group already holds
// to an item, a location or an area: one receipt for three items, one manual
// for every unit of a model. Attaching adds a link only; nothing is uploaded
// and no storage is used.
export function AttachExistingFileDialog({
  open,
  onOpenChange,
  entity,
  onUpload,
}: AttachExistingFileDialogProps) {
  const { t } = useTranslation()
  const toast = useAppToast()
  const [search, setSearch] = useState("")
  const [requestedPage, setPage] = useState(1)
  const results = useRef<HTMLDivElement>(null)
  const debounced = useDebouncedValue(search)
  const [view, setView] = useState<FilesViewMode>("grid")
  const [selectedId, setSelectedId] = useState<string>()
  // The file shown in the preview: the row it opened from, updated by an
  // attach and by Try again.
  const [previewed, setPreviewed] = useState<ListedFile>()
  // Each preview that opens or closes starts a new session. A retry applies
  // its answer only to the session that asked, so a late answer neither
  // reopens a closed preview nor replaces the file of a newer one.
  const previewSession = useRef(0)
  const opener = useRef<HTMLButtonElement>(null)
  const input = useRef<HTMLInputElement>(null)
  const attach = useAttachFile()
  const online = useOnline()
  const [pendingId, setPendingId] = useState<string | null>(null)

  useEffect(() => {
    // Start from an empty search every time the dialog opens.
    if (!open) {
      // eslint-disable-next-line react-hooks/set-state-in-effect
      setSearch("")
      setPage(1)
      setSelectedId(undefined)
      previewSession.current += 1
      setPreviewed(undefined)
    }
  }, [open])

  const typing = search !== debounced
  const query = useFiles(
    { picker: true, search: debounced, page: requestedPage, perPage: PAGE_SIZE },
    { enabled: open && !typing }
  )
  const loading = typing || query.isPending
  const { page, totalPages } = pageWithin(requestedPage, setPage, query.data?.total, PAGE_SIZE)
  const rows = query.data?.files ?? []
  const total = query.data?.total ?? 0
  const start = (page - 1) * PAGE_SIZE

  const selected = rows.find((row) => row.file.id === selectedId)
  // Offline, an attach would wait without a word, so Attach is disabled.
  const busy = pendingId !== null || query.isFetching || query.isPaused || !online
  // The preview reads the file's links from the current page, so it agrees
  // with the cards after an attach. Attaching can move the file to another
  // page, so the preview keeps its own copy, updated from the attach response
  // and by Try again. That copy also stands in while the page failed to load
  // again, as its rows can be out of date then. The preview keeps the signed
  // URL it opened with: every list request signs new URLs, and a new URL
  // would reload the image or PDF.
  const row = query.isError ? undefined : rows.find((item) => item.file.id === previewed?.file.id)
  const previewItem = previewed && {
    file: row?.file ?? previewed.file,
    signedUrl: previewed.signedUrl,
  }
  const noFiles = query.isSuccess && !typing && !search && total === 0
  const destination = entity.name
    ? t("files:attachExisting.titleWithName", { name: entity.name })
    : t("files:attachExisting.title")

  function showPreview(item: ListedFile | undefined) {
    previewSession.current += 1
    setPreviewed(item)
  }

  // The file can be on another page by now, so ask for it by ID: that also
  // signs a new URL for it. The page is read again as well, so a row still on
  // it, whose links the preview shows, agrees with the file.
  async function retryPreview(id: string) {
    const session = previewSession.current
    try {
      const [fresh] = await Promise.all([getFile(id), query.refetch()])
      if (previewSession.current === session) setPreviewed(fresh)
    } catch {
      // The preview tries its URL again and shows the error with Try again.
    }
  }

  function changeSearch(value: string) {
    setSearch(value)
    setPage(1)
    setSelectedId(undefined)
    if (results.current) results.current.scrollTop = 0
  }

  function changePage(next: number) {
    setSelectedId(undefined)
    setPage(next)
    // Return keyboard and scroll position to the first result on the new page.
    results.current?.focus()
    if (results.current) results.current.scrollTop = 0
  }

  async function onAttach(file: ListedFile["file"]) {
    setPendingId(file.id)
    try {
      const updated = await attach.mutateAsync({
        fileId: file.id,
        entityType: entity.type,
        entityId: entity.id,
      })
      setPreviewed((item) =>
        item?.file.id === file.id ? { ...item, file: { ...item.file, ...updated } } : item
      )
      const title = file.title || file.path || file.id
      toast.success(
        entity.name
          ? t("files:attachExisting.attachedTo", {
              title,
              name: entity.name,
              defaultValue: "Attached {{title}} to {{name}}",
            })
          : t("files:attachExisting.attached", { title, defaultValue: "Attached {{title}}" })
      )
    } catch (err) {
      toast.error(err instanceof Error ? err.message : String(err))
    } finally {
      setPendingId(null)
    }
  }

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent
        variant="fullscreen-mobile"
        className="sm:flex sm:max-h-[90dvh] sm:max-w-3xl sm:flex-col"
        data-testid="attach-existing-dialog"
      >
        <DialogHeader>
          <DialogTitle className="pr-6 wrap-anywhere">{destination}</DialogTitle>
          {!noFiles ? (
            <DialogDescription>{t("files:attachExisting.description")}</DialogDescription>
          ) : (
            <DialogDescription data-testid="attach-existing-empty">
              {t("files:attachExisting.first")}
            </DialogDescription>
          )}
        </DialogHeader>

        {noFiles ? (
          onUpload ? (
            <Button
              type="button"
              className="self-center"
              onClick={() => {
                onOpenChange(false)
                onUpload()
              }}
              data-testid="attach-existing-upload"
            >
              <Upload aria-hidden="true" />
              {t("files:entityPanel.attach")}
            </Button>
          ) : null
        ) : (
          <>
            <div className="flex items-center gap-2">
              <div className="relative min-w-0 flex-1">
                <Search
                  className="pointer-events-none absolute top-1/2 left-2.5 size-4 -translate-y-1/2 text-muted-foreground"
                  aria-hidden="true"
                />
                <Input
                  type="search"
                  value={search}
                  ref={input}
                  onChange={(e) => changeSearch(e.target.value)}
                  placeholder={t("files:attachExisting.searchPlaceholder", {
                    defaultValue: "Search files…",
                  })}
                  aria-label={t("files:attachExisting.searchPlaceholder", {
                    defaultValue: "Search files…",
                  })}
                  className="pl-8"
                  data-testid="attach-existing-search"
                />
              </div>

              {rows.length && !query.isError ? (
                <FileViewToggle
                  value={view}
                  testIdPrefix="attach-existing-view"
                  onChange={(mode) => {
                    setView(mode)
                    if (selected)
                      requestAnimationFrame(() =>
                        opener.current?.scrollIntoView?.({ block: "nearest" })
                      )
                  }}
                />
              ) : null}
            </div>

            <p role="status" className="text-xs text-muted-foreground">
              {loading ? (
                t("common:loading")
              ) : query.isError ? (
                t("files:attachExisting.failed")
              ) : total > 0 ? (
                t("files:attachExisting.range", {
                  start: start + 1,
                  end: start + rows.length,
                  total,
                })
              ) : (
                <span data-testid="attach-existing-empty">{t("files:attachExisting.empty")}</span>
              )}
              {!loading && !query.isError && total > 0 && page === totalPages
                ? " " + t("files:attachExisting.end")
                : null}
            </p>
            {!loading && query.isSuccess && !total && search ? (
              <Button
                type="button"
                className="self-start"
                variant="outline"
                onClick={() => {
                  changeSearch("")
                  input.current?.focus()
                }}
              >
                {t("files:attachExisting.clearSearch")}
              </Button>
            ) : null}
            <div
              data-testid="attach-existing-results"
              ref={results}
              hidden={!loading && !query.isError && !rows.length}
              tabIndex={-1}
              className="max-h-[55dvh] min-h-24 overflow-y-auto rounded-md border focus-visible:ring-2 focus-visible:ring-ring max-sm:max-h-none"
            >
              {loading ? (
                <div className="flex flex-col gap-2 p-3">
                  <Skeleton className="h-8 w-full" />
                  <Skeleton className="h-8 w-full" />
                  <Skeleton className="h-8 w-full" />
                </div>
              ) : query.isError ? (
                <div className="flex justify-center p-6">
                  <Button
                    variant="outline"
                    onClick={() => void query.refetch()}
                    disabled={query.isFetching}
                  >
                    {t("common:serverError.retry")}
                  </Button>
                </div>
              ) : (
                <ul
                  className={
                    view === "grid" ? "grid grid-cols-2 gap-2 p-2 sm:grid-cols-3" : "divide-y"
                  }
                >
                  {rows.map((item) => (
                    <PickerFile
                      key={item.file.id}
                      item={item}
                      entity={entity}
                      grid={view === "grid"}
                      selected={selectedId === item.file.id}
                      onPreview={(button) => {
                        opener.current = button
                        setSelectedId(item.file.id)
                        showPreview(item)
                      }}
                      disabled={busy}
                      onAttach={() => void onAttach(item.file)}
                    />
                  ))}
                </ul>
              )}
            </div>
            {!loading && !query.isError && totalPages > 1 ? (
              <div className="*:flex-wrap">
                <Pagination
                  page={page}
                  totalPages={totalPages}
                  onChange={changePage}
                  testId="attach-existing-pagination"
                />
              </div>
            ) : null}
          </>
        )}
        <DialogFooter>
          <Button
            variant="outline"
            onClick={() => onOpenChange(false)}
            data-testid="attach-existing-done"
          >
            {t("files:attachExisting.done", { defaultValue: "Done" })}
          </Button>
        </DialogFooter>
        {previewItem ? (
          <PickerPreview
            item={previewItem}
            entity={entity}
            destination={destination}
            onClose={() => showPreview(undefined)}
            // The file can leave the page after an attach: the list takes the
            // focus then.
            restoreFocus={() =>
              (opener.current?.isConnected ? opener.current : results.current)?.focus({
                preventScroll: true,
              })
            }
            retry={() => retryPreview(previewItem.file.id)}
            disabled={busy}
            onAttach={() => void onAttach(previewItem.file)}
          />
        ) : null}
      </DialogContent>
    </Dialog>
  )
}
