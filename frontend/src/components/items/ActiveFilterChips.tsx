import { useEffect, useRef, type RefObject } from "react"
import { useTranslation } from "react-i18next"
import { X } from "lucide-react"

import { Button } from "@/components/ui/button"
import type { QueryCondition } from "@/features/commodities/queryConditions"
import { cn } from "@/lib/utils"

interface ActiveFilterChipsProps {
  conditions: readonly QueryCondition[]
  onRemove: (condition: QueryCondition) => void
  onClearAll: () => void
  // Takes the focus once no chip is left to move it to.
  fallbackFocus: RefObject<HTMLElement | null>
}

// ActiveFilterChips names each filter of the phone item list once its panel
// is closed. A chip removes its filter, and the last button clears them all.
// The focus moves to the next chip, so removing several in a row from the
// keyboard keeps its place. Render it while the list has no filters too:
// it renders nothing then, but still moves the focus after the last chip.
export function ActiveFilterChips({
  conditions,
  onRemove,
  onClearAll,
  fallbackFocus,
}: ActiveFilterChipsProps) {
  const { t } = useTranslation()
  const groupRef = useRef<HTMLDivElement>(null)
  // The chips that are going away and the position of the one tapped.
  const pending = useRef<{ keys: string[]; index: number } | null>(null)

  useEffect(() => {
    const removal = pending.current
    if (!removal || conditions.some((c) => removal.keys.includes(c.key))) return
    pending.current = null
    const chips = groupRef.current?.querySelectorAll<HTMLElement>("[data-filter-chip]")
    const next = chips?.length ? chips[Math.min(removal.index, chips.length - 1)] : undefined
    ;(next ?? fallbackFocus.current)?.focus()
  }, [conditions, fallbackFocus])

  if (conditions.length === 0) return null
  return (
    <div
      ref={groupRef}
      role="group"
      aria-label={t("commodities:filter.applied", { count: conditions.length })}
      className="flex w-full min-w-0 flex-wrap items-center gap-1.5"
      data-testid="commodities-active-filters"
    >
      {conditions.map((condition, index) => (
        <Button
          key={condition.key}
          type="button"
          variant="secondary"
          size="sm"
          className={cn(
            "max-w-full rounded-full font-normal",
            condition.stale &&
              "border border-status-expiring/40 bg-status-expiring/10 text-status-expiring"
          )}
          aria-label={t("commodities:filter.remove", { filter: condition.label })}
          data-filter-chip=""
          data-stale={condition.stale ? "true" : undefined}
          data-testid="commodities-active-filter"
          onClick={() => {
            pending.current = { keys: [condition.key], index }
            onRemove(condition)
          }}
        >
          <span className="truncate">{condition.label}</span>
          <X className="size-3.5" aria-hidden="true" />
        </Button>
      ))}
      <Button
        type="button"
        variant="ghost"
        size="sm"
        data-testid="commodities-clear-filters"
        onClick={() => {
          pending.current = { keys: conditions.map((c) => c.key), index: 0 }
          onClearAll()
        }}
      >
        {t("commodities:filter.clear")}
      </Button>
    </div>
  )
}
