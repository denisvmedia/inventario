import { useMemo, type MouseEvent } from "react"
import { useTranslation } from "react-i18next"
import { useLocation } from "react-router-dom"

import {
  Pagination,
  PaginationContent,
  PaginationEllipsis,
  PaginationItem,
  PaginationLink,
  PaginationNext,
  PaginationPrevious,
} from "@/components/ui/pagination"

// Maximum numbered page links rendered before the list collapses to a
// windowed view with ellipses. 7 keeps the control to one line at the
// table's max width.
const MAX_PAGE_LINKS = 7

interface AdminPaginationProps {
  page: number
  totalPages: number
  total: number
  pageSize: number
  onPageChange: (page: number) => void
}

// Builds the visible page-number sequence. Short lists render every
// page; long lists window around the current page with `-1` sentinels
// standing in for ellipsis gaps (first + last always visible).
function buildPages(page: number, totalPages: number): number[] {
  if (totalPages <= MAX_PAGE_LINKS) {
    return Array.from({ length: totalPages }, (_, i) => i + 1)
  }
  const pages = new Set<number>([1, totalPages, page, page - 1, page + 1])
  const sorted = [...pages].filter((p) => p >= 1 && p <= totalPages).sort((a, b) => a - b)
  const out: number[] = []
  let prev = 0
  for (const p of sorted) {
    if (p - prev > 1) out.push(-1)
    out.push(p)
    prev = p
  }
  return out
}

// AdminPagination is the shared footer control for the paginated admin
// tables (tenants list, tenant-detail Users / Groups tabs). It wraps the
// shadcn <Pagination> primitive: a "showing X–Y of N" summary on the left
// and prev / numbered / next links on the right. Each link carries the
// address of its page, so it shows the hand cursor and opens in a new tab on
// a middle or modified click; a plain click goes through `onPageChange`,
// which persists the page in the URL.
export function AdminPagination({
  page,
  totalPages,
  total,
  pageSize,
  onPageChange,
}: AdminPaginationProps) {
  const { t } = useTranslation("admin")
  const pages = useMemo(() => buildPages(page, totalPages), [page, totalPages])
  const location = useLocation()

  function hrefFor(target: number): string {
    const params = new URLSearchParams(location.search)
    if (target <= 1) params.delete("page")
    else params.set("page", String(target))
    const search = params.toString()
    return search ? `${location.pathname}?${search}` : location.pathname
  }

  function follow(e: MouseEvent<HTMLAnchorElement>, target: number) {
    if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button !== 0) return
    e.preventDefault()
    onPageChange(target)
  }

  const from = total === 0 ? 0 : (page - 1) * pageSize + 1
  const to = Math.min(page * pageSize, total)

  return (
    <div className="flex items-center justify-between gap-4" data-testid="admin-pagination">
      <p className="text-xs text-muted-foreground">
        {t("pagination.showing", {
          from,
          to,
          total,
        })}
      </p>
      <Pagination className="mx-0 w-auto justify-end">
        <PaginationContent>
          <PaginationItem>
            <PaginationPrevious
              href={page <= 1 ? undefined : hrefFor(page - 1)}
              aria-label={t("pagination.previous")}
              label={t("pagination.previousLabel")}
              aria-disabled={page <= 1}
              tabIndex={page <= 1 ? -1 : undefined}
              onClick={(e) => {
                if (page > 1) follow(e, page - 1)
              }}
              className={page <= 1 ? "pointer-events-none opacity-50" : undefined}
            />
          </PaginationItem>
          {pages.map((p, i) =>
            p === -1 ? (
              <PaginationItem key={`gap-${i}`}>
                <PaginationEllipsis />
              </PaginationItem>
            ) : (
              <PaginationItem key={p}>
                <PaginationLink
                  href={hrefFor(p)}
                  isActive={p === page}
                  onClick={(e) => follow(e, p)}
                >
                  {p}
                </PaginationLink>
              </PaginationItem>
            )
          )}
          <PaginationItem>
            <PaginationNext
              href={page >= totalPages ? undefined : hrefFor(page + 1)}
              aria-label={t("pagination.next")}
              label={t("pagination.nextLabel")}
              aria-disabled={page >= totalPages}
              tabIndex={page >= totalPages ? -1 : undefined}
              onClick={(e) => {
                if (page < totalPages) follow(e, page + 1)
              }}
              className={page >= totalPages ? "pointer-events-none opacity-50" : undefined}
            />
          </PaginationItem>
        </PaginationContent>
      </Pagination>
    </div>
  )
}
