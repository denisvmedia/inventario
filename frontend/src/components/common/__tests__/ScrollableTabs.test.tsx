import { useState } from "react"
import { afterEach, beforeEach, describe, expect, it, onTestFinished, vi } from "vitest"
import { act, fireEvent, screen, waitFor } from "@testing-library/react"
import userEvent from "@testing-library/user-event"

import { ScrollableTabsList, ScrollableTabsTrigger } from "@/components/common/ScrollableTabs"
import { Tabs, TabsContent } from "@/components/ui/tabs"
import { renderWithProviders } from "@/test/render"

const KEYS = ["details", "warranty", "files", "lend", "service", "supplies", "maintenance"]
const TAB_WIDTH = 100

// jsdom lays nothing out. Each tab is TAB_WIDTH wide, side by side, in a
// strip `width` px wide that scrolls through scrollTo and scrollBy. As in a
// browser, a smooth scroll lands a moment later, and a ResizeObserver
// reports each observed element once soon after observe().
function fakeLayout(width: number) {
  let left = 0
  let active = true
  const timers: ReturnType<typeof setTimeout>[] = []
  const viewport = () =>
    document.querySelector<HTMLElement>('[data-slot="scrollable-tabs-viewport"]')!
  const isViewport = (el: Element) => el === viewport()
  const tabIndex = (el: Element) => [...document.querySelectorAll('[role="tab"]')].indexOf(el)
  const content = KEYS.length * TAB_WIDTH
  const max = Math.max(0, content - width)
  const set = (next: number) => {
    if (!active) return
    left = Math.max(0, Math.min(next, max))
    fireEvent.scroll(viewport())
  }
  const move = (opts: ScrollToOptions, next: number) => {
    if (opts.behavior === "smooth") timers.push(setTimeout(() => set(next), 0))
    else set(next)
  }
  const spies = {
    scrollTo: vi.fn((opts: ScrollToOptions) => move(opts, opts.left ?? left)),
    scrollBy: vi.fn((opts: ScrollToOptions) => move(opts, left + (opts.left ?? 0))),
    scrollIntoView: vi.fn(),
  }
  const ResizeObserverBefore = window.ResizeObserver
  window.ResizeObserver = class {
    private connected = true
    private readonly callback: ResizeObserverCallback
    constructor(callback: ResizeObserverCallback) {
      this.callback = callback
    }
    observe() {
      queueMicrotask(() => {
        if (active && this.connected) act(() => this.callback([], this))
      })
    }
    unobserve() {}
    disconnect() {
      this.connected = false
    }
  }
  const restore = [
    stub(HTMLElement.prototype, "scrollWidth", function (this: Element) {
      return isViewport(this) ? content : 0
    }),
    stub(HTMLElement.prototype, "clientWidth", function (this: Element) {
      return isViewport(this) ? width : 0
    }),
    stub(HTMLElement.prototype, "offsetWidth", function (this: Element) {
      return tabIndex(this) >= 0 ? TAB_WIDTH : 0
    }),
    stub(Element.prototype, "scrollLeft", function (this: Element) {
      return isViewport(this) ? left : 0
    }),
  ]
  const rect = Element.prototype.getBoundingClientRect
  Element.prototype.getBoundingClientRect = function (this: Element) {
    const i = tabIndex(this)
    const x = i >= 0 ? i * TAB_WIDTH - left : 0
    return DOMRect.fromRect({ x, y: 0, width: i >= 0 ? TAB_WIDTH : width, height: 36 })
  }
  const proto = Element.prototype as unknown as Record<string, unknown>
  const originals = Object.keys(spies).map(
    (key) => [key, Object.getOwnPropertyDescriptor(proto, key)] as const
  )
  Object.assign(proto, spies)
  return {
    spies,
    scroll: set,
    get left() {
      return left
    },
    restore() {
      active = false
      timers.forEach(clearTimeout)
      window.ResizeObserver = ResizeObserverBefore
      restore.forEach((r) => r())
      Element.prototype.getBoundingClientRect = rect
      for (const [key, descriptor] of originals) {
        if (descriptor) Object.defineProperty(proto, key, descriptor)
        else delete proto[key]
      }
    },
  }
}

function stub(proto: object, key: string, get: (this: Element) => number) {
  const previous = Object.getOwnPropertyDescriptor(proto, key)
  Object.defineProperty(proto, key, { configurable: true, get })
  return () => {
    // jsdom defines most of these getters further up the prototype chain,
    // so the stub is often an own property that has to go away again.
    if (previous) Object.defineProperty(proto, key, previous)
    else delete (proto as Record<string, unknown>)[key]
  }
}

function Strip({
  initial = "details",
  onChange,
}: {
  initial?: string
  onChange?: (v: string) => void
}) {
  const [value, setValue] = useState(initial)
  return (
    <Tabs
      value={value}
      onValueChange={(v) => {
        setValue(v)
        onChange?.(v)
      }}
    >
      <ScrollableTabsList value={value} data-testid="strip">
        {KEYS.map((k) => (
          <ScrollableTabsTrigger key={k} value={k}>
            {k}
          </ScrollableTabsTrigger>
        ))}
      </ScrollableTabsList>
      <TabsContent value={value}>{value} panel</TabsContent>
    </Tabs>
  )
}

describe("<ScrollableTabsList /> (#3289)", () => {
  let layout: ReturnType<typeof fakeLayout> | null = null
  afterEach(() => {
    layout?.restore()
    layout = null
  })

  describe("wider than its container", () => {
    beforeEach(() => {
      layout = fakeLayout(300)
    })

    it("shows the way to more tabs and pages the strip itself", async () => {
      const user = userEvent.setup()
      renderWithProviders({ children: <Strip /> })
      const forward = await screen.findByTestId("strip-scroll-forward")
      expect(screen.queryByTestId("strip-scroll-back")).toBeNull()
      // The buttons are pointer shortcuts: the tabs stay the keyboard path.
      expect(forward).toHaveAttribute("aria-hidden", "true")
      expect(forward).toHaveAttribute("tabindex", "-1")

      await user.click(forward)
      expect(forward).not.toHaveFocus()
      expect(layout!.spies.scrollBy).toHaveBeenCalledWith(
        expect.objectContaining({ left: 300 - 72 })
      )
      expect(await screen.findByTestId("strip-scroll-back")).toBeInTheDocument()

      layout!.scroll(10_000)
      expect(await screen.findByTestId("strip-scroll-back")).toBeInTheDocument()
      expect(screen.queryByTestId("strip-scroll-forward")).toBeNull()
      expect(layout!.spies.scrollIntoView).not.toHaveBeenCalled()
    })

    it("reveals the selected tab from a direct link, clear of the scroll button", () => {
      renderWithProviders({ children: <Strip initial="maintenance" /> })
      // The last tab ends at 700: the strip scrolls to its end, 400.
      expect(layout!.left).toBe(400)
      expect(screen.getByRole("tab", { name: "maintenance" })).toHaveAttribute(
        "aria-selected",
        "true"
      )
      expect(screen.getByTestId("strip-scroll-back")).toBeInTheDocument()
    })

    it("moves through the tabs with the arrow keys, Home and End", async () => {
      const user = userEvent.setup()
      const onChange = vi.fn()
      renderWithProviders({ children: <Strip onChange={onChange} /> })
      await user.click(screen.getByRole("tab", { name: "details" }))
      await user.keyboard("{ArrowRight}")
      expect(screen.getByRole("tab", { name: "warranty" })).toHaveFocus()
      expect(onChange).toHaveBeenLastCalledWith("warranty")
      await user.keyboard("{End}")
      expect(screen.getByRole("tab", { name: "maintenance" })).toHaveFocus()
      expect(onChange).toHaveBeenLastCalledWith("maintenance")
      expect(screen.getByRole("tabpanel")).toHaveTextContent("maintenance panel")
      // Revealing the last tab scrolls only the strip.
      await waitFor(() => expect(layout!.left).toBe(400))
      layout!.spies.scrollTo.mockClear()
      await user.keyboard("{ArrowLeft}")
      // Supplies spans 500 to 600, inside the visible 400 to 700.
      expect(layout!.spies.scrollTo).not.toHaveBeenCalled()
      await user.keyboard("{Home}")
      expect(screen.getByRole("tab", { name: "details" })).toHaveFocus()
      await waitFor(() => expect(layout!.left).toBe(0))
      expect(layout!.spies.scrollIntoView).not.toHaveBeenCalled()
    })

    it.each([
      ["a key", async (user: ReturnType<typeof userEvent.setup>) => user.keyboard("{End}")],
      [
        "a tap",
        async (user: ReturnType<typeof userEvent.setup>) =>
          user.click(screen.getByRole("tab", { name: "maintenance" })),
      ],
    ])("scrolls smoothly to a tab chosen by %s, with no jump on top", async (_, choose) => {
      const user = userEvent.setup()
      renderWithProviders({ children: <Strip /> })
      await user.click(screen.getByRole("tab", { name: "details" }))
      layout!.spies.scrollTo.mockClear()
      await choose(user)
      await waitFor(() => expect(layout!.left).toBe(400))
      const behaviors = layout!.spies.scrollTo.mock.calls.map(([opts]) => opts.behavior)
      expect(behaviors).not.toHaveLength(0)
      expect(behaviors.every((behavior) => behavior === "smooth")).toBe(true)
    })

    it("scrolls without animation when the user prefers reduced motion", async () => {
      const media = vi.spyOn(window, "matchMedia").mockImplementation(
        (query: string) =>
          ({
            matches: query.includes("reduced-motion"),
            media: query,
            addEventListener: () => {},
            removeEventListener: () => {},
          }) as unknown as MediaQueryList
      )
      onTestFinished(() => media.mockRestore())
      const user = userEvent.setup()
      renderWithProviders({ children: <Strip /> })
      await user.click(screen.getByRole("tab", { name: "details" }))
      layout!.spies.scrollTo.mockClear()
      await user.keyboard("{End}")
      expect(layout!.left).toBe(400)
      const behaviors = layout!.spies.scrollTo.mock.calls.map(([opts]) => opts.behavior)
      expect(behaviors).not.toHaveLength(0)
      expect(behaviors.every((behavior) => behavior === "auto")).toBe(true)
    })
  })

  it("leaves jsdom as it found it", () => {
    const keys = ["scrollWidth", "clientWidth", "offsetWidth", "scrollLeft", "scrollTo"] as const
    const own = () =>
      [HTMLElement.prototype, Element.prototype].map((proto) =>
        keys.map((key) => Object.getOwnPropertyDescriptor(proto, key))
      )
    const before = own()
    const observer = window.ResizeObserver
    fakeLayout(300).restore()
    expect(own()).toEqual(before)
    expect(window.ResizeObserver).toBe(observer)
  })

  it("shows no scroll buttons when every tab fits", () => {
    layout = fakeLayout(900)
    renderWithProviders({ children: <Strip initial="maintenance" /> })
    expect(screen.getAllByRole("tab")).toHaveLength(KEYS.length)
    expect(screen.queryByTestId("strip-scroll-back")).toBeNull()
    expect(screen.queryByTestId("strip-scroll-forward")).toBeNull()
    expect(layout.left).toBe(0)
  })
})
