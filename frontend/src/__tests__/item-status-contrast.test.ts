import { describe, expect, it } from "vitest"

import {
  COMMODITY_STATUSES,
  COMMODITY_STATUS_TEXT_TONES,
  COMMODITY_STATUS_TONES,
  TERMINAL_COMMODITY_STATUSES,
} from "@/features/commodities/constants"
import { contrast, inGamut, MODES, oklab, over, srgb, token } from "@/test/color-contrast"

/*
  Item status contrast guard (#2926).

  A status pill draws its label in the status color on a tint of that color.
  The pill sits on a card (list cards and rows) or on the page background
  (the item page and its sheet). accessibility.md asks for 4.5:1 for text.
  This test takes the classes each status uses from COMMODITY_STATUS_TONES,
  reads the colors behind them from src/index.css, draws the tint the way the
  browser does and measures the label against it, in light and dark mode.
  It measures the Change Status buttons of the item page as well, which use
  the same text color, and checks that no two statuses look alike.

  The colors must lie inside sRGB, so that what is measured here is what
  every display shows. The color math is in src/test/color-contrast.ts.
*/

// The text color and the tint of a status, read from its tone classes.
function tone(status: (typeof COMMODITY_STATUSES)[number]) {
  const classes = COMMODITY_STATUS_TONES[status].split(/\s+/)
  const text = classes.find((c) => c.startsWith("text-"))?.slice("text-".length)
  const bg = classes.find((c) => c.startsWith("bg-"))?.match(/^bg-([\w-]+?)(?:\/(\d+))?$/)
  if (!text || !bg) throw new Error(`${status} has no text or bg class`)
  return { text, tint: bg[1], tintAlpha: bg[2] ? Number(bg[2]) / 100 : 1 }
}

const SURFACES = ["card", "background"] as const
const cases = MODES.flatMap((mode) => COMMODITY_STATUSES.map((status) => [mode, status] as const))

describe("item status colors", () => {
  it.each(cases)("%s mode: the %s label reaches 4.5:1 on its tint", (mode, status) => {
    const { text, tint, tintAlpha } = tone(status)
    const label = srgb(token(mode, text))
    const tintColor = token(mode, tint)
    for (const surface of SURFACES) {
      const behind = srgb(token(mode, surface))
      const fill = over(srgb(tintColor), tintAlpha * tintColor.alpha, behind)
      expect(contrast(label, fill), `on the ${surface}`).toBeGreaterThanOrEqual(4.5)
    }
  })

  it.each(cases)("%s mode: the %s color lies inside sRGB", (mode, status) => {
    const { text, tint } = tone(status)
    expect(inGamut(token(mode, text)), text).toBe(true)
    expect(inGamut(token(mode, tint)), tint).toBe(true)
  })

  // A Change Status button is an outline button in a `bg-muted/30` row on
  // the page: `bg-background` in light mode, `bg-input/30` over the row in
  // dark mode. Its label has the pill's text color.
  const buttons = MODES.flatMap((mode) =>
    TERMINAL_COMMODITY_STATUSES.map((status) => [mode, status] as const)
  )
  it.each(buttons)("%s mode: the %s Change Status button reaches 4.5:1", (mode, status) => {
    const text = COMMODITY_STATUS_TEXT_TONES[status]
    expect(COMMODITY_STATUS_TONES[status].split(/\s+/)).toContain(text)
    const page = srgb(token(mode, "background"))
    let surface = page
    if (mode === "dark") {
      const row = over(srgb(token(mode, "muted")), 0.3, page)
      const input = token(mode, "input")
      surface = over(srgb(input), 0.3 * input.alpha, row)
    }
    const label = srgb(token(mode, text.slice("text-".length)))
    expect(contrast(label, surface)).toBeGreaterThanOrEqual(4.5)
  })

  // 0.08 is four times the OKLab distance that CSS Color 4 gamut mapping
  // treats as just noticeable (0.02).
  it.each(MODES)("%s mode: no two statuses share a color", (mode) => {
    for (const [i, a] of COMMODITY_STATUSES.entries()) {
      for (const b of COMMODITY_STATUSES.slice(i + 1)) {
        const [pa, pb] = [oklab(token(mode, tone(a).text)), oklab(token(mode, tone(b).text))]
        const distance = Math.hypot(pa[0] - pb[0], pa[1] - pb[1], pa[2] - pb[2])
        expect(distance, `${a} and ${b}`).toBeGreaterThanOrEqual(0.08)
      }
    }
  })
})
