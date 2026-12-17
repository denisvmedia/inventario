import { readFileSync } from "node:fs"
import { join } from "node:path"

/*
  Color math for the contrast tests: reads the theme tokens from
  src/index.css and measures WCAG contrast the way the browser draws the
  colors.

  Tailwind compiles `bg-x/10` to `color-mix(in oklab, var(--x) 10%,
  transparent)`, which is color x at alpha 0.1. The browser composites that
  over the surface in gamma-encoded sRGB. A color outside sRGB is clipped
  per channel, as Chromium draws it and as axe measures it; a token this
  repository tunes for contrast lies inside sRGB, so that what is measured
  is what every display shows.
*/

export type Oklch = { l: number; c: number; h: number; alpha: number }
export type Vec3 = [number, number, number]
export type Mode = "light" | "dark"

export const MODES: Mode[] = ["light", "dark"]

const css = readFileSync(join(__dirname, "..", "index.css"), "utf8").replace(
  /\/\*[\s\S]*?\*\//g,
  ""
)

function declarations(selector: string): Map<string, string> {
  const escaped = selector.replace(/[.]/g, "\\.")
  const body = new RegExp(`^${escaped}\\s*\\{([^}]*)\\}`, "m").exec(css)?.[1]
  if (body === undefined) throw new Error(`no ${selector} block in index.css`)
  const out = new Map<string, string>()
  for (const m of body.matchAll(/--([\w-]+)\s*:\s*([^;]+);/g)) out.set(m[1], m[2].trim())
  return out
}

const root = declarations(":root")
const tokens: Record<Mode, Map<string, string>> = {
  light: root,
  dark: new Map([...root, ...declarations(".dark")]),
}

function part(raw: string): number {
  return raw.endsWith("%") ? Number(raw.slice(0, -1)) / 100 : Number(raw)
}

/** The value of `--<name>` in a mode; `.dark` falls back to `:root`. */
export function token(mode: Mode, name: string): Oklch {
  const value = tokens[mode].get(name)
  const m = value?.match(/^oklch\(\s*([\d.]+%?)\s+([\d.]+)\s+([\d.]+)\s*(?:\/\s*([\d.]+%?)\s*)?\)$/)
  if (!m) throw new Error(`--${name} in ${mode} mode is not an oklch() color: ${value}`)
  return { l: part(m[1]), c: Number(m[2]), h: Number(m[3]), alpha: m[4] ? part(m[4]) : 1 }
}

export function oklab({ l, c, h }: Oklch): Vec3 {
  const rad = (h * Math.PI) / 180
  return [l, c * Math.cos(rad), c * Math.sin(rad)]
}

// OKLab to linear sRGB, with the matrices from Björn Ottosson's definition.
function linearSrgb(color: Oklch): Vec3 {
  const [l, a, b] = oklab(color)
  const l3 = (l + 0.3963377774 * a + 0.2158037573 * b) ** 3
  const m3 = (l - 0.1055613458 * a - 0.0638541728 * b) ** 3
  const s3 = (l - 0.0894841775 * a - 1.291485548 * b) ** 3
  return [
    4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3,
    -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3,
    -0.0041960863 * l3 - 0.7034186147 * m3 + 1.707614701 * s3,
  ]
}

export function inGamut(color: Oklch): boolean {
  return linearSrgb(color).every((x) => x >= -1e-4 && x <= 1 + 1e-4)
}

function encode(x: number): number {
  const v = Math.min(1, Math.max(0, x))
  return v <= 0.0031308 ? 12.92 * v : 1.055 * v ** (1 / 2.4) - 0.055
}

function decode(x: number): number {
  return x <= 0.04045 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4
}

export function srgb(color: Oklch): Vec3 {
  return linearSrgb(color).map(encode) as Vec3
}

export function over(fg: Vec3, alpha: number, bg: Vec3): Vec3 {
  return fg.map((f, i) => alpha * f + (1 - alpha) * bg[i]) as Vec3
}

function luminance(rgb: Vec3): number {
  const [r, g, b] = rgb.map(decode)
  return 0.2126 * r + 0.7152 * g + 0.0722 * b
}

export function contrast(a: Vec3, b: Vec3): number {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x)
  return (hi + 0.05) / (lo + 0.05)
}

/** `color-mix(in oklab, <a> <share>, <b>)` of two opaque tokens. */
export function mix(mode: Mode, a: string, share: number, b: string): Oklch {
  const [pa, pb] = [oklab(token(mode, a)), oklab(token(mode, b))]
  const [l, x, y] = pa.map((v, i) => v * share + pb[i] * (1 - share))
  return { l, c: Math.hypot(x, y), h: (Math.atan2(y, x) * 180) / Math.PI, alpha: 1 }
}

/** A layer of a surface: a token and the alpha it is drawn at. */
export type Layer = readonly [token: string, alpha: number]

/** Composites the layers, bottom first; the bottom one must be opaque. */
export function surface(mode: Mode, layers: readonly Layer[]): Vec3 {
  const [first, ...rest] = layers
  let rgb = srgb(token(mode, first[0]))
  for (const [name, alpha] of rest) {
    const color = token(mode, name)
    rgb = over(srgb(color), alpha * color.alpha, rgb)
  }
  return rgb
}

/** Splits `bg-x/10` into the token and its alpha; `bg-x` is opaque. */
export function bgLayer(className: string): Layer {
  const m = /^bg-([\w-]+?)(?:\/(\d+))?$/.exec(className)
  if (!m) throw new Error(`not a bg-* class: ${className}`)
  return [m[1], m[2] ? Number(m[2]) / 100 : 1]
}

/** The token behind a `text-x` class. */
export function textToken(className: string): string {
  if (!className.startsWith("text-")) throw new Error(`not a text-* class: ${className}`)
  return className.slice("text-".length)
}
