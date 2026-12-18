# Styles and tokens

Tailwind v4 + OKLCH tokens. The visual contract is canonical in the
internal design mock; this doc covers the Inventario codebase's
translation and the rules every PR must respect.

## Tailwind v4 setup

`frontend/src/index.css` is the **single source of truth** for CSS:

```css
@import "tailwindcss" source(none);
@source "../index.html";
@source "./**/*.{ts,tsx}";
@source not "./**/*.test.{ts,tsx}";
@source not "./test";
@import "tw-animate-css";

@custom-variant short (@media (max-height: 500px));
@custom-variant dark (&:is(.dark *));

@theme inline {
  --radius-sm: calc(var(--radius) - 4px);
  --radius-md: calc(var(--radius) - 2px);
  --radius-lg: var(--radius);
  --radius-xl: calc(var(--radius) + 4px);
  --color-background: var(--background);
  --color-foreground: var(--foreground);
  --color-primary: var(--primary);
  /* … one --color-* per token … */
}

:root { /* light mode token values */ }
.dark { /* dark mode token values */ }
```

Use `short:` to compact previews and their controls at heights up to 500px.
Keep production classes in the app markup. Test fixtures and localization
catalogs are outside the Tailwind scan.

Three layers:

1. `:root { --foo: <oklch …>; }` — the literal value per mode. Light is
   on `:root`, dark is on `.dark`.
2. `@theme inline { --color-foo: var(--foo); }` — registers the token
   with Tailwind so `text-foo`, `bg-foo`, `border-foo` exist.
3. Components consume the token via Tailwind utilities only. **Never**
   write `color: oklch(...)` or `color: var(--foo)` directly inside a
   component's CSS or `style={}`.

## OKLCH only

Every color is in OKLCH. Why: perceptually uniform across light/dark,
plays well with token-based dark mode, no `#hex` / `hsl()` drift.

```css
--background: oklch(0.985 0.004 75);   /* warm off-white */
--foreground: oklch(0.18 0.012 60);    /* near-black */
--primary:    oklch(0.26 0.02 60);     /* dark amber-tinted */
--accent:     oklch(0.85 0.12 75);     /* THE amber accent */
```

Hard rules:

- **No `hsl()` wrappers.** The token holds raw OKLCH; we never wrap it.
  This is a deliberate break from the legacy shadcn template.
- **No `#hex` anywhere** — not in CSS, not in `style={}`, not in inline
  SVG fills. Use the token (`fill-current`, `text-chart-1-foreground`, …).
- **No Tailwind named colors.** `text-amber-500`, `bg-green-100` are
  bans on sight — use the domain token (`text-status-expiring`) or the
  text shade of a chart color (`text-chart-1-foreground`).

## Dark mode

Dark mode toggles via the `.dark` class on `<html>`, written by
`useTheme()` (`src/components/theme-provider.tsx`). All `--color-*`
references resolve to the dark variant automatically — components write
the same Tailwind class in either mode.

```css
.dark {
  --background: oklch(0.155 0.01 55);
  --foreground: oklch(0.96 0.006 70);
  --primary:    oklch(0.88 0.09 75);   /* light amber in dark */
  --border:     oklch(1 0 0 / 10%);    /* white at 10% opacity */
}
```

Rules:

- **Both modes are first-class.** Every new token gets a value in both
  `:root` and `.dark`.
- **Never test only one mode.** When you take screenshots
  ([screenshots.md](screenshots.md)), capture both themes.
- **No `dark:` Tailwind variants on color tokens.** Tokens already swap
  via the `.dark` class. `dark:` is reserved for one-off layout tweaks
  (e.g. a border that should disappear in dark) and used sparingly.

## Density

Density scales the whole interface. There are three steps:

```ts
type Density = "comfortable" | "cozy" | "compact"
```

`DensityProvider` (`src/hooks/useDensity.tsx`) sets the root font size on
`<html>`: 100% for Comfortable (the default), 93.75% for Cozy and 87.5% for
Compact, which is 16px, 15px and 14px at the browser's default text size.
Everything sized in rem follows: Tailwind's text sizes, spacing, control
heights, icon sizes and the sidebar width. Media-query breakpoints do not
move, because a `rem` in a media query is the browser's default size, not
the root's; container-query variants (`@md:`) do. The value is stored per device in `localStorage`, followed
across tabs through the `storage` event, and set in a layout effect so the
first paint already has it. Print resets the root to 100% (`index.css`).

So that density reaches a new surface, size it in rem: theme spacing and
text utilities (`p-3`, `size-18`, `-ml-6.5`, `text-sm`) or an arbitrary
`rem` value. Keep `px` for hairlines, focus rings, and sizes that JavaScript
measures or positions in pixels (the onboarding tour card is 320px wide
because its placement code assumes that width). The `text-[10px]` and
`text-[11px]` labels stay in px on purpose: they are the smallest text in
the app, and Compact would take them under 10px. The `Input` and `Textarea`
primitives keep 16px text below `md` whatever the density, because iOS
Safari zooms into a focused field with smaller text; a field that needs
smaller text sets it from `md` up (`md:text-sm`), because a plain `text-sm`
replaces that floor. A touch target that must stay 44px uses
`size-[max(2.75rem,44px)]`, not `size-11`, which Compact takes to 38.5px.

The provider also mirrors the value into `<html data-density="…">`, so CSS
can tune a surface further for one density:

```css
[data-density="compact"] .row { padding-block: 0.5rem; }
```

## Domain tokens

Beyond shadcn defaults, the design encodes domain semantics. Always use
the domain token over a generic chart or status color:

| Token | Light value | Use |
| --- | --- | --- |
| `--status-active` | `oklch(0.475 0.149 145)` | Green — in use / valid warranty; text-safe on its `/10` tint |
| `--status-expiring` | `oklch(0.525 0.11 75)` | Amber — within 60 days; text-safe on its `/10` tint |
| `--status-expired` | `oklch(0.535 0.217 25)` | Red — past due; text-safe on its `/10` tint |
| `--status-none` | `oklch(0.52 0 0)` | Gray — no warranty; text-safe on its `/10` tint |
| `--item-status-in-use` … `--item-status-stolen` | `oklch(0.48–0.52 …)` | Item status pills and the icons of the Change status menu, one hue per status (`COMMODITY_STATUS_TONES`); text-safe on their `/10` tint |
| `--chart-1` … `--chart-5` | warm amber → red | Data viz fills and `bg-chart-N/10` tints; never text |
| `--chart-1-foreground` … `--chart-4-foreground` | `oklch(0.485–0.535 …)` | Text and icons in a chart hue, such as file categories and the User role badge; text-safe on the chart color's `/10` tint |
| `--tag-amber` … `--tag-muted` | tag-only palette | Tag pills (closed enum, not chart colors); text-safe on their `/10` and `/15` tint |
| `--sidebar` etc. | warm off-white | Sidebar surface — distinct from page bg |

Resolve the domain via `commodityKeys`-style config maps; never inline
the ternary at render:

```ts
WARRANTY_STATUS_CONFIG[status].color   // "text-status-active"
WARRANTY_STATUS_CONFIG[status].bg      // "bg-status-active/10"
WARRANTY_STATUS_CONFIG[status].label   // "Active" (i18n key in real code)
```

## Spacing patterns

| Surface | Outer | Inner |
| --- | --- | --- |
| Page | `flex flex-col gap-6 p-6 max-w-2xl mx-auto w-full` (or `max-w-4xl` for list) | `space-y-5` inside cards |
| Card | `rounded-xl border border-border bg-card p-6 space-y-5` | tight rows: `py-3.5` |
| Stat card | `rounded-xl border border-border bg-card px-4 py-3 flex items-center gap-3` | icon `size-8` |
| Stats row | `grid grid-cols-2 gap-4 lg:grid-cols-4` | — |
| Settings rows | `divide-y divide-border` | each row `flex items-center justify-between py-3.5` |

Rules:

- **`gap-*` between siblings, `space-y-*` inside containers.** Never mix
  `mt-*` and `mb-*` on individual children to get the same spacing — use
  the parent's `gap` / `space-y`.
- **`p-6` for cards, `py-3.5` for list rows.** These are the magic
  numbers from the mock; don't drift.
- **Don't introduce new spacing scales.** Tailwind's default scale (with
  `0.5` increments) is enough. If you need 14px, use `py-3.5`, not a
  custom token.

## Typography

shadcn provides no default element styles. Apply Tailwind classes
explicitly:

| Role | Classes |
| --- | --- |
| Page title (h1) | `scroll-m-20 text-3xl font-semibold tracking-tight` |
| Section heading (h2) | `text-base font-semibold` |
| Body | `text-sm leading-relaxed` |
| Muted | `text-sm text-muted-foreground` |
| Overline | `text-xs font-semibold uppercase tracking-widest text-muted-foreground` |
| Stat value | `text-2xl font-bold tracking-tight` |
| Code / mono | `font-mono text-xs` |

Use them in this exact form so the visual rhythm stays consistent across
pages. The design mock lists more — mirror them
when adding a new role.

## `tw-animate-css`, not `@tailwindcss/animate`

The mock left `@tailwindcss/animate` behind. We use `tw-animate-css`
(imported at the top of `index.css`) for `animate-in`, `animate-out`,
`fade-in-0`, `slide-in-from-top-2`, etc. Never install the legacy package.

## No drop shadows

The visual language uses borders, not shadows. The one exception is
`shadow-xs` on inputs (built into the shadcn `Input` primitive). Don't
add `shadow-md` / `shadow-lg` anywhere — when you reach for one, you
probably want a heavier border or a `border-border/60` subtle outline.

## Do / don't

| Do | Don't |
| --- | --- |
| `text-status-active` | `text-green-500` |
| `bg-chart-1/10 text-chart-1-foreground` | `bg-amber-100 text-amber-700`, or `text-chart-1` |
| `text-destructive` | `text-red-500` |
| Add a token in `index.css` (both modes) | Hardcode `oklch(...)` in a component |
| `cn(base, conditional)` | `` `${base} ${cond ? "…" : ""}` `` |
| `gap-6` between sections | `mt-6` then `mb-6` |
| `rounded-lg` (card), `rounded-xl` (large) | Pixel-perfect `rounded-[10px]` |
| Borders for elevation | Drop shadows |
| One color from the warm-amber palette | Purple / indigo / violet — **the theme has no purple** |

## Adding a new token

When the design genuinely needs a new color (a new status, a new chart
slot):

1. Add the OKLCH value to `:root` in `frontend/src/index.css`.
2. Add the dark-mode value to `.dark` in the same file.
3. Register it in `@theme inline` as `--color-<name>: var(--<name>);`.
4. Mirror the change in the internal design mock's `src/index.css` so
   the mock and the app stay in lockstep. Reference the mock PR in the
   Inventario PR.
5. Use the new token via the Tailwind utility (`text-<name>`,
   `bg-<name>`, `border-<name>`).
