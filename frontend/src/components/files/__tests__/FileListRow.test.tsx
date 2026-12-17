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
