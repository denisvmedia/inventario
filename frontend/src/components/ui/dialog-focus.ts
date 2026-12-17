import * as React from "react"

type FocusHandlers = {
  onOpenAutoFocus?: (event: Event) => void
  onCloseAutoFocus?: (event: Event) => void
}

// The element to give the focus back to when a dialog closes: what had the
// focus when it opened. A dialog opened from a menu item gets the menu's
// trigger, since the item goes away with the menu.
function returnTarget(active: Element | null): HTMLElement | null {
  if (!(active instanceof HTMLElement) || active === document.body) return null
  const menu = active.closest<HTMLElement>("[role=menu]")
  if (!menu) return active
  const triggerId = menu.getAttribute("aria-labelledby")
  const trigger = triggerId ? document.getElementById(triggerId) : null
  return trigger instanceof HTMLElement ? trigger : null
}

// Something outside the dialog already has the focus, so it is not this
// dialog's to move. The handler runs once the dialog's content is gone, so
// a focus that was in the dialog is on <body> by then.
function focusPlacedElsewhere(): boolean {
  const active = document.activeElement
  return active instanceof HTMLElement && active !== document.body
}

// Focus handlers for a Radix dialog's content that give the focus back when
// it closes. DialogContent and SheetContent use them for every dialog and
// sheet; a caller's own handlers run first.
//
// Radix returns the focus to a `DialogTrigger`. A dialog opened from a plain
// button or a route has none, and the focus falls to <body>: a keyboard user
// starts again from the top of the page. These handlers remember what had the
// focus when the dialog opened and return there when it is still on the page.
// Otherwise Radix focuses the trigger, when there is one (Safari does not
// focus a button on click, so a trigger opened with the pointer is not what
// had the focus), and `fallback`, when given, takes the focus only when
// nothing did, without scrolling the page to it. A caller that sets the focus
// itself calls `preventDefault()` in its own `onCloseAutoFocus`.
//
// Nothing moves when something already has the focus: a dialog that opened
// while this one was closing, a page that focused its own heading, or a
// control the person moved to during the closing animation.
export function useDialogReturnFocus({
  onOpenAutoFocus,
  onCloseAutoFocus,
  fallback,
}: FocusHandlers & { fallback?: () => HTMLElement | null | undefined }) {
  const returnRef = React.useRef<HTMLElement | null>(null)

  return {
    onOpenAutoFocus: (event: Event) => {
      // Fires before the focus moves into the dialog.
      returnRef.current = returnTarget(document.activeElement)
      onOpenAutoFocus?.(event)
    },
    onCloseAutoFocus: (event: Event) => {
      onCloseAutoFocus?.(event)
      const recorded = returnRef.current
      returnRef.current = null
      if (event.defaultPrevented) return
      if (focusPlacedElsewhere()) {
        event.preventDefault()
        return
      }
      if (recorded?.isConnected) {
        event.preventDefault()
        recorded.focus()
        return
      }
      if (!fallback) return
      // Radix's own handler runs next and focuses the trigger, if any.
      queueMicrotask(() => {
        if (focusPlacedElsewhere()) return
        // The page stays where the person left it: a fallback near the top
        // must not scroll a long list back up.
        fallback()?.focus({ preventScroll: true })
      })
    },
  }
}

// pageHeading is the heading of the page in the main landmark, made
// focusable by script only, as a `fallback` for a dialog that closes onto a
// page with no control to return to: a screen reader names the page, and Tab
// goes on from there. Like the item page's name, the heading draws no focus
// outline: it is a place to start from, not a control.
export function pageHeading(): HTMLElement | null {
  const heading = document.querySelector<HTMLElement>("main h1")
  if (heading && !heading.hasAttribute("tabindex")) {
    heading.setAttribute("tabindex", "-1")
    heading.classList.add("outline-none")
  }
  return heading
}
