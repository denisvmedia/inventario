import { useState } from "react"
import { useTranslation } from "react-i18next"
import { Link } from "react-router-dom"
import { Box, FilePen, MapPin, Package, ScanText, X } from "lucide-react"

import { Button } from "@/components/ui/button"
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog"
import { useCommodity } from "@/features/commodities/hooks"
import {
  ordinaryLinks,
  type FileEntity,
  type FileLink,
  type AttachFileRequest,
} from "@/features/files/api"
import { useAttachFile, useDetachFile } from "@/features/files/hooks"
import { useLinkName, useLinkTypeLabel } from "@/features/files/labels"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useAppToast } from "@/hooks/useAppToast"

// entityPath is the detail page of a linked entity inside the group.
function entityPath(slug: string, link: FileLink): string | null {
  const id = link.entity_id
  if (!slug || !id) return null
  const base = `/g/${encodeURIComponent(slug)}`
  switch (link.entity_type) {
    case "commodity":
      return `${base}/commodities/${encodeURIComponent(id)}`
    case "location":
      return `${base}/locations/${encodeURIComponent(id)}`
    case "area":
      return `${base}/areas/${encodeURIComponent(id)}`
    case "draft":
      return `${base}/commodities/new?draft=${encodeURIComponent(id)}`
    default:
      return null
  }
}

function LinkIcon({ entityType }: { entityType?: string }) {
  const className = "size-3.5 shrink-0 text-muted-foreground"
  switch (entityType) {
    case "location":
      return <MapPin className={className} aria-hidden="true" />
    case "area":
      return <Box className={className} aria-hidden="true" />
    case "draft":
      return <FilePen className={className} aria-hidden="true" />
    case "intake":
      return <ScanText className={className} aria-hidden="true" />
    default:
      return <Package className={className} aria-hidden="true" />
  }
}

export interface FileLinksListProps {
  file: FileEntity & { id: string }
  fileLabel: string
  // May the caller remove attachments (features/group/roles.ts)? Without
  // it the list only names and links what the file is attached to.
  canEdit: boolean
}

// FileLinksList is the "Linked to" list of the file detail sheet: every item,
// location, area and open draft the file is attached to, each with a link to
// its page (a draft's opens it in the Add item dialog) and, for a role that
// may change files, a "Remove attachment" action. Removing an attachment
// never deletes the file; after the last one it stays as a standalone file
// on the Files page.
export function FileLinksList({ file, fileLabel, canEdit }: FileLinksListProps) {
  const { t } = useTranslation()
  const toast = useAppToast()
  const { currentGroup } = useCurrentGroup()
  const typeLabel = useLinkTypeLabel()
  const linkName = useLinkName()
  const detach = useDetachFile()
  const attach = useAttachFile()
  const links = ordinaryLinks(file)
  const slug = currentGroup?.slug ?? ""
  const [selectedId, setSelectedId] = useState<string>()
  const [removed, setRemoved] = useState<RemovedLink[]>([])
  const selected = canEdit && selectedId ? links.find((link) => link.id === selectedId) : undefined
  const photoItem =
    selected?.entity_type === "commodity" && selected.meta === "images"
      ? selected.entity_id
      : undefined
  const detail = useCommodity(photoItem)
  const item = detail.data?.commodity
  const cover = !!photoItem && (item?.cover_file_id === file.id || item?.cover?.fileId === file.id)
  const busy = detach.isPending || attach.isPending

  async function remove() {
    if (busy || !selected?.id) return
    const request = attachment(selected)
    if (!request) return
    const name = linkName(selected)
    setSelectedId(undefined)
    try {
      const updated = await detach.mutateAsync({ fileId: file.id, linkId: selected.id })
      setRemoved((previous) => [...previous, { request, name, cover }])
      toast.success(
        ordinaryLinks(updated).length === 0
          ? t("files:links.removedLast", { name })
          : t("files:links.removed", { name })
      )
    } catch (err) {
      toast.error(err instanceof Error ? err.message : String(err))
    }
  }

  async function restore(entry: RemovedLink) {
    if (busy || !canEdit) return
    try {
      // Attach is idempotent and preserves the original bucket. Never
      // overwrite a cover someone may have chosen since detaching.
      await attach.mutateAsync({ fileId: file.id, ...entry.request })
      setRemoved((previous) => previous.filter((row) => row !== entry))
      toast.success(t("files:links.restored", { name: entry.name }))
    } catch (err) {
      toast.error(err instanceof Error ? err.message : String(err))
    }
  }

  return (
    <>
      {links.length === 0 ? (
        <p className="text-muted-foreground" data-testid="file-links-standalone">
          {t("files:links.standalone")}
        </p>
      ) : (
        <ul className="flex flex-col gap-1" data-testid="file-links">
          {links.map((link) => {
            const name = linkName(link)
            const path = entityPath(slug, link)
            return (
              <li
                key={link.id}
                className="flex min-w-0 items-center gap-1.5"
                data-testid={`file-link-${link.entity_type}-${link.entity_id}`}
              >
                <LinkIcon entityType={link.entity_type} />
                {link.entity_type !== "draft" && link.entity_type !== "intake" && (
                  // A draft's name already says what it is, and a batch of
                  // dropped files is named by its kind alone.
                  <span className="sr-only">{typeLabel(link.entity_type)}:</span>
                )}
                {path ? (
                  <Link to={path} className="min-w-0 truncate underline-offset-4 hover:underline">
                    {name}
                  </Link>
                ) : (
                  <span className="min-w-0 truncate">{name}</span>
                )}
                {/* A batch of dropped files (#2810) holds its files until the
                batch is removed; the link is not removed on its own. */}
                {!canEdit || !link.id || !attachment(link) ? null : (
                  <Button
                    type="button"
                    variant="ghost"
                    size="icon"
                    className="ml-auto size-6 shrink-0"
                    onClick={() => setSelectedId(link.id)}
                    disabled={busy}
                    aria-label={t("files:links.remove", {
                      name,
                      defaultValue: "Remove attachment to {{name}}",
                    })}
                    title={t("files:links.removeShort", { defaultValue: "Remove attachment" })}
                    data-testid={`file-link-remove-${link.entity_type}-${link.entity_id}`}
                  >
                    <X className="size-3.5" aria-hidden="true" />
                  </Button>
                )}
              </li>
            )
          })}
        </ul>
      )}
      {canEdit &&
        removed.map((entry) => (
          <div
            key={entry.request.entityType + entry.request.entityId}
            className="mt-2 space-y-2 rounded-md border p-2 text-sm wrap-anywhere"
            role="status"
          >
            <p>{t("files:links.removed", { name: entry.name })}</p>
            <Button
              type="button"
              size="sm"
              variant="outline"
              disabled={busy}
              aria-label={t("files:links.restoreTo", { name: entry.name })}
              onClick={() => void restore(entry)}
            >
              {t("files:links.restore")}
            </Button>
            {entry.cover && (
              <p className="text-muted-foreground">{t("files:links.restoreCover")}</p>
            )}
          </div>
        ))}
      <Dialog
        open={!!selected}
        onOpenChange={(open) => {
          if (!open) setSelectedId(undefined)
        }}
      >
        {selected && (
          <DialogContent className="wrap-anywhere" data-testid="detach-dialog">
            <DialogHeader>
              <DialogTitle>
                {t("files:links.detachTitle", { file: fileLabel, name: linkName(selected) })}
              </DialogTitle>
              <DialogDescription>{t("files:links.detachDescription")}</DialogDescription>
            </DialogHeader>
            {photoItem && detail.isError ? (
              <p role="alert">{t("files:links.coverError")}</p>
            ) : (
              cover && (
                <p>
                  {t("files:links.coverWarning")} {t("files:links.restoreCover")}
                </p>
              )
            )}
            <DialogFooter>
              <Button type="button" variant="outline" onClick={() => setSelectedId(undefined)}>
                {t("common:actions.cancel")}
              </Button>
              <Button
                type="button"
                disabled={busy || (!!photoItem && (detail.isFetching || !item || detail.isError))}
                data-testid="detach-confirm"
                onClick={() => void remove()}
              >
                {t("files:links.detach")}
              </Button>
            </DialogFooter>
          </DialogContent>
        )}
      </Dialog>
    </>
  )
}

interface RemovedLink {
  request: AttachFileRequest
  name: string
  cover: boolean
}

function attachment(link: FileLink): AttachFileRequest | undefined {
  const { entity_type: entityType, entity_id: entityId, meta } = link
  if (!entityId) return
  switch (entityType) {
    case "commodity":
    case "area":
    case "location":
    case "draft":
      return { entityType, entityId, meta }
  }
}

// useDeleteFileDescription is the body of the "Delete file" confirmation. A
// file attached to several entities goes to Trash and leaves all of them, so
// the confirmation names them and points at "Remove attachment" for the case
// where the user wants to take it off one entity only.
export function useDeleteFileDescription(): (file: FileEntity, title: string) => string {
  const { t } = useTranslation()
  const linkName = useLinkName()
  return (file, title) => {
    const links = ordinaryLinks(file)
    if (links.length === 0) {
      return t("files:detail.deleteConfirm.description", { title })
    }
    const names = links.map(linkName).join(", ")
    return t("files:detail.deleteConfirm.descriptionLinked", {
      title,
      names,
      count: links.length,
      defaultValue:
        "{{title}} moves to the trash and leaves {{names}}. Restoring it puts it back. To take it off one of them only, remove that attachment instead.",
    })
  }
}
