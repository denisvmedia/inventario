import { useTranslation } from "react-i18next"
import { Link } from "react-router-dom"
import { Info } from "lucide-react"

import { Button } from "@/components/ui/button"
import { TERMINAL_COMMODITY_STATUSES } from "@/features/commodities/constants"
import { commodityListHref } from "@/features/commodities/query"
import { cn } from "@/lib/utils"

interface ValueCoverageNoteProps {
  slug: string
  draftCount: number
  inactiveCount: number
  // Scopes the items-not-in-use link to one area.
  areaId?: string
  className?: string
  testId?: string
}

// ValueCoverageNote names the items the estimated value leaves out because
// of the valuation rule and links to them: the items marked as draft, which
// the inbox and this note call items to review, open in the inbox; the
// items no longer in use open in the items list. Reports and Profile render it under their totals, so an item
// count that is higher than the valued items always says why. Nothing
// renders while no item is left out that way.
export function ValueCoverageNote({
  slug,
  draftCount,
  inactiveCount,
  areaId,
  className,
  testId = "value-coverage-note",
}: ValueCoverageNoteProps) {
  const { t } = useTranslation()
  if (draftCount <= 0 && inactiveCount <= 0) return null
  const parts: string[] = []
  if (draftCount > 0) parts.push(t("dashboard:valueNote.toReview", { count: draftCount }))
  if (inactiveCount > 0) parts.push(t("dashboard:valueNote.inactive", { count: inactiveCount }))
  const base = `/g/${encodeURIComponent(slug)}`
  return (
    <div
      role="note"
      className={cn(
        "flex flex-wrap items-center gap-x-4 gap-y-2 rounded-xl border border-border bg-card px-5 py-4",
        className
      )}
      data-testid={testId}
    >
      <div className="flex size-10 shrink-0 items-center justify-center rounded-lg bg-muted text-muted-foreground">
        <Info aria-hidden="true" className="size-5" />
      </div>
      <p className="min-w-0 flex-1 basis-48 text-sm" data-testid={`${testId}-text`}>
        {t("dashboard:valueNote.text", { parts: parts.join(" · ") })}
      </p>
      <div className="flex min-w-0 flex-wrap items-center gap-2">
        {draftCount > 0 ? (
          <Button asChild variant="outline" size="sm">
            <Link to={`${base}/inbox?reason=item_draft`} data-testid={`${testId}-drafts`}>
              {t("dashboard:valueNote.reviewItems")}
            </Link>
          </Button>
        ) : null}
        {inactiveCount > 0 ? (
          <Button asChild variant="ghost" size="sm">
            <Link
              // Without "show hidden items" the list leaves drafts out and
              // keeps the chosen statuses: exactly the items inactiveCount
              // counts, a draft that is no longer in use being a draft.
              to={commodityListHref(slug, {
                statuses: [...TERMINAL_COMMODITY_STATUSES],
                ...(areaId ? { areaId } : {}),
              })}
              data-testid={`${testId}-inactive`}
            >
              {t("dashboard:valueNote.showInactive")}
            </Link>
          </Button>
        ) : null}
      </div>
    </div>
  )
}
