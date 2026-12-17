import { ChevronDown, FilePenLine, HandCoins, Wrench } from "lucide-react"
import { useTranslation } from "react-i18next"

import { CommodityPageLink, CommodityPreviewLink } from "@/components/items/CommodityListLinks"
import { CommodityBadges, type CommodityCardProps } from "@/components/items/CommodityPhotoCard"
import { SearchMatchHint } from "@/components/items/SearchMatchHint"
import { TagPill } from "@/components/tags/TagPill"
import { Card } from "@/components/ui/card"
import { Checkbox } from "@/components/ui/checkbox"
import { Popover, PopoverContent, PopoverTrigger } from "@/components/ui/popover"
import { WARRANTY_STATUS_CONFIG } from "@/components/warranty/config"
import { brandModelText } from "@/features/commodities/brand"
import { CommodityThumb } from "@/features/commodities/CommodityThumb"
import {
  COMMODITY_STATUS_TONES,
  warrantyStatus,
  type CommodityStatusValue,
} from "@/features/commodities/constants"
import { commodityHref } from "@/features/commodities/listContext"
import { formatPrice } from "@/features/commodities/price"
import { formatCurrency, formatDate } from "@/lib/intl"
import { cn } from "@/lib/utils"

export function CommodityCompactCard({
  row,
  slug,
  listContext,
  selected,
  onToggleSelected,
  areaName,
  typeIcon,
  tagLabel,
  resolveTag,
  tagHref,
  currency,
  lent,
  inService,
  match,
}: CommodityCardProps) {
  const { t } = useTranslation()
  const id = row.id ?? ""
  const href = slug && id ? commodityHref(slug, id, listContext) : "#"
  const subtitle = brandModelText(row) || (row.short_name !== row.name ? row.short_name : "")
  const area = areaName(row.area_id)
  const price = formatPrice(row.current_price, currency, "—", formatCurrency)
  const status = row.status as CommodityStatusValue | undefined
  const warranty = warrantyStatus({ warranty_expires_at: row.warranty_expires_at })
  const warrantyStyle = WARRANTY_STATUS_CONFIG[warranty]
  const inspectLabel = t("commodities:list.inspect", { name: row.name ?? "" })

  return (
    <Card
      className={cn(
        "relative flex-row items-center gap-2 p-2 transition-colors hover:bg-muted/50",
        row.draft && "border-dashed"
      )}
      data-testid="commodity-card"
      data-commodity-id={id}
      data-variant="compact"
    >
      <CommodityPreviewLink href={href} name={row.name} />
      <Checkbox
        checked={selected}
        onCheckedChange={() => onToggleSelected(id)}
        aria-label={t("commodities:list.selectItem", { name: row.name ?? "" })}
        data-testid="commodity-select"
        className="relative z-10 size-5 after:absolute after:-inset-2"
      />
      <div className="pointer-events-none shrink-0">
        <CommodityThumb
          cover={row.cover}
          type={row.type}
          icon={typeIcon(row.type)}
          name={row.name}
          size={44}
          testId="commodity-card-thumb"
        />
      </div>
      <div className="pointer-events-none min-w-0 flex-1">
        <p
          className="truncate text-sm leading-tight font-semibold"
          data-testid="commodity-card-title"
        >
          {row.name}
        </p>
        {match ? (
          <SearchMatchHint match={match} tagLabel={tagLabel} className="leading-4" />
        ) : area || subtitle ? (
          <p className="truncate text-xs text-muted-foreground">
            <span data-testid="commodity-card-area">{area}</span>
            {area && subtitle && " · "}
            <span data-testid="commodity-card-subtitle">{subtitle}</span>
          </p>
        ) : null}
        <p className="truncate text-xs font-medium tabular-nums">{price}</p>
      </div>
      <div className="flex shrink-0 flex-col items-end">
        <CommodityPageLink href={href} name={row.name} />
        <Popover>
          <PopoverTrigger asChild>
            <button
              type="button"
              className="relative z-10 flex min-h-8 max-w-24 min-w-9 items-center justify-end gap-1 rounded-md px-1 text-muted-foreground hover:bg-muted focus-visible:ring-2 focus-visible:ring-ring"
              aria-label={inspectLabel}
              title={inspectLabel}
              data-testid="commodity-card-inspect"
            >
              {row.draft && (
                <FilePenLine
                  className="size-3.5 shrink-0"
                  aria-label={t("commodities:list.draftBadge")}
                />
              )}
              {lent && (
                <HandCoins
                  className="size-3.5 shrink-0"
                  aria-label={t("loans:badge.lentOut")}
                  data-testid="commodity-lent-badge"
                />
              )}
              {inService && (
                <Wrench
                  className="size-3.5 shrink-0"
                  aria-label={t("services:badge.inService")}
                  data-testid="commodity-in-service-badge"
                />
              )}
              {status && status !== "in_use" && (
                <span
                  className={cn(
                    "truncate rounded-full border px-1 text-[10px]",
                    COMMODITY_STATUS_TONES[status]
                  )}
                >
                  {t(`commodities:status.${status}`)}
                </span>
              )}
              {warranty !== "none" && (
                <warrantyStyle.icon
                  className={cn("size-3.5 shrink-0", warrantyStyle.text)}
                  aria-label={t(warrantyStyle.i18nKey)}
                  data-status={warranty}
                  data-testid="commodity-card-warranty"
                />
              )}
              <ChevronDown className="size-3.5 shrink-0" aria-hidden="true" />
            </button>
          </PopoverTrigger>
          <PopoverContent
            align="end"
            className="max-h-[var(--radix-popover-content-available-height)] max-w-[calc(100vw-2rem)] space-y-2 overflow-auto text-sm [overflow-wrap:anywhere]"
            aria-label={inspectLabel}
          >
            <p className="font-semibold">{row.name}</p>
            {subtitle && <p>{subtitle}</p>}
            {area && <p>{area}</p>}
            <SearchMatchHint match={match} tagLabel={tagLabel} className="whitespace-normal" />
            <p>{price}</p>
            {row.purchase_date && (
              <p>
                {t("commodities:card.purchasedOn", {
                  date: formatDate(row.purchase_date, { style: "short" }),
                })}
              </p>
            )}
            <CommodityBadges row={row} lent={lent} inService={inService} />
            {!!row.tags?.length && (
              <div className="flex flex-wrap gap-1">
                {row.tags.map((slug) => {
                  const tag = resolveTag(slug)
                  return (
                    <TagPill
                      key={slug}
                      href={tagHref(slug)}
                      label={tag.label}
                      color={tag.color}
                      className="h-auto min-h-5 max-w-full"
                    />
                  )
                })}
              </div>
            )}
          </PopoverContent>
        </Popover>
      </div>
    </Card>
  )
}
