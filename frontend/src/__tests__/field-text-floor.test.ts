import { readdirSync, readFileSync } from "node:fs"
import { join, relative } from "node:path"

import { describe, expect, it } from "vitest"

// Input and Textarea keep 16px text below `md` at every density, because iOS
// Safari zooms into a focused field with smaller text. A plain `text-sm` or
// `text-xs` from a caller replaces that floor (tailwind-merge keeps the last
// font size), so a field that needs smaller text sets it from `md` up.
const SRC = join(__dirname, "..")

function sourceFiles(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name)
    if (entry.isDirectory()) return entry.name === "__tests__" ? [] : sourceFiles(path)
    return entry.name.endsWith(".tsx") && !entry.name.includes(".test.") ? [path] : []
  })
}

describe("field text floor", () => {
  it("sets a smaller text size on an Input or Textarea only from md up", () => {
    const offenders: string[] = []
    for (const file of sourceFiles(SRC)) {
      const rel = relative(SRC, file)
      if (rel.startsWith(join("components", "ui"))) continue
      const text = readFileSync(file, "utf8")
      for (const match of text.matchAll(/<(Input|Textarea)\b[\s\S]*?\/?>/g)) {
        const className = /className=(\{[\s\S]*?\}|"[^"]*")/.exec(match[0])?.[1] ?? ""
        if (/(?<![\w:-])text-(xs|sm)\b/.test(className)) {
          const line = text.slice(0, match.index).split("\n").length
          offenders.push(`${rel}:${line}`)
        }
      }
    }
    expect(offenders).toEqual([])
  })
})
