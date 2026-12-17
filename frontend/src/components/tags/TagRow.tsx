import { Pencil, Trash2 } from "lucide-react"
import { useTranslation } from "react-i18next"
import { Link } from "react-router-dom"

import { Button } from "@/components/ui/button"
import { cn } from "@/lib/utils"

import { TAG_DOT_TONE } from "./TagBadge"
import type { TagColor, TagEntity, TagKind } from "@/features/tags/api"

export interface TagRowProps {
  tag: TagEntity & { id: string }
  kind: TagKind
  count: number
  // Left out for a member who may not change it; the row then has no
  // edit button. The same holds for onDelete.
  onEdit?: () => void
  onDelete?: () => void
  href: string
  className?: string
}

// The label and count share one keyboard stop and one destination. Usage
// comes from the tag list's per-kind totals, including inactive items.
export function TagRow({ tag, kind, count, onEdit, onDelete, href, className }: TagRowProps) {
  const { t } = useTranslation(["tags"])
  const color = (tag.color ?? "muted") as TagColor
  const label = tag.label ?? tag.slug ?? ""

  return (
    <div
      data-testid={`tag-row-${tag.slug}`}
      className={cn("flex items-center gap-3 px-4 py-3", className)}
    >
      <div
        className={cn("size-2.5 rounded-full shrink-0", TAG_DOT_TONE[color])}
        data-testid={`tag-row-${tag.slug}-dot`}
        aria-hidden="true"
      />
      <Link
        to={href}
        className="flex min-w-0 flex-1 flex-col items-start gap-1 text-sm hover:underline sm:flex-row sm:items-center sm:justify-between sm:gap-3"
        data-testid={`tag-row-${tag.slug}-link`}
      >
        <span className="flex min-w-0 gap-1 font-medium">
          <span aria-hidden="true" className="text-muted-foreground">
            #
          </span>
          <span className="wrap-anywhere">{label}</span>
        </span>
        <span
          className={cn(
            "shrink-0 tabular-nums",
            count > 0 ? "underline underline-offset-4" : "text-muted-foreground"
          )}
          data-testid={`tag-row-${tag.slug}-usage`}
        >
          {kind === "file"
            ? t("tags:list.usageFiles", { count })
            : t("tags:list.usageItems", { count })}
        </span>
      </Link>
      {onEdit || onDelete ? (
        <div className="flex gap-0.5 shrink-0">
          {onEdit ? (
            <Button
              type="button"
              size="icon"
              variant="ghost"
              className="size-8"
              onClick={onEdit}
              aria-label={t("tags:list.edit", { label })}
              data-testid={`tag-row-${tag.slug}-edit`}
            >
              <Pencil aria-hidden="true" className="size-3.5" />
            </Button>
          ) : null}
          {onDelete ? (
            <Button
              type="button"
              size="icon"
              variant="ghost"
              className="size-8 text-destructive hover:bg-destructive/10 hover:text-destructive dark:hover:bg-destructive/10 dark:hover:text-destructive"
              onClick={onDelete}
              aria-label={t("tags:list.delete", { label })}
              data-testid={`tag-row-${tag.slug}-delete`}
            >
              <Trash2 aria-hidden="true" className="size-3.5" />
            </Button>
          ) : null}
        </div>
      ) : null}
    </div>
  )
}
