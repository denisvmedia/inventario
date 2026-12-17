import { useEffect, useRef } from "react"
import { useLocation } from "react-router-dom"

import { pageChanged } from "@/components/ui/focus-recovery"

// usePageChangeFocus tells the focus recovery (focus-recovery.ts) when the
// shell that calls it shows another page, so a focus left on a sidebar link
// or another control of the shell moves to the new page's heading.
//
// Only a new path is another page. A query string or a hash changes what
// the page shows (filters, a page of results, a tab), and the first page the
// shell shows is left alone, so the first Tab still reaches the skip link.
// The shell renders the page under a dialog route (router.tsx), and its
// location is that page's, so a dialog route opening or closing over the
// page is not a page change either.
export function usePageChangeFocus(): void {
  const { pathname } = useLocation()
  const shown = useRef(pathname)
  useEffect(() => {
    if (shown.current === pathname) return
    shown.current = pathname
    pageChanged()
  }, [pathname])
}
