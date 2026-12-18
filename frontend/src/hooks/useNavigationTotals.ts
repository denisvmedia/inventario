import { useEffect, useRef } from "react"
import { useQueryClient } from "@tanstack/react-query"

import { useCommodities } from "@/features/commodities/hooks"
import { commodityKeys } from "@/features/commodities/keys"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { useSectionVisible } from "@/features/group/sections"
import { useInboxCount } from "@/features/inbox/hooks"
import { useLoanTotals } from "@/features/loans/hooks"
import { loanKeys } from "@/features/loans/keys"
import { useServiceTotals } from "@/features/services/hooks"
import { serviceKeys } from "@/features/services/keys"
import { useUtcDay } from "@/hooks/useUtcDay"

function tracking({ open, overdue }: { open?: number; overdue?: number }) {
  if (open === undefined || overdue === undefined) return
  return { kind: "tracking" as const, open, overdue }
}

export type NavTotals = ReturnType<typeof useNavigationTotals>

export function useNavigationTotals() {
  const { currentGroup } = useCurrentGroup()
  const slug = currentGroup?.slug
  const warranties = useSectionVisible("warranties")
  const loans = useLoanTotals({ enabled: useSectionVisible("loans") })
  const services = useServiceTotals({ enabled: useSectionVisible("maintenance") })
  const inbox = useInboxCount()
  // The Expiring soon tab of the Warranties page: items All Items lists by
  // default (in use, not drafts) whose warranty ends within 60 days.
  const expiring = useCommodities(
    { perPage: 1, includeInactive: false, warrantyStatuses: ["expiring"] },
    { enabled: !!slug && warranties }
  )
  // Refresh open lists along with their totals. A due date can cross the
  // boundary without a mutation. Suspended tabs catch up on resume.
  const day = useUtcDay()
  const lastDay = useRef(day)
  const client = useQueryClient()
  useEffect(() => {
    if (day === lastDay.current) return
    lastDay.current = day
    if (!slug) return
    for (const keys of [loanKeys, serviceKeys, commodityKeys]) {
      void client.invalidateQueries({ queryKey: keys.group(slug) })
    }
  }, [day, client, slug])
  return {
    loans: tracking(loans),
    services: tracking(services),
    warranties:
      expiring.isSuccess && !expiring.isPlaceholderData
        ? { kind: "warranties" as const, total: expiring.data.total }
        : undefined,
    inbox: inbox.isSuccess ? { kind: "inbox" as const, total: inbox.data.total } : undefined,
  }
}
