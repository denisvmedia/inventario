# Components

Where components live, what each layer is allowed to do, and how to add a
new one.

## Three layers

```
frontend/src/components/
├── ui/              # vendored shadcn primitives (Radix-based)
├── routing/         # composition-only — ProtectedRoute, GroupRequiredRoute, RouteTitle, UngroupedRedirect
├── auth/            # cross-page composites for the auth pages
├── coming-soon/     # ComingSoonBanner / ComingSoonPage registry
├── dashboard/       # widgets shared across dashboard surfaces
├── exports/         # cross-page composites for exports/restore
├── files/           # file-list helpers
├── groups/          # group-settings composites
├── items/           # commodity composites
├── locations/       # locations / areas composites
├── tags/            # tag pill, color picker, badges
├── search/          # search composites
└── <Standalone>.tsx # AppSidebar, AppLogo, CommandPalette, GroupSelector, ModeToggle, …

frontend/src/features/<name>/
└── (api.ts, hooks.ts, keys.ts, schemas.ts — no .tsx)
```

Three categories with three rule sets:

### `components/ui/` — shadcn primitives

Vendored copies of shadcn's new-york style primitives (Button, Dialog,
Sheet, DropdownMenu, Sidebar, Sonner toaster, …). Owned upstream by
shadcn and mirrored 1:1 against the internal design mock.

Rules:

- **Never edit a primitive directly.** If you need a variant, extend via
  `cva` or wrap. If shadcn upstream changes, re-run `npx shadcn@latest add
  <component>` from `frontend/` to refresh the file.
- **Mirror the mock.** When the design mock bumps a primitive, copy 1:1.
  Document the diff in the PR if you must deviate (e.g. swapping
  `next-themes` out of `sonner.tsx`).
- **No `forwardRef`.** React 19 + Tailwind v4 lets primitives accept `ref`
  as a prop. Match the existing files.
- **One primitive per file** named after the component. Re-exports go via
  the file's named exports — there is no barrel.
- **Excluded from coverage.** `src/components/ui/**` is in
  `vitest.config.ts`'s `coverage.exclude`. Test composites that consume
  them, not the primitives themselves.

When to add a new primitive: only when you need a Radix primitive the
project doesn't already vendor. `npx shadcn@latest add <name>` is the
on-ramp; the CLI will copy the file in and add the import. Pick the
component name from <https://ui.shadcn.com/docs/components>.

### `components/<Name>.tsx` (and folders) — cross-feature components

Used by 2+ feature slices, or owns a domain concept that should look the
same everywhere (e.g. `WarrantyBadge`, `CurrencyCombobox`, `AppSidebar`,
`CommandPalette`, `TagPill`).

Rules:

- **No data fetching inside.** Composite components accept props; the
  feature page above them does the `useQuery` / `useMutation`. Exceptions
  are explicit cross-feature shells (`AppSidebar` reads `useCurrentUser` /
  `useCurrentGroup` because every page renders it).
- **Accept `className?`** for layout flexibility at the call site, and
  merge it with `cn(base, className)` from `@/lib/utils`.
- **Don't accept `style`** unless the value is dynamic from data (e.g. a
  tag's color token). Tokens win over inline styles — see
  [styles-and-tokens.md](styles-and-tokens.md).
- **Never import from `pages/`.** Page → component is one-way; the moment
  a component needs a page, it has become a page wrapper.
- **Stay dumb.** Props in, JSX out. If state lives across renders, lift it
  to the page that owns the route boundary.
- **A folder is a component family.** Group related composites under
  `components/<feature>/` (`exports/ExportRow.tsx`, `exports/WizardSteps.tsx`)
  rather than spraying `ExportRow.tsx` directly into `components/`.

### `pages/<Page>.tsx` — route components

One file (or one folder) per route in `app/router.tsx`. A page does:

1. Reads URL params via `useParams` / `useSearchParams`.
2. Calls the feature slice's hooks (`useCommodities`, `useCommodity`, …).
3. Composes UI primitives + cross-feature components into a layout.
4. Owns top-level state that the route boundary scopes (open dialog,
   wizard step, draft form values).

Rules:

- **Code-split via `React.lazy`** in `app/router.tsx`. Real pages are
  always lazy; placeholder pages share `PlaceholderPage` and stay eager.
- **Page wrapper:** start every page with the standard outer shell (mock
  pattern):
  ```tsx
  <div className="flex flex-col gap-6 p-6 max-w-2xl mx-auto w-full">…</div>
  ```
  Use `max-w-2xl` for settings/detail and `max-w-4xl` for list/data pages.

## Variants via `cva`

shadcn primitives encode variants using `class-variance-authority` (`cva`).
Mirror that pattern when extending — never reach for prop-driven `if/else`
class concatenation:

```tsx
const buttonVariants = cva("base classes", {
  variants: {
    variant: { default: "…", outline: "…", ghost: "…" },
    size: { default: "h-9", sm: "h-8", lg: "h-10", icon: "size-9" },
  },
  defaultVariants: { variant: "default", size: "default" },
})
```

Domain-specific badges follow the same shape — `WarrantyBadge` reads
`WARRANTY_STATUS_CONFIG[status]` from a config map and applies the matching
classes. Don't inline ternaries on color or icon choice.

## Compose, don't theme-drill

A new "X but with a green border" is almost never a new component. Reach
for a className override at the call site first:

```tsx
<Card className="border-status-active/40">…</Card>
```

When the override repeats 3+ times, extract a thin wrapper (still in
`components/`) — never duplicate primitive markup.

## Content of menu, select and command items

A highlighted `DropdownMenuItem`, `SelectItem` or `CommandItem` sits on
`bg-accent` and its label turns `text-accent-foreground`. Content that sets
a color of its own keeps it there: muted text is 1.28:1 on the accent in
dark mode and 3.76:1 in light mode, primary 1.75:1. So a secondary line, a
count, a muted or colored icon and a check mark inside an item follow the
item's text while it is highlighted:

```tsx
<DropdownMenuItem>
  <User className="size-4 text-muted-foreground in-data-[highlighted]:text-current" />
  {t("common:nav.profile")}
</DropdownMenuItem>

<CommandItem>
  <span className="font-mono font-semibold">{meta.code}</span>
  <span className="truncate text-muted-foreground in-data-[selected=true]:text-current">
    — {meta.name}
  </span>
</CommandItem>
```

Radix marks a highlighted item with `data-highlighted`, cmdk with
`data-selected="true"`, hence the two variants. The class goes on the
element that sets the color, including one rendered by a small component
inside the item (`PageSection` in `CommandPalette.tsx`, `Count` in
`TagFilterMenu.tsx`). An icon without a text class needs nothing: the item
primitives mute it at rest and let it follow the item in every state that
puts the item on the accent (`focus:`, `data-[state=open]:` on a sub-trigger,
`data-[selected=true]:` in cmdk).

Two exceptions:

- Content on an opaque tile of its own, such as the `bg-muted` icon tile of a
  command palette result, keeps its color, because the tile and not the
  accent is behind it. An icon without a text class on such a tile is still
  muted by the primitive, so it takes `text-current` to inherit the tile's
  text color (the state marks in `TagFilterMenu.tsx`).
- A translucent tile (`bg-primary/10`) lets the accent through, so its icon
  follows the item like any other content (the group switcher's
  `Building2`).

A custom row that highlights on the accent (a trigger, an option list, a
thumbnail rail) sets `text-accent-foreground` in the same state as
`bg-accent`, and its muted content follows in that state too, for example
with `group-hover:text-current`.

A selected row on the full accent does the same. It marks itself with a
data attribute, and its content follows with the matching `in-` variant
(the file list's `FileListRow.tsx`):

```tsx
<div
  data-selected={selected}
  className={cn(
    "data-[selected=true]:bg-accent data-[selected=true]:text-accent-foreground",
    !selected && "hover:bg-muted/40"
  )}
>
  <span className="text-xs text-muted-foreground in-data-[selected=true]:text-current">
    {sizeStr}
  </span>
</div>
```

Content on a translucent tint (`bg-chart-3/10`) follows the row too; content
on an opaque tile (`bg-muted`) keeps its own color, since accent-foreground
on that tile fails. A selected tile that does not need the full accent can
take a lighter tint and keep its content's colors, as long as muted text
passes on it: the Attach existing picker marks a selected file with a ring
and `bg-accent/40`, `dark:bg-accent/15` in dark mode, where muted text on
the 40% tint is 2.82:1.

The focus rings and the checkbox of a selected row follow the row as well.
`--ring` on the accent is 1.01:1 in dark mode, so a ring on the row takes
`accent-foreground` in the selected state. The file list's desktop button
is as tall as its row, so the row draws the button's ring inset on its own
background (`ring-inset has-[>button:not([role=checkbox]):focus-visible]:ring-2`);
a ring around the button would fall on the dark card next to the row, where
accent-foreground is 1.11:1. The checkbox of a selected row gets its ring in
`accent-foreground` with an accent gap, and in dark mode a checked box in
`accent-foreground` with a `primary` check, since the primitive's dark
`bg-primary` is 1.75:1 on the accent (`SELECTED_CHECKBOX` in
`FileListRow.tsx`).

`frontend/src/__tests__/token-contrast.test.ts` scans every item and every
`data-[...]:bg-accent` row for content with a color of its own that does
not follow, every element that sets `bg-accent` in some state for the
`text-accent-foreground` of that state, and the primitives for a state that
sets the accent without letting icons follow; see
[accessibility.md](accessibility.md#color-and-contrast).

## Cursor: links show the hand, buttons the arrow

The cursor follows what a control does, as it does on the desktop.

- A control that opens another page is a link and shows the hand: a page
  number, an item card, a tag chip, a sidebar entry, a breadcrumb, Open
  inbox, a menu entry that goes somewhere. Render it as a real `<a href>`:
  react-router's `<Link>`, `<Button asChild><Link …/></Button>`, or
  `<DropdownMenuItem asChild><Link …/></DropdownMenuItem>`. A link gets
  the hand, middle-click and open in a new tab.
- A control that acts in place is a button and shows the arrow: submit,
  toggle, select, delete, show hidden items, open a dialog, a menu or a
  sheet. A button needs no cursor class. A `div` or `Card` with a tab role
  sets `cursor-default`, or it shows the text cursor over its text.
- A disabled control shows the arrow and a text field the I-beam.

The base layer of `frontend/src/index.css` sets these cursors: `a[href]`
gets `cursor: pointer`, `button` and `[role="button"]` get `cursor: default`,
and text inputs and `textarea` get `cursor: text`. Chromium's own stylesheet
does the same, but Firefox and WebKit leave some of them at `auto`, and
Tailwind v4's preflight sets none.
Utility classes win over the base layer, so `cursor-pointer`,
`cursor-not-allowed` and `cursor-default` on an element still apply.

`DropdownMenuItem` and `CommandItem` set `cursor-default` for an item that
acts and `[&[href]]:cursor-pointer` for one rendered as a link, since a
utility class would otherwise override the link's own hand. A list that
keeps its page in the URL passes `hrefFor` to `components/common/Pagination`
and gets links; a list that pages in memory passes `onChange` and gets
buttons.

Add `cursor-pointer` only to a control that navigates but cannot be a link:
history Back (`navigate(-1)` has no address), a step that runs the
unsaved-changes guard or a request first, or a command palette row. Say why
in a comment next to it. `e2e/tests/cursor.spec.ts` reads the cursor of a
link, a button, a disabled button and a text field on the items list.

## Delete triggers

A delete trigger opens a confirmation; the solid red button is the action
that confirms it. The trigger is red at rest, except on a dense row where it
stays muted until hover, and the variant depends on where it sits:

| Where | Trigger | Mock |
| --- | --- | --- |
| Detail surface: the header of the item, location and area pages, the file detail sheet's footer | `variant="outline"`, the size of the buttons next to it | `ItemDetail.tsx` L705, `FileDetail.tsx` L302 |
| List row or card row: tags, sellers, supplies, reminders, maintenance schedules | `variant="ghost"`; `size="icon"` (or `size-7`) with an `aria-label`, or `size="sm"` with a label when the row's other actions have labels | `TagsView.tsx` L314, `FilePreviewDialog.tsx` L153 |
| Dense row where delete is one of several icon actions: exports, inbox and intake rows | `variant="ghost"` icon button with an `aria-label`, muted until hover: `text-muted-foreground hover:bg-destructive/10 hover:text-destructive dark:hover:bg-destructive/10` | `ItemDetail.tsx` L371 |
| Confirmation dialog, and a danger-zone action such as Delete group | `variant="destructive"` | `LocationPickerView.tsx` L731, `GroupSettingsView.tsx` L165 |
| Dropdown menu | `<DropdownMenuItem variant="destructive">` | `MembersView.tsx` L400 colors a default item with `text-destructive` instead, which puts the red label on the amber accent when highlighted (#3141) |

A red outline trigger takes this className:

```tsx
<Button
  variant="outline"
  size="sm"
  className="text-destructive hover:bg-destructive/10 hover:text-destructive dark:hover:text-destructive"
  onClick={() => setDeleteOpen(true)}
  aria-label={t("commodities:detail.delete")}
>
  <Trash2 className="size-3.5" aria-hidden="true" />
</Button>
```

A red ghost trigger adds `dark:hover:bg-destructive/10` and
`dark:hover:text-destructive`:

```tsx
<Button
  variant="ghost"
  size="icon"
  className="size-8 text-destructive hover:bg-destructive/10 hover:text-destructive dark:hover:bg-destructive/10 dark:hover:text-destructive"
  onClick={onDelete}
  aria-label={t("tags:list.delete", { label })}
>
  <Trash2 className="size-3.5" aria-hidden="true" />
</Button>
```

`hover:text-destructive` is needed: both variants set
`hover:text-accent-foreground`, which turns the text dark on the red hover.
In dark mode the ghost variant hovers on `dark:hover:bg-accent/50` and the
outline variant on `dark:hover:bg-input/50`, both with
`dark:hover:text-foreground` (the dark accent-foreground is 2.82:1 on the
ghost tint, #3347, and 1.17:1 to 1.53:1 on the outline tint, #3352). These
classes outrank the `hover:` ones in dark mode, so without
`dark:hover:text-destructive` a red trigger loses its red on hover, and
without `dark:hover:bg-destructive/10` a red ghost icon sits on the amber
tint at about 2.3:1 (#3148). The outline variant's `dark:hover:bg-input/50`
keeps the red above 4.5:1 and needs no dark tint; in light mode its
`hover:bg-accent` puts red at 3.65:1, so `hover:bg-destructive/10` is needed.
`frontend/src/__tests__/token-contrast.test.ts` fails on a red ghost button
without the dark tint or the dark text, and on a red outline button without
the red tint or the dark text. The className is written at the call site,
as the mock does, and is not a `Button` variant.

## Adding a new component — step by step

1. **Decide the layer:**
   - shadcn primitive → `npx shadcn@latest add <name>` from `frontend/`.
   - Cross-feature composite → `src/components/<Name>.tsx` (or
     `src/components/<feature>/<Name>.tsx`).
   - Page-local helper → keep it in the page file until it's used twice.
2. **Write the type:**
   ```tsx
   interface FooProps {
     value: string
     onChange: (next: string) => void
     className?: string
   }
   ```
   Avoid `style?` unless you genuinely need it.
3. **Write the named export:**
   ```tsx
   export function Foo({ value, onChange, className }: FooProps) {
     return <div className={cn("base classes", className)}>…</div>
   }
   ```
4. **Add a test** under `__tests__/Foo.test.tsx` using
   `renderWithProviders`. Cover the empty / loaded / error states; run
   `axe(container)` if the component renders interactive UI. See
   [testing.md](testing.md).
5. **Translate every string** through `useTranslation()`. See [i18n.md](i18n.md).
6. **Run `npm run i18n:check`** to confirm the catalog stays in sync, and
   `npm run lint && npm run typecheck && npm run test` before opening the PR.

## Anti-patterns

- **Class-name template literals.** Use `cn()` from `@/lib/utils`, not
  `` `${base} ${active ? "..." : "..."}` `` — it deduplicates Tailwind
  conflicts and is what shadcn primitives use.
- **Re-implementing a primitive.** If `<Button>` exists, don't write `<button
  className="border rounded …">`. Same for `<Input>`, `<Dialog>`,
  `<DropdownMenu>`.
- **`window.confirm()`.** Use `useConfirm()`
  (`src/hooks/useConfirm.tsx`) for destructive flows, which wraps the
  generic `<Dialog>` in a promise (there is no `AlertDialog` primitive).
- **Pulling DOM refs to coerce focus.** Radix primitives expose
  `onOpenChange`, `onSelect`, `onCloseAutoFocus`, etc. Read the primitive's
  props before reaching for an imperative ref.
- **Inline color or spacing styles.** `style={{ color: "#f59e0b" }}` is a
  ban on sight; use the token (`text-chart-1`) and update `index.css` if
  the token doesn't exist.
