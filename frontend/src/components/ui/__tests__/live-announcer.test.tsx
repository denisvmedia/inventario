import { afterEach, beforeEach, describe, expect, it, vi } from "vitest"
import { act, render, screen } from "@testing-library/react"

import {
  ANNOUNCE_KEEP_MS,
  ANNOUNCE_MAX_WAIT_MS,
  ANNOUNCE_SETTLE_MS,
  LiveAnnouncer,
  announce,
} from "@/components/ui/live-announcer"

function Page() {
  return (
    <>
      <button type="button">Add location</button>
      <button type="button">Add area</button>
      <LiveAnnouncer />
    </>
  )
}

const region = () => screen.getByTestId("live-announcer")
const button = (name: string) => screen.getByRole("button", { name })
const advance = (ms: number) =>
  act(() => {
    vi.advanceTimersByTime(ms)
  })
const say = (message: string) =>
  act(() => {
    announce(message)
  })
const focus = (el: HTMLElement) =>
  act(() => {
    el.focus()
  })

beforeEach(() => {
  vi.useFakeTimers()
})

afterEach(() => {
  vi.useRealTimers()
})

describe("<LiveAnnouncer />", () => {
  it("is a polite region on the page before anything is said in it", () => {
    render(<Page />)
    expect(region()).toHaveAttribute("role", "log")
    // Radix keeps elements with aria-live readable over a modal dialog.
    expect(region()).toHaveAttribute("aria-live", "polite")
    expect(region()).toHaveAttribute("aria-relevant", "additions")
    expect(region()).toBeEmptyDOMElement()
  })

  it("says a message once the focus has stayed put", () => {
    render(<Page />)
    focus(button("Add location"))
    say("Location created.")
    advance(ANNOUNCE_SETTLE_MS - 1)
    expect(region()).toBeEmptyDOMElement()
    advance(1)
    expect(region()).toHaveTextContent("Location created.")
  })

  it("waits for a focus that moves after the message", () => {
    render(<Page />)
    focus(button("Add location"))
    say("Area created.")
    advance(300)
    // The dialog has closed and given the focus back.
    focus(button("Add area"))
    advance(ANNOUNCE_SETTLE_MS - 1)
    expect(region()).toBeEmptyDOMElement()
    advance(1)
    expect(region()).toHaveTextContent("Area created.")
  })

  it("waits while the focus is on <body>, until it is placed", () => {
    render(<Page />)
    focus(button("Add location"))
    say("2 items updated.")
    act(() => button("Add location").blur())
    advance(ANNOUNCE_SETTLE_MS * 2)
    expect(region()).toBeEmptyDOMElement()
    focus(button("Add area"))
    advance(ANNOUNCE_SETTLE_MS)
    expect(region()).toHaveTextContent("2 items updated.")
  })

  it("does not wait longer than ANNOUNCE_MAX_WAIT_MS", () => {
    render(<Page />)
    focus(button("Add location"))
    say("Profile saved.")
    // The focus keeps moving, faster than it settles.
    let elapsed = 0
    for (let i = 1; elapsed + 400 < ANNOUNCE_MAX_WAIT_MS; i++) {
      advance(400)
      elapsed += 400
      focus(button(i % 2 === 0 ? "Add location" : "Add area"))
    }
    advance(ANNOUNCE_MAX_WAIT_MS - elapsed - 1)
    expect(region()).toBeEmptyDOMElement()
    advance(1)
    expect(region()).toHaveTextContent("Profile saved.")
  })

  it("says the same message twice as two messages, and lets them go", () => {
    render(<Page />)
    focus(button("Add location"))
    say("Item saved.")
    advance(ANNOUNCE_SETTLE_MS)
    say("Item saved.")
    advance(ANNOUNCE_SETTLE_MS)
    const said = Array.from(region().querySelectorAll("p"), (p) => p.textContent)
    expect(said).toEqual(["Item saved.", "Item saved."])
    advance(ANNOUNCE_KEEP_MS)
    expect(region()).toBeEmptyDOMElement()
  })

  it("says the messages that came while it waited together", () => {
    render(<Page />)
    focus(button("Add location"))
    say("Location created.")
    advance(200)
    say("  Area\n created. ")
    advance(ANNOUNCE_SETTLE_MS)
    const said = Array.from(region().querySelectorAll("p"), (p) => p.textContent)
    expect(said).toEqual(["Location created.", "Area created."])
  })

  it("ignores an empty message", () => {
    render(<Page />)
    focus(button("Add location"))
    say("   ")
    advance(ANNOUNCE_MAX_WAIT_MS)
    expect(region()).toBeEmptyDOMElement()
  })
})
