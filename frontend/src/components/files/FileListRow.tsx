import { useTranslation } from "react-i18next"
import { File as FileIcon, FileImage, FileText } from "lucide-react"

import { Checkbox } from "@/components/ui/checkbox"
import { ordinaryLinks, type FileEntity } from "@/features/files/api"
import { FILE_CATEGORY_TILES, FILE_TAG_PILLS, getFileVisualMeta } from "@/features/files/constants"
import { useCategoryLabel, useLinkSummary, useTagPillLabel } from "@/features/files/labels"
import { formatBytes, formatDate } from "@/lib/intl"
import { cn } from "@/lib/utils"

import { FileOpener } from "./FileOpener"

// One row in the Files list-view (the table-style alternate to the
// FileCard grid). Mirrors design-mocks/src/views/FileBrowserView.tsx
// rows ~700–765: 5-column desktop layout (icon / Name+meta / Category
// badge / Uploaded / Size) and a mobile card-style collapse.
//
// Activating the row (click or Enter/Space) opens the detail sheet via
// `onOpen`. The checkbox sits behind a `data-row-checkbox` boundary so
// its clicks don't bubble into the row activation handler.
export interface FileListRowProps {
  file: FileEntity & { id: string }
  // Selection is optional: when `onToggleSelect` is omitted the row
  // renders without a checkbox (read-only), mirroring FileCard — so the
  // same row works on the bulk-select Files page and on the
  // checkbox-free entity-detail surfaces (#1966).
  selected?: boolean
  onToggleSelect?: (id: string) => void
  onOpen?: (id: string) => void
  // The file's own address, where the page opens files at one; the row
  // then opens it as a link (see FileOpener).
  openHref?: string
  // Resolves a stored tag slug to the tag's label (see FileCard).
  tagLabel?: (slug: string) => string
}

export function FileListRow({
  file,
  selected = false,
  onToggleSelect,
  onOpen,
  openHref,
  tagLabel,
}: FileListRowProps) {
  const { t } = useTranslation()
  const labelOf = useCategoryLabel()
  const tagLabelOf = useTagPillLabel()
  const linkSummary = useLinkSummary()
  const linkedLabel = linkSummary(ordinaryLinks(file))
  const title = file.title?.trim() || file.path?.trim() || file.id
  const tile = FILE_CATEGORY_TILES.find((c) => c.key === file.category)
  const chipBg = tile?.activeBg ?? "bg-muted"
  const chipText = cn(tile?.activeColor ?? "text-muted-foreground", follows(chipBg))
  const categoryIconClass = cn("size-3 shrink-0", chipText)
  const categoryLabel = labelOf((tile?.key ?? "other") as Parameters<typeof labelOf>[0])
  const tags = file.tags ?? []
  // The curated tag pills carry colour metadata; for any tag the user
  // tagged with (lowercase match) we fall back to the tag's label and the
  // standard text colour so unknown tags still surface on the row.
  const matchedTags = tags.map((tag) => {
    const pill = FILE_TAG_PILLS.find((p) => p.id === tag.toLowerCase())
    return {
      id: tag,
      label: pill ? tagLabelOf(pill.id) : (tagLabel?.(tag) ?? tag),
      colorClass: pill?.colorClass ?? "text-muted-foreground",
    }
  })
  const dateStr = file.created_at ? formatDate(file.created_at) : ""
  const sizeStr = file.size_bytes ? formatBytes(file.size_bytes) : ""
  // Per-MIME / per-category palette via shared helper so the leading
  // icon picks up the same accent as the FileCard fallback and the
  // mock's mimeIconAndColor (lines 152-157).
  const visual = getFileVisualMeta(file)
  const LeadingIcon = visual.icon
  // When no selection handler is wired, drop the checkbox column (and
  // its leading grid track) so the row collapses cleanly to 5 columns.
  const showCheckbox = !!onToggleSelect

  return (
    <li>
      {/* Desktop row (sm+). The Checkbox lives in column 1 OUTSIDE the
          activation button so axe doesn't see nested interactive
          elements; the button covers columns 2–6 which is everything
          else (icon / Name+meta / Category badge / Uploaded / Size).
          Both row buttons take their name from the text they show, so a
          voice-control user can say what they see (WCAG 2.5.3). */}
      <div
        className={cn(
          "hidden items-center gap-4 px-4 transition-colors sm:grid",
          showCheckbox
            ? "grid-cols-[auto_auto_1fr_auto_auto_auto]"
            : "grid-cols-[auto_1fr_auto_auto_auto]",
          "data-[selected=true]:bg-accent data-[selected=true]:text-accent-foreground",
          ROW_FOCUS_RING,
          !selected && "hover:bg-muted/40"
        )}
        data-selected={selected}
        data-testid={`file-row-${file.id}`}
        data-category={file.category}
        data-mime-group={visual.group}
      >
        {showCheckbox ? (
          <Checkbox
            checked={selected}
            onCheckedChange={() => onToggleSelect?.(file.id)}
            aria-label={t("files:list.selectFile", { title, defaultValue: `Select ${title}` })}
            data-testid={`file-row-checkbox-${file.id}`}
            className={cn(selected && SELECTED_CHECKBOX)}
          />
        ) : null}
        <FileOpener
          href={openHref}
          onOpen={() => onOpen?.(file.id)}
          className="col-span-5 grid grid-cols-subgrid items-center gap-4 py-3 text-left focus-visible:outline-none"
        >
          <LeadingIcon
            className={cn(
              "size-4 shrink-0",
              visual.colorClass,
              "in-data-[selected=true]:text-current"
            )}
            aria-hidden="true"
          />
          <div className="min-w-0">
            <p className="truncate text-sm font-medium" title={title}>
              {title}
            </p>
            {(linkedLabel || matchedTags.length > 0) && (
              <div className="mt-0.5 flex flex-wrap items-center gap-x-2 gap-y-0.5">
                {linkedLabel ? (
                  <span className="truncate text-xs text-muted-foreground in-data-[selected=true]:text-current">
                    {linkedLabel}
                  </span>
                ) : null}
                {matchedTags.slice(0, 4).map((tag) => (
                  <span
                    key={tag.id}
                    className={cn(
                      "text-[10px] font-medium",
                      tag.colorClass,
                      "in-data-[selected=true]:text-current"
                    )}
                    data-testid={`file-row-tag-${file.id}-${tag.id.toLowerCase()}`}
                  >
                    #{tag.label}
                  </span>
                ))}
              </div>
            )}
          </div>
          <div
            className={cn(
              "flex w-24 items-center justify-center gap-1 rounded-full px-2 py-0.5",
              chipBg
            )}
          >
            {renderCategoryIcon(file.category, categoryIconClass)}
            <span className={cn("text-[10px] font-medium", chipText)}>{categoryLabel}</span>
          </div>
          <span className="w-28 text-right text-xs text-muted-foreground tabular-nums in-data-[selected=true]:text-current">
            {dateStr}
          </span>
          <span className="w-16 text-right text-xs text-muted-foreground tabular-nums in-data-[selected=true]:text-current">
            {sizeStr}
          </span>
        </FileOpener>
      </div>

      {/* Mobile row — card-style collapse. Same Checkbox-outside-button
          structure as the desktop row, just stacked. */}
      <div
        className={cn(
          "flex items-start gap-3 px-4 py-3 transition-colors sm:hidden",
          "data-[selected=true]:bg-accent data-[selected=true]:text-accent-foreground",
          !selected && "active:bg-muted/40"
        )}
        data-selected={selected}
      >
        {showCheckbox ? (
          <Checkbox
            checked={selected}
            onCheckedChange={() => onToggleSelect?.(file.id)}
            aria-label={t("files:list.selectFile", { title, defaultValue: `Select ${title}` })}
            className={cn("mt-0.5", selected && SELECTED_CHECKBOX)}
          />
        ) : null}
        <FileOpener
          href={openHref}
          onOpen={() => onOpen?.(file.id)}
          className={cn(
            "flex flex-1 items-start gap-3 text-left",
            "ring-ring focus-visible:outline-none focus-visible:ring-2 in-data-[selected=true]:ring-accent-foreground"
          )}
        >
          <div
            className={cn(
              "mt-0.5 flex size-9 shrink-0 items-center justify-center rounded-lg",
              visual.bgClass
            )}
          >
            <LeadingIcon
              className={cn("size-4", visual.colorClass, follows(visual.bgClass))}
              aria-hidden="true"
            />
          </div>
          <div className="min-w-0 flex-1">
            <p className="truncate text-sm font-medium leading-tight" title={title}>
              {title}
            </p>
            <div className="mt-1.5 flex flex-wrap items-center gap-x-2 gap-y-0.5">
              <span className={cn("flex items-center gap-1 rounded-full px-2 py-0.5", chipBg)}>
                {renderCategoryIcon(file.category, cn("size-2.5 shrink-0", chipText))}
                <span className={cn("text-[10px] font-medium", chipText)}>{categoryLabel}</span>
              </span>
              {matchedTags.slice(0, 3).map((tag) => (
                <span
                  key={tag.id}
                  className={cn(
                    "text-[10px] font-medium",
                    tag.colorClass,
                    "in-data-[selected=true]:text-current"
                  )}
                >
                  #{tag.label}
                </span>
              ))}
            </div>
          </div>
          <div className="mt-0.5 flex shrink-0 flex-col items-end gap-0.5">
            <span className="text-xs text-muted-foreground tabular-nums in-data-[selected=true]:text-current">
              {sizeStr}
            </span>
            <span className="text-[10px] whitespace-nowrap text-muted-foreground tabular-nums in-data-[selected=true]:text-current">
              {dateStr}
            </span>
          </div>
        </FileOpener>
      </div>
    </li>
  )
}

// A selected row sits on the accent, and its content takes the row's
// accent-foreground: muted text on the dark mode accent is 1.28:1 and the
// category and tag colors fall to 1.0:1 to 1.4:1 (#3347). A tint such as
// bg-chart-3/10 lets the accent through, so content on it follows the row
// too; an opaque bg-muted tile hides the accent and its content keeps its
// own color.
function follows(bg: string): string {
  return bg.includes("/") ? "in-data-[selected=true]:text-current" : ""
}

// The focus ring of a selected row takes the row's accent-foreground too:
// the ring color on the accent is 1.01:1 in dark mode and 2.04:1 in light
// mode, accent-foreground 8.02:1 and 10.87:1 (#3352). The desktop button is
// as tall as its row, so its own ring would fall on the rows above and
// below, and no color reaches 3:1 on both the dark accent and the dark
// card. The row draws the ring inset instead, on its own background, while
// its button (not the checkbox, which has a ring of its own) has the focus.
// The mobile button sits inside the row's padding and keeps its own ring.
const ROW_FOCUS_RING =
  "ring-ring ring-inset has-[>button:not([role=checkbox]):focus-visible]:ring-2 data-[selected=true]:ring-accent-foreground"

// The checkbox of a selected row: its ring/50 on the accent is 1.00:1 in
// dark mode and 1.40:1 in light mode, and its dark mode primary fill 1.75:1
// (#3352). The ring takes accent-foreground, with an accent gap that keeps
// it apart from the dark fill, and in dark mode the checked box takes
// accent-foreground (8.02:1) with a primary check (14.03:1). Light mode
// keeps the primary fill (9.73:1).
const SELECTED_CHECKBOX =
  "focus-visible:border-accent-foreground focus-visible:ring-accent-foreground focus-visible:ring-offset-2 focus-visible:ring-offset-accent dark:data-[state=checked]:border-accent-foreground dark:data-[state=checked]:bg-accent-foreground dark:data-[state=checked]:text-primary"

function renderCategoryIcon(
  category: FileEntity["category"],
  className = "size-3 shrink-0 text-muted-foreground"
) {
  switch (category) {
    case "images":
      return <FileImage className={className} aria-hidden="true" />
    case "documents":
      return <FileText className={className} aria-hidden="true" />
    default:
      return <FileIcon className={className} aria-hidden="true" />
  }
}
