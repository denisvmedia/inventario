import { readdirSync, readFileSync } from "node:fs"
import { join, relative } from "node:path"

import ts from "typescript"
import { describe, expect, it } from "vitest"

import { ROLE_BADGE_CLASS } from "@/components/RoleBadge"
import { buttonVariants } from "@/components/ui/button"
import { WARRANTY_STATUS_CONFIG } from "@/components/warranty/config"
import { FILE_CATEGORY_TILES, FILE_TAG_PILLS, getFileVisualMeta } from "@/features/files/constants"
import { TAG_COLORS } from "@/features/tags/api"
import {
  bgLayer,
  contrast,
  inGamut,
  mix,
  MODES,
  oklab,
  over,
  srgb,
  surface,
  textToken,
  token,
  type Layer,
  type Mode,
  type Vec3,
} from "@/test/color-contrast"

/*
  Text contrast of the theme tokens (#3106 to #3110).

  Each case draws a text token on the surfaces it sits on in the app and
  asks for the 4.5:1 that accessibility.md asks for text, or the 3:1 of an
  icon (#3148), in light and dark mode: the status colors on the page and on their tint, the tag chips on
  theirs, destructive red on its tint, and the file category and role
  colors, which take the `chart-*-foreground` text shade over a chart tint.
  The classes come from the config maps the components read, so a map that
  starts drawing a chart color as text fails here. The math is in
  src/test/color-contrast.ts.
*/

const MIN = 4.5

type Case = { text: string; alpha?: number; on: readonly Layer[] }

const PAGE: readonly Layer[][] = [[["card", 1]], [["background", 1]], [["popover", 1]]]

function onTint(tint: Layer, alphas?: number[]): Layer[][] {
  const layers: Layer[] = alphas ? alphas.map((a) => [tint[0], a] as const) : [tint]
  return layers.flatMap((l) => [
    [["card", 1], l],
    [["background", 1], l],
  ])
}

function label(on: readonly Layer[]): string {
  return on.map(([n, a]) => (a === 1 ? n : `${n}/${Math.round(a * 100)}`)).join(" > ")
}

function measure(mode: Mode, { text, alpha = 1, on }: Case): number {
  const behind = surface(mode, on)
  const color = token(mode, text)
  return contrast(over(srgb(color), alpha * color.alpha, behind), behind)
}

function split(classes: string): { text: string; bg?: Layer } {
  const list = classes.split(/\s+/)
  const text = list.find((c) => c.startsWith("text-"))
  const bg = list.find((c) => c.startsWith("bg-"))
  if (!text) throw new Error(`no text-* class in "${classes}"`)
  return { text: textToken(text), bg: bg ? bgLayer(bg) : undefined }
}

// Every `focus:bg-destructive/NN` class in src/components/ui. A class with a
// `dark:` variant applies in dark mode; one without applies in both modes
// unless a `dark:` class overrides it, so it is measured in both.
const UI = join(__dirname, "..", "components", "ui")
const FOCUS_TINTS = readdirSync(UI)
  .filter((f) => f.endsWith(".tsx"))
  .flatMap((f) =>
    [...readFileSync(join(UI, f), "utf8").matchAll(/(\S*?)focus:(bg-destructive\/\d+)/g)].map(
      (m) => ({ dark: m[1].split(":").includes("dark"), bg: m[2] })
    )
  )

// A check mark or an icon is a graphic, which needs 3:1.
const MIN_ICON = 3

// The surfaces a focus ring can sit on (#3383).
const FOCUS_SURFACES = ["background", "card", "popover", "muted", "sidebar"] as const

// A highlighted menu, select or command item: the accent over the popover.
const HIGHLIGHT: readonly Layer[] = [
  ["popover", 1],
  ["accent", 1],
]

function expectAll(mode: Mode, cases: Case[], min = MIN) {
  for (const c of cases) {
    expect(measure(mode, c), `${c.text} on ${label(c.on)}`).toBeGreaterThanOrEqual(min)
  }
}

// The classes of the string literal in a source file that holds `marker`.
function classesOf(file: string, marker: string): string[] {
  const code = readFileSync(join(__dirname, "..", file), "utf8")
  const literal = [...code.matchAll(/"([^"\n]*)"/g)]
    .map((m) => m[1])
    .find((l) => l.includes(marker))
  if (!literal) throw new Error(`no "${marker}" in ${file}`)
  return literal.split(/\s+/)
}

// The class a mode applies among `<prefix>x` and `dark:<prefix>x`.
function inMode(classes: string[], mode: Mode, prefix: string): string | undefined {
  const pick = (p: string) => classes.find((c) => c.startsWith(p))?.slice(p.length)
  return (mode === "dark" ? pick(`dark:${prefix}`) : undefined) ?? pick(prefix)
}

describe.each(MODES)("%s mode", (mode) => {
  // #3106: warranty, export, file and admin badges, the dashboard and
  // warranty stats.
  it.each(Object.entries(WARRANTY_STATUS_CONFIG))("status %s reaches 4.5:1", (_, visual) => {
    const text = textToken(visual.text)
    const tint = bgLayer(visual.bg)
    expect(tint[0]).toBe(text)
    expectAll(
      mode,
      [...PAGE, ...onTint(tint)].map((on) => ({ text, on }))
    )
  })

  // The file chips of the Add item dialog draw an image on a /15 tint.
  it("status-active reaches 4.5:1 on its /15 tint", () => {
    expectAll(
      mode,
      onTint(["status-active", 0.15]).map((on) => ({ text: "status-active", on }))
    )
  })

  // #3107: TagBadge draws the label on a /10 tint, TagPill on a /15 one.
  it.each(TAG_COLORS)("tag %s reaches 4.5:1 on its tint", (color) => {
    const text = `tag-${color}`
    expectAll(
      mode,
      onTint([text, 1], [0.1, 0.15]).map((on) => ({ text, on }))
    )
  })

  // #3109: error text, the danger zone (/5), failed and destructive chips
  // (/10), and the description of a destructive Alert, which is destructive
  // at 90%.
  it("destructive reaches 4.5:1 on the page and on its tint", () => {
    const tints = onTint(["destructive", 1], [0.05, 0.1])
    expectAll(mode, [
      ...[...PAGE, ...tints].map((on) => ({ text: "destructive", on })),
      ...PAGE.map((on) => ({ text: "destructive", alpha: 0.9, on })),
    ])
  })

  // #3132: a focused destructive menu item, red text on a red tint over the
  // popover, with the tints the ui primitives give it in this mode.
  it("a focused destructive menu item reaches 4.5:1 on its tint", () => {
    const tints = FOCUS_TINTS.filter((t) => mode === "dark" || !t.dark)
    expect(tints.length).toBeGreaterThan(0)
    expectAll(
      mode,
      tints.map((t) => ({ text: "destructive", on: [["popover", 1], bgLayer(t.bg)] as const }))
    )
  })

  // #3148: the check mark of a selected option. At rest it is primary (the
  // group switcher, the role picker, the currency picker) or muted (a select
  // item) on the popover. On a highlighted option it takes the item's
  // accent-foreground, as the label does; primary on the accent is 1.75:1
  // and muted 1.28:1 in dark mode.
  it("a selected check mark reaches 3:1 at rest and on a highlighted option", () => {
    expectAll(
      mode,
      [
        { text: "primary", on: [["popover", 1]] },
        { text: "muted-foreground", on: [["popover", 1]] },
        { text: "accent-foreground", on: HIGHLIGHT },
      ],
      MIN_ICON
    )
  })

  // #3335: the secondary text and icons of a highlighted menu, select or
  // command item. At rest they are muted on the popover; on the accent they
  // take the item's accent-foreground, as the label does. The group
  // switcher's icon is primary on a primary/10 tile, at rest and over the
  // accent when it follows.
  it("secondary text reaches 4.5:1 at rest and on a highlighted item", () => {
    expectAll(mode, [
      { text: "muted-foreground", on: [["popover", 1]] },
      { text: "accent-foreground", on: HIGHLIGHT },
    ])
    expectAll(
      mode,
      [
        {
          text: "primary",
          on: [
            ["popover", 1],
            ["primary", 0.1],
          ],
        },
        { text: "accent-foreground", on: [...HIGHLIGHT, ["primary", 0.1]] },
      ],
      MIN_ICON
    )
  })

  // #3148: a red ghost button on hover sits on the `/10` red tint in both
  // modes (it sets `dark:hover:bg-destructive/10` over the ghost variant's
  // amber tint). #3352: a red outline button sits on the same tint in light
  // mode and on `input/50` in dark mode, the outline variant's own hover
  // tint, which outranks the red one; it keeps its red label there with
  // `dark:hover:text-destructive`. Both can carry a label, so they take the
  // 4.5:1 of text.
  it("a red ghost or outline button reaches 4.5:1 on its hover tint", () => {
    const SURFACES = ["background", "card", "popover"] as const
    const outline = inMode(buttonVariants({ variant: "outline" }).split(/\s+/), mode, "hover:bg-")
    const tints: Layer[] = [
      ["destructive", 0.1],
      ...(mode === "dark" && outline ? [bgLayer(`bg-${outline}`)] : []),
    ]
    expectAll(
      mode,
      SURFACES.flatMap((s) => tints.map((t) => ({ text: "destructive", on: [[s, 1], t] as const })))
    )
  })

  // #3347, #3352: the variant's own text on its hover tint. Both variants
  // hover on the full accent in light mode. In dark mode the ghost variant
  // hovers on the accent at 50%, where the dark accent-foreground is 2.82:1,
  // and the outline variant on input at 50%, where it is 1.17:1 to 1.53:1;
  // both set foreground instead. The classes come from buttonVariants, so a
  // resync of the primitive that drops the dark text color fails here.
  it.each(["ghost", "outline"] as const)(
    "the %s variant reaches 4.5:1 on its hover tint",
    (variant) => {
      const classes = buttonVariants({ variant }).split(/\s+/)
      const bg = inMode(classes, mode, "hover:bg-")
      const text = inMode(classes, mode, "hover:text-")
      if (!bg || !text) throw new Error(`the ${variant} variant sets no hover color`)
      expectAll(
        mode,
        (["background", "card", "popover", "muted", "sidebar"] as const).map((s) => ({
          text,
          on: [[s, 1], bgLayer(`bg-${bg}`)] as const,
        }))
      )
    }
  )

  // #3108: the category chip on the file list, the selected category tile
  // and the category badge of a file card. The badge sits on the card's
  // fallback tile when the file has no thumbnail; that tile takes the tint
  // getFileVisualMeta gives the file.
  const FILES = [
    { category: "images", mime_type: "image/heic" },
    { category: "documents", mime_type: "application/pdf" },
    { category: "documents", mime_type: "text/plain" },
    { category: "documents", mime_type: "application/pdf", tags: ["invoice"] },
    { category: "documents", mime_type: "application/pdf", tags: ["manual"] },
    { category: "other", mime_type: "application/zip" },
    { category: "other", mime_type: "application/octet-stream" },
  ] as const
  it.each(FILE_CATEGORY_TILES.map((tile) => [tile.key, tile] as const))(
    "file category %s reaches 4.5:1 on its chip and on a file card",
    (key, tile) => {
      const text = textToken(tile.activeColor)
      const chip = bgLayer(tile.activeBg)
      const badges = FILES.filter((f) => key === "all" || f.category === key).map((file) => {
        const meta = getFileVisualMeta({ ...file, tags: [...("tags" in file ? file.tags : [])] })
        return [["card", 1], bgLayer(meta.bgClass), chip] as Layer[]
      })
      expectAll(
        mode,
        [...onTint(chip), ...badges].map((on) => ({ text, on }))
      )
    }
  )

  // The leading icon of a file row and the icon on a file card's fallback
  // tile. An icon needs 3:1; they share the text colors, so 4.5:1 holds.
  it.each(FILES.map((f) => [`${f.category} ${f.mime_type}`, f] as const))(
    "file icon for %s reaches 4.5:1 on its tile",
    (_, file) => {
      const meta = getFileVisualMeta({ ...file, tags: [...("tags" in file ? file.tags : [])] })
      expectAll(mode, [
        { text: textToken(meta.colorClass), on: [["card", 1], bgLayer(meta.bgClass)] },
      ])
    }
  )

  // #3347: a selected file row sits on the accent, and its title, muted text,
  // icons and tags take the row's accent-foreground, also on the category
  // chip and the leading tile, whose tints let the accent through. Content
  // on an opaque tile keeps its own color, measured above.
  it("a selected file row reaches 4.5:1 on the accent", () => {
    const tints = [
      ...FILE_CATEGORY_TILES.map((t) => t.activeBg),
      ...FILES.map(
        (f) => getFileVisualMeta({ ...f, tags: [...("tags" in f ? f.tags : [])] }).bgClass
      ),
    ]
      .filter((bg) => bg.includes("/"))
      .map(bgLayer)
    const row: Layer[] = [
      ["card", 1],
      ["accent", 1],
    ]
    expectAll(
      mode,
      [row, ...tints.map((t) => [...row, t])].map((on) => ({ text: "accent-foreground", on }))
    )
  })

  // #3347: a selected file in the Attach existing picker sits on an accent
  // tint in the dialog, with its muted details, its title and the primary
  // Preview link on it. The tint of each mode comes from PickerFile.tsx.
  it("a selected file in the picker reaches 4.5:1 on its tint", () => {
    const tint = inMode(classesOf("components/files/PickerFile.tsx", "ring-primary"), mode, "bg-")
    if (!tint) throw new Error("PickerFile.tsx sets no tint on a selected file")
    expectAll(
      mode,
      ["muted-foreground", "foreground", "primary"].map((text) => ({
        text,
        on: [["background", 1], bgLayer(`bg-${tint}`)] as const,
      }))
    )
  })

  // #3352: the focus ring of a file row. On a selected row, the accent over
  // the card, the ring color is 1.01:1 in dark mode and 2.04:1 in light
  // mode, and the checkbox's ring/50 1.00:1 and 1.40:1, so both take the
  // row's accent-foreground; the row draws its button's ring inset, on its
  // own background. An unselected row keeps the ring color on the card and
  // on its muted hover tint. The classes come from FileListRow.tsx.
  it("a focus ring on a file row reaches 3:1", () => {
    const row = classesOf("components/files/FileListRow.tsx", "ring-inset")
    const box = classesOf("components/files/FileListRow.tsx", "ring-offset-accent")
    const selected = inMode(row, mode, "data-[selected=true]:ring-")
    const resting = row.find((c) => /^ring-(?!inset$)/.test(c))?.slice("ring-".length)
    const checkbox = box
      .find((c) => /^focus-visible:ring-(?!offset-|inset$|\[|\d)/.test(c))
      ?.slice("focus-visible:ring-".length)
    if (!selected || !resting || !checkbox) throw new Error("FileListRow.tsx sets no ring color")
    const accent: Layer[] = [
      ["card", 1],
      ["accent", 1],
    ]
    expectAll(
      mode,
      [
        { text: selected, on: accent },
        { text: checkbox, on: accent },
        { text: resting, on: [["card", 1]] },
        {
          text: resting,
          on: [
            ["card", 1],
            ["muted", 0.4],
          ],
        },
      ],
      MIN_ICON
    )
  })

  // #3352: a checked checkbox on a selected file row. The checkbox's dark
  // mode primary fill is 1.75:1 on the accent, so the row gives it
  // accent-foreground in dark mode, with a primary check. The fill and the
  // check are the row's classes from FileListRow.tsx over the primitive's
  // own; light mode keeps the primitive's.
  it("a checked checkbox on a selected file row reaches 3:1", () => {
    const classes = [
      ...classesOf("components/files/FileListRow.tsx", "ring-offset-accent"),
      ...classesOf("components/ui/checkbox.tsx", "data-[state=checked]:bg-primary"),
    ]
    const fill = inMode(classes, mode, "data-[state=checked]:bg-")
    const check = inMode(classes, mode, "data-[state=checked]:text-")
    if (!fill || !check) throw new Error("a checked checkbox sets no fill or check color")
    const row = surface(mode, [
      ["card", 1],
      ["accent", 1],
    ])
    expect(
      contrast(surface(mode, [[fill, 1]]), row),
      `${fill} on the accent`
    ).toBeGreaterThanOrEqual(MIN_ICON)
    expectAll(mode, [{ text: check, on: [[fill, 1]] }], MIN_ICON)
  })

  // #3383: a focus ring or outline sits on the page, a card, a popover,
  // muted (a tab list, a hover tint) or the sidebar, and needs 3:1 there
  // (WCAG 1.4.11). The scan in "focus rings and outlines" below measures
  // every focus color the app draws; this case pins the tokens themselves,
  // so a resync of the mock's light --ring (2.78:1 on muted, just under 3:1
  // on the sidebar) fails here.
  it.each(["ring", "sidebar-ring", "destructive"])(
    "--%s reaches 3:1 as a focus ring on every surface",
    (name) => {
      expectAll(
        mode,
        FOCUS_SURFACES.map((s) => ({ text: name, on: [[s, 1]] as const })),
        MIN_ICON
      )
    }
  )

  // #3383: the boundary of an unchecked checkbox, a radio button and an off
  // switch is what shows the control at all. The mock's `border-input` is
  // 1.35:1 on a card in light mode, and the off switch has no border and an
  // `input` track, 1.35:1 light and 1.30:1 dark. The edge is the border
  // drawn over the control's own fill, or the fill where the border is
  // transparent; the classes come from the primitives.
  const CONTROLS = [
    ["checkbox", "components/ui/checkbox.tsx", "data-[state=checked]:bg-primary", ""],
    ["radio button", "components/ui/radio-group.tsx", "aspect-square", ""],
    ["switch", "components/ui/switch.tsx", "data-[state=unchecked]:bg-", "data-[state=unchecked]:"],
  ] as const
  it.each(CONTROLS)("an unchecked %s reaches 3:1 on the page", (_, file, marker, state) => {
    const classes = classesOf(file, marker)
    const fill = (state && inMode(classes, mode, `${state}bg-`)) || inMode(classes, mode, "bg-")
    const border =
      (state && inMode(classes, mode, `${state}border-`)) || inMode(classes, mode, "border-")
    for (const s of ["background", "card", "popover"] as const) {
      const page = surface(mode, [[s, 1]])
      const inside = surface(mode, [[s, 1], ...(fill ? [bgLayer(`bg-${fill}`)] : [])])
      const line = border && border !== "transparent" ? token(mode, border) : undefined
      const edge = line ? over(srgb(line), line.alpha, inside) : inside
      expect(
        contrast(edge, page),
        `${border ?? "no border"} over ${fill ?? "no fill"} on ${s}`
      ).toBeGreaterThanOrEqual(MIN_ICON)
    }
  })

  // #3383: the checked and invalid states keep their colors over the field
  // border. A checked box and an on switch fill with primary, the check sits
  // on that fill, and an invalid box takes the destructive border.
  it("a checked checkbox, an on switch and an invalid checkbox reach 3:1 on the page", () => {
    const box = classesOf("components/ui/checkbox.tsx", "data-[state=checked]:bg-primary")
    const toggle = classesOf("components/ui/switch.tsx", "data-[state=unchecked]:bg-")
    const fill = inMode(box, mode, "data-[state=checked]:bg-")
    const check = inMode(box, mode, "data-[state=checked]:text-")
    const track = inMode(toggle, mode, "data-[state=checked]:bg-")
    const invalid = inMode(box, mode, "aria-invalid:border-")
    if (!fill || !check || !track || !invalid) {
      throw new Error("a checked or invalid state sets no color")
    }
    expectAll(
      mode,
      [fill, track, invalid].flatMap((text) => PAGE.map((on) => ({ text, on }))),
      MIN_ICON
    )
    expectAll(mode, [{ text: check, on: [[fill, 1]] }], MIN_ICON)
  })

  // #3347: the exclude mark of the tag filter, a white icon on red. White on
  // the dark mode red is 2.89:1, so the mark takes the color-mix its classes
  // name in dark mode, which is opaque and holds on a highlighted option as
  // well. The classes come from TagFilterMenu.tsx.
  it("the tag filter's exclude mark reaches 3:1", () => {
    const classes = classesOf("components/tags/TagFilterMenu.tsx", "text-white")
    expect(classes).toContain("bg-destructive")
    const fill = inMode(classes, mode, "bg-") ?? ""
    const mixed = /^\[color-mix\(in_oklab,var\(--([\w-]+)\)_(\d+)%,var\(--([\w-]+)\)\)\]$/.exec(
      fill
    )
    const color = mixed ? mix(mode, mixed[1], Number(mixed[2]) / 100, mixed[3]) : token(mode, fill)
    const white = srgb({ l: 1, c: 0, h: 0, alpha: 1 })
    expect(contrast(white, srgb(color)), `white on ${fill}`).toBeGreaterThanOrEqual(MIN_ICON)
  })

  // The `#tag` labels next to a file's title, on a card or a list row.
  it.each(FILE_TAG_PILLS.map((p) => [p.id, p] as const))("file tag %s reaches 4.5:1", (_, p) => {
    expectAll(
      mode,
      PAGE.map((on) => ({ text: textToken(p.colorClass), on }))
    )
  })

  it.each(Object.entries(ROLE_BADGE_CLASS))("role badge %s reaches 4.5:1", (_, classes) => {
    const { text, bg } = split(classes)
    const on = bg ? onTint(bg) : PAGE
    expectAll(
      mode,
      on.map((layers) => ({ text, on: layers }))
    )
  })

  // #3110: the location address and the seller note, muted text without a
  // fade.
  it("muted-foreground reaches 4.5:1 on the page and on muted", () => {
    expectAll(mode, [
      ...PAGE.map((on) => ({ text: "muted-foreground", on })),
      { text: "muted-foreground", on: [["muted", 1]] },
    ])
  })

  // #3110: the Generated and Total Items labels of the insurance report
  // header, primary-foreground at 70% on primary.
  it("report header labels reach 4.5:1", () => {
    expectAll(mode, [{ text: "primary-foreground", alpha: 0.7, on: [["primary", 1]] }])
  })

  // 0.08 is four times the OKLab distance that CSS Color 4 gamut mapping
  // treats as just noticeable (0.02).
  it("no two status colors look alike", () => {
    const statuses = Object.values(WARRANTY_STATUS_CONFIG).map((v) => textToken(v.text))
    for (const [i, a] of statuses.entries()) {
      for (const b of statuses.slice(i + 1)) {
        const [pa, pb] = [oklab(token(mode, a)), oklab(token(mode, b))]
        const distance = Math.hypot(pa[0] - pb[0], pa[1] - pb[1], pa[2] - pb[2])
        expect(distance, `${a} and ${b}`).toBeGreaterThanOrEqual(0.08)
      }
    }
  })
})

// The values tuned for contrast lie inside sRGB, so that the measured color
// is the one every display shows. The mock's values that pass as they are
// stay untouched, some of them outside sRGB.
const TUNED: Record<Mode, string[]> = {
  light: [
    "status-active",
    "status-expiring",
    "status-expired",
    "status-none",
    ...TAG_COLORS.filter((c) => c !== "muted").map((c) => `tag-${c}`),
    "destructive",
    "chart-1-foreground",
    "chart-2-foreground",
    "chart-3-foreground",
    "chart-4-foreground",
    "ring",
    "sidebar-ring",
  ],
  dark: [
    "status-active",
    "status-expired",
    "status-none",
    "chart-1-foreground",
    "chart-2-foreground",
    "chart-3-foreground",
    "chart-4-foreground",
  ],
}

describe("tuned token values", () => {
  it.each(MODES.flatMap((mode) => TUNED[mode].map((name) => [mode, name] as const)))(
    "%s mode: --%s lies inside sRGB",
    (mode, name) => {
      expect(inGamut(token(mode, name))).toBe(true)
    }
  )
})

// The source files of the app, tests left out.
const SRC = join(__dirname, "..")
const SOURCES = readdirSync(SRC, { recursive: true, encoding: "utf8" }).filter(
  (f) => /\.(ts|tsx)$/.test(f) && !/(^|\/)(__tests__|test)\//.test(f) && !/\.test\.tsx?$/.test(f)
)

// A chart color is a fill. Drawn as text it reaches 1.9:1 to 2.9:1 in light
// mode, so text and icons take its `-foreground` shade.
describe("chart colors as text", () => {
  it("no component draws text in a chart fill color", () => {
    const offenders = SOURCES.flatMap((f) => {
      const code = readFileSync(join(SRC, f), "utf8")
      return [...code.matchAll(/\btext-chart-[1-5](?![\w-])/g)].map(
        (m) => `${relative(SRC, join(SRC, f))}: ${m[0]}`
      )
    })
    expect(offenders).toEqual([])
  })
})

// A class whose utility, after any `hover:`-style variants and the `!`
// modifier (leading or trailing), is text-destructive, with or without an
// opacity.
const isRedClass = (c: string) =>
  /^text-destructive(\/(\d+|\[[^\]]+\]|\([^)]+\)))?$/.test(
    (c.split(":").pop() ?? "").replace(/^!|!$/g, "")
  )
const isRed = (classes: string) => classes.split(/\s+/).some(isRedClass)

// The classes in every string literal under a node: a className, the
// arguments of a cn() call.
function classesIn(node: ts.Node): string[] {
  if (ts.isStringLiteralLike(node) || ts.isTemplateLiteralToken(node)) {
    return node.text.split(/\s+/).filter(Boolean)
  }
  const found: string[] = []
  ts.forEachChild(node, (child) => {
    found.push(...classesIn(child))
  })
  return found
}

type JsxTag = ts.JsxOpeningElement | ts.JsxSelfClosingElement

function jsxTag(node: ts.Node): JsxTag | undefined {
  return ts.isJsxElement(node)
    ? node.openingElement
    : ts.isJsxSelfClosingElement(node)
      ? node
      : undefined
}

function attribute(tag: JsxTag, source: ts.SourceFile, name: string) {
  return tag.attributes.properties.find(
    (p): p is ts.JsxAttribute => ts.isJsxAttribute(p) && p.name.getText(source) === name
  )
}

// variant="x" or variant={"x"}.
function hasVariant(tag: JsxTag, source: ts.SourceFile, variant: string): boolean {
  const init = attribute(tag, source, "variant")?.initializer
  const value = init && ts.isJsxExpression(init) ? init.expression : init
  return value !== undefined && ts.isStringLiteralLike(value) && value.text === variant
}

function lineOf(source: ts.SourceFile, tag: JsxTag): number {
  return source.getLineAndCharacterOfPosition(tag.getStart(source)).line + 1
}

// #3141: a highlighted menu item sits on the accent, unless it is a
// DropdownMenuItem with variant="destructive", which sits on a red tint
// that the focused destructive menu item case above measures. Red text or a
// red icon on the accent fails, so a red item takes that variant. The other
// items (checkbox, radio, sub-trigger, select and command items) have no
// such variant and are never red. The scan reads the string literals inside
// each item element; a class held in a constant or imported from another
// file is not seen.
describe("red menu items", () => {
  const ITEMS = new Set([
    "DropdownMenuItem",
    "DropdownMenuCheckboxItem",
    "DropdownMenuRadioItem",
    "DropdownMenuSubTrigger",
    "SelectItem",
    "CommandItem",
  ])

  // Any string in the element (its className, a cn() argument, a child's
  // class) that holds a red class.
  function hasRed(node: ts.Node): boolean {
    if (ts.isStringLiteralLike(node) || ts.isTemplateLiteralToken(node)) {
      if (isRed(node.text)) return true
    }
    return ts.forEachChild(node, hasRed) ?? false
  }

  function redItems(file: string, code: string): string[] {
    const source = ts.createSourceFile(file, code, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX)
    const found: string[] = []
    const visit = (node: ts.Node) => {
      const tag = jsxTag(node)
      const name = tag?.tagName.getText(source)
      if (tag && name && ITEMS.has(name)) {
        if (!hasVariant(tag, source, "destructive") && hasRed(node)) {
          found.push(`${file}:${lineOf(source, tag)}: <${name}>`)
        }
      }
      ts.forEachChild(node, visit)
    }
    visit(source)
    return found
  }

  it.each([
    ['<DropdownMenuItem className="gap-2 text-destructive focus:text-destructive" />', true],
    ['<DropdownMenuItem className={cn("gap-2", danger && "focus:text-destructive")} />', true],
    ['<DropdownMenuItem><Trash2 className="text-destructive" />Delete</DropdownMenuItem>', true],
    ['<DropdownMenuItem variant={kind} className="text-destructive" />', true],
    ['<SelectItem value="x" className="text-destructive/80">X</SelectItem>', true],
    ['<CommandItem className="data-[selected=true]:text-destructive!" />', true],
    ['<DropdownMenuItem className="hover:!text-destructive" />', true],
    ['<DropdownMenuItem className="text-destructive/[0.8]" />', true],
    ['<DropdownMenuItem variant="destructive" className="text-destructive" />', false],
    ['<DropdownMenuItem variant={"destructive"} className="text-destructive" />', false],
    ['<DropdownMenuItem className="text-destructive-foreground" />', false],
    ['<p className="text-destructive">Failed</p>', false],
  ])("%s is flagged: %s", (jsx, red) => {
    expect(redItems("fixture.tsx", `const x = ${jsx}`).length > 0).toBe(red)
  })

  it("a red menu item takes the destructive variant", () => {
    const offenders = SOURCES.filter((f) => f.endsWith(".tsx")).flatMap((f) => {
      const code = readFileSync(join(SRC, f), "utf8")
      return code.includes("text-destructive") ? redItems(f, code) : []
    })
    const onAccent = MODES.map((mode) => {
      const ratio = measure(mode, {
        text: "destructive",
        on: [
          ["popover", 1],
          ["accent", 1],
        ],
      })
      return `${mode} ${ratio.toFixed(2)}:1`
    })
    expect(offenders, `destructive on the accent: ${onAccent.join(", ")}`).toEqual([])
  })
})

// #3148, #3335: a menu, select or command item highlights on the accent and
// its label takes accent-foreground. Content with a text color of its own
// keeps that color there unless it follows the item's text: muted is 1.28:1
// on the accent in dark mode and 3.76:1 in light mode, primary 1.75:1. Radix
// marks a highlighted item with data-highlighted, cmdk with
// data-selected="true", and the content follows with
// `in-data-[highlighted]:text-current` or
// `in-data-[selected=true]:text-current`. An icon without a text class takes
// the item's muted svg color, which the primitive lets follow the item in
// every state that puts it on the accent. Content on an opaque tile of its
// own keeps its color, but an icon without a text class there is still
// muted by the primitive, so it takes a class too. A custom row that puts
// itself on the accent through a data attribute
// (`data-[selected=true]:bg-accent`, a selected file row, #3347) is held to
// the same rule with that attribute. The scan reads the string literals in
// each element's className and follows the components defined in the same
// file; a class held in a constant or a component imported from another
// file is not seen.
describe("content of a highlighted item", () => {
  const HIGHLIGHTED: Record<string, string> = {
    DropdownMenuItem: "data-[highlighted]",
    DropdownMenuCheckboxItem: "data-[highlighted]",
    DropdownMenuRadioItem: "data-[highlighted]",
    DropdownMenuSubTrigger: "data-[highlighted]",
    "DropdownMenuPrimitive.Item": "data-[highlighted]",
    "DropdownMenuPrimitive.CheckboxItem": "data-[highlighted]",
    "DropdownMenuPrimitive.RadioItem": "data-[highlighted]",
    "DropdownMenuPrimitive.SubTrigger": "data-[highlighted]",
    SelectItem: "data-[highlighted]",
    "SelectPrimitive.Item": "data-[highlighted]",
    CommandItem: "data-[selected=true]",
    "CommandPrimitive.Item": "data-[selected=true]",
  }
  const MUTED_ICONS = "[&_svg:not([class*='text-'])]:text-muted-foreground"
  // The items whose primitive in src/components/ui carries MUTED_ICONS.
  const MUTES_ICONS = new Set([
    "DropdownMenuItem",
    "DropdownMenuSubTrigger",
    "SelectItem",
    "CommandItem",
  ])

  // A text-* utility, after its variants and the `!` modifier, that sets a
  // color other than the item's own: not a size, an alignment or a wrap
  // mode.
  const NOT_A_COLOR =
    /^text-(xs|sm|base|lg|\d?xl|\[\d[^\]]*\]|left|center|right|justify|start|end|wrap|nowrap|balance|pretty|ellipsis|clip|current|inherit|accent-foreground)$/
  const isTextColor = (c: string) => {
    const utility = (c.split(":").pop() ?? "").replace(/^!|!$/g, "")
    return utility.startsWith("text-") && !NOT_A_COLOR.test(utility)
  }
  // An opaque background without a variant: a tile the content sits on.
  const isOpaqueBg = (c: string) => /^bg-(?!transparent$)[a-z][\w-]*$/.test(c)

  function localComponents(source: ts.SourceFile): Map<string, ts.Node> {
    const found = new Map<string, ts.Node>()
    const visit = (node: ts.Node) => {
      if (ts.isFunctionDeclaration(node) && node.name) found.set(node.name.text, node)
      if (ts.isVariableDeclaration(node) && ts.isIdentifier(node.name) && node.initializer) {
        found.set(node.name.text, node.initializer)
      }
      ts.forEachChild(node, visit)
    }
    visit(source)
    return found
  }

  function lucideIcons(source: ts.SourceFile): Set<string> {
    const found = new Set<string>()
    for (const s of source.statements) {
      if (
        ts.isImportDeclaration(s) &&
        ts.isStringLiteral(s.moduleSpecifier) &&
        s.moduleSpecifier.text === "lucide-react" &&
        s.importClause?.namedBindings &&
        ts.isNamedImports(s.importClause.namedBindings)
      ) {
        for (const e of s.importClause.namedBindings.elements) found.add(e.name.text)
      }
    }
    return found
  }

  type Item = { state: string; mutesIcons: boolean }

  function stuckContent(file: string, code: string): string[] {
    const source = ts.createSourceFile(file, code, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX)
    const components = localComponents(source)
    const icons = lucideIcons(source)
    const found: string[] = []
    const visit = (node: ts.Node, item: Item | undefined, onTile: boolean, seen: Set<string>) => {
      const tag = jsxTag(node)
      const name = tag?.tagName.getText(source)
      let inside = item
      let tile = onTile
      if (tag && name) {
        const className = attribute(tag, source, "className")
        const classes = className ? classesIn(className) : []
        const at = `${file}:${lineOf(source, tag)}: <${name}>`
        const custom = classes
          .map((c) => /^(data-\[[^\]]+\]):bg-accent$/.exec(c)?.[1])
          .find(Boolean)
        const state = HIGHLIGHTED[name] ?? custom
        if (state) {
          const mutesIcons = MUTES_ICONS.has(name) || classes.includes(MUTED_ICONS)
          inside = { state, mutesIcons }
          tile = false
          // The primitive: every state that puts the item on the accent
          // lets an icon without a text class follow the item's text.
          if (classes.includes(MUTED_ICONS)) {
            for (const c of classes.filter((c) => c.endsWith(":bg-accent"))) {
              const variant = c.slice(0, -":bg-accent".length)
              if (!classes.includes(`${variant}:[&_svg:not([class*='text-'])]:text-current`)) {
                found.push(`${at} ${variant}`)
              }
            }
          }
        } else if (item) {
          tile = onTile || classes.some(isOpaqueBg)
          // `group-<state>` follows the state of an item that is the group.
          const follows = ["in", "group"].some((v) =>
            classes.includes(`${v}-${item.state}:text-current`)
          )
          if (!tile && classes.some(isTextColor) && !follows) found.push(at)
          const isIcon = icons.has(name) || name.endsWith("Icon")
          if (onTile && item.mutesIcons && isIcon && !classes.some((c) => c.includes("text-"))) {
            found.push(at)
          }
          const local = components.get(name)
          if (local && !seen.has(name)) visit(local, item, tile, new Set([...seen, name]))
        }
      }
      ts.forEachChild(node, (child) => visit(child, inside, tile, seen))
    }
    visit(source, undefined, false, new Set())
    return [...new Set(found)]
  }

  it.each([
    ['<DropdownMenuItem><Check className="size-4 text-primary" /></DropdownMenuItem>', true],
    [
      '<DropdownMenuItem><Check className="size-4 text-primary in-data-[highlighted]:text-current" /></DropdownMenuItem>',
      false,
    ],
    [
      '<CommandItem><Check className="text-primary in-data-[highlighted]:text-current" /></CommandItem>',
      true,
    ],
    [
      '<CommandItem><Check className="text-primary in-data-[selected=true]:text-current" /></CommandItem>',
      false,
    ],
    [
      '<SelectPrimitive.Item><span><CheckIcon className="size-4 text-muted-foreground" /></span></SelectPrimitive.Item>',
      true,
    ],
    [
      '<DropdownMenuItem><Check className={cn("size-4", "text-primary")} /></DropdownMenuItem>',
      true,
    ],
    ['<DropdownMenuItem><Check className="size-4" /></DropdownMenuItem>', false],
    ['<p><Check className="size-4 text-primary" /></p>', false],
    [
      '<DropdownMenuItem><span className="text-xs text-muted-foreground">Hint</span></DropdownMenuItem>',
      true,
    ],
    [
      '<DropdownMenuItem><span className="text-xs text-muted-foreground in-data-[highlighted]:text-current">Hint</span></DropdownMenuItem>',
      false,
    ],
    ['<SelectItem><Icon className="size-3.5 text-muted-foreground" /></SelectItem>', true],
    ['<DropdownMenuItem><Icon className="dark:text-status-expiring" /></DropdownMenuItem>', true],
    ['<CommandItem><span className="text-muted-foreground/70">EUR</span></CommandItem>', true],
    [
      '<DropdownMenuItem><span className="text-[10px] font-medium">Note</span></DropdownMenuItem>',
      false,
    ],
    ['<DropdownMenuItem className="text-muted-foreground"><Plus />New</DropdownMenuItem>', false],
    // A translucent tile lets the accent through; an opaque one does not.
    [
      '<DropdownMenuItem><div className="bg-primary/10"><Building2 className="text-primary" /></div></DropdownMenuItem>',
      true,
    ],
    [
      '<CommandItem><div className="bg-muted"><Icon className="text-muted-foreground" /></div></CommandItem>',
      false,
    ],
    [
      '<CommandItem><span className="bg-primary text-primary-foreground">3</span></CommandItem>',
      false,
    ],
    // An icon without a text class on a tile is muted by the primitive.
    [
      '<CommandItem><span className="bg-primary"><CheckIcon className="size-3" /></span></CommandItem>',
      true,
    ],
    [
      '<CommandItem><span className="bg-primary"><CheckIcon className="size-3 text-current" /></span></CommandItem>',
      false,
    ],
    [
      '<DropdownMenuCheckboxItem><span className="bg-primary"><CheckIcon className="size-3" /></span></DropdownMenuCheckboxItem>',
      false,
    ],
    // The primitives.
    [
      "<DropdownMenuPrimitive.Item className=\"focus:bg-accent [&_svg:not([class*='text-'])]:text-muted-foreground\" />",
      true,
    ],
    [
      "<DropdownMenuPrimitive.Item className=\"focus:bg-accent [&_svg:not([class*='text-'])]:text-muted-foreground focus:[&_svg:not([class*='text-'])]:text-current\" />",
      false,
    ],
    [
      "<DropdownMenuPrimitive.SubTrigger className=\"focus:bg-accent data-[state=open]:bg-accent [&_svg:not([class*='text-'])]:text-muted-foreground focus:[&_svg:not([class*='text-'])]:text-current\" />",
      true,
    ],
    [
      "<CommandPrimitive.Item className=\"data-[selected=true]:bg-accent [&_svg:not([class*='text-'])]:text-muted-foreground focus:[&_svg:not([class*='text-'])]:text-current\" />",
      true,
    ],
    ['<DropdownMenuPrimitive.CheckboxItem className="focus:bg-accent" />', false],
    // A custom row on the accent.
    [
      '<li className="data-[selected=true]:bg-accent"><span className="text-xs text-muted-foreground">2 MB</span></li>',
      true,
    ],
    [
      '<li className="data-[selected=true]:bg-accent"><span className="text-muted-foreground in-data-[selected=true]:text-current">2 MB</span></li>',
      false,
    ],
    [
      '<li className="data-[selected=true]:bg-accent"><Icon className="text-chart-3-foreground in-data-[highlighted]:text-current" /></li>',
      true,
    ],
    [
      '<button className="group data-[state=open]:bg-accent"><Icon className="text-muted-foreground group-data-[state=open]:text-current" /></button>',
      false,
    ],
    [
      '<li className="hover:bg-muted/40"><span className="text-muted-foreground">2 MB</span></li>',
      false,
    ],
  ])("%s is flagged: %s", (jsx, stuck) => {
    expect(stuckContent("fixture.tsx", `const x = ${jsx}`).length > 0).toBe(stuck)
  })

  it.each([
    [
      'function Count() { return <span className="text-muted-foreground">3</span> }\nconst x = <CommandItem><Count /></CommandItem>',
      true,
    ],
    [
      'const Count = () => <span className="text-muted-foreground in-data-[selected=true]:text-current">3</span>\nconst x = <CommandItem><Count /></CommandItem>',
      false,
    ],
    [
      'function Count() { return <span className="text-muted-foreground">3</span> }\nconst x = <p><Count /></p>',
      false,
    ],
    [
      'import { Ban } from "lucide-react"\nfunction Mark() { return <span className="bg-destructive"><Ban className="size-3" /></span> }\nconst x = <CommandItem><Mark /></CommandItem>',
      true,
    ],
  ])("a component of the same file: %s is flagged: %s", (code, stuck) => {
    expect(stuckContent("fixture.tsx", code).length > 0).toBe(stuck)
  })

  it("content with a color of its own follows the item's text when highlighted", () => {
    const ITEM =
      /\b(DropdownMenu\w*(Item|SubTrigger)|SelectItem|CommandItem|\w+Primitive\.(Item|CheckboxItem|RadioItem|SubTrigger))\b/
    const offenders = SOURCES.filter((f) => f.endsWith(".tsx")).flatMap((f) => {
      const code = readFileSync(join(SRC, f), "utf8")
      return ITEM.test(code) || /data-\[[^\]]+\]:bg-accent/.test(code) ? stuckContent(f, code) : []
    })
    const mutedOnAccent = MODES.map(
      (mode) => `${mode} ${measure(mode, { text: "muted-foreground", on: HIGHLIGHT }).toFixed(2)}:1`
    )
    expect(offenders, `muted-foreground on the accent: ${mutedOnAccent.join(", ")}`).toEqual([])
  })
})

// #3347: an element on the full accent sets the accent's text color in the
// same state: the foreground on the dark mode accent is 2.25:1, and a
// selected file row kept it. `bg-accent` takes `text-accent-foreground`,
// `data-[selected=true]:bg-accent` takes
// `data-[selected=true]:text-accent-foreground`. The scan reads the string
// literals in each element's className.
describe("text on the accent", () => {
  function plainText(file: string, code: string): string[] {
    const source = ts.createSourceFile(file, code, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX)
    const found: string[] = []
    const visit = (node: ts.Node) => {
      const tag = jsxTag(node)
      const className = tag && attribute(tag, source, "className")
      if (tag && className) {
        const classes = classesIn(className)
        for (const c of classes.filter((c) => c === "bg-accent" || c.endsWith(":bg-accent"))) {
          const text = `${c.slice(0, -"bg-accent".length)}text-accent-foreground`
          if (!classes.includes(text)) found.push(`${file}:${lineOf(source, tag)}: ${c}`)
        }
      }
      ts.forEachChild(node, visit)
    }
    visit(source)
    return found
  }

  it.each([
    ['<div className={cn("px-4", selected ? "bg-accent" : "hover:bg-muted/40")} />', true],
    ['<div className={cn("px-4", selected && "bg-accent text-accent-foreground")} />', false],
    ['<div className="data-[selected=true]:bg-accent" />', true],
    [
      '<div className="data-[selected=true]:bg-accent data-[selected=true]:text-accent-foreground" />',
      false,
    ],
    ['<div className="hover:bg-accent hover:text-foreground" />', true],
    ['<div className="hover:bg-accent hover:text-accent-foreground" />', false],
    ['<div className="bg-accent/15 text-foreground" />', false],
  ])("%s is flagged: %s", (jsx, flagged) => {
    expect(plainText("fixture.tsx", `const x = ${jsx}`).length > 0).toBe(flagged)
  })

  it("an element on the accent takes the accent's text color", () => {
    const offenders = SOURCES.filter((f) => f.endsWith(".tsx")).flatMap((f) => {
      const code = readFileSync(join(SRC, f), "utf8")
      return code.includes("bg-accent") ? plainText(f, code) : []
    })
    const onAccent = MODES.map(
      (mode) => `${mode} ${measure(mode, { text: "foreground", on: HIGHLIGHT }).toFixed(2)}:1`
    )
    expect(offenders, `foreground on the accent: ${onAccent.join(", ")}`).toEqual([])
  })
})

// #3148, #3347: the ghost variant hovers on `dark:hover:bg-accent/50` with
// `dark:hover:text-foreground`, which outrank `hover:bg-destructive/10` and
// `hover:text-destructive` in dark mode. A ghost button that turns red on
// hover puts the red on the amber tint (2.2:1 to 2.5:1) unless it sets
// `dark:hover:bg-destructive/10`, and loses the red unless it sets
// `dark:hover:text-destructive`. #3352: the outline variant hovers on
// `hover:bg-accent`, where red is 3.65:1 in light mode, and sets
// `dark:hover:text-foreground` too, so a red outline button sets
// `hover:bg-destructive/10` and `dark:hover:text-destructive`; its dark
// hover tint keeps the red at 4.5:1. The scan reads the string literals in
// each ghost or outline Button's className.
describe("red ghost and outline buttons", () => {
  const redOnHover = (c: string) => c.split(":").includes("hover") && isRedClass(c)
  const RED_HOVER: Record<string, string[]> = {
    ghost: ["dark:hover:bg-destructive/10", "dark:hover:text-destructive"],
    outline: ["hover:bg-destructive/10", "dark:hover:text-destructive"],
  }

  function bareRedButtons(file: string, code: string): string[] {
    const source = ts.createSourceFile(file, code, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX)
    const found: string[] = []
    const visit = (node: ts.Node) => {
      const tag = jsxTag(node)
      const variant =
        tag &&
        tag.tagName.getText(source) === "Button" &&
        Object.keys(RED_HOVER).find((v) => hasVariant(tag, source, v))
      if (tag && variant) {
        const className = attribute(tag, source, "className")
        const classes = className ? classesIn(className) : []
        if (classes.some(redOnHover) && !RED_HOVER[variant].every((c) => classes.includes(c))) {
          found.push(`${file}:${lineOf(source, tag)}: <Button variant="${variant}">`)
        }
      }
      ts.forEachChild(node, visit)
    }
    visit(source)
    return found
  }

  it.each([
    ['<Button variant="ghost" className="text-muted-foreground hover:text-destructive" />', true],
    [
      '<Button variant="ghost" className="text-destructive hover:bg-destructive/10 hover:text-destructive" />',
      true,
    ],
    [
      '<Button variant="ghost" className={cn("size-8", busy ? "" : "hover:text-destructive")} />',
      true,
    ],
    [
      '<Button variant="ghost" className="hover:bg-destructive/10 hover:text-destructive dark:hover:bg-destructive/10" />',
      true,
    ],
    [
      '<Button variant="ghost" className="hover:bg-destructive/10 hover:text-destructive dark:hover:bg-destructive/10 dark:hover:text-destructive" />',
      false,
    ],
    [
      '<Button variant="outline" className="text-destructive hover:bg-destructive/10 hover:text-destructive" />',
      true,
    ],
    [
      '<Button variant="outline" className="text-destructive hover:text-destructive dark:hover:text-destructive" />',
      true,
    ],
    [
      '<Button variant="outline" className="text-destructive hover:bg-destructive/10 hover:text-destructive dark:hover:text-destructive" />',
      false,
    ],
    [
      '<Button variant="outline" className="text-destructive border-destructive/40 hover:bg-destructive/10" />',
      false,
    ],
    ['<Button variant="ghost" className="text-destructive" />', false],
    ['<Button className="hover:text-destructive" />', false],
  ])("%s is flagged: %s", (jsx, bare) => {
    expect(bareRedButtons("fixture.tsx", `const x = ${jsx}`).length > 0).toBe(bare)
  })

  it("a ghost or outline button that turns red on hover sets the red tint and the dark red text", () => {
    const offenders = SOURCES.filter((f) => f.endsWith(".tsx")).flatMap((f) => {
      const code = readFileSync(join(SRC, f), "utf8")
      return code.includes("text-destructive") ? bareRedButtons(f, code) : []
    })
    expect(offenders).toEqual([])
  })
})

// #3383: a focus indicator needs 3:1 against the surface it sits on (WCAG
// 1.4.11). The primitives drew a translucent ring, `ring-ring/50`, at 1.60:1
// to 1.71:1 in light mode and 2.62:1 to 2.74:1 in dark mode, and an invalid
// or destructive ring at `destructive/20` and `/40`, 1.43:1 to 2.00:1. The
// scan reads every string literal in the app and collects the ring and
// outline colors that show focus: a class with a focus or aria-invalid
// variant, or a ring or outline color in a string that also sets a focus
// width (`ring-sidebar-ring focus-visible:ring-2`). It fails on a translucent
// one and measures each solid one on the page, a card, a popover, muted and
// the sidebar, in the modes it applies to. A ring on a selected row sits on
// the accent and is measured with the file row above. A color held in
// another string than its focus width is not seen.
describe("focus rings and outlines", () => {
  type FocusColor = { at: string; cls: string; name: string; alpha: number; modes: Mode[] }

  // Splits `has-[>button:focus-visible]:ring-2` at the colons outside brackets.
  function splitVariants(c: string): string[] {
    const parts: string[] = []
    let depth = 0
    let part = ""
    for (const ch of c) {
      if (ch === "[") depth++
      if (ch === "]") depth--
      if (ch === ":" && depth === 0) {
        parts.push(part)
        part = ""
      } else {
        part += ch
      }
    }
    return [...parts, part]
  }

  const COLOR = /^(?:ring|outline)-([a-z][\w-]*?)(?:\/(.+))?$/
  const NOT_COLOR =
    /^(?:ring-(?:inset|offset-.*)|outline-(?:none|hidden|solid|dashed|dotted|double|offset-.*))$/
  const WIDTH = /^(?:ring|outline)(?:-\d+|-\[[^\]]+\])?$/
  const showsFocus = (variant: string) => variant.includes("focus") || variant === "aria-invalid"

  function alphaOf(raw: string | undefined): number {
    if (raw === undefined) return 1
    const m = /^(\d+)$|^\[([\d.]+)%?\]$/.exec(raw)
    return m ? (m[1] ? Number(m[1]) / 100 : Number(m[2])) : 0
  }

  function focusColors(file: string, code: string): FocusColor[] {
    const kind = file.endsWith(".tsx") ? ts.ScriptKind.TSX : ts.ScriptKind.TS
    const source = ts.createSourceFile(file, code, ts.ScriptTarget.Latest, true, kind)
    const found: FocusColor[] = []
    const visit = (node: ts.Node) => {
      if (ts.isStringLiteralLike(node) || ts.isTemplateLiteralToken(node)) {
        const classes = node.text
          .split(/\s+/)
          .filter(Boolean)
          .map((cls) => {
            const parts = splitVariants(cls)
            const utility = (parts.pop() ?? "").replace(/^!|!$/g, "")
            return { cls, variants: parts, utility }
          })
        const sized = classes.some((k) => k.variants.some(showsFocus) && WIDTH.test(k.utility))
        const onAccent = classes.some((k) => k.utility === "ring-offset-accent")
        const line = source.getLineAndCharacterOfPosition(node.getStart(source)).line + 1
        for (const k of classes) {
          const m = COLOR.exec(k.utility)
          if (!m || NOT_COLOR.test(k.utility)) continue
          if (!sized && !k.variants.some(showsFocus)) continue
          if (onAccent || k.variants.some((v) => v.includes("selected"))) continue
          found.push({
            at: `${file}:${line}`,
            cls: k.cls,
            name: m[1],
            alpha: alphaOf(m[2]),
            modes: k.variants.includes("dark") ? ["dark"] : MODES,
          })
        }
      }
      ts.forEachChild(node, visit)
    }
    visit(source)
    return found
  }

  it.each([
    ['"focus-visible:ring-[3px] focus-visible:ring-ring/50"', ["focus-visible:ring-ring/50"]],
    ['"focus-visible:ring-[3px] focus-visible:ring-ring"', ["focus-visible:ring-ring"]],
    ['"ring-sidebar-ring focus-visible:ring-2"', ["ring-sidebar-ring"]],
    [
      '"aria-invalid:border-destructive dark:aria-invalid:ring-destructive/40"',
      ["dark:aria-invalid:ring-destructive/40"],
    ],
    ['"focus-visible:outline-2 focus-visible:outline-ring/50"', ["focus-visible:outline-ring/50"]],
    [
      '"has-[input:focus-visible]:ring-[3px] has-[input:focus-visible]:ring-ring"',
      ["has-[input:focus-visible]:ring-ring"],
    ],
    [
      '"ring-ring ring-inset has-[>button:focus-visible]:ring-2 data-[selected=true]:ring-accent-foreground"',
      ["ring-ring"],
    ],
    [
      '"focus-visible:ring-accent-foreground focus-visible:ring-offset-2 focus-visible:ring-offset-accent"',
      [],
    ],
    ['"ring-2 ring-primary ring-offset-2 ring-offset-background"', []],
    ['"focus-visible:outline-none focus-visible:ring-offset-2 outline-hidden"', []],
  ])("%s shows focus with %j", (literal, expected) => {
    expect(focusColors("fixture.ts", `const x = ${literal}`).map((f) => f.cls)).toEqual(expected)
  })

  const ALL = SOURCES.flatMap((f) => {
    const code = readFileSync(join(SRC, f), "utf8")
    return /\b(?:ring|outline)-/.test(code) ? focusColors(f, code) : []
  })

  it("the scan sees the primitives' rings", () => {
    expect(ALL.some((f) => f.at.startsWith("components/ui/button.tsx:"))).toBe(true)
    expect(ALL.some((f) => f.at.startsWith("components/ui/sidebar.tsx:"))).toBe(true)
  })

  it("no focus ring or outline is translucent", () => {
    expect(ALL.filter((f) => f.alpha < 1).map((f) => `${f.at}: ${f.cls}`)).toEqual([])
  })

  // The image viewer is black in both themes, so the white outline of its
  // thumbnail strip (21:1 there) never sits on a theme surface. Quick view's
  // photo thumbnails sit on a black band over the cover in both themes; the
  // next test measures their white outline there.
  const OFF_THEME = new Set([
    "components/files/ImageStrip.tsx focus-visible:outline-white",
    "components/items/CommodityPreviewPhotos.tsx focus-visible:outline-white",
  ])

  // The band is at least 67% black where the outline runs
  // (CommodityPreviewPhotos.tsx), over a photo that may be pure white.
  it("the white outline of Quick view's photo thumbnails reaches 3:1 on their band", () => {
    const white: Vec3 = [1, 1, 1]
    const band = over([0, 0, 0], 0.67, white)
    expect(contrast(white, band)).toBeGreaterThanOrEqual(MIN_ICON)
  })

  it("every focus ring or outline reaches 3:1 on each surface it can sit on", () => {
    const first = new Map<string, FocusColor>()
    for (const f of ALL) {
      if (OFF_THEME.has(`${f.at.replace(/:\d+$/, "")} ${f.cls}`)) continue
      const key = `${f.name}/${f.alpha}/${f.modes.join()}`
      if (!first.has(key)) first.set(key, f)
    }
    const failures = [...first.values()].flatMap((f) =>
      f.modes.flatMap((mode) =>
        FOCUS_SURFACES.flatMap((s) => {
          const ratio = measure(mode, { text: f.name, alpha: f.alpha, on: [[s, 1]] })
          return ratio < MIN_ICON
            ? [`${f.at}: ${f.cls} on ${s} in ${mode} mode is ${ratio.toFixed(2)}:1`]
            : []
        })
      )
    )
    expect(failures).toEqual([])
  })
})
