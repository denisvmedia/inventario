import type { ReactNode } from "react"
import {
  Calendar,
  DollarSign,
  Hash,
  ListPlus,
  MapPin,
  Package,
  Store,
  Tag,
  type LucideIcon,
} from "lucide-react"
import { useTranslation } from "react-i18next"

import { CustomFieldValue } from "@/components/customFields/CustomFieldValue"
import { Separator } from "@/components/ui/separator"
import { WARRANTY_STATUS_CONFIG } from "@/components/warranty/config"
import type { Commodity, LinkedItemSummary } from "@/features/commodities/api"
import { brandedName } from "@/features/commodities/brand"
import { warrantyStatus } from "@/features/commodities/constants"
import { commodityValue, formatPrice } from "@/features/commodities/price"
import type { CustomFieldValues } from "@/features/customFields/api"
import { useCustomFields } from "@/features/customFields/hooks"
import { hasValue } from "@/features/customFields/values"
import type { ListedFile } from "@/features/files/api"
import { useItemTypeLookup } from "@/features/itemTypes/hooks"
import { formatCurrency, formatDate } from "@/lib/intl"
import { cn } from "@/lib/utils"

import { PhotoSection, type PhotoSize } from "./PhotoSection"
import { UnavailableNote } from "./UnavailableNote"
import { reportAmountClass } from "../amount"
import { filesToPhotos } from "../photos"
import { reportSubtitle } from "../subtitle"

// ItemReport is the single-item insurance report body (#1370). Mirrors
// the design mock's ItemReport, adapted to real fields: the title is the
// brand and the name, the subtitle the model (the short name for an item
// without one), category → the item type, currency via the group / purchase
// currencies, warranty via the canonical WARRANTY_STATUS_CONFIG.
interface ItemReportProps {
  commodity: Commodity
  // Image-category files attached to the commodity (from the unified
  // /files surface). Drives the photo gallery.
  imageFiles: ListedFile[]
  imageSize: PhotoSize
  forPrint?: boolean
  // "{Location} · {Area}" breadcrumb for the item's area.
  areaLabel: string
  // The seller the item was bought from, "" for none, null when the sellers
  // could not be loaded (the cell stays empty with a note).
  sellerName?: string | null
  // Group currency: the estimated value is in it.
  groupCurrency: string
  // Purchase currency — `original_price` lives here.
  purchaseCurrency: string
  generatedDate: string
  // Names of the items the item's link fields point at (meta.linked_items).
  linkedItems?: Record<string, LinkedItemSummary>
}

export function ItemReport({
  commodity,
  imageFiles,
  imageSize,
  forPrint,
  areaLabel,
  sellerName = "",
  groupCurrency,
  purchaseCurrency,
  generatedDate,
  linkedItems,
}: ItemReportProps) {
  const { t } = useTranslation()
  const noValue = t("reports:insurance.noValue")
  const itemTypes = useItemTypeLookup()
  const typeLabel = itemTypes.get(commodity.type)?.label
  const status = warrantyStatus({ warranty_expires_at: commodity.warranty_expires_at })
  const wConfig = WARRANTY_STATUS_CONFIG[status]
  const WarrantyIcon = wConfig.icon
  const photos = filesToPhotos(imageFiles, imageSize)
  const subtitle = reportSubtitle(commodity)

  const purchasePrice = formatPrice(
    commodity.original_price,
    purchaseCurrency,
    noValue,
    formatCurrency
  )
  // The value every total uses: the current value, else the purchase price
  // in the group currency.
  const estimatedValue = formatPrice(
    commodityValue(commodity, groupCurrency),
    groupCurrency,
    noValue,
    formatCurrency
  )

  const customFields = useCustomFields().data ?? []
  const customValues = commodity.custom_fields as CustomFieldValues | undefined

  const details: { icon: LucideIcon; label: string; value: ReactNode; note?: string }[] = [
    {
      icon: Tag,
      label: t("reports:insurance.fields.type"),
      value: typeLabel || noValue,
    },
    {
      icon: Hash,
      label: t("reports:insurance.fields.serialNumber"),
      value: commodity.serial_number || noValue,
    },
    {
      icon: Calendar,
      label: t("reports:insurance.fields.purchaseDate"),
      value: commodity.purchase_date
        ? formatDate(commodity.purchase_date, { style: "long" })
        : noValue,
    },
    sellerName === null
      ? {
          icon: Store,
          label: t("reports:insurance.fields.seller"),
          value: "",
          note: t("reports:insurance.sellerUnavailable"),
        }
      : {
          icon: Store,
          label: t("reports:insurance.fields.seller"),
          value: sellerName || noValue,
        },
    {
      icon: MapPin,
      label: t("reports:insurance.fields.location"),
      value: areaLabel || noValue,
    },
    // The custom fields the item has a value for (#2803), in the group's
    // order. The mock has no custom fields; they take the rows' shape.
    ...customFields
      .filter((field) => hasValue(customValues, field.id))
      .map((field) => ({
        icon: ListPlus,
        label: field.name,
        value: (
          <CustomFieldValue
            field={field}
            raw={customValues?.[field.id]}
            linkedItems={linkedItems}
          />
        ),
      })),
  ]

  return (
    <div className="space-y-8" data-testid="report-item">
      {/* Header */}
      {/* The band bleeds to the sheet's edges, so its margins follow the
          sheet's padding. In a band narrower than 32rem, on a phone or on
          a tablet beside the sidebar, the Generated date moves under the
          title instead of squeezing it (#3293). */}
      <div className="@container -mx-5 -mt-6 bg-primary px-5 py-6 text-primary-foreground sm:-mx-10 sm:-mt-8 sm:px-10 sm:py-8 print:mx-0">
        <div className="flex flex-col gap-4 @lg:flex-row @lg:items-start @lg:justify-between @lg:gap-6">
          <div className="min-w-0">
            <div className="mb-3 flex items-center gap-2">
              <Package className="size-5 opacity-70" aria-hidden="true" />
              <span className="text-sm font-medium uppercase tracking-widest opacity-70">
                {t("reports:insurance.itemReportTitle")}
              </span>
            </div>
            <h1 className="text-2xl font-bold leading-tight tracking-tight [overflow-wrap:anywhere] sm:text-3xl">
              {brandedName(commodity)}
            </h1>
            {subtitle ? <p className="mt-1 text-sm opacity-70">{subtitle}</p> : null}
          </div>
          <div className="shrink-0 @lg:text-right" data-testid="report-generated">
            <div className="mb-1 text-xs uppercase tracking-widest opacity-70">
              {t("reports:insurance.generated")}
            </div>
            <div className="text-sm font-medium">{generatedDate}</div>
          </div>
        </div>
      </div>

      {/* Value cards. The columns follow the sheet's width, which the
          sidebar narrows on tablets, rather than the screen's. An amount
          keeps one line and shrinks with its card, so 9,999,999.99 with a
          currency code fits (#3293). */}
      <div className="@container">
        <div className="grid grid-cols-1 gap-3 @md:grid-cols-2 @md:gap-4">
          <div className="@container min-w-0 rounded-xl border border-border bg-muted/30 p-4 sm:p-5">
            <div className="mb-2 flex items-center gap-2">
              <DollarSign className="size-4 shrink-0 text-muted-foreground" aria-hidden="true" />
              <span className="text-xs font-semibold uppercase tracking-wide text-muted-foreground">
                {t("reports:insurance.cards.purchasePrice")}
              </span>
            </div>
            <p className={reportAmountClass}>{purchasePrice}</p>
            {commodity.purchase_date ? (
              <p className="mt-1 text-xs text-muted-foreground">
                {formatDate(commodity.purchase_date, { style: "long" })}
              </p>
            ) : null}
          </div>
          <div className="@container min-w-0 rounded-xl border border-border bg-muted/30 p-4 sm:p-5">
            <div className="mb-2 flex items-center gap-2">
              <DollarSign className="size-4 shrink-0 text-muted-foreground" aria-hidden="true" />
              <span className="text-xs font-semibold uppercase tracking-wide text-muted-foreground">
                {t("reports:insurance.cards.estimatedValue")}
              </span>
            </div>
            <p className={reportAmountClass}>{estimatedValue}</p>
            <p className="mt-1 text-xs text-muted-foreground">
              {t("reports:insurance.cards.estimatedValueHint")}
            </p>
          </div>
        </div>
      </div>

      {/* Details */}
      <div>
        <h2 className="mb-4 text-xs font-semibold uppercase tracking-widest text-muted-foreground">
          {t("reports:insurance.sections.itemDetails")}
        </h2>
        <div className="grid grid-cols-1 gap-y-4 sm:grid-cols-2 sm:gap-x-8">
          {details.map(({ icon: Icon, label, value, note }, i) => (
            <div key={i} className="flex min-w-0 items-start gap-3">
              <div className="mt-0.5 flex size-8 shrink-0 items-center justify-center rounded-lg bg-muted">
                <Icon className="size-3.5 text-muted-foreground" aria-hidden="true" />
              </div>
              <div className="min-w-0">
                <p className="text-xs text-muted-foreground">{label}</p>
                {value ? (
                  <p className="mt-0.5 text-sm font-medium [overflow-wrap:anywhere]">{value}</p>
                ) : null}
                {note ? <UnavailableNote text={note} /> : null}
              </div>
            </div>
          ))}
        </div>
      </div>

      <Separator />

      {/* Warranty */}
      <div>
        <h2 className="mb-4 text-xs font-semibold uppercase tracking-widest text-muted-foreground">
          {t("reports:insurance.sections.warranty")}
        </h2>
        <div
          className={cn("flex items-start gap-3 rounded-xl border border-border p-4", wConfig.bg)}
        >
          <div className="flex size-9 shrink-0 items-center justify-center rounded-lg border border-border bg-background">
            <WarrantyIcon className={cn("size-4", wConfig.text)} aria-hidden="true" />
          </div>
          <div className="min-w-0 flex-1">
            <div className="flex flex-wrap items-center gap-x-2 gap-y-0.5">
              <span className={cn("text-sm font-semibold", wConfig.text)}>
                {t(wConfig.i18nKey)}
              </span>
              {commodity.warranty_expires_at ? (
                <span className="text-xs text-muted-foreground">
                  {t("reports:insurance.warranty.expires", {
                    date: formatDate(commodity.warranty_expires_at, { style: "long" }),
                  })}
                </span>
              ) : null}
            </div>
            {commodity.warranty_notes ? (
              <p className="mt-1 text-sm text-muted-foreground">{commodity.warranty_notes}</p>
            ) : null}
          </div>
        </div>
      </div>

      {/* Photos */}
      {photos.length > 0 ? (
        <>
          <Separator />
          <PhotoSection photos={photos} imageSize={imageSize} forPrint={forPrint} />
        </>
      ) : null}

      {/* Notes */}
      {commodity.comments ? (
        <>
          <Separator />
          <div>
            <h2 className="mb-3 text-xs font-semibold uppercase tracking-widest text-muted-foreground">
              {t("reports:insurance.sections.notes")}
            </h2>
            <p className="rounded-xl border border-border bg-muted/30 px-4 py-3 text-sm leading-relaxed text-foreground whitespace-pre-wrap [overflow-wrap:anywhere]">
              {commodity.comments}
            </p>
          </div>
        </>
      ) : null}
    </div>
  )
}
