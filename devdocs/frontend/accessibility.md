# Accessibility

The shadcn primitives ship with sensible a11y defaults; the rules below
keep the rest of the codebase from undoing them. Lighthouse, jest-axe,
and `@axe-core/playwright` all run in CI — see [perf.md](perf.md) and
[testing.md](testing.md) for the gates.

## Targets

| Surface | Tool | Threshold |
| --- | --- | --- |
| Unit / integration | `jest-axe` | No violations at `critical` or `serious` |
| End-to-end | `@axe-core/playwright` | Same — see `e2e/utils/axe.ts` |
| In-browser audit | Lighthouse `accessibility` | ≥ 0.95 |

If a violation is genuinely intentional (a vendored Radix primitive's
known issue), suppress it locally with `runOptions` rather than skipping
the test or weakening the threshold globally.

## Focus

- **Never `outline: none` without a replacement.** The primitives use
  `focus-visible:ring-[3px] focus-visible:ring-ring` — keep it. The ring
  color (`--ring`) is amber in both themes and reaches 3:1 on every surface
  a control sits on, the page, a card, a popover, muted and the sidebar:
  3.40:1 to 3.99:1 in light mode and 6.29:1 to 7.78:1 in dark mode.
- **A focus ring is a solid color.** Use `ring-ring` or `outline-ring`,
  `ring-sidebar-ring` in the sidebar, and `aria-invalid:ring-destructive`
  for an invalid control (4.98:1 or more). Never a translucent one: the
  mock's `ring-ring/50` is 1.60:1 to 1.71:1 in light mode and 2.62:1 to
  2.74:1 in dark mode, and `ring-destructive/20` 1.43:1 to 1.46:1 (#3383).
  A destructive button keeps the amber ring, since a red one merges with
  its red fill in light mode. On the accent, a selected row's rings take
  `ring-accent-foreground` (see "Color and contrast" below).
- **`focus-visible:`, not `focus:`.** Visible focus rings appear only for
  keyboard users; mouse-clickers don't see the ring around a button they
  just pressed. shadcn does this correctly out of the box; mirror it
  when you write a new interactive element.
- **Trap focus inside modals.** Radix `<Dialog>`, `<Sheet>`,
  `<DropdownMenu>` already do this. Don't roll your own modal — use the
  primitive.
- **Initial focus.** Radix returns focus to the trigger when the modal
  closes. If you need a specific control to focus on open, use Radix's
  `onOpenAutoFocus` / `<DialogContent autoFocus={false}>` and ref the
  target manually.
- **A shell starts with the skip link.** `Shell` and `AdminShell` render
  `<SkipLink />` (`src/components/SkipLink.tsx`) as their first focusable
  element and give the page's `<main>` the id `MAIN_CONTENT_ID`. A new shell
  does the same and calls `usePageChangeFocus()`.
- **A page change moves the focus to the new page's heading** when the focus
  was left on a control of the shell: a sidebar link, a link in a `nav`
  landmark of the page, or the button of a menu whose item opened the page.
  `usePageChangeFocus` reports a new path (not a query string or a hash) to
  the focus recovery in `components/ui/focus-recovery.ts`, which waits for
  closing menus and dialogs first. Give every page an `h1` in `<main>`.
- **A wizard's step change moves the focus to the element that names the
  new step**, with its number: the Add item dialog's description ("Step 2
  of 5 — Purchase"), the New export step list's entry for the current step.
  The person's Continue, Next, Back or a click on the step list asks
  `useStepFocus` (`src/hooks/useStepFocus.ts`) for the focus on the next
  step before the step changes, and the hook focuses the element in a
  layout effect. The
  element takes `tabIndex={-1}` and `outline-none`, like a page heading. The
  focus announces the step rather than a live region: VoiceOver drops a
  live region that speaks while the focus moves, and the focus moves
  whenever the pressed button leaves with its step. A step change the
  person did not ask for, such as a failed check opening the step with the
  error, puts the focus on the field instead.
- **Toasts pause while they have the focus.** `useToasterFocus`
  (`components/ui/toaster-focus.ts`) holds Sonner's timers while a toast or
  its action has the focus, and Escape on a toast dismisses it.

## Announcements

- **Toasts are said through the app's live region.** `LiveAnnouncer`
  (`components/ui/live-announcer.tsx`), mounted with the `Toaster` in
  both shells, is one polite region that is on the page before anything
  is said in it. `announceToasts` (`components/ui/toast-announcer.ts`)
  turns Sonner's own region off and passes it every toast. A toast is
  said once the focus has been on one control, not `<body>`, for half a
  second, and three seconds after it showed at the latest. VoiceOver drops
  a toast said at the moment a closing dialog moves the focus (#3396);
  said later, it follows the name of the new focus target.
- **A message that comes with a focus move goes through `announce()`.**
  Mounting a live region together with its text, or changing it as the
  focus moves, is the bug above again.
- **A status that changes in place is on the page before its text.** A
  result count is a `role="status"` element mounted empty, emptied while
  a search runs and filled when it settles, so each outcome is a change,
  as in the command palette. A visible line that says the same as the
  status takes `aria-hidden`, so it is not read twice.
- **Name a field once.** A screen reader reads the placeholder of an empty
  field (VoiceOver says "8 characters" for the dots of a password
  placeholder) and the description on every focus. Leave out a
  placeholder that repeats a visible label or shows a mask such as dots.
  Keep one that adds a short hint (the registration password's "At least 8
  characters"), and keep it where it is the only visible cue of a field
  without a visible label (the All Items search). Put long help behind a
  button next to the field, as the All Items search does.

## Labels

- **Every form field has a programmatic label.** Either:
  ```tsx
  <Label htmlFor="email">{t("auth:login.email")}</Label>
  <Input id="email" {...form.register("email")} />
  ```
  or use `aria-label` when the visual label is intentionally absent
  (e.g. a search box where the placeholder is the only cue).
- **`<label>` and `htmlFor` are always paired.** A floating `<label>`
  above an input without `htmlFor` is a11y debt. ESLint's
  `jsx-a11y/label-has-associated-control` catches the obvious cases —
  see `frontend/eslint.config.js`.
- **Icon-only controls need an explicit label.** `<Button size="icon">`
  must include an `aria-label`. See [icons.md](icons.md).
- **Form errors associate via `aria-invalid` + `aria-describedby`.** The
  shadcn `Field`/`FieldError` primitives wire this; for plain
  `Input + Label`, set `aria-invalid={!!error}` and render the error
  text in an element with the same `id` referenced via
  `aria-describedby`.

## Modals

Use Radix primitives:

| Need | Primitive |
| --- | --- |
| Generic dialog with form | `Dialog` (`@/components/ui/dialog`) |
| Destructive confirmation | `useConfirm()` (`@/hooks/useConfirm`, built on `Dialog` — no `alert-dialog` primitive) |
| Side-sheet (item detail, settings preview) | `Sheet` (`@/components/ui/sheet`) |
| Popover (combobox, date picker) | `Popover` |
| Dropdown menu (kebab actions) | `DropdownMenu` |

Rules:

- **Title + description.** Always render `<DialogTitle>` and
  `<DialogDescription>`. Radix wires them to `aria-labelledby` /
  `aria-describedby` on the dialog content. If you don't render a
  title, axe complains.
- **Close on Esc and backdrop click.** Radix does this; don't override
  `onPointerDownOutside` / `onEscapeKeyDown` to disable closure unless
  you have a reason (an unsaved-changes guard, e.g.).
- **No `window.confirm()` / `alert()`.** Use `useConfirm()`. Native
  dialogs aren't styleable, aren't translatable, and break in tests.
- **Full-screen dialogs on phones.** Below `sm` a
  `<DialogContent variant="fullscreen-mobile">` follows
  `window.visualViewport`: while the on-screen keyboard is open the
  dialog fills the part of the screen above it, so the footer stays in
  sight. A step back in the browser history (the Android back gesture,
  the iOS edge swipe) closes it through a hidden `DialogClose`, the same
  path as its close button, so an unsaved-changes question still asks;
  for that the dialog pushes a history entry with the same URL while it
  is open, and takes it off when it closes another way. While that entry
  is the current one, `history.pushState` replaces it instead, so a page
  the app opens as the dialog closes takes the entry's place and leaves
  no extra step back; `history.replaceState` keeps the entry and hands
  its URL to the entry below when the dialog closes. A push that comes
  while the dialog steps back over its entry is pushed once the step
  lands; until then the entry being left shows the new URL. Toasts
  shown while it is open sit above its footer. The call site does
  nothing for any of this; the hooks live in
  `src/components/ui/dialog-phone.ts`. From `sm` up the card behaves as
  a default dialog: Back leaves the page.

## Color and contrast

The OKLCH tokens are tuned for WCAG AA contrast (4.5:1 for body text,
3:1 for UI cues):

- `text-foreground` on `bg-background` — body text.
- `text-muted-foreground` on `bg-card` — secondary text. Verified at
  light + dark.
- `text-destructive` on `bg-card`, on `bg-destructive/5` and on
  `bg-destructive/10` — error text, the danger zone, failed chips.
- `text-destructive` on `bg-popover` under `bg-destructive/10` — a focused
  destructive menu item, in both modes; a stronger dark tint fails.
- `text-destructive` on `bg-destructive/10` over the page, the card or a
  popover — a red ghost or outline button on hover, and on `bg-input/50` in
  dark mode, the outline variant's own hover tint.
- `text-accent-foreground` on `bg-accent` — the label, the check mark, and
  the secondary text and icons of a highlighted menu, select or command
  item, and all content of a selected file row, also on the `/10` tints of
  its category chip and leading tile.
- `text-accent-foreground` on `bg-accent` in light mode and `text-foreground`
  on `bg-accent/50` in dark mode — a ghost button on hover, over the page, a
  card, a popover, muted and the sidebar; and on `bg-input/50` in dark mode,
  an outline button on hover.
- `ring-accent-foreground` on `bg-accent` — the focus rings of a selected
  file row and its checkbox; `ring-ring` on the card and on `bg-muted/40` —
  the focus ring of an unselected row.
- `ring-ring`, `outline-ring`, `ring-sidebar-ring` and `ring-destructive`
  on the page, a card, a popover, muted and the sidebar — every other
  focus ring and outline, in both modes.
- `border-field-border` on the page, a card and a popover — the edge of a
  field and of an unchecked checkbox, a radio button and an off switch:
  3.23:1 to 3.37:1 in light mode, 4.10:1 to 4.74:1 in dark mode.
- `bg-accent-foreground` on `bg-accent` in dark mode, with a `text-primary`
  check — a checked checkbox on a selected file row; light mode keeps the
  primitive's `bg-primary`.
- `text-muted-foreground`, `text-foreground` and `text-primary` on
  `bg-accent/40` in light mode and `bg-accent/15` in dark mode — a selected
  file in the Attach existing picker.
- White on `bg-destructive` in light mode and on the opaque mix of
  destructive at 60% and the popover in dark mode — the tag filter's
  exclude mark.
- `text-status-*` on `bg-status-*/10` — warranty and other status badges.
- `text-tag-*` on `bg-tag-*/10` and `/15` — tag chips.
- `text-chart-N-foreground` on `bg-chart-N/10` — file categories, the
  User role badge. A chart color itself is a fill and never text.
- `text-item-status-*` on `bg-item-status-*/10` — item status pills.

`src/__tests__/token-contrast.test.ts` and
`src/__tests__/item-status-contrast.test.ts` measure these pairs in both
modes, over the card and the page background, and fail on a `text-chart-N`
class without `-foreground`, on a red menu item without the destructive
variant, on muted or colored content (text, an icon, a check mark) in an
item or a `data-[...]:bg-accent` row that keeps its color when the item is
highlighted, on an element that sets `bg-accent` without
`text-accent-foreground` in the same state, on a red ghost button without
the dark hover tint and text, on a red outline button without the red
tint and the dark text, and on a translucent focus ring or outline. They
measure every focus ring and outline color in the source on the five
surfaces, and the edge of an unchecked checkbox, radio button and off
switch on the page, a card and a popover. The ghost and outline hover
pairs are read from `buttonVariants`, the picker tint, the exclude mark,
the file row's focus rings and checkbox and the controls' edges from their
source files. The axe sweep in
`e2e/tests/a11y-routes.spec.ts` runs
`color-contrast` on every route in both themes, and on a focused
destructive menu item.

Hard rules:

- **Never convey error / success state by color alone.** Pair with
  icon + text:
  ```tsx
  <div className="flex items-center gap-2">
    <CheckCircle2 className="size-4 text-status-active" />
    <span className="text-sm">{t("…success")}</span>
  </div>
  ```
- **A red menu item takes `variant="destructive"`.** A default
  `DropdownMenuItem` highlights on `bg-accent`, and `text-destructive` on
  the accent is 3.65:1 in light mode and 1.14:1 in dark mode. The variant
  highlights on `bg-destructive/10` and colors the icon too. Select,
  command, checkbox and radio items and sub-triggers have no such
  variant, so they are never red.
- **The content of a highlighted item takes the item's text color.**
  `text-muted-foreground` on the accent is 1.28:1 in dark mode and 3.76:1
  in light mode, and `text-primary` 1.75:1 in dark mode. Secondary text, an
  icon or a check mark with a color of its own adds
  `in-data-[highlighted]:text-current`, or
  `in-data-[selected=true]:text-current` in a `CommandItem`, so it turns
  `text-accent-foreground` with the label. An icon without a text class
  follows the item through the primitive. Content on an opaque tile of its
  own keeps its color; a custom row that highlights on the accent sets
  `text-accent-foreground` with the accent and lets its muted content
  follow (see [components.md](components.md#content-of-menu-select-and-command-items)).
- **A selected row on the accent follows the same rule.** On the full
  accent the foreground is 2.25:1 in dark mode, muted text 1.28:1 and the
  category and tag colors 1.0:1 to 1.4:1. The row sets
  `data-[selected=true]:bg-accent data-[selected=true]:text-accent-foreground`
  and its content `in-data-[selected=true]:text-current`. A selected tile
  that keeps its content's colors takes a tint on which muted text passes
  in both modes and marks the selection another way, such as a ring. In
  dark mode that is 15% of the accent on the page (4.88:1) and 10% on a
  card (4.86:1). The row's focus rings and a checked checkbox follow too:
  `--ring` on the accent is 1.01:1 in dark mode and 2.04:1 in light mode,
  and the checkbox's dark `bg-primary` fill 1.75:1, so they take
  `accent-foreground`. A control as tall as its row leaves its ring to the
  row, which draws it inset, since a ring that falls on the dark card next
  to the row cannot reach 3:1 there and on the accent at once.
- **A red ghost button sets its dark hover tint and text.** The ghost
  variant's `dark:hover:bg-accent/50` and `dark:hover:text-foreground`
  outrank `hover:bg-destructive/10` and `hover:text-destructive`; red on that
  amber tint is about 2.3:1, and without a dark text class the icon loses
  its red. Add `dark:hover:bg-destructive/10 dark:hover:text-destructive`
  (see [components.md](components.md#delete-triggers)).
- **A red outline button sets its red tint and dark text.** The outline
  variant hovers on `bg-accent`, where red is 3.65:1, and sets
  `dark:hover:text-foreground`, which outranks `hover:text-destructive` in
  dark mode. Add `hover:bg-destructive/10 dark:hover:text-destructive`; the
  variant's own dark tint keeps the red above 4.5:1.
- **White on red takes the dark red fill.** White on the dark mode
  `--destructive` is 2.89:1. The destructive button and badge use
  `dark:bg-destructive/60`; a mark inside a menu item, where a highlighted
  item's accent would show through that tint, takes the same color mixed
  opaque with the popover, as the tag filter's exclude mark does.
- **Don't fade active text.** `text-muted-foreground/80` falls under
  4.5:1 on the page; text that has to be read takes the full token.
  `primary-foreground` on `primary` keeps at least 70% opacity, since 60%
  fails in dark mode.
- **Tokens, not raw colors.** A new contrast pair is a token PR —
  update both `:root` and `.dark`. See
  [styles-and-tokens.md](styles-and-tokens.md).

## Reduced motion

`tw-animate-css` has no reduced-motion rule of its own. Under
`prefers-reduced-motion: reduce`, a rule in `src/index.css` sets the
scale, translate and rotate of every `animate-in` / `animate-out` use
back to rest, so dialogs, menus and list rows fade without zooming or
sliding. A new use of these utilities (`animate-in`, `fade-in-0`,
`zoom-in-95`, `slide-in-from-*`) is covered without a gate of its own.

Anything else that moves, such as a `transition-transform` or your own
`@keyframes`, needs its own gate:

```tsx
<div className="transition-colors motion-reduce:transition-none">…</div>
```

See [design/05-motion.md](design/05-motion.md#reduced-motion).

Don't fall back to JS-driven animations (Framer Motion, react-spring) —
none of them are in the bundle, and Tailwind v4 + `tw-animate-css`
covers every animation the design uses.

## Disabled state

- Use the `disabled` prop on buttons / inputs — never `pointer-events:
  none` or `opacity-50` to fake-disable. Radix and shadcn handle the
  attribute, ARIA state, and focus semantics together.
- A disabled submit button still must be reachable by Tab. Don't move
  focus over it; don't `tabindex={-1}` it.

## Tooltips

- **Tooltips supplement, never replace, a label.** A `Tooltip` on an
  icon-only button is an enhancement; the `aria-label` is still required.
- **Don't tooltip text that's already visible.** Lighthouse and axe
  flag redundant tooltips.

## Tests

Every page-level component test runs `axe(container)`:

```tsx
import { axe } from "jest-axe"

it("has no axe violations", async () => {
  const { container } = renderWithProviders({ children: <Page /> })
  expect(await axe(container)).toHaveNoViolations()
})
```

End-to-end: import `axeAudit` from `e2e/utils/axe.ts` and call it
(`await axeAudit(page)`) inside the relevant `test()` block. The default
severity floor is `serious` + `critical`. See [testing.md](testing.md).

Screen reader: `e2e/screen-reader/` walks the main flows with VoiceOver
on a macOS runner (the `Screen reader` workflow) and keeps what VoiceOver
said, step by step, in the `voiceover-transcripts` artifact. It runs every
night on master, on pull requests that touch its specs, and on demand; a
pull request that changes the app does not wait for it. Run it by hand on
your branch after changing how a dialog, a form error, a toast or a result
count is announced, and read the transcript of the flow, since a soft
assertion only covers the words the spec names.

Mark a field required with `aria-required="true"` and validate it in the
form, not with the native `required` attribute. Safari reports an empty
native `required` field as invalid data the moment it gets the focus,
before the person has typed anything.

## Anti-patterns

- `outline: none` on `:focus` without a `:focus-visible` replacement.
- A new modal built from `<div className="fixed inset-0">` instead of
  `<Dialog>`.
- `onClick` on a `<div>` to make it "clickable". Use `<Button>` or a
  real `<a>`.
- Color-only error indication (red border, no icon, no text).
- `tabindex={-1}` on a focus target the user is supposed to reach.
- Skipping a label "because the placeholder says it" — placeholders
  disappear on focus and aren't read by screen readers as labels.
