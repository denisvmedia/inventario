import { useTranslation } from "react-i18next"

import { formatCurrency } from "@/lib/intl"

// What the estimated value covers, as the values endpoint reports it. Reports
// and Profile read the same fields, so both say the same about a total.
export interface ValueCoverage {
  totalValue: number
  valuedCount: number
  unvaluedCount: number
  draftCount: number
  inactiveCount: number
}

// "known": at least one in-use item has a value, so the total is a number,
// even when it is 0. "unknown": in-use items exist but none has a value.
// "nothing": no in-use item counts at all (only drafts, inactive items, or
// nothing yet).
export type ValueState = "known" | "unknown" | "nothing"

export function valueState(c: ValueCoverage): ValueState {
  if (c.valuedCount > 0) return "known"
  if (c.unvaluedCount > 0) return "unknown"
  return "nothing"
}

// formatValueTotal renders the total, or "—" when no item has a known value:
// a zero there would read as a genuine zero.
export function formatValueTotal(
  c: ValueCoverage,
  currency: string,
  options?: Parameters<typeof formatCurrency>[2]
): string {
  return valueState(c) === "known" ? formatCurrency(c.totalValue, currency, options) : "—"
}

// useValueCaption returns the line under the total: which items it sums, or
// why there is no number. Drafts and inactive items are explained by
// ValueCoverageNote, next to the links that open them.
export function useValueCaption(c: ValueCoverage): string {
  const { t } = useTranslation()
  switch (valueState(c)) {
    case "known":
      return c.unvaluedCount > 0
        ? t("dashboard:stats.totalValueExcludes", { count: c.unvaluedCount })
        : t("dashboard:stats.totalValueFrom", { count: c.valuedCount })
    case "unknown":
      return t("dashboard:stats.totalValueUnknown", { count: c.unvaluedCount })
    case "nothing":
      return t("dashboard:stats.totalValueNothing")
  }
}
