import {
  useCallback,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type ComponentProps,
} from "react"
import { ChevronLeft, ChevronRight } from "lucide-react"
import { Tabs as TabsPrimitive } from "radix-ui"

import { cn } from "@/lib/utils"

// Room kept between a revealed tab and the strip's edge: the width of a
// scroll button, so the selected tab never sits under one.
const EDGE = 36

type ScrollableTabsListProps = ComponentProps<typeof TabsPrimitive.List> & {
  // The selected tab's value. The strip scrolls it into view whenever it
  // changes, including on the first render from a direct link.
  value: string
  "data-testid"?: string
}

// A row of underlined tabs that scrolls on its own when it is wider than
// its container, so the page around it never scrolls sideways (#3289).
// Place it in a <Tabs> root from @/components/ui/tabs: the Radix list
// moves between the tabs with the arrow keys, Home and End. A button over
// each end that has more tabs shows that more are there and pages the
// strip when clicked or tapped; keyboard and screen reader users reach
// every tab through the list itself.
export function ScrollableTabsList({
  value,
  className,
  children,
  onFocus,
  "data-testid": testId,
  ...props
}: ScrollableTabsListProps) {
  const viewport = useRef<HTMLDivElement>(null)
  const shown = useRef(false)
  const [more, setMore] = useState({ back: false, forward: false })

  const measure = useCallback(() => {
    const el = viewport.current
    if (!el) return
    const back = el.scrollLeft > 1
    const forward = el.scrollLeft + el.clientWidth < el.scrollWidth - 1
    setMore((prev) => (prev.back === back && prev.forward === forward ? prev : { back, forward }))
  }, [])

  // Scrolls only the strip. scrollIntoView would also scroll the page, the
  // main region or a sheet around it.
  const reveal = useCallback((tab: HTMLElement, smooth: boolean) => {
    const el = viewport.current
    if (!el) return
    const start = tab.getBoundingClientRect().left - el.getBoundingClientRect().left + el.scrollLeft
    const end = start + tab.offsetWidth
    let next = el.scrollLeft
    if (start - EDGE < next) next = start - EDGE
    else if (end + EDGE > next + el.clientWidth) next = end + EDGE - el.clientWidth
    next = Math.max(0, Math.min(next, el.scrollWidth - el.clientWidth))
    if (Math.abs(next - el.scrollLeft) < 1) return
    const reduced = window.matchMedia?.("(prefers-reduced-motion: reduce)").matches
    el.scrollTo({ left: next, behavior: smooth && !reduced ? "smooth" : "auto" })
  }, [])

  const revealSelected = useCallback(
    (smooth: boolean) => {
      const el = viewport.current
      if (!el) return
      const selected = el.querySelector<HTMLElement>('[role="tab"][data-state="active"]')
      if (selected) reveal(selected, smooth)
      measure()
    },
    [reveal, measure]
  )

  // Instantly on the first render (a direct link), smoothly afterwards.
  useLayoutEffect(() => {
    revealSelected(shown.current)
    shown.current = true
  }, [value, revealSelected])

  // Labels change width with the language, counts and fonts. One observer
  // for the life of the strip: a new one reports at once with the old
  // scroll position and would cut a smooth scroll short.
  useEffect(() => {
    const el = viewport.current
    if (!el || typeof ResizeObserver === "undefined") return
    const observer = new ResizeObserver(() => revealSelected(false))
    observer.observe(el)
    if (el.firstElementChild) observer.observe(el.firstElementChild)
    return () => observer.disconnect()
  }, [revealSelected])

  function page(direction: -1 | 1) {
    const el = viewport.current
    if (!el) return
    const reduced = window.matchMedia?.("(prefers-reduced-motion: reduce)").matches
    el.scrollBy({
      left: direction * Math.max(EDGE, el.clientWidth - 2 * EDGE),
      behavior: reduced ? "auto" : "smooth",
    })
  }

  return (
    <div className="relative min-w-0" data-slot="scrollable-tabs">
      <div
        ref={viewport}
        onScroll={measure}
        className="overflow-x-auto overscroll-x-contain [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
        data-slot="scrollable-tabs-viewport"
      >
        <TabsPrimitive.List
          data-slot="scrollable-tabs-list"
          data-testid={testId}
          className={cn("flex w-max min-w-full gap-1 border-b border-border", className)}
          onFocus={(event) => {
            onFocus?.(event)
            if (event.target.getAttribute("role") === "tab") reveal(event.target, true)
          }}
          {...props}
        >
          {children}
        </TabsPrimitive.List>
      </div>
      {/* Pointer shortcuts only: the tabs themselves stay reachable by
          keyboard and screen readers, so these are hidden from both and
          never take focus, which would fall to the page when one goes. */}
      {more.back ? (
        <button
          type="button"
          tabIndex={-1}
          aria-hidden="true"
          onMouseDown={(event) => event.preventDefault()}
          onClick={() => page(-1)}
          className="absolute top-0 bottom-px left-0 flex w-8 items-center justify-center bg-background text-muted-foreground hover:text-foreground"
          data-slot="scrollable-tabs-back"
          data-testid={testId ? `${testId}-scroll-back` : undefined}
        >
          <ChevronLeft className="size-4" />
        </button>
      ) : null}
      {more.forward ? (
        <button
          type="button"
          tabIndex={-1}
          aria-hidden="true"
          onMouseDown={(event) => event.preventDefault()}
          onClick={() => page(1)}
          className="absolute top-0 right-0 bottom-px flex w-8 items-center justify-center bg-background text-muted-foreground hover:text-foreground"
          data-slot="scrollable-tabs-forward"
          data-testid={testId ? `${testId}-scroll-forward` : undefined}
        >
          <ChevronRight className="size-4" />
        </button>
      ) : null}
    </div>
  )
}

// One tab of a ScrollableTabsList: the label with a primary underline
// when selected.
export function ScrollableTabsTrigger({
  className,
  ...props
}: ComponentProps<typeof TabsPrimitive.Trigger>) {
  return (
    <TabsPrimitive.Trigger
      data-slot="scrollable-tabs-trigger"
      className={cn(
        "-mb-px inline-flex shrink-0 items-center gap-1.5 rounded-t-md border-b-2 border-transparent px-3 py-2 text-sm whitespace-nowrap text-muted-foreground outline-none transition-colors hover:text-foreground focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-inset disabled:pointer-events-none disabled:opacity-50 data-[state=active]:border-primary data-[state=active]:text-foreground",
        className
      )}
      {...props}
    />
  )
}
