import { useNavigate } from "react-router-dom"

import { CommodityFormDialog } from "@/components/items/CommodityFormDialog"
import { ANON_ITEM_SLOT } from "@/features/commodities/draft"
import type { CreateCommodityRequest } from "@/features/commodities/api"
import { savePendingFirstItem } from "@/features/auth/firstItemHandoff"
import { inferDefaultCurrency } from "@/lib/currency-default"

// Fixed localStorage draft key for the anonymous flow. Shared by the
// dialog's auto-save, the explicit writeDraft on submit, and the
// post-login FirstItemResolver replay — they MUST agree on one key so
// the resolver can find the stashed values + IndexedDB pending files.
export const ANON_DRAFT_KEY = ANON_ITEM_SLOT

// Where the resolver replays the stash. The hand-off sends the visitor to
// /register first (the anonymous fill is new-user onboarding); the marker
// survives the register → verify-email → sign-in round-trip, and the LOGIN
// page is what finally bounces here once peekPendingFirstItem() is set.
const WELCOME_PATH = "/welcome"

interface AnonymousCommodityDialogProps {
  open: boolean
  onOpenChange: (open: boolean) => void
  // Mirrors the `public_scan` deployment flag. When false the wrapped
  // form skips the AI photo-scan step and opens directly on manual
  // entry — the public scan endpoint is unmounted (404) in that posture,
  // so offering the scan UI would only dead-end. The rest of the
  // hand-off (stash draft → login → replay) is unaffected. Defaults to
  // false so a caller that forgets to pass it degrades safely to manual.
  aiScanEnabled?: boolean
}

// The anonymous dialog persists the form and staged files on this device.
// With no group yet, it uses the browser default for current and converted
// values. The user can choose a different purchase currency.
export function AnonymousCommodityDialog({
  open,
  onOpenChange,
  aiScanEnabled = false,
}: AnonymousCommodityDialogProps) {
  const navigate = useNavigate()
  const defaultCurrency = inferDefaultCurrency()

  // Keep the marker until the resolver saves the item. On a partial
  // save, suggest the form default and leave the purchase price as typed.
  function handOff(currency: string) {
    savePendingFirstItem({
      draftKey: ANON_DRAFT_KEY,
      currency,
      valueCurrency: defaultCurrency,
      savedAt: Date.now(),
    })
    navigate(`/register?redirect=${encodeURIComponent(WELCOME_PATH)}`)
  }

  async function handleSubmit(values: CreateCommodityRequest) {
    handOff(values.original_price_currency || defaultCurrency)
  }

  return (
    <CommodityFormDialog
      open={open}
      onOpenChange={onOpenChange}
      mode="create"
      anonymous
      enableAiScan={aiScanEnabled}
      // Start as a draft so the first-time visitor only needs name +
      // short name + type; everything else (price, date, …) is optional.
      defaultDraft
      areas={[]}
      locations={[]}
      defaultCurrency={defaultCurrency}
      onSubmit={handleSubmit}
      onSaveDraft={() => handOff(defaultCurrency)}
      draftKey={ANON_DRAFT_KEY}
    />
  )
}
