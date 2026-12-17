import { pageHeading } from "@/components/ui/dialog-focus"

// How long code that places the focus itself gets before the focus is
// recovered: Radix gives it back to a dialog's opener in a timeout once the
// dialog has gone, and a page focuses its own field or heading in an effect.
const SETTLE_MS = 60
// How long to wait for the next page to show its heading.
const HEADING_WAIT_MS = 3000
// How long after a press a focus that leaves for nowhere counts as taken
// off by the press.
const PRESS_MS = 500

function focusIsLost(doc: Document): boolean {
  const active = doc.activeElement
  return !active || active === doc.body
}

// focusPageHeadingWhenShown moves the focus to the heading of the page in
// the main landmark (pageHeading), waiting for a page that is still loading
// to show it. It gives up when something else takes the focus first or
// after a few seconds. Returns a function that stops waiting.
export function focusPageHeadingWhenShown(doc: Document = document): () => void {
  let done = false
  const stop = () => {
    if (done) return
    done = true
    observer.disconnect()
    clearTimeout(timer)
    doc.removeEventListener("focusin", stop, true)
  }
  const attempt = () => {
    if (done) return
    if (!focusIsLost(doc)) {
      stop()
      return
    }
    const heading = pageHeading()
    if (!heading) return
    stop()
    heading.focus({ preventScroll: true })
  }
  const observer = new MutationObserver(attempt)
  observer.observe(doc.body, { childList: true, subtree: true })
  const timer = setTimeout(stop, HEADING_WAIT_MS)
  doc.addEventListener("focusin", stop, true)
  attempt()
  return stop
}

// installFocusRecovery handles the focus that an action drops on <body>, so
// that the next Tab does not start again at the top of the app and a screen
// reader is not left with nothing to say:
//
//   - The control that had the focus is removed (a page change, a wizard
//     step, a form replaced by what it saved). When nothing else places the
//     focus within a moment, the heading of the page takes it.
//   - The control is disabled while a request runs (a form locks itself
//     while it saves). It gets the focus back when it is enabled again, so
//     a refused save leaves the person in the field they were filling in.
//
// It works on the whole document, so every page gets it without opting in;
// a page that has a better place for the focus puts it there itself, and
// focus the person moved is never taken back. A control removed from a
// dialog is left to the dialog while it is on the page: an open one keeps
// the focus in itself, and a closing one gives it back to its opener once
// it has gone (dialog-focus.ts).
export function installFocusRecovery(doc: Document = document): () => void {
  // The control that has the focus, or had it until an action took it.
  let last: HTMLElement | null = null
  // `last` was disabled while it had the focus.
  let disabledWhileFocused = false
  // The dialog `last` is in.
  let dialog: Element | null = null
  let timer: ReturnType<typeof setTimeout> | undefined
  let stopWaiting: (() => void) | undefined

  const onFocusIn = (event: FocusEvent) => {
    last = event.target instanceof HTMLElement ? event.target : null
    disabledWhileFocused = false
    dialog = last?.closest('[role="dialog"],[role="alertdialog"]') ?? null
  }
  // Focus the person took off a control with a press on the page's
  // background is not given back. A focus lost any other way is: the
  // browser also takes it off a control disabled while a request runs,
  // and the control can be enabled again before anything looks at it.
  let pressedAt = -Infinity
  const onPointerDown = () => {
    pressedAt = performance.now()
  }
  const onFocusOut = (event: FocusEvent) => {
    if (event.relatedTarget || event.target !== last) return
    if (performance.now() - pressedAt < PRESS_MS) last = null
  }
  const observer = new MutationObserver(() => {
    const control = last
    if (!control) return
    if (control.isConnected && control.matches(":disabled")) {
      disabledWhileFocused = true
      return
    }
    if (!focusIsLost(doc)) return
    if (control.isConnected) {
      if (!disabledWhileFocused) return
      disabledWhileFocused = false
      control.focus({ preventScroll: true })
      return
    }
    if (dialog?.isConnected) return
    last = null
    dialog = null
    disabledWhileFocused = false
    clearTimeout(timer)
    timer = setTimeout(() => {
      if (!focusIsLost(doc)) return
      stopWaiting?.()
      stopWaiting = focusPageHeadingWhenShown(doc)
    }, SETTLE_MS)
  })

  doc.addEventListener("focusin", onFocusIn, true)
  doc.addEventListener("focusout", onFocusOut, true)
  doc.addEventListener("pointerdown", onPointerDown, true)
  observer.observe(doc.body, {
    childList: true,
    subtree: true,
    attributes: true,
    attributeFilter: ["disabled"],
  })
  return () => {
    doc.removeEventListener("focusin", onFocusIn, true)
    doc.removeEventListener("focusout", onFocusOut, true)
    doc.removeEventListener("pointerdown", onPointerDown, true)
    observer.disconnect()
    clearTimeout(timer)
    stopWaiting?.()
  }
}
