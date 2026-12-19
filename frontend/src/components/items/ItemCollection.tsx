import {
  createContext,
  Fragment,
  useCallback,
  useContext,
  useId,
  useState,
  type ReactNode,
} from "react"
import { useTranslation } from "react-i18next"
import { Link } from "react-router-dom"
import { LayoutGrid, LayoutList, List, type LucideIcon } from "lucide-react"

import {
  CommodityPhotoGrid,
  CommodityPhotoGridSkeleton,
} from "@/components/items/CommodityPhotoCard"
import { PHOTO_CARD_IMAGE_SIZES } from "@/components/items/photoCardSizes"
import { Button } from "@/components/ui/button"
import { Card, CardContent, CardHeader } from "@/components/ui/card"
import { Separator } from "@/components/ui/separator"
import { Skeleton } from "@/components/ui/skeleton"
import type { CommodityCover } from "@/features/commodities/api"
import { CommodityThumb } from "@/features/commodities/CommodityThumb"
import { isItemViewMode, type ItemViewMode } from "@/features/commodities/viewMode"
import { useItemTypeLookup } from "@/features/itemTypes/hooks"
import { cn } from "@/lib/utils"

// The item collection draws a list of rows that each name one item in the
// three layouts of the Items list: photo cards, compact cards and a table.
// The Follow-up pages (Inbox, Upcoming, Warranties, Maintenance, Lent out,
// In service) use it; each page says what a row shows and keeps its own
// tabs, counts and actions around it.
//
// A page plugs in like this:
//
//   const [view, setView] = useStoredItemView(FOLLOW_UP_VIEW_MODE_KEYS.loans)
//   <PageHeader actions={<ItemViewToggle value={view} onChange={setView} testIdPrefix="lent" />} />
//   <ItemCollection
//     view={view} rows={rows} rowKey={(r) => r.id} testId="lent"
//     itemHeader={t("loans:list.headerItem")}
//     columns={[{ id: "borrower", header: t("loans:list.headerBorrower") }, ...]}
//     loading={list.isPending} empty={<PageEmpty />}
//     renderRow={(r) => <ItemCollectionRow entry={{ name, href, cover, type, details, status }} cells={[...]} />}
//   />
//
// `cells` fill the table's columns in order; `details` and `status` fill
// the cards. renderRow may return a component of the page's own, so a row
// can use hooks (the Inbox rows do), as long as it renders an
// ItemCollectionRow.

export function useItemViewModes(): { mode: ItemViewMode; label: string; Icon: LucideIcon }[] {
  const { t } = useTranslation()
  return [
    { mode: "grid", label: t("commodities:list.viewGrid"), Icon: LayoutGrid },
    { mode: "compact", label: t("commodities:list.viewCompact"), Icon: LayoutList },
    { mode: "list", label: t("commodities:list.viewList"), Icon: List },
  ]
}

interface ItemViewToggleProps {
  value: ItemViewMode
  onChange: (mode: ItemViewMode) => void
  // Each button's data-testid is `${testIdPrefix}-view-${mode}`.
  testIdPrefix: string
}

// The three layout buttons of the Items toolbar. Each is a toggle button
// named after its layout; the current one is pressed.
export function ItemViewToggleButtons({ value, onChange, testIdPrefix }: ItemViewToggleProps) {
  const modes = useItemViewModes()
  return modes.map(({ mode, label, Icon }) => (
    <Button
      key={mode}
      variant={value === mode ? "secondary" : "ghost"}
      size="icon"
      className="size-8"
      onClick={() => onChange(mode)}
      aria-label={label}
      aria-pressed={value === mode}
      title={label}
      data-testid={`${testIdPrefix}-view-${mode}`}
    >
      <Icon className="size-4" aria-hidden="true" />
    </Button>
  ))
}

// The layout buttons as one group named "Layout", for a page without the
// Items toolbar.
export function ItemViewToggle(props: ItemViewToggleProps) {
  const { t } = useTranslation()
  return (
    <div
      role="group"
      aria-label={t("commodities:list.layout")}
      className="flex items-center gap-1"
      data-testid={`${props.testIdPrefix}-view-toggle`}
    >
      <ItemViewToggleButtons {...props} />
    </div>
  )
}

// The layout picked on a page, kept on this device under the page's key.
// Without a stored choice (or without storage) the page opens with
// `fallback`.
export function useStoredItemView(
  storageKey: string,
  fallback: ItemViewMode = "grid"
): [ItemViewMode, (mode: ItemViewMode) => void] {
  const [view, setView] = useState<ItemViewMode>(() => {
    try {
      const raw = localStorage.getItem(storageKey)
      return isItemViewMode(raw) ? raw : fallback
    } catch {
      return fallback
    }
  })
  const pick = useCallback(
    (mode: ItemViewMode) => {
      setView(mode)
      try {
        localStorage.setItem(storageKey, mode)
      } catch {
        // Storage can be unavailable (private mode, blocked site data); the
        // choice then lasts until the page is left.
      }
    },
    [storageKey]
  )
  return [view, pick]
}

// The compact card grid: one column on a phone, up to four on a wide
// window, by the width the grid gets.
export function CompactCardGrid({
  children,
  ...rest
}: {
  children: ReactNode
  "data-testid"?: string
  "data-view"?: string
  role?: string
  "aria-label"?: string
}) {
  return (
    <div className="@container">
      <div
        className="grid grid-cols-1 gap-2 @2xl:grid-cols-2 @5xl:grid-cols-3 @7xl:grid-cols-4"
        {...rest}
      >
        {children}
      </div>
    </div>
  )
}

// Placeholders while the first rows load, in the shape of the layout.
export function ItemViewSkeleton({
  view,
  testId = "commodities-loading",
}: {
  view: ItemViewMode
  testId?: string
}) {
  if (view === "grid") return <CommodityPhotoGridSkeleton testId={testId} />
  if (view === "list") {
    return (
      <Card className="overflow-hidden p-0" data-testid={testId}>
        <ul>
          {Array.from({ length: 5 }).map((_, i) => (
            <li key={i}>
              {i > 0 ? <Separator /> : null}
              <div className="flex items-center gap-3 px-5 py-3.5">
                <Skeleton className="size-9 rounded-lg" />
                <div className="flex-1 space-y-1.5">
                  <Skeleton className="h-3 w-full max-w-40" />
                  <Skeleton className="h-3 w-full max-w-24" />
                </div>
                <Skeleton className="h-3 w-full max-w-20" />
              </div>
            </li>
          ))}
        </ul>
      </Card>
    )
  }
  return (
    <div className="grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-3" data-testid={testId}>
      {Array.from({ length: 6 }).map((_, i) => (
        <Card key={i}>
          <CardHeader>
            <Skeleton className="size-9 rounded-lg" />
            <Skeleton className="mt-2 h-4 w-32" />
            <Skeleton className="h-3 w-full max-w-24" />
          </CardHeader>
          <CardContent>
            <div className="flex justify-between">
              <Skeleton className="h-3 w-full max-w-20" />
              <Skeleton className="h-3 w-12" />
            </div>
          </CardContent>
        </Card>
      ))}
    </div>
  )
}

export interface ItemCollectionColumn {
  id: string
  header: ReactNode
  // Classes for the column's header and for each row's cell in it.
  className?: string
}

// What a row shows about its item.
export interface ItemEntry {
  // The item's name: the link text, the tooltip of a cut name.
  name: string
  // Shown instead of the name, for a name that needs markup.
  title?: ReactNode
  // A muted line under the name in the table's item cell, for a fact the
  // cards show among their details and the table has no column for, such
  // as the short name.
  subtitle?: ReactNode
  // Where the row leads. Without it the row is not a link.
  href?: string
  linkState?: unknown
  linkTestId?: string
  cover?: CommodityCover
  // The item type's slug, for its icon when there is no photo.
  type?: string
  // An icon that replaces the item type's, for a row that is not an item
  // yet (a draft, a batch of files).
  icon?: LucideIcon
  // The page's facts on the cards, one line each. With the status they
  // describe the card's link, so a list of links tells apart two cards of
  // the same item.
  details?: ReactNode[]
  // The row's state on the cards, under the facts.
  status?: ReactNode
  // Buttons that act on the row, in every layout.
  actions?: ReactNode
  testId?: string
  // Classes for the table row only.
  rowClassName?: string
}

interface CollectionContext {
  view: ItemViewMode
  testId: string
  columns: readonly ItemCollectionColumn[]
  actions: boolean
  typeIcon: (type?: string) => LucideIcon | undefined
}

const ItemCollectionContext = createContext<CollectionContext | null>(null)

interface ItemCollectionProps<Row> {
  view: ItemViewMode
  rows: readonly Row[]
  rowKey: (row: Row) => string
  // Returns the row's ItemCollectionRow, directly or from a component.
  renderRow: (row: Row) => ReactNode
  // The header of the table's first column, which shows the item.
  itemHeader: ReactNode
  // The table's other columns, in the order of each row's cells.
  columns: readonly ItemCollectionColumn[]
  // Adds a last column for each row's actions to the table.
  actions?: boolean
  // The collection is `${testId}-list` in every layout and the table
  // `${testId}-table`; placeholders are `${testId}-loading`.
  testId: string
  // The accessible name of the list of cards and of the table.
  label: string
  loading?: boolean
  // Shown when there are no rows.
  empty?: ReactNode
}

export function ItemCollection<Row>({
  view,
  rows,
  rowKey,
  renderRow,
  itemHeader,
  columns,
  actions = false,
  testId,
  label,
  loading = false,
  empty = null,
}: ItemCollectionProps<Row>) {
  const { t } = useTranslation()
  const itemTypes = useItemTypeLookup()
  if (loading) return <ItemViewSkeleton view={view} testId={`${testId}-loading`} />
  if (rows.length === 0) return <>{empty}</>
  const context: CollectionContext = {
    view,
    testId,
    columns,
    actions,
    typeIcon: (type) => itemTypes.get(type)?.Icon,
  }
  const items = rows.map((row) => <Fragment key={rowKey(row)}>{renderRow(row)}</Fragment>)
  let body: ReactNode
  if (view === "grid") {
    body = (
      <CommodityPhotoGrid role="list" aria-label={label}>
        {items}
      </CommodityPhotoGrid>
    )
  } else if (view === "compact") {
    body = (
      <CompactCardGrid role="list" aria-label={label}>
        {items}
      </CompactCardGrid>
    )
  } else {
    body = (
      <Card className="min-w-0">
        <CardContent>
          <div className="overflow-x-auto">
            <table className="w-full text-sm" data-testid={`${testId}-table`} aria-label={label}>
              <thead className="text-left text-xs text-muted-foreground">
                <tr>
                  <th className="px-2 py-2 font-medium">{itemHeader}</th>
                  {columns.map((c) => (
                    <th key={c.id} className={cn("px-2 py-2 font-medium", c.className)}>
                      {c.header}
                    </th>
                  ))}
                  {actions ? (
                    <th className="px-2 py-2 font-medium">
                      <span className="sr-only">{t("common:itemCollection.actions")}</span>
                    </th>
                  ) : null}
                </tr>
              </thead>
              <tbody>{items}</tbody>
            </table>
          </div>
        </CardContent>
      </Card>
    )
  }
  return (
    <ItemCollectionContext.Provider value={context}>
      <div className="min-w-0" data-testid={`${testId}-list`} data-view={view}>
        {body}
      </div>
    </ItemCollectionContext.Provider>
  )
}

// A fact on a card: a muted label, then the value.
export function ItemFact({ label, children }: { label: ReactNode; children: ReactNode }) {
  return (
    <>
      <span>{label}</span> <span className="text-foreground">{children}</span>
    </>
  )
}

// The row's name. On a card the link covers the whole card (its ::after
// stretches over it), so the card opens the row with one tab stop and the
// name as the link's text. The actions sit above it.
function EntryTitle({
  entry,
  stretched,
  describedBy,
}: {
  entry: ItemEntry
  stretched: boolean
  // The ids of the card's facts and status, which describe the link.
  describedBy?: string
}) {
  const label = entry.title ?? entry.name
  if (!entry.href) return <>{label}</>
  return (
    <Link
      to={entry.href}
      state={entry.linkState}
      aria-describedby={describedBy}
      data-testid={entry.linkTestId}
      className={
        stretched
          ? "after:absolute after:inset-0 after:rounded-xl focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:-outline-offset-2 focus-visible:after:outline-ring"
          : "font-medium wrap-anywhere hover:underline"
      }
    >
      {label}
    </Link>
  )
}

export function ItemCollectionRow({
  entry,
  cells = [],
}: {
  entry: ItemEntry
  // The table's cells after the item, in the order of the columns.
  cells?: ReactNode[]
}) {
  const ctx = useContext(ItemCollectionContext)
  const id = useId()
  if (!ctx) throw new Error("ItemCollectionRow must be rendered by ItemCollection")
  const icon = entry.icon ?? ctx.typeIcon(entry.type)
  const details = entry.details?.filter((line) => line != null && line !== false && line !== "")
  const detailsId = details?.length ? `${id}-details` : undefined
  const statusId = entry.status ? `${id}-status` : undefined
  const describedBy = [detailsId, statusId].filter(Boolean).join(" ") || undefined

  if (ctx.view === "list") {
    return (
      <tr
        className={cn("border-t border-border align-middle", entry.rowClassName)}
        data-testid={entry.testId}
      >
        <td className="px-2 py-2">
          <div className="flex min-w-40 items-center gap-2">
            <CommodityThumb
              cover={entry.cover}
              type={entry.type}
              icon={icon}
              name=""
              size={36}
              testId={`${ctx.testId}-thumb`}
            />
            <span className="min-w-0">
              <EntryTitle entry={entry} stretched={false} />
              {entry.subtitle ? (
                <span className="block text-xs wrap-anywhere text-muted-foreground">
                  {entry.subtitle}
                </span>
              ) : null}
            </span>
          </div>
        </td>
        {cells.map((cell, i) => (
          <td key={i} className={cn("px-2 py-2", ctx.columns[i]?.className)}>
            {cell}
          </td>
        ))}
        {ctx.actions ? (
          <td className="px-2 py-2">
            {entry.actions ? (
              <div className="flex items-center justify-end gap-2">{entry.actions}</div>
            ) : null}
          </td>
        ) : null}
      </tr>
    )
  }

  if (ctx.view === "compact") {
    return (
      <Card
        role="listitem"
        className={cn(
          "relative min-w-0 flex-row flex-wrap items-center gap-x-3 gap-y-2 p-2",
          entry.href && "transition-colors hover:bg-muted/50"
        )}
        data-testid={entry.testId}
        data-view="compact"
      >
        <CommodityThumb
          cover={entry.cover}
          type={entry.type}
          icon={icon}
          name=""
          size={44}
          testId={`${ctx.testId}-thumb`}
        />
        <div className="min-w-0 flex-1">
          <p className="truncate text-sm leading-tight font-semibold" title={entry.name}>
            <EntryTitle entry={entry} stretched describedBy={describedBy} />
          </p>
          {details?.length ? (
            <div id={detailsId}>
              {details.map((line, i) => (
                <p key={i} className="truncate text-xs text-muted-foreground">
                  {line}
                </p>
              ))}
            </div>
          ) : null}
        </div>
        {entry.status ? (
          <div id={statusId} className="flex max-w-full shrink-0 flex-col items-end gap-1 text-xs">
            {entry.status}
          </div>
        ) : null}
        {entry.actions ? (
          <div className="relative z-10 flex w-full flex-wrap items-center justify-end gap-2">
            {entry.actions}
          </div>
        ) : null}
      </Card>
    )
  }

  return (
    <Card
      role="listitem"
      className={cn(
        "relative min-w-0 gap-0 py-0",
        entry.href && "transition-all hover:-translate-y-0.5 hover:shadow-md"
      )}
      data-testid={entry.testId}
      data-view="grid"
    >
      <div className="relative aspect-[4/3] overflow-hidden rounded-t-xl border-b">
        <CommodityThumb
          fill
          cover={entry.cover}
          type={entry.type}
          icon={icon}
          name=""
          sizes={PHOTO_CARD_IMAGE_SIZES}
          className="rounded-none"
          testId={`${ctx.testId}-thumb`}
        />
      </div>
      <div className="flex flex-1 flex-col gap-1.5 p-3">
        <p className="truncate text-sm leading-tight font-semibold" title={entry.name}>
          <EntryTitle entry={entry} stretched describedBy={describedBy} />
        </p>
        {details?.length ? (
          <div id={detailsId} className="min-w-0 space-y-0.5 text-xs text-muted-foreground">
            {details.map((line, i) => (
              <p key={i} className="wrap-anywhere">
                {line}
              </p>
            ))}
          </div>
        ) : null}
        {entry.status ? (
          <div id={statusId} className="flex min-w-0 flex-wrap items-center gap-1 text-xs">
            {entry.status}
          </div>
        ) : null}
        {entry.actions ? (
          <div className="relative z-10 mt-auto flex flex-wrap items-center gap-2 pt-1">
            {entry.actions}
          </div>
        ) : null}
      </div>
    </Card>
  )
}
