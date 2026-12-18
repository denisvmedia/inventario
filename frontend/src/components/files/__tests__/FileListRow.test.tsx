import { beforeAll, describe, expect, it, vi } from "vitest"
import { render } from "@testing-library/react"

import { FileListRow } from "@/components/files/FileListRow"
import type { FileEntity } from "@/features/files/api"
import { initI18n } from "@/i18n"

beforeAll(async () => {
  await initI18n({ lng: "en" })
})

function file(overrides: Partial<FileEntity>): FileEntity & { id: string } {
  return {
    id: "f1",
    title: "My file",
    path: "my-file",
    created_at: "2026-04-30T10:00:00Z",
    size_bytes: 2048,
    links: [{ entity_type: "commodity", entity_id: "c1", meta: "images" }],
    ...overrides,
  } as FileEntity & { id: string }
}

// One file per leading icon and category chip, which color their content
// from the config in features/files/constants.ts, with a colored, a muted
// and an unknown tag.
const TAGS = ["warranty", "backup", "kitchen"]
const FILES: [string, Partial<FileEntity>][] = [
  ["image", { category: "images", mime_type: "image/jpeg", tags: TAGS }],
  ["pdf", { category: "documents", mime_type: "application/pdf", tags: TAGS }],
  ["text", { category: "documents", mime_type: "text/plain", tags: TAGS }],
  ["invoice", { category: "documents", mime_type: "application/pdf", tags: ["invoice", ...TAGS] }],
  ["manual", { category: "documents", mime_type: "application/pdf", tags: ["manual", ...TAGS] }],
  ["archive", { category: "other", mime_type: "application/zip", tags: TAGS }],
  ["other", { category: "other", mime_type: "application/octet-stream", tags: TAGS }],
  ["uncategorized", { category: undefined, mime_type: "application/octet-stream", tags: TAGS }],
]

// A text-* class that sets a color other than the row's own.
const COLOR =
  /^text-(?!(xs|sm|base|lg|\d?xl|\[[^\]]*\]|left|center|right|current|inherit|accent-foreground)$)/
const FOLLOW = "in-data-[selected=true]:text-current"
const OPAQUE = /^bg-[a-z][\w-]*$/

const classesOf = (el: Element) => (el.getAttribute("class") ?? "").split(/\s+/)

// The elements of a selected row with the wrong color: content with a color
// of its own that keeps it on the accent, or content on an opaque tile that
// follows the row's dark text onto the tile.
function misplaced(row: Element): string[] {
  return [...row.querySelectorAll("*")].flatMap((el) => {
    const classes = classesOf(el)
    if (!classes.some((c) => COLOR.test(c))) return []
    let onTile = false
    for (let p = el.parentElement; p && p !== row; p = p.parentElement) {
      onTile ||= classesOf(p).some((c) => OPAQUE.test(c))
    }
    return onTile === classes.includes(FOLLOW)
      ? [`<${el.tagName.toLowerCase()} class="${el.getAttribute("class")}">`]
      : []
  })
}

describe("<FileListRow />", () => {
  // #3347: a selected row sits on the accent, where muted text is 1.28:1 and
  // the category and tag colors 1.0:1 to 1.4:1 in dark mode. Its content
  // takes the row's accent-foreground; content on an opaque tile keeps its
  // own color. token-contrast.test.ts measures the pairs.
  it.each(FILES)("a selected %s row lets its content follow the accent", (_, overrides) => {
    const { container } = render(
      <FileListRow file={file(overrides)} selected onToggleSelect={vi.fn()} onOpen={vi.fn()} />
    )
    const rows = container.querySelectorAll('[data-selected="true"]')
    expect(rows).toHaveLength(2)
    for (const row of rows) {
      expect(row).toHaveClass("data-[selected=true]:bg-accent")
      expect(row).toHaveClass("data-[selected=true]:text-accent-foreground")
      expect(misplaced(row)).toEqual([])
    }
  })

  // #3352: the focus rings and the checked checkbox of a selected row take
  // the row's accent-foreground, where the ring color is 1.01:1 in dark mode
  // and the checkbox's dark primary fill 1.75:1. The desktop row draws its
  // button's ring inset, so the button draws none. token-contrast.test.ts
  // measures the pairs.
  it("a selected row draws its focus rings and checkbox in the row's text color", () => {
    const { container } = render(
      <FileListRow
        file={file({ category: "images", mime_type: "image/jpeg" })}
        selected
        onToggleSelect={vi.fn()}
        onOpen={vi.fn()}
      />
    )
    const [desktop, mobile] = container.querySelectorAll('[data-selected="true"]')
    expect(desktop).toHaveClass(
      "ring-ring",
      "ring-inset",
      "has-[>button:not([role=checkbox]):focus-visible]:ring-2",
      "data-[selected=true]:ring-accent-foreground"
    )
    const desktopButton = desktop.querySelector(':scope > button:not([role="checkbox"])')
    expect(classesOf(desktopButton!).filter((c) => c.includes("ring"))).toEqual([])
    expect(mobile.querySelector(':scope > button:not([role="checkbox"])')).toHaveClass(
      "ring-ring",
      "focus-visible:ring-2",
      "in-data-[selected=true]:ring-accent-foreground"
    )
    const boxes = container.querySelectorAll('[data-slot="checkbox"]')
    expect(boxes).toHaveLength(2)
    for (const box of boxes) {
      expect(box).toHaveAttribute("data-state", "checked")
      expect(box).toHaveClass(
        "focus-visible:ring-accent-foreground",
        "focus-visible:ring-offset-2",
        "focus-visible:ring-offset-accent",
        "dark:data-[state=checked]:bg-accent-foreground",
        "dark:data-[state=checked]:border-accent-foreground",
        "dark:data-[state=checked]:text-primary"
      )
      // The row's classes replace the primitive's, not just follow them.
      expect(box).not.toHaveClass(
        "focus-visible:ring-ring/50",
        "dark:data-[state=checked]:bg-primary"
      )
    }
  })

  it("an unselected row keeps the checkbox of the primitive", () => {
    const { container } = render(
      <FileListRow
        file={file({ category: "images", mime_type: "image/jpeg" })}
        onToggleSelect={vi.fn()}
        onOpen={vi.fn()}
      />
    )
    for (const box of container.querySelectorAll('[data-slot="checkbox"]')) {
      expect(box).toHaveClass("focus-visible:ring-ring/50", "dark:data-[state=checked]:bg-primary")
      expect(classesOf(box).filter((c) => c.includes("accent"))).toEqual([])
    }
  })

  it("an unselected row stays off the accent and hovers on muted", () => {
    const { container } = render(
      <FileListRow file={file({ category: "images", mime_type: "image/jpeg" })} onOpen={vi.fn()} />
    )
    const rows = container.querySelectorAll('[data-selected="false"]')
    expect(rows).toHaveLength(2)
    expect(rows[0]).toHaveClass("hover:bg-muted/40")
    expect(rows[1]).toHaveClass("active:bg-muted/40")
  })
})
