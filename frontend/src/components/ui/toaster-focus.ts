import { useEffect } from "react"

const LIST = "[data-sonner-toaster]"

// useToasterFocus keeps Tab moving through the toasts instead of trapping it.
//
// Sonner gives each toast tabIndex 0, so Tab reaches the toasts at the end of
// the page. It also gives the focus back to the element it came from as soon
// as the focus leaves the toasts. That suits its hotkey (Alt+T), which
// focuses the list itself: look at the toasts, then go back to where you
// were. For a toast reached with Tab it is a trap: Tab on the toast sends the
// focus back to the control before it, and the next Tab to the toast again,
// until the toast times out.
//
// For any way in other than the hotkey, Sonner is told that the focus came
// from nowhere (its focus event loses its relatedTarget), so it has nothing
// to give the focus back to, and the focus moves on from a toast as from any
// other control. When the toast that has the focus goes away (it times out,
// or its action ran), the focus goes back to the control it came from, which
// is what Sonner does for the hotkey.
export function useToasterFocus(): void {
  useEffect(() => {
    let cameFrom: HTMLElement | null = null
    let leaveTimer: ReturnType<typeof setTimeout> | undefined

    const observer = new MutationObserver(() => {
      const active = document.activeElement
      if (active && active !== document.body) return
      const target = cameFrom
      stop()
      if (target?.isConnected) target.focus({ preventScroll: true })
    })
    function stop() {
      cameFrom = null
      clearTimeout(leaveTimer)
      observer.disconnect()
    }

    const onFocusIn = (event: FocusEvent) => {
      const target = event.target
      const list = target instanceof Element ? target.closest(LIST) : null
      if (!list) {
        stop()
        return
      }
      const from = event.relatedTarget
      if (from instanceof Node && list.contains(from)) return
      stop()
      // The hotkey focuses the list itself; Sonner looks after that visit.
      if (target === list) return
      cameFrom = from instanceof HTMLElement ? from : null
      Object.defineProperty(event, "relatedTarget", { value: null, configurable: true })
      if (list.parentElement) {
        observer.observe(list.parentElement, { childList: true, subtree: true })
      }
    }
    // The focus leaves for nowhere: past the end of the page, or because
    // the toast that had it was removed. Only a toast that is gone sends it
    // back.
    const onFocusOut = (event: FocusEvent) => {
      const target = event.target
      if (!(target instanceof Element) || !target.closest(LIST) || event.relatedTarget) return
      clearTimeout(leaveTimer)
      leaveTimer = setTimeout(() => {
        if (target.isConnected) stop()
      }, 0)
    }

    document.addEventListener("focusin", onFocusIn, true)
    document.addEventListener("focusout", onFocusOut, true)
    return () => {
      document.removeEventListener("focusin", onFocusIn, true)
      document.removeEventListener("focusout", onFocusOut, true)
      stop()
    }
  }, [])
}
