import { useQuery } from "@tanstack/react-query"
import { useState } from "react"
import { useTranslation } from "react-i18next"

import { FieldError } from "@/components/FieldError"
import { Alert, AlertDescription } from "@/components/ui/alert"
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
import { Label } from "@/components/ui/label"
import { NativeSelect } from "@/components/ui/native-select"
import { listAreas } from "@/features/areas/api"
import type { Commodity, MoveCommodityToGroupRequest } from "@/features/commodities/api"
import { useCurrentGroup } from "@/features/group/GroupContext"
import { listLocations } from "@/features/locations/api"
import { HttpError } from "@/lib/http"
import { getServerErrorCode } from "@/lib/server-error"

export interface MoveToGroupDialogProps {
  open: boolean
  onOpenChange: (open: boolean) => void
  /** The item to move; unset for several items. */
  item?: Commodity
  /** How many items move, for several items. */
  count?: number
  onSubmit: (req: MoveCommodityToGroupRequest) => Promise<void>
  isPending?: boolean
  /** Why the server refused the move, shown above the buttons. */
  error?: string | null
}

// Moves one item, or several, to another group of the user: pick the group,
// then an area there or none. One item moved to a group of another currency
// takes its converted purchase price and current value in that currency.
export function MoveToGroupDialog(props: MoveToGroupDialogProps) {
  return (
    <Dialog open={props.open} onOpenChange={props.onOpenChange}>
      {props.open ? <MoveToGroupForm {...props} /> : null}
    </Dialog>
  )
}

function MoveToGroupForm({
  onOpenChange,
  item,
  count = 1,
  onSubmit,
  isPending = false,
  error,
}: MoveToGroupDialogProps) {
  const { t } = useTranslation()
  const { groups, currentGroup } = useCurrentGroup()
  const targets = (groups ?? []).filter(
    (g) => g.id !== currentGroup?.id && (g.status ?? "active") === "active" && !!g.slug
  )
  const [targetSlug, setTargetSlug] = useState("")
  const [areaId, setAreaId] = useState("")
  const [converted, setConverted] = useState("")
  const [current, setCurrent] = useState("")

  const target = targets.find((g) => g.slug === targetSlug)
  const places = useQuery({
    queryKey: ["move-to-group", "places", targetSlug],
    queryFn: async ({ signal }) => {
      const [locations, areas] = await Promise.all([
        listLocations({ signal, group: targetSlug }),
        listAreas({ signal, group: targetSlug }),
      ])
      const locationName = new Map(locations.map((l) => [l.id, l.name ?? ""]))
      return areas
        .filter((a) => !!a.id)
        .map((a) => ({
          id: a.id as string,
          label: `${locationName.get(a.location_id ?? "") ?? ""} / ${a.name ?? ""}`,
        }))
        .sort((a, b) => a.label.localeCompare(b.label))
    },
    enabled: !!targetSlug,
  })

  const sourceCurrency = currentGroup?.group_currency ?? ""
  const targetCurrency = target?.group_currency ?? ""
  const currencyChanges = !!target && targetCurrency !== sourceCurrency
  // A single item asks for its prices in the target currency. Its purchase
  // price stays in the currency it was paid in; the converted price is only
  // asked when that currency is not the target one.
  const askPrices = currencyChanges && !!item
  const askConverted =
    askPrices &&
    item?.original_price != null &&
    !!item.original_price_currency &&
    item.original_price_currency !== targetCurrency
  const priceError = (value: string) =>
    value.trim() !== "" && !/^\d+(\.\d{1,2})?$/.test(value.trim())
      ? "commodities:moveToGroup.priceInvalid"
      : undefined
  const convertedError = priceError(converted)
  const currentError = priceError(current)

  function submit() {
    if (!target?.slug || convertedError || currentError) return
    const req: MoveCommodityToGroupRequest = {
      targetGroup: target.slug,
      areaId,
      expectedCurrency: targetCurrency || undefined,
    }
    if (askPrices) {
      req.prices = {
        convertedOriginalPrice: askConverted && converted.trim() ? converted.trim() : null,
        currentPrice: current.trim() ? current.trim() : null,
      }
    }
    void onSubmit(req)
  }

  return (
    <DialogContent className="sm:max-w-md" data-testid="move-to-group-dialog">
      <DialogHeader>
        <DialogTitle>
          {item
            ? t("commodities:moveToGroup.title", { name: item.short_name || item.name })
            : t("commodities:moveToGroup.titleMany", { count })}
        </DialogTitle>
        <DialogDescription>{t("commodities:moveToGroup.description")}</DialogDescription>
      </DialogHeader>
      {targets.length === 0 ? (
        <p className="text-sm text-muted-foreground" data-testid="move-to-group-no-targets">
          {t("commodities:moveToGroup.noTargets")}
        </p>
      ) : (
        <form
          className="flex flex-col gap-4"
          onSubmit={(e) => {
            e.preventDefault()
            submit()
          }}
        >
          <div className="flex flex-col gap-1.5">
            <Label htmlFor="move-to-group-target">{t("commodities:moveToGroup.groupLabel")}</Label>
            <NativeSelect
              id="move-to-group-target"
              value={targetSlug}
              onChange={(e) => {
                setTargetSlug(e.target.value)
                setAreaId("")
              }}
              wrapperClassName="w-full"
              data-testid="move-to-group-target"
            >
              <option value="">{t("commodities:moveToGroup.groupPlaceholder")}</option>
              {targets.map((g) => (
                <option key={g.id} value={g.slug}>
                  {g.name}
                </option>
              ))}
            </NativeSelect>
          </div>
          {target ? (
            <div className="flex flex-col gap-1.5">
              <Label htmlFor="move-to-group-area">{t("commodities:moveToGroup.areaLabel")}</Label>
              <NativeSelect
                id="move-to-group-area"
                value={areaId}
                onChange={(e) => setAreaId(e.target.value)}
                wrapperClassName="w-full"
                disabled={places.isLoading}
                data-testid="move-to-group-area"
              >
                <option value="">{t("commodities:moveToGroup.noArea")}</option>
                {(places.data ?? []).map((a) => (
                  <option key={a.id} value={a.id}>
                    {a.label}
                  </option>
                ))}
              </NativeSelect>
            </div>
          ) : null}
          {currencyChanges && !item ? (
            <Alert data-testid="move-to-group-currency-many">
              <AlertDescription>
                {t("commodities:moveToGroup.currencyMany", {
                  from: sourceCurrency,
                  to: targetCurrency,
                })}
              </AlertDescription>
            </Alert>
          ) : null}
          {askPrices ? (
            <div className="flex flex-col gap-3" data-testid="move-to-group-prices">
              <p className="text-sm text-muted-foreground">
                {t("commodities:moveToGroup.currencyOne", {
                  from: sourceCurrency,
                  to: targetCurrency,
                })}
              </p>
              {askConverted ? (
                <div className="flex flex-col gap-1.5">
                  <Label htmlFor="move-to-group-converted">
                    {t("commodities:moveToGroup.convertedLabel", { currency: targetCurrency })}
                  </Label>
                  <Input
                    id="move-to-group-converted"
                    inputMode="decimal"
                    value={converted}
                    onChange={(e) => setConverted(e.target.value)}
                    aria-invalid={!!convertedError}
                    data-testid="move-to-group-converted"
                  />
                  <FieldError
                    id="move-to-group-converted-error"
                    testId="move-to-group-converted-error"
                    message={convertedError}
                  />
                </div>
              ) : null}
              <div className="flex flex-col gap-1.5">
                <Label htmlFor="move-to-group-current">
                  {t("commodities:moveToGroup.currentLabel", { currency: targetCurrency })}
                </Label>
                <Input
                  id="move-to-group-current"
                  inputMode="decimal"
                  value={current}
                  onChange={(e) => setCurrent(e.target.value)}
                  aria-invalid={!!currentError}
                  data-testid="move-to-group-current"
                />
                <FieldError
                  id="move-to-group-current-error"
                  testId="move-to-group-current-error"
                  message={currentError}
                />
              </div>
            </div>
          ) : null}
          {error ? (
            <p className="text-sm text-destructive" role="alert" data-testid="move-to-group-error">
              {error}
            </p>
          ) : null}
          <DialogFooter>
            <Button type="button" variant="outline" onClick={() => onOpenChange(false)}>
              {t("common:actions.cancel")}
            </Button>
            <Button
              type="submit"
              disabled={isPending || !target || !!convertedError || !!currentError}
              data-testid="move-to-group-confirm"
            >
              {t("commodities:moveToGroup.confirm")}
            </Button>
          </DialogFooter>
        </form>
      )}
    </DialogContent>
  )
}

const MOVE_ERROR_KEYS: Record<string, string> = {
  "group_move.unavailable": "commodities:moveToGroup.errors.unavailable",
  "group_move.target_not_found": "commodities:moveToGroup.errors.targetNotFound",
  "group_move.target_forbidden": "commodities:moveToGroup.errors.targetForbidden",
  "group_move.same_group": "commodities:moveToGroup.errors.sameGroup",
  "group_move.area_not_found": "commodities:moveToGroup.errors.areaNotFound",
  "group_move.lent_out": "commodities:moveToGroup.errors.lentOut",
  "group_move.in_trash": "commodities:moveToGroup.errors.inTrash",
  "currency_migration.locked": "commodities:moveToGroup.errors.migrating",
  "group_move.currency_changed": "commodities:moveToGroup.errors.currencyChanged",
}

// moveToGroupErrorKey is the i18n key of why the server refused a move. A
// refusal without a code is the item's validation in the target group: in
// practice a price missing in the target currency.
export function moveToGroupErrorKey(err: unknown): string {
  const code = getServerErrorCode(err)
  if (code && MOVE_ERROR_KEYS[code]) return MOVE_ERROR_KEYS[code]
  if (err instanceof HttpError && err.status === 422)
    return "commodities:moveToGroup.errors.invalid"
  return "commodities:moveToGroup.errors.failed"
}
