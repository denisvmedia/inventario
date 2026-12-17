import { createContext, useLayoutEffect } from "react"
import type { Location } from "react-router-dom"

export const ItemBackdropContext = createContext(false)

interface ReturnPoint {
  item?: string
  pageTop: number
  mainTop: number
}

// The collection and detail views may be unmounted while another page is
// open. Keep the point on the originating history entry (including across
// reloads) without serializing filters or other item data a second time.
export function useItemReturn(location: Location) {
  const preview = Boolean((location.state as { background?: Location } | null)?.background)
  useLayoutEffect(() => {
    // Start new pages at the heading. Switching tabs stays in place.
    if (!preview && /\/commodities\/[^/]+(?:\/edit)?\/?$/.test(location.pathname)) {
      if (window.scrollY) window.scrollTo(0, 0)
    }
  }, [location.pathname, preview])

  useLayoutEffect(() => {
    function remember(event: MouseEvent) {
      if (event.button || event.altKey || event.ctrlKey || event.shiftKey || event.metaKey) return
      if (!(event.target instanceof Element)) return
      const link = event.target.closest("a[href], [data-item-edit]")
      if (!link || link.closest('[data-slot="sheet-content"]')) return
      const item = link.closest<HTMLElement>("[data-commodity-id]")?.dataset.commodityId
      if (!item && !link.hasAttribute("data-item-edit")) return
      // Like the mobile dialog marker, the point belongs beside the
      // router's state. It disappears when this entry is replaced.
      window.history.replaceState(
        {
          ...window.history.state,
          itemReturn: {
            item,
            pageTop: window.scrollY,
            mainTop: link.closest("main")?.scrollTop ?? 0,
          },
        },
        ""
      )
    }
    document.addEventListener("click", remember, true)
    const point: ReturnPoint | undefined = window.history.state?.itemReturn
    let observer: MutationObserver | undefined
    let frame: number | undefined
    let timeout: number | undefined
    if (point) {
      const { item, pageTop, mainTop } = point
      function restore() {
        const row = item && document.querySelector('[data-commodity-id="' + CSS.escape(item) + '"]')
        const target = row || document.querySelector("[data-commodity-id]")
        const control = item
          ? (target?.querySelector<HTMLElement>("a[data-commodity-preview]") ??
            target?.querySelector<HTMLElement>("a[href]"))
          : document.querySelector<HTMLElement>("[data-item-edit]")
        if (!control) return
        observer?.disconnect()
        frame = requestAnimationFrame(() => {
          control.focus({ preventScroll: true })
          const main = control.closest("main")
          if (main) main.scrollTop = mainTop
          window.scrollTo(0, pageTop)
        })
      }
      // Lazy routes may resolve after this layout effect. Stop waiting on
      // navigation or when a changed filter has left the list empty.
      observer = new MutationObserver(restore)
      observer.observe(document.body, { childList: true, subtree: true })
      timeout = window.setTimeout(() => observer?.disconnect(), 5000)
      restore()
    }
    return () => {
      document.removeEventListener("click", remember, true)
      observer?.disconnect()
      if (frame !== undefined) cancelAnimationFrame(frame)
      window.clearTimeout(timeout)
    }
  }, [location.key, location.pathname])
}
