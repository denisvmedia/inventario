import { Building2, Calendar, DollarSign, Hash, Package, Store } from "lucide-react"
import { useTranslation } from "react-i18next"

import { Separator } from "@/components/ui/separator"
import { WARRANTY_STATUS_CONFIG } from "@/components/warranty/config"
import type { Commodity, CommodityCover } from "@/features/commodities/api"
import { brandedName } from "@/features/commodities/brand"
import { warrantyStatus } from "@/features/commodities/constants"
import { useItemTypeLookup } from "@/features/itemTypes/hooks"
import {
  commodityValue,
  formatPrice,
  purchasePriceInGroupCurrency,
} from "@/features/commodities/price"
import { formatCurrency, formatDate } from "@/lib/intl"
import { cn } from "@/lib/utils"

import { PhotoSection, type PhotoSize } from "./PhotoSection"
import { UnavailableNote } from "./UnavailableNote"
import { aggregateLocationTotals } from "../aggregate"
import { reportAmountClass } from "../amount"
import { coverToPhotos } from "../photos"
import { reportSubtitle } from "../subtitle"

// LocationReport is the whole-location insurance report body (#1370).
// Mirrors the design mock's LocationReport: a hero header, three summary
// value cards (count / total purchase / est. value), then a per-item
// section for every commodity in the location. Photos per item are the
// item's cover thumbnail (the list endpoint surfaces covers, not full
// galleries — see the design-deviations entry).
interface LocationReportProps {
  locationName: string
  locationIcon?: string
  groupName: string
  // Commodities that belong to this location (already filtered by the
  // page from `area_id ∈ location's areas`).
  commodities: Commodity[]
  // Per-id cover descriptors from the list endpoint's `meta.covers`.
  covers: Record<string, CommodityCover>
  // "{Location} · {Area}" resolver for each item's area_id.
  areaLabelFor: (areaId?: string) => string
  // The name of the seller an item was bought from, "" for none, null when
  // the sellers could not be loaded (the cell stays empty with a note).
  sellerNameFor?: (sellerId?: string) => string | null
  imageSize: PhotoSize
  forPrint?: boolean
  groupCurrency: string
  generatedDate: string
}

export function LocationReport({
  locationName,
  locationIcon,
  groupName,
  commodities,
  covers,
  areaLabelFor,
  sellerNameFor = () => "",
  imageSize,
  forPrint,
  groupCurrency,
  generatedDate,
}: LocationReportProps) {
  const { t } = useTranslation()
  const itemTypes = useItemTypeLookup()
  const noValue = t("reports:insurance.noValue")
  const totals = aggregateLocationTotals(commodities, groupCurrency)

  return (
    <div className="space-y-10" data-testid="report-location">
      {/* Header */}
      {/* The band bleeds to the sheet's edges, so its margins follow the
          sheet's padding. In a band narrower than 32rem, on a phone or on
          a tablet beside the sidebar, the Generated date moves under the
          title instead of squeezing it (#3293). */}
      <div className="@container -mx-5 -mt-6 bg-primary px-5 py-6 text-primary-foreground sm:-mx-10 sm:-mt-8 sm:px-10 sm:py-8 print:mx-0">
        <div className="flex flex-col gap-4 @lg:flex-row @lg:items-start @lg:justify-between @lg:gap-6">
          <div className="min-w-0">
            <div className="mb-3 flex items-center gap-2">
              <Building2 className="size-5 opacity-70" aria-hidden="true" />
              <span className="text-sm font-medium uppercase tracking-widest opacity-70">
                {t("reports:insurance.locationReportTitle")}
              </span>
            </div>
            <h1 className="text-2xl font-bold leading-tight tracking-tight [overflow-wrap:anywhere] sm:text-3xl">
              {locationIcon ? <span aria-hidden="true">{locationIcon} </span> : null}
              {locationName}
            </h1>
            {groupName ? <p className="mt-1 text-sm opacity-70">{groupName}</p> : null}
          </div>
          <div className="shrink-0 @lg:text-right" data-testid="report-generated">
            <div className="mb-1 text-xs uppercase tracking-widest opacity-70">
              {t("reports:insurance.generated")}
            </div>
            <div className="text-sm font-medium">{generatedDate}</div>
            <div className="mt-1 text-xs opacity-70">
              {t("reports:insurance.cards.totalItems")}: {totals.count}
            </div>
          </div>
        </div>
      </div>

      {/* Summary cards. They share a row once the sheet is 39rem wide, which
          A4 paper is, with Total Items only as wide as its label; the
          sidebar can leave a tablet's sheet narrower than a phone's in
          landscape, so the sheet decides rather than the screen (#3293). */}
      <div className="@container">
        <div className="grid grid-cols-1 gap-3 @min-[39rem]:grid-cols-[minmax(0,auto)_minmax(0,1fr)_minmax(0,1fr)] @min-[39rem]:gap-4">
          <SummaryCard
            icon={Package}
            label={t("reports:insurance.cards.totalItems")}
            value={String(totals.count)}
          />
          <SummaryCard
            icon={DollarSign}
            label={t("reports:insurance.cards.totalPurchase")}
            value={formatCurrency(totals.purchase.total, groupCurrency)}
            amount
            note={
              totals.purchase.excluded > 0
                ? t("reports:insurance.cards.excludesUnpriced", { count: totals.purchase.excluded })
                : undefined
            }
            testId="report-location-total-purchase"
          />
          <SummaryCard
            icon={DollarSign}
            label={t("reports:insurance.cards.totalValue")}
            value={formatCurrency(totals.value.total, groupCurrency)}
            amount
            note={
              totals.value.excluded > 0
                ? t("reports:insurance.cards.excludesUnvalued", { count: totals.value.excluded })
                : undefined
            }
            testId="report-location-total-value"
          />
        </div>
      </div>

      {/* Per-item sections */}
      {commodities.map((item, idx) => {
        const typeLabel = itemTypes.get(item.type)?.label
        const status = warrantyStatus({ warranty_expires_at: item.warranty_expires_at })
        const wConfig = WARRANTY_STATUS_CONFIG[status]
        const WarrantyIcon = wConfig.icon
        const photos = coverToPhotos(
          item.id ? covers[item.id] : undefined,
          imageSize,
          item.name ?? ""
        )
        // Both rows are in the group currency and use the rules of the
        // totals above them: the purchase price itself when paid in the
        // group currency, otherwise its converted amount; the value is the
        // current value, else that purchase price.
        const purchasePrice = purchasePriceInGroupCurrency(item, groupCurrency)
        const purchase = formatPrice(purchasePrice, groupCurrency, noValue, formatCurrency)
        const value = formatPrice(
          commodityValue(item, groupCurrency),
          groupCurrency,
          noValue,
          formatCurrency
        )
        return (
          <div
            key={item.id}
            className="print:break-inside-avoid"
            data-testid="report-location-item"
          >
            {idx > 0 ? <Separator className="mb-10" /> : null}

            {/* Item heading */}
            <div className="mb-6 flex flex-wrap items-start justify-between gap-x-4 gap-y-2 sm:flex-nowrap">
              <div className="min-w-0">
                <div className="mb-1 flex flex-wrap items-center gap-x-2 gap-y-0.5">
                  <span className="text-xs font-semibold uppercase tracking-widest text-muted-foreground">
                    {typeLabel || noValue}
                  </span>
                  <span className="text-xs text-muted-foreground">·</span>
                  <span className="text-xs text-muted-foreground">
                    {areaLabelFor(item.area_id)}
                  </span>
                </div>
                <h2 className="text-xl font-bold tracking-tight [overflow-wrap:anywhere]">
                  {brandedName(item)}
                </h2>
                {reportSubtitle(item) ? (
                  <p className="text-sm text-muted-foreground">{reportSubtitle(item)}</p>
                ) : null}
              </div>
              <div
                className={cn(
                  "flex shrink-0 items-center gap-1.5 rounded-full border border-border px-3 py-1 text-xs font-semibold",
                  wConfig.bg,
                  wConfig.text
                )}
              >
                <WarrantyIcon className="size-3" aria-hidden="true" />
                {t(wConfig.i18nKey)}
              </div>
            </div>

            {/* Financials + details, in two columns once the sheet has room
                for an amount beside the serial number. */}
            <div className="@container mb-6">
              <div className="grid grid-cols-1 gap-3 @md:grid-cols-2 @md:gap-6">
                <div className="space-y-3">
                  <ItemDetail
                    icon={DollarSign}
                    label={t("reports:insurance.cards.purchasePrice")}
                    value={purchase}
                    mono
                    nowrap
                  />
                  <ItemDetail
                    icon={DollarSign}
                    label={t("reports:insurance.cards.estimatedValue")}
                    value={value}
                    mono
                    nowrap
                  />
                </div>
                <div className="space-y-3">
                  <ItemDetail
                    icon={Hash}
                    label={t("reports:insurance.fields.serialNumber")}
                    value={item.serial_number || noValue}
                    mono
                  />
                  <ItemDetail
                    icon={Calendar}
                    label={t("reports:insurance.fields.purchaseDate")}
                    value={
                      item.purchase_date
                        ? formatDate(item.purchase_date, { style: "long" })
                        : noValue
                    }
                  />
                  <SellerDetail
                    label={t("reports:insurance.fields.seller")}
                    name={sellerNameFor(item.seller_id)}
                    noValue={noValue}
                    unavailable={t("reports:insurance.sellerUnavailable")}
                  />
                </div>
              </div>
            </div>

            {/* Warranty note */}
            {item.warranty_expires_at || item.warranty_notes ? (
              <div
                className={cn("mb-6 rounded-lg border border-border px-4 py-3 text-sm", wConfig.bg)}
              >
                <span className={cn("font-medium", wConfig.text)}>
                  {t("reports:insurance.warranty.label")}{" "}
                </span>
                {item.warranty_expires_at ? (
                  <span className="text-muted-foreground">
                    {t("reports:insurance.warranty.expires", {
                      date: formatDate(item.warranty_expires_at, { style: "long" }),
                    })}
                    .{" "}
                  </span>
                ) : null}
                {item.warranty_notes ? (
                  <span className="text-muted-foreground">{item.warranty_notes}</span>
                ) : null}
              </div>
            ) : null}

            {/* Photos */}
            <PhotoSection photos={photos} imageSize={imageSize} forPrint={forPrint} />
          </div>
        )
      })}

      {commodities.length === 0 ? (
        <div
          className="rounded-xl border border-dashed border-border p-10 text-center"
          data-testid="report-location-empty"
        >
          <Package className="mx-auto mb-3 size-10 text-muted-foreground/30" aria-hidden="true" />
          <p className="text-sm text-muted-foreground">{t("reports:insurance.empty.noItems")}</p>
        </div>
      ) : null}
    </div>
  )
}

function SummaryCard({
  icon: Icon,
  label,
  value,
  amount,
  note,
  testId,
}: {
  icon: typeof Package
  label: string
  value: string
  // An amount keeps one line and fits its card. Only an amount card is a
  // size container: the Total Items column is sized by its content.
  amount?: boolean
  // What the total leaves out, shown under it.
  note?: string
  testId?: string
}) {
  return (
    <div
      className={cn(
        "min-w-0 rounded-xl border border-border bg-muted/30 p-4 sm:p-5",
        amount && "@container"
      )}
      data-testid={testId}
    >
      <div className="mb-2 flex items-center gap-2">
        <Icon className="size-4 shrink-0 text-muted-foreground" aria-hidden="true" />
        <span className="text-xs font-semibold uppercase tracking-wide text-muted-foreground">
          {label}
        </span>
      </div>
      <p className={amount ? reportAmountClass : "text-2xl font-bold tabular-nums"}>{value}</p>
      {note ? <p className="mt-1 text-xs text-muted-foreground">{note}</p> : null}
    </div>
  )
}

function ItemDetail({
  icon: Icon,
  label,
  value,
  mono,
  nowrap,
  note,
}: {
  icon: typeof Package
  label: string
  value: string
  mono?: boolean
  // For an amount: one line, never broken inside the number. Other values
  // wrap anywhere, so a long serial number stays inside the column.
  nowrap?: boolean
  note?: string
}) {
  return (
    <div className="flex min-w-0 items-start gap-3">
      <div className="mt-0.5 flex size-7 shrink-0 items-center justify-center rounded-md bg-muted">
        <Icon className="size-3 text-muted-foreground" aria-hidden="true" />
      </div>
      <div className="min-w-0">
        <p className="text-xs text-muted-foreground">{label}</p>
        {value ? (
          <p
            className={cn(
              "text-sm font-medium",
              nowrap ? "whitespace-nowrap" : "[overflow-wrap:anywhere]",
              mono ? "font-mono tabular-nums" : ""
            )}
          >
            {value}
          </p>
        ) : null}
        {note ? <UnavailableNote text={note} /> : null}
      </div>
    </div>
  )
}

// SellerDetail is the seller cell of an item: its name, "—" for none, or
// empty with a note when the sellers could not be loaded (name === null).
function SellerDetail({
  label,
  name,
  noValue,
  unavailable,
}: {
  label: string
  name: string | null
  noValue: string
  unavailable: string
}) {
  return name === null ? (
    <ItemDetail icon={Store} label={label} value="" note={unavailable} />
  ) : (
    <ItemDetail icon={Store} label={label} value={name || noValue} />
  )
}
