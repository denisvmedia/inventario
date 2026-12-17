import type { QueryClient } from "@tanstack/react-query"

import { loanKeys } from "@/features/loans/keys"
import { serviceKeys } from "@/features/services/keys"
import { tagKeys } from "@/features/tags/keys"
import { sellerKeys } from "@/features/sellers/keys"

// Trashed items no longer contribute to related group totals. A cascading
// area or location deletion has the same effect as deleting the items.
export function invalidateItemCounts(client: QueryClient, slug: string) {
  for (const keys of [loanKeys, serviceKeys, tagKeys, sellerKeys]) {
    void client.invalidateQueries({ queryKey: keys.group(slug) })
  }
}
