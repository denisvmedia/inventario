import { pageHeading } from "@/components/ui/dialog-focus"

// Radix's focus scopes (dialogs, sheets, drawers, menus, popovers, selects)
// dispatch these events on their content: the first when the content takes
// the focus, the second once the content has gone, from a timeout, right
// before Radix gives the focus back to what had it. A scope whose content
// has left the page and that has not dispatched the second yet is still
// closing. The events do not bubble, so a capture listener on the document
// sees the first, and a listener on the content the second.
export const SCOPE_MOUNT_EVENT = "focusScope.autoFocusOnMount"
export const SCOPE_UNMOUNT_EVENT = "focusScope.autoFocusOnUnmount"
// How long a scope may take to report its close. React runs the cleanup
// that schedules Radix's timeout in a task of its own after the commit that
// removed the content, so a long task can delay it. A scope that never
// reports is not waited for again.
const SCOPE_CLOSE_LIMIT_MS = 2000
// How long to wait for the next page to show its heading.
const HEADING_WAIT_MS = 3000
// How long after a press a focus that leaves for nowhere counts as taken
// off by the press.
const PRESS_MS = 500
// What pageChanged() dispatches on the document for installFocusRecovery.
const PAGE_CHANGE_EVENT = "inventario:pagechange"

// The id of a shell's main region: the page, without the sidebar, the top
// bar and the banners. The skip link moves the focus there, and a page
// change moves it off a control outside it.
export const MAIN_CONTENT_ID = "main-content"

function focusIsLost(doc: Document): boolean {
  const active = doc.activeElement
  return !active || active === doc.body
}

// keyboardFocused reports whether the focused control shows keyboard focus:
// a control pressed with the keyboard, not with a pointer or a tap. A form
// moves the focus on to its next field only then, since focusing a field
// on a phone opens the on-screen keyboard over the form.
export function keyboardFocused(): boolean {
  const active = document.activeElement
  try {
    return active instanceof HTMLElement && active.matches(":focus-visible")
  } catch {
    // A DOM without :focus-visible (jsdom).
    return false
  }
}

// currentPage is the page the app shows, for a control that closes a menu
// or a palette as it opens another page: the focus then goes to the new
// page's heading (focusPageHeadingWhenShown), not back to the opener.
export function currentPage(): string {
  return window.location.pathname + window.location.search
}

// focusMainContent moves the focus to the start of the main region, for the
// skip link: the next Tab goes to the first control of the page, which is a
// back link or a breadcrumb on some pages, not the heading. The region is
// focusable only until it loses the focus; one that stayed focusable would
// take the focus from every click on the page's background.
export function focusMainContent(doc: Document = document): void {
  const main = doc.getElementById(MAIN_CONTENT_ID)
  if (!main) return
  if (!main.hasAttribute("tabindex")) {
    main.setAttribute("tabindex", "-1")
    main.addEventListener("blur", () => main.removeAttribute("tabindex"), { once: true })
  }
  main.focus()
}

// focusPageHeadingWhenShown moves the focus to the heading of the page in
// the main landmark (pageHeading), waiting for a page that is still loading
// to show it. The focus moves only from <body>, or from `from` while it
// still has it. It gives up when something else takes the focus first or
// after a few seconds. Returns a function that stops waiting.
export function focusPageHeadingWhenShown(
  doc: Document = document,
  from: Element | null = null
): () => void {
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
    if (!focusIsLost(doc) && doc.activeElement !== from) {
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

// pageChanged tells installFocusRecovery that a shell shows another page
// (usePageChangeFocus).
export function pageChanged(doc: Document = document): void {
  doc.dispatchEvent(new Event(PAGE_CHANGE_EVENT))
}

// installFocusRecovery handles the focus that an action drops on <body>, so
// that the next Tab does not start again at the top of the app and a screen
// reader is not left with nothing to say:
//
//   - The control that had the focus is removed (a page change, a wizard
//     step, a form replaced by what it saved). When nothing else places the
//     focus, the heading of the page takes it.
//   - The control is disabled while a request runs (a form locks itself
//     while it saves). It gets the focus back when it is enabled again, so
//     a refused save leaves the person in the field they were filling in.
//   - A shell shows another page (pageChanged) while the focus stays on a
//     control of the shell: a sidebar link, a link of a section's own
//     navigation, a top bar control, or the button of a menu whose item
//     opened the page. The new page's heading takes the focus, so a screen
//     reader names the page and Tab goes on in it. A focus in a menu or a
//     dialog is looked at once the menu or dialog has closed; the command
//     palette and the phone's menu send it to the heading themselves.
//
// It works on the whole document, so every page gets it without opting in;
// a page that has a better place for the focus puts it there itself, and
// focus the person moved is never taken back. A control removed from a
// dialog is left to the dialog while it is on the page: an open one keeps
// the focus in itself. A closing one, like any Radix focus scope, gives it
// back to its opener once it has gone (dialog-focus.ts), so the recovery
// waits for every scope that is closing to have done that. It also lets the
// task that removed the control end first, since a page focuses its own
// field or heading in an effect.
export function installFocusRecovery(doc: Document = document): () => void {
  // The control that has the focus, or had it until an action took it.
  let last: HTMLElement | null = null
  // `last` was disabled while it had the focus.
  let disabledWhileFocused = false
  // The dialog `last` is in.
  let dialog: Element | null = null
  // The content of the focus scopes on the page or still closing.
  const scopes = new Set<Element>()
  // A recovery is due: a removed control dropped the focus.
  let pending = false
  let closeLimit = 0
  let timer: ReturnType<typeof setTimeout> | undefined
  let stopWaiting: (() => void) | undefined

  const closing = () => [...scopes].filter((scope) => !scope.isConnected)
  const cancel = () => {
    pending = false
    clearTimeout(timer)
  }
  const recover = () => {
    if (!pending) return
    clearTimeout(timer)
    if (!focusIsLost(doc)) {
      pending = false
      return
    }
    const stillClosing = closing()
    if (stillClosing.length > 0) {
      const left = closeLimit - performance.now()
      // The scope's close comes back through onScopeUnmount; the limit only
      // covers one that never does.
      if (left > 0) {
        timer = setTimeout(recover, left)
        return
      }
      for (const scope of stillClosing) scopes.delete(scope)
    }
    pending = false
    stopWaiting?.()
    stopWaiting = focusPageHeadingWhenShown(doc)
  }

  // The time until which a page change waits for focus scopes to close; 0
  // when no page change is due.
  let pageChangeLimit = 0
  let pageTimer: ReturnType<typeof setTimeout> | undefined
  // The focus is on a control the new page did not bring: outside the main
  // region, or in a navigation landmark inside it, such as the back
  // office's section links. Anything else in the region belongs to the page.
  const leftOnShell = (el: Element) => {
    const main = doc.getElementById(MAIN_CONTENT_ID)
    if (!main) return false
    return !main.contains(el) || (el !== main && el.closest("nav") !== null)
  }
  const settlePageChange = () => {
    if (!pageChangeLimit) return
    clearTimeout(pageTimer)
    const active = doc.activeElement
    const inScope =
      active instanceof Element &&
      [...scopes].some((scope) => scope.isConnected && scope.contains(active))
    // A menu that opened the page gives the focus back to its button once
    // it has gone; a dialog places it itself.
    const left = pageChangeLimit - performance.now()
    const stillClosing = closing()
    if ((inScope || stillClosing.length > 0) && left > 0) {
      pageTimer = setTimeout(settlePageChange, left)
      return
    }
    // A scope that never reported its close is not waited for again.
    for (const scope of stillClosing) scopes.delete(scope)
    pageChangeLimit = 0
    // A focus on <body> is the recovery's when a control was removed; a
    // scope that stayed open keeps its focus.
    if (inScope || !(active instanceof HTMLElement) || active === doc.body) return
    if (!leftOnShell(active)) return
    stopWaiting?.()
    stopWaiting = focusPageHeadingWhenShown(doc, active)
  }
  const onPageChange = () => {
    pageChangeLimit = performance.now() + SCOPE_CLOSE_LIMIT_MS
    clearTimeout(pageTimer)
    pageTimer = setTimeout(settlePageChange, 0)
  }

  const onScopeUnmount = (event: Event) => {
    const content = event.currentTarget
    // This listener runs before Radix's own, which places the focus after
    // it; look once that is done.
    setTimeout(() => {
      // A scope that took the focus again in the meantime stays.
      if (content instanceof Element && !content.isConnected) scopes.delete(content)
      recover()
      settlePageChange()
    }, 0)
  }
  const onScopeMount = (event: Event) => {
    const content = event.target
    if (!(content instanceof Element)) return
    scopes.add(content)
    content.addEventListener(SCOPE_UNMOUNT_EVENT, onScopeUnmount, { once: true })
  }
  const onFocusIn = (event: FocusEvent) => {
    last = event.target instanceof HTMLElement ? event.target : null
    disabledWhileFocused = false
    dialog = last?.closest('[role="dialog"],[role="alertdialog"]') ?? null
  }
  // Focus the person took off a control with a press on the page's
  // background is not given back. A focus lost any other way is: the
  // browser also takes it off a control disabled while a request runs,
  // and the control can be enabled again before anything looks at it. A
  // press on the focused control itself, as VoiceOver's VO+Space in
  // Safari makes it, does not take the focus off it.
  let pressedAt = -Infinity
  let pressedOn: Node | null = null
  const onPointerDown = (event: PointerEvent) => {
    pressedAt = performance.now()
    pressedOn = event.target instanceof Node ? event.target : null
    if (!focusIsLost(doc)) return
    // The focus is already off the control (the browser took it off a
    // disabled one), so no focusout says the press moved the person on.
    if (last && event.target instanceof Node && last.contains(event.target)) return
    last = null
    dialog = null
    disabledWhileFocused = false
    cancel()
  }
  const onFocusOut = (event: FocusEvent) => {
    if (!last || event.relatedTarget || event.target !== last) return
    if (pressedOn && last.contains(pressedOn)) return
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
    pending = true
    closeLimit = performance.now() + SCOPE_CLOSE_LIMIT_MS
    clearTimeout(timer)
    timer = setTimeout(recover, 0)
  })

  doc.addEventListener(SCOPE_MOUNT_EVENT, onScopeMount, true)
  doc.addEventListener("focusin", onFocusIn, true)
  doc.addEventListener("focusout", onFocusOut, true)
  doc.addEventListener("pointerdown", onPointerDown, true)
  doc.addEventListener(PAGE_CHANGE_EVENT, onPageChange)
  observer.observe(doc.body, {
    childList: true,
    subtree: true,
    attributes: true,
    attributeFilter: ["disabled"],
  })
  return () => {
    doc.removeEventListener(SCOPE_MOUNT_EVENT, onScopeMount, true)
    doc.removeEventListener("focusin", onFocusIn, true)
    doc.removeEventListener("focusout", onFocusOut, true)
    doc.removeEventListener("pointerdown", onPointerDown, true)
    doc.removeEventListener(PAGE_CHANGE_EVENT, onPageChange)
    observer.disconnect()
    cancel()
    pageChangeLimit = 0
    clearTimeout(pageTimer)
    stopWaiting?.()
  }
}
