import { useEffect } from "react"
import { toast, type ToastT } from "sonner"

const LIST = "[data-sonner-toaster]"
const TOAST = "[data-sonner-toast]"

// press tells Sonner's toast list that a pointer press began or ended on
// it; Sonner pauses the timers of the list's toasts while it is pressed.
// The event stops at <body>, past React's listener: the document's own
// listeners would take it for a press outside an open popover or menu.
function press(list: Element, type: "pointerdown" | "pointerup"): void {
  const event = new Event(type, { bubbles: true })
  const body = list.ownerDocument.body
  const stop = (e: Event) => {
    if (e === event) e.stopPropagation()
  }
  body.addEventListener(type, stop)
  list.dispatchEvent(event)
  body.removeEventListener(type, stop)
}

// The text of a toast as Sonner shows it, or "" for one it renders from
// React elements.
function shownText(value: ToastT["title"] | ToastT["description"]): string {
  return typeof value === "string" || typeof value === "number" ? String(value) : ""
}

// The id of the toast `item` shows. Sonner does not put the id on the
// element, so the toast is found by its title and description. Toasts with
// the same text look the same, and the newest of them is taken.
function toastId(item: Element): string | number | undefined {
  const text = (part: string) => item.querySelector(`[data-${part}]`)?.textContent ?? ""
  const title = text("title")
  const description = text("description")
  if (!title && !description) return undefined
  const shown = toast.getToasts().filter((t): t is ToastT => !("dismiss" in t))
  return shown
    .reverse()
    .find((t) => shownText(t.title) === title && shownText(t.description) === description)?.id
}

// useToasterFocus makes the toasts work with the keyboard.
//
// Tab moves through the toasts instead of being trapped. Sonner gives each
// toast tabIndex 0, so Tab reaches the toasts at the end of the page. It
// also gives the focus back to the element it came from as soon as the
// focus leaves the toasts. That suits its hotkey (Alt+T), which focuses the
// list itself: look at the toasts, then go back to where you were. For a
// toast reached with Tab it is a trap: Tab on the toast sends the focus
// back to the control before it, and the next Tab to the toast again.
//
// For any way in other than the hotkey, Sonner is told that the focus came
// from nowhere (its focus event loses its relatedTarget), so it has nothing
// to give the focus back to, and the focus moves on from a toast as from any
// other control. When the toast that has the focus goes away (Escape, or
// its action ran), the focus goes back to the control it came from, which
// is what Sonner does for the hotkey.
//
// A toast does not time out while it or its action has the focus (WCAG
// 2.2.1, Timing Adjustable). Sonner pauses its timers on hover and while
// the list is pressed, not on focus, so the list is told that a press began
// while the focus is in one of its toasts, and that it ended once the focus
// has left them; the timers then go on with the time they had left. Escape
// on a toast dismisses it.
export function useToasterFocus(): void {
  useEffect(() => {
    let cameFrom: HTMLElement | null = null
    let leaveTimer: ReturnType<typeof setTimeout> | undefined
    // The list told that a press began, while a toast in it has the focus.
    let held: Element | null = null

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

    // The list goes on timing its toasts once the focus is not in one of
    // them that stays: it left, or the toast is being dismissed. A list
    // that has already gone took its pause with it.
    const holdObserver = new MutationObserver(() => releaseIfLeft())
    function hold(list: Element) {
      // Sent for every focus in a toast: a real press on the list since the
      // last one may have ended the pause.
      held = list
      press(list, "pointerdown")
      if (list.parentElement) {
        holdObserver.observe(list.parentElement, {
          childList: true,
          subtree: true,
          attributes: true,
          attributeFilter: ["data-removed"],
        })
      }
    }
    function release() {
      const list = held
      held = null
      holdObserver.disconnect()
      if (list?.isConnected) press(list, "pointerup")
    }
    function releaseIfLeft() {
      if (!held) return
      const item = document.activeElement?.closest(TOAST)
      if (item && held.contains(item) && item.getAttribute("data-removed") !== "true") return
      release()
    }

    const onFocusIn = (event: FocusEvent) => {
      const target = event.target
      const list = target instanceof Element ? target.closest(LIST) : null
      if (!list) {
        stop()
        release()
        return
      }
      if (target instanceof Element && target.closest(TOAST)) hold(list)
      else releaseIfLeft()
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
      if (held) setTimeout(releaseIfLeft, 0)
      if (!(target instanceof Element) || !target.closest(LIST) || event.relatedTarget) return
      clearTimeout(leaveTimer)
      leaveTimer = setTimeout(() => {
        if (target.isConnected) stop()
      }, 0)
    }
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key !== "Escape" || event.defaultPrevented) return
      const item = event.target instanceof Element ? event.target.closest(TOAST) : null
      if (!item?.closest(LIST)) return
      const id = toastId(item)
      if (id === undefined) return
      event.preventDefault()
      toast.dismiss(id)
    }

    document.addEventListener("focusin", onFocusIn, true)
    document.addEventListener("focusout", onFocusOut, true)
    document.addEventListener("keydown", onKeyDown)
    return () => {
      document.removeEventListener("focusin", onFocusIn, true)
      document.removeEventListener("focusout", onFocusOut, true)
      document.removeEventListener("keydown", onKeyDown)
      stop()
      release()
    }
  }, [])
}
