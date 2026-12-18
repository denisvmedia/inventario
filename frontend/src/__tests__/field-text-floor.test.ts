import { readdirSync, readFileSync } from "node:fs"
import { join, relative } from "node:path"

import ts from "typescript"
import { describe, expect, it } from "vitest"

// Input and Textarea keep 16px text below `md` at every density, because iOS
// Safari zooms into a focused field with smaller text. A caller's smaller
// size replaces that floor (tailwind-merge keeps the last font size), so a
// field that needs smaller text sets it only from `md` up.
const SRC = join(__dirname, "..")
const FIELDS = new Set(["Input", "Textarea"])
// Variants that apply only at `md` width or wider.
const FROM_MD = new Set(["md", "lg", "xl", "2xl"])

function sourceFiles(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name)
    if (entry.isDirectory()) return entry.name === "__tests__" ? [] : sourceFiles(path)
    return entry.name.endsWith(".tsx") && !entry.name.includes(".test.") ? [path] : []
  })
}

// smallTextBelowMd reports a class that sets text-xs or text-sm at a width
// below md: no variant, or variants none of which starts at md or wider.
function smallTextBelowMd(token: string): boolean {
  const parts = token.split(":")
  if (!/^!?text-(xs|sm)$/.test(parts.at(-1) ?? "")) return false
  return !parts.slice(0, -1).some((variant) => FROM_MD.has(variant))
}

// classStrings returns every string written inside an attribute's value:
// a literal, or the literals and template parts of an expression.
function classStrings(node: ts.Node): string[] {
  if (ts.isStringLiteral(node) || ts.isNoSubstitutionTemplateLiteral(node)) return [node.text]
  if (ts.isTemplateExpression(node)) {
    return [
      node.head.text,
      ...node.templateSpans.flatMap((span) => [
        span.literal.text,
        ...classStrings(span.expression),
      ]),
    ]
  }
  const found: string[] = []
  node.forEachChild((child) => {
    found.push(...classStrings(child))
  })
  return found
}

// smallFieldLines returns the lines of the Input and Textarea elements in a
// TSX source whose className sets small text below md.
function smallFieldLines(name: string, text: string): number[] {
  const source = ts.createSourceFile(name, text, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX)
  const lines: number[] = []
  const visit = (node: ts.Node) => {
    if (
      (ts.isJsxSelfClosingElement(node) || ts.isJsxOpeningElement(node)) &&
      FIELDS.has(node.tagName.getText(source))
    ) {
      for (const attr of node.attributes.properties) {
        if (
          !ts.isJsxAttribute(attr) ||
          attr.name.getText(source) !== "className" ||
          !attr.initializer
        )
          continue
        const tokens = classStrings(attr.initializer).flatMap((s) => s.split(/\s+/))
        if (tokens.some(smallTextBelowMd)) {
          lines.push(source.getLineAndCharacterOfPosition(node.getStart(source)).line + 1)
        }
      }
    }
    node.forEachChild(visit)
  }
  visit(source)
  return lines
}

describe("field text floor", () => {
  it.each([
    ["text-sm", true],
    ["sm:text-xs", true],
    ["max-md:text-sm", true],
    ["dark:text-sm", true],
    ["md:text-sm", false],
    ["lg:text-xs", false],
    ["text-base", false],
  ])("%s sets small text below md: %s", (token, expected) => {
    expect(smallTextBelowMd(token)).toBe(expected)
  })

  it("sets a smaller text size on an Input or Textarea only from md up", () => {
    const offenders = sourceFiles(SRC)
      .filter((file) => !relative(SRC, file).startsWith(join("components", "ui")))
      .flatMap((file) =>
        smallFieldLines(file, readFileSync(file, "utf8")).map(
          (line) => `${relative(SRC, file)}:${line}`
        )
      )
    expect(offenders).toEqual([])
  })

  it("finds a small size after an arrow callback and inside a template", () => {
    const source = [
      '<Input onChange={(e) => update(e.target.value)} className="text-sm" />',
      '<Textarea className={`w-full ${wide ? "sm:text-xs" : ""}`} />',
      '<Input className="md:text-sm" />',
    ].join("\n")
    expect(smallFieldLines("probe.tsx", source)).toEqual([1, 2])
  })
})
