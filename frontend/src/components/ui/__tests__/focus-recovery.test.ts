import { afterEach, beforeEach, describe, expect, it } from "vitest"
import { waitFor } from "@testing-library/react"

import {
  focusMainContent,
  installFocusRecovery,
  pageChanged,
  SCOPE_MOUNT_EVENT,
  SCOPE_UNMOUNT_EVENT,
} from "@/components/ui/focus-recovery"

const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms))

describe("installFocusRecovery", () => {
  let stop: () => void

  beforeEach(() => {
    document.body.innerHTML =
      '<main><h1>Items</h1><button id="next">Next</button><button id="other">Other</button></main>'
    stop = installFocusRecovery()
  })

  afterEach(() => {
    stop()
    document.body.innerHTML = ""
  })

  const byId = (id: string) => document.getElementById(id) as HTMLElement

  it("gives the page heading the focus a removed control dropped", async () => {
    byId("next").focus()
    byId("next").remove()
    const heading = document.querySelector("h1")!
    await waitFor(() => expect(document.activeElement).toBe(heading))
    expect(heading).toHaveAttribute("tabindex", "-1")
    expect(heading).toHaveClass("outline-none")
  })

  it("waits for the next page to show its heading", async () => {
    document.querySelector("h1")!.remove()
    byId("next").focus()
    byId("next").remove()
    await wait(120)
    expect(document.activeElement).toBe(document.body)
    const heading = document.createElement("h1")
    heading.textContent = "Locations"
    document.querySelector("main")!.prepend(heading)
    await waitFor(() => expect(document.activeElement).toBe(heading))
  })

  it("leaves the focus where code put it", async () => {
    byId("next").focus()
    byId("next").remove()
    byId("other").focus()
    await wait(120)
    expect(document.activeElement).toBe(byId("other"))
  })

  it("does nothing when the focus leaves a control that stays", async () => {
    byId("next").focus()
    byId("next").blur()
    byId("other").remove()
    await wait(120)
    expect(document.activeElement).toBe(document.body)
  })

  it("leaves a control removed from a dialog to the dialog until it has gone", async () => {
    const dialog = document.createElement("div")
    dialog.setAttribute("role", "dialog")
    dialog.innerHTML = '<button id="reveal">Show coordinates</button>'
    document.body.append(dialog)
    byId("reveal").focus()
    // The dialog's content goes first, as it starts to close.
    byId("reveal").remove()
    await wait(120)
    expect(document.activeElement).toBe(document.body)
    // Once it has gone and nothing took the focus, the heading takes it.
    dialog.remove()
    await waitFor(() => expect(document.activeElement).toBe(document.querySelector("h1")))
  })

  // A dialog as Radix runs one: its content reports the focus scope when it
  // opens and, once it has gone, from a timeout, right before Radix gives
  // the focus back to the opener.
  function openScope(): HTMLElement {
    const dialog = document.createElement("div")
    dialog.setAttribute("role", "dialog")
    dialog.innerHTML = '<button id="save">Save</button>'
    document.body.append(dialog)
    dialog.dispatchEvent(new CustomEvent(SCOPE_MOUNT_EVENT, { cancelable: true }))
    byId("save").focus()
    return dialog
  }
  function reportClosed(dialog: HTMLElement, opener: HTMLElement) {
    dialog.dispatchEvent(new CustomEvent(SCOPE_UNMOUNT_EVENT, { cancelable: true }))
    opener.focus()
  }
  function watchHeading(): { focused: boolean } {
    const seen = { focused: false }
    document.querySelector("h1")!.addEventListener("focus", () => (seen.focused = true))
    return seen
  }

  it("leaves the focus to a dialog that gives it back in a timeout, as Radix does", async () => {
    const heading = watchHeading()
    const dialog = openScope()
    dialog.remove()
    setTimeout(() => reportClosed(dialog, byId("other")), 0)
    await waitFor(() => expect(byId("other")).toHaveFocus())
    await wait(120)
    expect(byId("other")).toHaveFocus()
    expect(heading.focused).toBe(false)
  })

  it("waits for a dialog whose close is reported late", async () => {
    // A long task can delay the effect cleanup that schedules Radix's
    // timeout well past the commit that removed the dialog.
    const heading = watchHeading()
    const dialog = openScope()
    dialog.remove()
    await wait(300)
    expect(document.activeElement).toBe(document.body)
    reportClosed(dialog, byId("other"))
    await wait(120)
    expect(byId("other")).toHaveFocus()
    expect(heading.focused).toBe(false)
  })

  it("gives the heading the focus a closed dialog did not place", async () => {
    const dialog = openScope()
    dialog.remove()
    await wait(20)
    dialog.dispatchEvent(new CustomEvent(SCOPE_UNMOUNT_EVENT, { cancelable: true }))
    await waitFor(() => expect(document.activeElement).toBe(document.querySelector("h1")))
  })

  it("stops waiting for a dialog that never reports its close", async () => {
    const heading = document.querySelector("h1")!
    openScope().remove()
    await wait(500)
    expect(document.activeElement).toBe(document.body)
    await waitFor(() => expect(document.activeElement).toBe(heading), { timeout: 3000 })
    // The next removed control does not wait for it again.
    byId("next").focus()
    byId("next").remove()
    await waitFor(() => expect(document.activeElement).toBe(heading), { timeout: 200 })
  })

  // jsdom keeps the focus on a disabled control, so these tests take it off
  // the way a browser does once the control is disabled.
  async function disable(el: HTMLElement) {
    el.setAttribute("disabled", "")
    await Promise.resolve()
    el.blur()
  }

  it("gives the focus back when the browser takes it off only after the request", async () => {
    // The browser can move the focus off a disabled control late, once the
    // control is enabled again; the dialog it is in then goes.
    const dialog = document.createElement("div")
    dialog.setAttribute("role", "dialog")
    dialog.innerHTML = '<button id="save">Save</button>'
    document.body.append(dialog)
    const save = byId("save")
    save.focus()
    save.setAttribute("disabled", "")
    await Promise.resolve()
    save.removeAttribute("disabled")
    save.blur()
    await wait(10)
    dialog.remove()
    await waitFor(() => expect(document.activeElement).toBe(document.querySelector("h1")))
  })

  it("gives the focus back to a control a request disabled", async () => {
    const field = byId("next")
    field.focus()
    await disable(field)
    expect(document.activeElement).toBe(document.body)
    field.removeAttribute("disabled")
    await waitFor(() => expect(document.activeElement).toBe(field))
  })

  it("leaves the focus where the person put it while the control was disabled", async () => {
    const field = byId("next")
    field.focus()
    await disable(field)
    byId("other").focus()
    field.removeAttribute("disabled")
    await wait(20)
    expect(document.activeElement).toBe(byId("other"))
  })

  it("does not give the focus back after a click on the background", async () => {
    const field = byId("next")
    field.focus()
    document.body.dispatchEvent(new Event("pointerdown", { bubbles: true }))
    field.blur()
    await wait(10)
    field.setAttribute("disabled", "")
    await Promise.resolve()
    field.removeAttribute("disabled")
    await wait(20)
    expect(document.activeElement).toBe(document.body)
  })

  it("gives the focus back after a press on the control itself (#3323)", async () => {
    // VoiceOver's VO+Space in Safari presses the focused button with a
    // simulated click; the save it starts disables the button.
    const field = byId("next")
    field.focus()
    field.dispatchEvent(new Event("pointerdown", { bubbles: true }))
    await disable(field)
    expect(document.activeElement).toBe(document.body)
    field.removeAttribute("disabled")
    await waitFor(() => expect(document.activeElement).toBe(field))
  })

  it("gives the heading the focus a pressed control dropped when it goes (#3323)", async () => {
    const field = byId("next")
    field.focus()
    field.dispatchEvent(new Event("pointerdown", { bubbles: true }))
    await disable(field)
    field.remove()
    await waitFor(() => expect(document.activeElement).toBe(document.querySelector("h1")))
  })

  it("does not give the focus back after a press while it is off the control", async () => {
    // The browser took the focus off the disabled control already, so no
    // focusout follows the press.
    const field = byId("next")
    field.focus()
    await disable(field)
    expect(document.activeElement).toBe(document.body)
    document.body.dispatchEvent(new Event("pointerdown", { bubbles: true }))
    field.removeAttribute("disabled")
    await wait(20)
    expect(document.activeElement).toBe(document.body)
  })
})

describe("a page change in a shell", () => {
  let stop: () => void

  beforeEach(() => {
    document.body.innerHTML = `
      <nav><a id="sidebar-link" href="/locations">Locations</a></nav>
      <button id="menu-button">Account</button>
      <main id="main-content">
        <nav><a id="section-link" href="/admin/users">Users</a></nav>
        <h1>Locations</h1>
        <button id="in-page">Add location</button>
      </main>`
    stop = installFocusRecovery()
  })

  afterEach(() => {
    stop()
    document.body.innerHTML = ""
  })

  const byId = (id: string) => document.getElementById(id) as HTMLElement
  const heading = () => document.querySelector("h1")!

  it("moves the focus from the sidebar link to the new page's heading", async () => {
    byId("sidebar-link").focus()
    pageChanged()
    await waitFor(() => expect(document.activeElement).toBe(heading()))
    expect(heading()).toHaveAttribute("tabindex", "-1")
  })

  it("waits for the new page to show its heading", async () => {
    heading().remove()
    byId("sidebar-link").focus()
    pageChanged()
    await wait(120)
    expect(byId("sidebar-link")).toHaveFocus()
    const next = document.createElement("h1")
    next.textContent = "Locations"
    byId("main-content").prepend(next)
    await waitFor(() => expect(document.activeElement).toBe(next))
  })

  it("moves the focus from a section link inside the main region", async () => {
    byId("section-link").focus()
    pageChanged()
    await waitFor(() => expect(document.activeElement).toBe(heading()))
  })

  it("leaves a focus the new page placed", async () => {
    byId("in-page").focus()
    pageChanged()
    await wait(120)
    expect(byId("in-page")).toHaveFocus()
  })

  it("leaves a focus on <body> alone", async () => {
    pageChanged()
    await wait(120)
    expect(document.activeElement).toBe(document.body)
  })

  it("stops when the person moves the focus first", async () => {
    heading().remove()
    byId("sidebar-link").focus()
    pageChanged()
    await wait(20)
    byId("menu-button").focus()
    const next = document.createElement("h1")
    byId("main-content").prepend(next)
    await wait(120)
    expect(byId("menu-button")).toHaveFocus()
  })

  it("does nothing for a page that was not changed", async () => {
    byId("sidebar-link").focus()
    await wait(120)
    expect(byId("sidebar-link")).toHaveFocus()
  })

  // A menu as Radix runs one: its item has the focus as the page changes,
  // and once the menu has gone Radix gives the focus back to its button.
  function openMenu(): HTMLElement {
    const menu = document.createElement("div")
    menu.setAttribute("role", "menu")
    menu.innerHTML = '<a id="menu-item" href="/settings" role="menuitem">Preferences</a>'
    document.body.append(menu)
    menu.dispatchEvent(new CustomEvent(SCOPE_MOUNT_EVENT, { cancelable: true }))
    byId("menu-item").focus()
    return menu
  }

  it("moves the focus on once a menu that opened the page gave it back to its button", async () => {
    const menu = openMenu()
    pageChanged()
    await wait(60)
    expect(byId("menu-item")).toHaveFocus()
    menu.remove()
    setTimeout(() => {
      menu.dispatchEvent(new CustomEvent(SCOPE_UNMOUNT_EVENT, { cancelable: true }))
      byId("menu-button").focus()
    }, 0)
    await waitFor(() => expect(document.activeElement).toBe(heading()))
  })

  it("leaves the focus a closing dialog placed in the page", async () => {
    const dialog = document.createElement("div")
    dialog.setAttribute("role", "dialog")
    dialog.innerHTML = '<button id="result">Locations</button>'
    document.body.append(dialog)
    dialog.dispatchEvent(new CustomEvent(SCOPE_MOUNT_EVENT, { cancelable: true }))
    byId("result").focus()
    pageChanged()
    dialog.remove()
    setTimeout(() => {
      dialog.dispatchEvent(new CustomEvent(SCOPE_UNMOUNT_EVENT, { cancelable: true }))
      byId("in-page").focus()
    }, 0)
    await wait(120)
    expect(byId("in-page")).toHaveFocus()
  })
})

describe("focusMainContent", () => {
  beforeEach(() => {
    document.body.innerHTML =
      '<a id="skip" href="#main-content">Skip</a><main id="main-content"><button id="first">Back</button></main>'
  })

  afterEach(() => {
    document.body.innerHTML = ""
  })

  it("focuses the main region until it loses the focus", () => {
    const main = document.getElementById("main-content")!
    document.getElementById("skip")!.focus()
    focusMainContent()
    expect(main).toHaveFocus()
    expect(main).toHaveAttribute("tabindex", "-1")
    document.getElementById("first")!.focus()
    // A region that stayed focusable would take the focus from every click
    // on the page's background.
    expect(main).not.toHaveAttribute("tabindex")
  })

  it("does nothing without a main region", () => {
    document.body.innerHTML = '<a id="skip" href="#main-content">Skip</a>'
    const skip = document.getElementById("skip")!
    skip.focus()
    focusMainContent()
    expect(skip).toHaveFocus()
  })
})
