import { ArrowUpRight } from "lucide-react"
import { useTranslation } from "react-i18next"
import { Link, useLocation } from "react-router-dom"

import { Button } from "@/components/ui/button"
import { cn } from "@/lib/utils"

interface ItemLinkProps {
  href: string
  name?: string
}

// Both destinations have a real item URL, including ?from=. Only a plain
// activation of the preview link carries the background location. Native
// new-tab, copy-link and modifier clicks all get the standalone page.
export function CommodityPreviewLink({ href, name, row }: ItemLinkProps & { row?: boolean }) {
  const { t } = useTranslation()
  const location = useLocation()
  const label = t("commodities:list.quickView", { name: name ?? "" })
  return (
    <Link
      to={href}
      state={{ background: location }}
      aria-label={label}
      title={label}
      className={cn(
        "absolute inset-0 focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-ring",
        !row && "rounded-xl"
      )}
      data-testid={row ? "commodity-row-link" : "commodity-card-link"}
      data-commodity-preview=""
    />
  )
}

export function CommodityPageLink({ href, name, photo }: ItemLinkProps & { photo?: boolean }) {
  const { t } = useTranslation()
  const label = t("commodities:list.fullPage", { name: name ?? "" })
  return (
    <Button
      asChild
      size="sm"
      variant={photo ? "outline" : "ghost"}
      className={cn(
        "pointer-events-auto z-10 h-9 gap-1 px-1.5 text-xs",
        photo ? "absolute top-2 right-2 bg-background dark:bg-background" : "relative"
      )}
    >
      <Link
        to={href}
        state={{ fromCollection: true }}
        aria-label={label}
        title={label}
        data-testid="commodity-page-link"
      >
        {t("commodities:list.details")}
        <ArrowUpRight aria-hidden="true" className="size-3.5" />
      </Link>
    </Button>
  )
}
