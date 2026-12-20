# Frontend design deviations

Tracks every place where Inventario's React frontend (`frontend/`) intentionally diverges from the canonical visual contract in [`design-mocks/`](../../design-mocks/).

`design-mocks/` is a read-only mirror of `github.com/denisvmedia/inventario-design` (see [AGENTS.md](../../AGENTS.md)). Default fidelity is 1:1; this file is the trail of every decision _not_ to be 1:1.

## When to add an entry

- Default is 1:1 fidelity. Any divergence is a deliberate decision.
- If the agent suggests a deviation, it must be **explicitly approved by the user** before merge.
- If the user requests a deviation, the agent must **explain the consequences** (visual drift, maintenance friction, future review cost) and confirm understanding before implementing.
- Backend/data realities that don't fit the mock count as deviations and must be logged.
- Pages or surfaces absent from `design-mocks/` should fall back to [`design-mocks/src/views/UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) and the gap should be logged here (`Why: not present in mock`).

A change that diverges without a corresponding entry here is **not finished**.

## Entry format

Append entries to the matching section. Use this template:

```markdown
### YYYY-MM-DD — Surface name

- **Issue/PR**: #NNNN / PR #NNNN
- **Mock**: <what the design mock shows — view file, key visual element>
- **Reality**: <what we ship, and why it differs visually or behaviourally>
- **Why**: <reason — backend constraint, missing data, UX decision, mock-omission, etc.>
- **Approved by**: user (explicit) | agent-suggested-then-user-confirmed
- **Reversion plan**: <how/when this might be reconciled, or "permanent">
```

Do not edit prior entries except to fix factual errors (typos, wrong issue number). When a deviation is reverted (the code is brought back in line with the mock), keep the entry but append a final line `- **Resolved**: YYYY-MM-DD, PR #NNNN — back to 1:1`.

## Sections

### Items / Commodities

#### 2026-12-19 — Quick view leads with the cover and the other photos

- **Issue/PR**: PR #3431
- **Mock**: [ItemDetail](../../design-mocks/src/components/ItemDetail.tsx) has no photo in the sheet header and shows the photos as a 3-column grid in the files section.
- **Reality**: The Quick view header keeps the title, status and Close, without the 96px cover (`frontend/src/pages/commodities/CommodityDetailPage.tsx`). The scrolling area starts with the cover across the panel, uncropped (`object-contain` on `bg-muted`, a 4:3 box no taller than 40% of the window), with one row of square thumbnails of the other photos over its bottom edge (`frontend/src/components/items/CommodityPreviewPhotos.tsx`): 40px, or 44px on a touch screen, with a white border on a black band in both themes (`from-black/70`, solid over its lower 70% and fading above), and a white outline for keyboard focus as in the gallery's own strip; the band keeps that outline at 7:1 or more over the brightest photo (`frontend/src/__tests__/token-contrast.test.ts`). The band passes clicks between and above the thumbnails to the cover. The row scrolls sideways, with pointer-only chevrons, as in the item tab strip, over an end that has more; it shows up to 24 photos and a **+N** tile that opens the gallery at the next one. With one photo there is no band. The cover or a thumbnail opens the shared gallery at that photo, the cover first and the rest in the order of the row, and Escape returns the focus to what opened it. **View full details** and **Edit** follow the photo in a row that sticks to the top of the scrolling area, under the header, with the panel background and a bottom border; the area's scroll padding (`scroll-pt-18`, `short:scroll-pt-15`) keeps a control reached by Tab from sliding under it. An item without a photo, or with a cover that fails to load, keeps its 48px type tile and both buttons in the header. The full item page is unchanged.
- **Why**: The owner found the 96px cover in the header smaller than the thumbnails in the file list and asked for a large main photo with the other photos one click away, then for smaller thumbnails on the photo itself and the two buttons under it. Thumbnails on the photo leave the location and the other properties on the first screen of a laptop and a phone; the sticky row keeps both destinations in reach once the photo scrolls away. The band is black in both themes because it lies on a photo, not on the panel.
- **Approved by**: user (explicit)
- **Reversion plan**: Reconcile when the mock draws photos in the item sheet.

#### 2026-12-17 — Change status menu in Quick view and full details

- **Issue/PR**: #3299
- **Mock**: [ItemDetail](../../design-mocks/src/components/ItemDetail.tsx) puts a **Change Status** box with one outline button per status (Sold, Lost, Disposed, Written Off), each labeled in its status color, between the actions and the tabs of an item in use. An item in an end status shows a status card with a ghost **Revert to In Use** button instead.
- **Reality**: One outline **Change status** button opens a menu, built like the bulk action menu from the [showcase](../../design-mocks/src/views/UIShowcaseView.tsx) dropdown pattern. It follows **Edit** on the full page and leads Quick view's action row. The menu names the current status, then lists Sold, Lost, Disposed, Written Off, Donated and Stolen, each with an icon of its own drawn in the status color beside a label in the menu's text color, or **Revert to In Use** for an item in an end status. The dialogs behind each entry are unchanged. The status card keeps the status, date, note and sale price without a button, and the status pill stays in the header.
- **Why**: With Donated and Stolen the box held six colored buttons in two or three rows, above the location, warranty and identification an ordinary review needs; on a 390 px page the first screen ended at the tabs. The menu keeps every change one tap or one Enter away and leaves color as a second cue after the label and icon.
- **Approved by**: user (explicit), 2026-12-17, for the P2 acceptance criteria using the existing visual language.
- **Reversion plan**: Reconcile when the mock groups the status changes.

#### 2026-12-17 — Tab strips that scroll on a narrow screen

- **Issue/PR**: #3289
- **Mock**: [ItemDetail](../../design-mocks/src/components/ItemDetail.tsx) has four line tabs that fit the panel (`<TabsList variant="line" className="w-full justify-start">`); the [showcase](../../design-mocks/src/views/UIShowcaseView.tsx) tabs never overflow either.
- **Reality**: The item page's seven tabs and the Upcoming filters use one underlined strip (`components/common/ScrollableTabs.tsx`) that scrolls by itself when it is wider than the page. The selected tab scrolls into view, including from a `?tab=` link, and a chevron over each end that has more tabs pages the strip by pointer. The tabs are a Radix tab list, so the arrow keys, Home and End move between them. The Inbox keeps wrapping its four filters onto a second row.
- **Why**: An unconstrained strip widens the main region to 615 px at 360 and 390 px, so reaching Maintenance moves the title and **Edit** 115 to 145 px off the left edge. Wrapped, the seven tabs take two or three rows on a phone, depending on the language; a scrolling strip keeps one.
- **Approved by**: user (explicit), 2026-12-17, for the P2 acceptance criteria using the existing visual language.
- **Reversion plan**: Reconcile when the mock shows more tabs than fit its panel.

#### 2026-12-17 — Phone item toolbar: filter panel, filter chips, and one sort and layout menu

- **Issue/PR**: #3298
- **Mock**: [ItemsPanel](../../design-mocks/src/components/ItemsPanel.tsx) wraps search, the filter dropdowns, sort and the layout toggles into one row at every width. It has no phone layout.
- **Reality**: Below `sm` the toolbar keeps the search box and one row: **Filters** with a count badge, **Views** as an icon until a saved view is open, and an arrows button. **Filters** opens a bottom [Sheet](../../design-mocks/src/views/UIShowcaseView.tsx) with the same filter menus as the wide toolbar, a description, **Clear filters** and **Show N items**. The arrows button opens one dropdown with **Sort by** and the custom field sorts as radio items, **Order** (Ascending, Descending), the three layouts, and the **Columns** choice in the List layout. Removable secondary chips under the bar name each applied filter with the saved view condition labels, followed by **Clear filters**. From `sm` up the toolbar is unchanged.
- **Why**: At 360 × 740 with a review notice, the search, the filter toggle and the separate views and layout row put the first card below the fold in Czech and Russian. The phone bar takes two rows instead of three and opens no inline filter bank, so the name and one detail of the first item fit in every layout and locale. The chips show the meaning of the applied filters once the panel is closed.
- **Approved by**: user (explicit), 2026-12-17, for the P2 acceptance criteria using the existing visual language.
- **Reversion plan**: Reconcile when the mock gains a phone toolbar.

#### 2026-12-17 — Add item dialog: Add item on every step, quiet AI notice, focus after closing

- **Issue/PR**: #3297, #3302
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) shows Continue on every form step and the save button on the last step only (L702–L714). The mock has no state for AI scanning being unavailable and says nothing about where the focus goes when the dialog closes.
- **Reality**: `frontend/src/components/items/CommodityFormDialog.tsx` shows **Add item** on every step of a new item, as edit mode shows **Save changes** (#2795), with Continue as an outline button beside it. Pressing it validates every step and opens the first one with an invalid value. When AI scanning is unavailable, the Basics step ends with one muted line with a `Sparkles` icon instead of an `Alert` above the Name field; it no longer tells the reader to ask an administrator. The draft switch's help reads "Put it aside unfinished and finish it later". Closing the dialog returns the focus to the **Add item** button that opened it (sidebar, dashboard or page), or to the page's **Add item** button or `h1` when that button is gone; a new item opens with the focus on its name.
- **Why**: #3297 asks for a direct save once the essentials on Basics are valid, alongside the guided route, and for the unavailable-AI notice to stay secondary: the alert took about 128 px above the name on a phone. Showing **Add item** from the start, rather than only once Basics is valid, keeps the footer from shifting while the person types. #3302 reports the focus dropping to the page body when the dialog closes.
- **Approved by**: user (explicit), 2026-12-17, for the P2 acceptance criteria using the existing visual language.
- **Reversion plan**: Follow the mock if `inventario-design` draws a direct save from Basics or an unavailable-AI state; otherwise permanent.

#### 2026-12-17 — Add item dialog: the Files step drop zone shows the keyboard focus

- **Issue/PR**: #3098
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) draws the drop zone as a dashed `label` around an `sr-only` file input (L1467–L1478) and gives the label no focus style, so Tab reaches the input with nothing visible on the screen.
- **Reality**: `frontend/src/components/items/CommodityFormDialog.tsx` gives the drop zone label the focus ring of the shared controls (`border-ring`, a 3px `ring-ring/50`) while its hidden input has the keyboard focus (`has-[input:focus-visible]:…`). A pointer click shows nothing new.
- **Why**: WCAG 2.4.7 asks for a visible focus. A keyboard user tabbed to an invisible stop and could not tell that Space would open the file chooser.
- **Approved by**: user (explicit), 2026-12-17, for the #3098 keyboard pass.
- **Reversion plan**: Follow the mock if `inventario-design` gives the drop zone a focus style; otherwise permanent.

#### 2026-12-17 — Shared item browser, search, compact cards, and direct item links

- **Issue/PR**: #3250, #3251, #3252, #3253, #3255 under #3247
- **Mock**: [ItemsPanel](../../design-mocks/src/components/ItemsPanel.tsx) shares a grid and list between All Items and an area. The grid stacks the name and badges under an icon. One click opens the item.
- **Reality**: Both routes share all three layouts, search help, filters, selection, and pagination. The area fixes the scope, offers **Add item** above the list, and counts active warranties across matching pages. The [showcase](../../design-mocks/src/views/UIShowcaseView.tsx) button and popover patterns cover the search help and compact disclosure. The list wraps values, aligns its header and rows by container width, and moves extra columns to labeled fields. Compact cards place the thumbnail beside the name, one identifying line and the value. The status icons and down arrow open the complete values. **Details** opens the full page in each layout.
- **Why**: We compared an underlined name with a separate **Quick view** button against a card-wide preview with **Details** on populated desktop and phone layouts. The name link was a small touch target on short names and the longer preview button left less room for identifying text. Both designs took two keyboard stops for the two destinations. Keeping the card-wide preview maintains the first stop and familiar tap target. The explicit page link costs space on each card but needs no hover or modifier. With the same 24 synthetic items in both themes, the number of fully visible compact cards rose from 9 to 21 at 1440 × 900 and from 3 to 7 at 390 × 844. Photo mode fit 10 and 4 respectively.
- **Approved by**: user (explicit) for the #3247 acceptance criteria using the existing visual language.
- **Reversion plan**: Reconcile the responsive rows, compact disclosure, and direct links when the design mock covers these flows.

#### 2026-12-17 — Item gallery in Quick view and full details

- **Issue/PR**: #3263, #3264, #3265
- **Mock**: [ItemDetail](../../design-mocks/src/components/ItemDetail.tsx) shows a photo grid. [ImageViewerView](../../design-mocks/src/views/ImageViewerView.tsx) starts at 100% and puts zoom and thumbnails together.
- **Reality**: The existing cover in Quick view opens the same gallery as full details. Both use a dark viewer with a responsive toolbar, Fit and 100% actions, 10% to 300% manual zoom, bounded dragging and a separate scrollable thumbnail strip for multiple photos. Escape restores the cover's focus without moving the panel.
- **Why**: A large photo must fit above the strip at any window size. Paging the item photos keeps the full count reachable, including a pinned cover beyond the first batch.
- **Approved by**: user (explicit) for #3247.
- **Reversion plan**: Reconcile when the mock includes the shared gallery and Quick view interactions.

#### 2026-12-16 — Find and review an item saved as a draft

- **Issue/PR**: #3286
- **Mock**: [ItemsPanel](../../design-mocks/src/components/ItemsPanel.tsx) hides drafts and items no longer in use by default. [ItemDetail](../../design-mocks/src/components/ItemDetail.tsx) has no review action.
- **Reality**: When all matches are hidden, a card shows their count, names a single draft and offers **Show hidden items**. The Inbox notice also offers that action alongside visible items when the group has items to review. Its summary wraps above the buttons on phones. A saved item shows the Inbox review bar and an explanation on the page and in the side panel. Only reviews started in the Inbox advance to another item.
- **Why**: The default list told a new user to add the same item again. The card follows the [UI showcase](../../design-mocks/src/views/UIShowcaseView.tsx) and the existing empty states. Unfinished forms still belong to the separate Inbox **Drafts** tab.
- **Approved by**: user (explicit) for #3286 with the existing visual language.
- **Reversion plan**: Reconcile the card and review bar when the mock covers hidden results and item review.

#### 2026-12-13 — Move items to another group: item page button, bulk menu entry, dialog, history line

- **Issue/PR**: #3243
- **Mock**: Not present in mock. [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) has no way to move an item between groups, and the mock has one inventory, not groups. Fallback: the existing action row of the item page and the Items bulk bar's Edit menu (recorded in the entries above), and [`design-mocks/src/views/UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) (Dialog, Select, Input, Alert).
- **Reality**: The item page's action row gets an outline icon button (`ArrowRightLeft`, labeled **Move to another group**) between Print label and Delete, for members who may edit items. The Items bulk bar's **Edit** menu starts with **Move to another group…** and a separator. Both open `frontend/src/components/items/MoveToGroupDialog.tsx`: a `NativeSelect` of the user's other active groups, then a `NativeSelect` of that group's areas as "Location / Area" with **No area** first. For one item moved to a group of another currency, a muted line and two inputs ask for the purchase price and current value in that currency; for several items, an `Alert` says that values in the old currency are cleared. A refused move is shown in the dialog in destructive text. After a single move the page opens the item in its new group with a success toast. The history timeline shows **Moved to another group: A → B** with the `ArrowRightLeft` icon.
- **Why**: not present in mock. The user asked for moving items between groups, from the item page and in bulk, taking everything that fits along, and asking for the values when the currencies differ.
- **Approved by**: user (explicit) — the 2026-12-13 request to build the move, with the answers: everything that fits, keep the original price and ask for the values, item page action and bulk action. The icon button and the place in the Edit menu are agent-suggested.
- **Reversion plan**: Follow the mock if `inventario-design` draws a cross-group move; otherwise permanent.

#### 2026-11-27 — Item edit form: a save refused because the item changed meanwhile

- **Issue/PR**: #2981
- **Mock**: `ItemEditForm` in [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) (L429–L593) saves with **Save Changes** and has no error state; the mock never refuses a save.
- **Reality**: When the server refuses a save with 409 `commodity.revision_conflict` (the item was written after the form opened), `frontend/src/components/items/CommodityEditForm.tsx` keeps what was typed and shows a destructive `Alert` above the hidden-field alert: "This item changed since you opened it, so your changes were not saved. Reload it to see the item as it is now, then make your changes again." with an outline `sm` **Reload** button (`RefreshCw` icon). Reload reads the item again and opens a fresh form on it. The **All fields** dialog shows the same refusal in its server-error banner and asks to close the dialog and reload; the edit form under it shows the alert. A quick edit or a status change refused this way shows an error toast instead, and the page shows the item as it is now.
- **Why**: Not present in mock. A save from a form opened before a bulk change would undo that change; the refusal needs a visible state and a way out. Fallback: the destructive `Alert` of [`design-mocks/src/views/UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) (L629–L633), with an outline `sm` button as the form's other alert has.
- **Approved by**: user (explicit) — pre-approved for #2981 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: Follow the mock if `inventario-design` draws a conflict state for the edit form; otherwise permanent.

#### 2026-11-27 — Item edit dialog: status shown, not changed

- **Issue/PR**: #2915 / PR #2954
- **Mock**: The step-by-step dialog ([`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx)) has no status field; the status changes from the Change Status row of [`ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) (L720).
- **Reality**: In edit mode (**All fields**), the Basics step of `frontend/src/components/items/CommodityFormDialog.tsx` keeps the Status select at the end of the step, disabled, with the item's status in it and a muted `text-xs` line under it that names **Change Status** on the item page. Saving the dialog sends the status, its date, note and sale price as the item has them. When the server refuses one of those (the status was changed meanwhile), the server-error banner says so in the app's words instead of the server's text.
- **Why**: Leaving In Use needs a date and Sold a sale price, which only the Change Status dialog asks for; an editable select there could not save such a change. The disabled select keeps the status visible in a dialog the edit form calls All fields.
- **Approved by**: user (explicit) — pre-approved for #2915 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: Drop the disabled select and keep the mock's form without a status once the edit form shows the status.

#### 2026-11-27 — Item edit dialog: new files upload before Save changes

- **Issue/PR**: #2916 / PR #2967
- **Mock**: The step-by-step dialog ([`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx)) is for adding an item and has no upload states; editing is the mock's `ItemEditForm`, which has no files.
- **Reality**: In edit mode (**All fields**), **Save changes** in `frontend/src/components/items/CommodityFormDialog.tsx` uploads the staged files one at a time and attaches each to the item before it sends the changes, with the per-file icons and the "Uploading 1 of 3…" button of the Add item entry below. A failure shows the same destructive `Alert` (`DraftSaveAlert`) titled "Changes not saved", naming the files not uploaded, saying that the files that made it are on the item, and offering **Retry**; the dialog opens the Files step. The attached files leave the list.
- **Why**: The issue asks that files added while editing are uploaded before the dialog closes or kept for a retry; reusing the Add item states keeps one look for the same work.
- **Approved by**: user (explicit) — pre-approved for #2916 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: Permanent while the dialog stays the editor behind All fields.

#### 2026-11-27 — Item status colors

- **Issue/PR**: #2926
- **Mock**: `COMMODITY_STATUS_CONFIG` in [`design-mocks/src/data/mock.ts`](../../design-mocks/src/data/mock.ts) (L589–L598) colors In Use `status-active` (green), Sold `chart-2` (green), Lost `status-expiring` (amber), Disposed `text-muted-foreground` on `bg-muted` and Written Off `status-expired` (red), as text on a `/10` tint of the same color. The status pills of [`ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) (L447, L512), the status pill, Change Status buttons and status card of [`ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) (L669, L727, L740–L743) read it.
- **Reality**: Seven `--item-status-*` tokens in `frontend/src/index.css`, with a `.dark` value each, color the status pills on cards and rows, the status pill and status card on the item page and the Change Status buttons, through `COMMODITY_STATUS_TONES` and `COMMODITY_STATUS_TEXT_TONES` in `frontend/src/features/commodities/constants.ts`: In Use green, Sold teal, Lost amber, Disposed gray, Written Off red, Donated blue, Stolen pink, as text on a `/10` tint with the mock's `border-current/20` border (the status card had a `/30` border of the status color, now the same `border-current/20`). In light mode they are darker than the mock's colors. Disposed has a gray tint in place of `bg-muted`. The pills had colored Sold amber, Lost red and Written Off gray, and the Change Status buttons Sold green; both now take the mock's hues, except Sold, which is teal on both. Donated and Stolen leave `chart-3` and `chart-4` (orange) of the "Donated and Stolen item statuses" entry below.
- **Why**: As pill text the mock's colors reach 1.9:1 to 3.2:1 in light mode, and Lost 4.1:1 in dark mode, under the 4.5:1 that [accessibility.md](accessibility.md) asks for text. The new values reach at least 4.7:1 on their tint over the card and over the page background in both modes, stay inside sRGB so that every display shows the measured color, and lie at least 0.08 apart in OKLab; `frontend/src/__tests__/item-status-contrast.test.ts` measures all three, and the Change Status buttons too. Sold has the green of In Use in the mock; Disposed and Written Off were the same gray in the app, and Stolen's orange sat between Lost's amber and Written Off's red, so those three got hues of their own. One color per status on the pill and the button replaces two maps that disagreed on Sold, Lost and Written Off. The hues and values are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2926 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: Add the seven tokens to `inventario-design`'s `src/index.css` and use them in its `COMMODITY_STATUS_CONFIG`; this entry is then resolved.

#### 2026-11-26 — Add item dialog: each file's upload state while Add item runs

- **Issue/PR**: #1626 / #2905
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) disables Cancel and Back while it saves and turns the primary button into a spinner with "Saving…" (L658, L698–L711). Its file rows in `FileDropZone` (L1454–L1497) show an icon, the name, the size and a remove button, with no upload state; the mock has no failure state for a file.
- **Reality**: In create mode for a signed-in user, **Add item** saves the form as a server draft, uploads the staged files to it one at a time, and promotes the draft only once all of them are on it. While this runs, each pending-file row shows a status icon before the size, as `IntakeUploadDialog` does: a spinning `Loader2` while uploading, a `CheckCircle2` in `text-status-active` once uploaded, an `AlertCircle` in `text-destructive` and the line "Upload failed" (in place of the category line) when it failed; a screen reader hears the state after the file name. The primary button reads "Uploading 1 of 3…" next to the spinner until the files are up, then "Saving…"; a polite `sr-only` status region repeats the count. When a file fails, nothing is promoted: the destructive `Alert` below the steps reads "Item not added", names the files not uploaded, says that the uploaded files stay under "Saved with this draft", where they can be removed, and that Retry goes on from where it stopped; its **Retry** runs Add item again without re-picking files. The files that made it move to the "Saved with this draft" list. A promotion that fails shows the existing server-error banner with **Retry**, which only promotes.
- **Why**: The owner decision on #1626 (2026-11-26) is that files go up with the draft before the item exists, so a failed upload is visible and retryable instead of a toast after the dialog closed. The icons and colors are the ones `IntakeUploadDialog` already uses for the same states. Showing the same count on **Save draft**, locking the Save as draft switch, the stepper, Continue, the dropzone and the file rows (no edit, no remove) while a save runs, discarding the draft Add item made when the form is discarded, and moving an uploaded file to Trash when its row is removed were agent-suggested; they follow the owner's #1626 decisions (orphans are deleted on cancel, design deviations pre-approved).
- **Approved by**: agent-suggested-then-user-confirmed — pre-approved for #1626 by the 2026-11-26 owner decisions; the agent-suggested parts accepted in the #2905 review (2026-11-26).
- **Reversion plan**: Follow the mock if `inventario-design` draws upload progress for the Add item dialog; otherwise permanent.

#### 2026-11-26 — Add item dialog: an editable title per staged file

- **Issue/PR**: #1626 / #2905
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) `FileDropZone` rows (L1483–L1493) show the file name as plain text; a file cannot be named in the dialog.
- **Reality**: Each pending-file row has a compact `Input` (`h-7`, `text-xs`) between the name line and the tags input, filled with the file name without its extension and labeled "Title of {name}" for screen readers. The title is kept with the staged file in IndexedDB and sent with the file's tags in `PUT /files/{id}`; an empty title falls back to the default. While a save runs the input is disabled.
- **Why**: The owner decision on #1626 (2026-11-26) asks for an editable title per file in the Add item dialog. Without it the server names an upload after the file and the time of the upload (`receipt-1767225600`).
- **Approved by**: user (explicit) — pre-approved for #1626 by the 2026-11-26 owner decisions.
- **Reversion plan**: Permanent unless the mock adds its own way to name a file before upload.

#### 2026-11-26 — Add item dialog: the scan's tag and title on each file

- **Issue/PR**: #1626 / #2937
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) `FileDropZone` rows (L1483–L1493) show the file name, the size and a remove button. The mock has no per-file tags, and its AI review (L761–L786) lists item fields only; nothing the scan reads is shown on a file.
- **Reality**: After **Use these values**, each scanned file the scan classified gets the matching tag (**Invoice** for an invoice or a receipt, **Manual**, **Warranty**, **Photo**) in its tags input. The chip is a `Badge variant="outline"` with a dashed `border-amber-500/60` border, a `Sparkles` icon in `text-amber-500` (the AI accent the mock uses on the Fill with AI title and dropzone, L514 and L845), and the pill color of that tag from `FILE_TAG_PILLS`; it reads "suggested by the AI scan" on hover and to screen readers, and is removed with its X like any chip. A suggested title fills the title input and gets a `Sparkles` icon before it, with the same note for screen readers; typing over it clears the marker. The review gets one muted line with a `Sparkles` icon saying how many files got a suggestion. The suggestion applies only while the file has its default title and none of those four tags, and a tag the user removed is not suggested again on the next scan.
- **Why**: The owner decision on #1626 (2026-11-26) asks for the suggested tag as a removable chip on each file, using the existing file tag UI, and the suggested title only while the title is the default. The sparkle marker, the review line and remembering a removed tag across scans were agent-suggested; they follow those decisions (design deviations for #1626 pre-approved).
- **Approved by**: user (explicit) — pre-approved for #1626 by the 2026-11-26 owner decisions; the marker, the review line and the removed-tag memory are agent-suggested.
- **Reversion plan**: Follow the mock if `inventario-design` draws per-file tags or AI suggestions in the Add item dialog; otherwise permanent.

#### 2026-11-26 — AI scan review: the user's value next to the scan's

- **Issue/PR**: #1626 / #2937
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) review phase (L761–L786) shows a two-column grid of read-only cards, one value each, and no way to keep a value the form already holds.
- **Reality**: The review keeps the row per field, with a checkbox and a confidence badge, that it already had. A row for a field that already holds a value the user entered shows two lines in a small `auto / 1fr` grid: "Yours" with the form's value, then "Scan" with the scan's value in `font-medium`, labels in `text-[11px] text-muted-foreground`. Such a row starts unticked whatever its confidence. The tags row adds "Ticked, these tags are added to yours." below, and ticked scanned tags merge into the form's tags (case-insensitive) instead of replacing them. The same holds for custom fields and for a second scan.
- **Why**: Decision 3 of the owner's #1626 comment (2026-11-26): a scan never overwrites user input; a field with a user value shows both values and is unticked by default, and scanned tags merge. What counts as entered was decided by the agent: a value that differs from what a new, empty form holds, so the group currency a new form starts with, the short name the form derives from the name, and a custom field value equal to its item type's default do not count, while values typed, accepted from an earlier scan, brought by a resumed draft, or an existing item's saved values do.
- **Approved by**: user (explicit) — pre-approved for #1626 by the 2026-11-26 owner decisions; the "entered" rule and the merge hint line are agent-suggested.
- **Reversion plan**: Permanent unless the mock draws its own conflict state for the AI review.

#### 2026-11-26 — Add item dialog: title and tags on the files saved with a draft

- **Issue/PR**: #1626 / #2937
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) has no drafts and no files already on the server; its `FileDropZone` rows (L1483–L1493) show a name, a size and a remove button.
- **Reality**: Each row under "Saved with this draft" keeps its name, size and remove button, and gains the same compact title `Input` and tags input the pending-file rows have (#2905). A tag change is saved at once and a title when the field loses focus or on Enter, with `PUT /files/{id}`, which also sends the file's description back since the PUT replaces it; an empty title saves the file name. While Add item runs, the row's fields are disabled; a failed save shows an error toast and the row shows the file's saved title and tags again.
- **Why**: The owner decision on #1626 (2026-11-26) asks for the saved-file rows of a resumed draft to show title and tags and let the user edit both, saved through the files API, so the tags and titles batch intake set can be checked before the item is added. Saving on blur instead of with the form was agent-suggested: the files already exist on the server, and the form's Save draft does not write files.
- **Approved by**: user (explicit) — pre-approved for #1626 by the 2026-11-26 owner decisions; saving on blur is agent-suggested.
- **Reversion plan**: Permanent unless the mock adds drafts with their own file rows.

#### 2026-11-26 — Donated and Stolen item statuses

- **Issue/PR**: #1607 / #2903
- **Mock**: [`design-mocks/src/data/mock.ts`](../../design-mocks/src/data/mock.ts) has five statuses (`in_use`, `sold`, `lost`, `disposed`, `written_off`) in `CommodityStatus` (L10) and `COMMODITY_STATUS_CONFIG` (L589–L598); the Change Status row of [`ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) lists Sold, Lost, Disposed and Written Off (L720).
- **Reality**: Two more statuses, **Donated** and **Stolen**, follow Written Off everywhere a status is listed: the Change Status row on the item page, the status select of the item form, the Status filter on All Items and on an area's items, and the bulk **Set status** menu. Donated uses the `chart-3` color (blue) and Stolen `chart-4` (orange): as the text color of the Change Status button, and as text, `/30` border and `/10` background of the status pill on cards and rows and of the status card on the item page. They open the same date and note dialog as Lost, with their own description and note placeholder. Like the other statuses, they have no icon.
- **Why**: Owner decision 5 on #1607 (2026-11-26) makes Donated and Stolen statuses of their own. The mock's status colors (green, amber, red, muted) are all in use, so the two take chart colors that the file category badges already use. In light mode the two colors fall short of the 4.5:1 that [accessibility.md](accessibility.md) asks for text: as pill text `chart-3` measures about 3.2:1 and `chart-4` about 2.2:1 (in dark mode 4.6:1 and 6.1:1), and Stolen's orange sits between Lost's red and Sold's amber. No existing token does better on both counts: blue is the only hue the statuses do not use, and `tag-blue`, the darkest blue, reaches 4.1:1 as pill text. The four existing status colors measure 1.9:1 to 3.2:1 as pill text in light mode too, so 4.5:1 for status pills needs new status tokens, a token change of its own. Appending Donated and Stolen after Written Off keeps the mock's order for the existing statuses. The order and the two colors are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #1607 by the owner's decisions of 2026-11-26; the order and the colors agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws the two statuses; otherwise permanent.

#### 2026-11-26 — Item form, edit form and item page follow the group's hidden sections

- **Issue/PR**: #1607
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) always has the Warranty step; [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) always has the Warranty tab (L771); [`design-mocks/src/components/WarrantyBadge.tsx`](../../design-mocks/src/components/WarrantyBadge.tsx) shows "No warranty" for an item without one.
- **Reality**: While the group hides warranties, the Add item / edit dialog leaves out the Warranty step (the stepper and the "Step N of M" counter count one step fewer) and the in-place edit form leaves out the Warranty section, unless the item already holds a warranty date or notes. The item page leaves out the Warranty, Lend, Service and Maintenance tabs of hidden sections once it has read the item's data and found none in them, and then opens Details for a link to such a tab; while the data loads, or when it cannot be read, the tab stays; when the item has data, the tab stays and shows it, without the button that starts a new loan, service visit or schedule. The "No warranty" badge goes; a badge for a warranty the item has stays.
- **Why**: The owner decision removes a hidden section from the item form and the item's actions while existing data still shows. Hiding the "No warranty" badge is agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #1607 by the 2026-11-26 owner decision on hideable sections; the "No warranty" badge agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Permanent while sections can be hidden.

#### 2026-11-25 — Server drafts in the Add item dialog: Save draft on every step, draft alerts, close-confirm copy

- **Issue/PR**: #2812 / #2861
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) has the **Save as draft** `Switch` row on the form steps (L554–L569); with it on, the last step's primary button reads "Save Draft" (L702–L711) and the earlier steps keep Continue. The mock has no notice about where a draft is saved, no conflict handling, and no list of files already saved with a draft.
- **Reality**: In create mode for a signed-in user (`serverDrafts`), turning the switch on adds a primary **Save draft** button on every form step and turns Continue into an outline button; it saves the form and the staged files as a server draft without checking the form, then closes. A draft opened with **Continue** skips the Fill with AI step, opens on Basics with the switch off, and hides the fields behind "Opening the draft…" until the draft has loaded. Below the steps, a destructive `Alert` "Draft not saved to the server" names the files that did not upload and has a **Retry** button; a destructive `Alert` "This draft changed elsewhere" has two outline buttons, **Load the newer version** and **Save as a new draft**. When the draft was finished elsewhere, **Save draft** or **Add item** shows a destructive `Alert` "This draft is already an item" with **Open item** and **Save as a new draft**; when it was discarded elsewhere, "This draft was discarded" with **Save as a new draft**. Under the switch, default `Alert`s say "Restored from this device" (input kept locally that the server lacks), "Draft not found" or "This draft is already an item". The Files step lists "Saved with this draft" rows with the pending-file row's anatomy, without the tags input. The close confirm says the draft is saved for any device, reads **Discard changes** when a draft is being continued, and for the anonymous landing-page form reads **Keep on this device** with copy about signing in.
- **Why**: The issue asks for quick capture without the full validation, explicit handling of a stale save from another tab or device, and copy that tells local recovery from a server save. The notices compose existing `Alert` and `Button` primitives from [`UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx). Save draft on every step (rather than on the last step only) and opening a continued draft on Basics with the switch off go beyond the issue text and are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2812 by the 2026-11-24 goal to implement the open enhancements; Save draft on every step and the continued-draft opening agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws server drafts; otherwise permanent.

#### 2026-11-25 — Drafts card on the Items page

- **Issue/PR**: #2812 / #2861
- **Mock**: [`design-mocks/src/views/ItemsView.tsx`](../../design-mocks/src/views/ItemsView.tsx) has no list of drafts.
- **Reality**: `frontend/src/components/items/DraftsCard.tsx` renders a `Card` between the page header and the toolbar, only while the group has drafts. The title "Drafts" carries a secondary `Badge` with the count, and a `CardDescription` says drafts can be continued on any device. Each row shows the draft's name (an italic muted "Untitled draft" when it has none), "Saved {relative time}" and a paperclip with the file count, then an outline small **Continue** button and a ghost icon button (`Trash2`) that discards after the confirm dialog. The card lists five drafts; a ghost small "Show all N" in `CardAction` lists up to 100. Viewers see the rows without the buttons.
- **Why**: not present in mock. The issue asks that drafts can be found and resumed on another device, with the inbox of #2794 as the later home; the card follows the `Card` anatomy in [`UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx). The placement above the toolbar and the five-row cap are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2812 by the 2026-11-24 goal to implement the open enhancements; placement and the row cap agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Move the list into the inbox when #2794 lands.
- **Resolved**: 2026-11-25, #2794 — the list moved to the inbox; the Items page keeps the notice described in "Inbox notice on the Items page instead of a Drafts filter".

#### 2026-11-25 — Short name follows the name in the Add item dialog

- **Issue/PR**: #2812 / #2861
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) Basics step has an independent Short name input with a 20-character limit (L215–L216).
- **Reality**: In create mode the short name is filled from the name as the user types it, cut to whole words of up to 20 characters (counted as code points, so an emoji counts once), until the user types in the short name field or the AI scan supplies one. Edit mode leaves the short name alone. The field keeps its 40-character limit, the server's.
- **Why**: The issue asks for a short name derived from the title that keeps a manual choice. The 20-character cut follows the mock's limit and is agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2812 by the 2026-11-24 goal to implement the open enhancements; the 20-character cut agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Permanent.

#### 2026-11-25 — Batch intake on the Items page: drop target, Add from files, intake dialog, batches card

- **Issue/PR**: #2810 / #2869
- **Mock**: [`design-mocks/src/views/ItemsView.tsx`](../../design-mocks/src/views/ItemsView.tsx) has one primary **Add Item** button in the header, no drop target and no list of scanned files. [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) scans photos for one item only.
- **Reality**: Files dragged from the desktop over the Items page show a fixed overlay (`bg-background/80`, a dashed `border-primary` card with a `FileUp` icon, "Drop files to add items"); dropping them opens `frontend/src/components/items/IntakeUploadDialog.tsx`. An outline **Add from files** button (`FileUp`) before **Add item** opens the same dialog with no files. Both show only to members who can edit items, outside a currency migration, when the server has an AI scan provider. The dialog (`sm:max-w-lg`) states the limits, lists each file with its size or the reason it will not be sent (a type the scan does not read, naming the types it reads; a HEIC photo, saying to save it as JPEG; size; batch count), has an outline small **Add files** button, a **All files show one item** `Switch` with a hint line, a destructive `Alert` when the scan queue has no room, and a destructive `Alert` when an upload or the queue request fails; the primary button reads "Scan N files", "Uploading N of M…" while it runs, then "Try again"; an `sr-only` polite status region announces the upload progress and each row's name carries an `sr-only` "uploading" or "uploaded". `frontend/src/components/items/IntakeCard.tsx` renders a `Card` between the page header and the inbox line while the group has batches: a `ScanText` title "Added from files" with a count `Badge`, one row per batch with a state icon, "N files", a state `Badge` (Scanning / To review / Done), "Added {relative time} · summary", an outline small **Review** or **Open** button and, for a batch that is not scanning, a ghost `Trash2` button that removes it after the confirm dialog.
- **Why**: not present in mock. The issue asks for a drop target on the Items page, explicit limits and progress, and a summary such as "7 drafts created, 1 file unreadable". The **Add from files** button gives keyboard and touch users the same entry as the drop target, and the queued-batch navigation to the review page follows from the issue's progress requirement; both are agent-suggested. The card's placement above the inbox line and its remove button are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2810 by the 2026-11-24 goal to implement the open enhancements; the Add from files button, the opening of the review after queuing, the card placement and the card's remove button agent-suggested, listed in the PR for the owner.
- **Reversion plan**: The inbox lists the open batches too (see "Batches of files in the inbox"); the card stays as the Items page's list of every batch, the finished ones included. Follow the mock if `inventario-design` draws batch intake.

#### 2026-11-25 — Batch review page (`/g/:slug/intake/:id`)

- **Issue/PR**: #2810 / #2869
- **Mock**: No such page in [`design-mocks/src/views/`](../../design-mocks/src/views/). Fallback: [`design-mocks/src/views/UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) (Card, Checkbox, Badge, Alert, Button, Input).
- **Reality**: `frontend/src/pages/intake/IntakeSessionPage.tsx` is a narrow `Page` with a detail `PageHeader`: a back link to Items, "Review files" with the state `Badge`, "Added {date} · summary" as the subtitle, and for members who can edit an outline **Stop scanning** (while scanning), an outline **Retry unfinished** (when files failed or were stopped) and a ghost `Trash2` remove button. While files are scanned a default `Alert` with a spinning `Loader2` says the scan runs on the server. Each purchase is a `Card`: a 40px thumbnail or `FileText` tile, the file name (or "name and N more files"), a **One item** outline `Badge`, a status line (queued, waiting for the hourly scan limit, retried shortly, scanning, stopped, N products found, or why it failed in destructive text) and a ghost small **Rescan** in `CardAction` while the file is not queued or scanned and none of its products has a draft; when the server still refuses (a draft the page did not know of, or a scan still running after Stop scanning), an error toast says why and the page reads the batch again. Each product is a row with a `Checkbox` (make a draft), the name (italic muted "Unnamed product" without one), brand, model and the line amount, a quantity `Input` (`h-8 w-20`), a ghost toggle "N fields used" that lists every field the scan read with a `Checkbox`, its value and the confidence, and an outcome `Badge` (Draft created / Left out / Draft failed) with an outline **Continue** button that opens the draft in the item form. A sticky footer with a top border says how many products become drafts and holds the primary **Create N drafts** (or **Leave all out**) button while something is undecided; a click first waits for the product choices still being saved (the button stays enabled meanwhile, since the quantity field saves on the blur that the press on the button causes, and a button disabled between press and release loses the click), and the button and every **Rescan** stay disabled until the drafts are made.
- **Why**: not present in mock. The issue asks for a durable review where the member keeps some detected products, accepts or rejects fields, and sees per-product and per-file outcomes on any device. The sticky footer and the per-field confidence are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2810 by the 2026-11-24 goal to implement the open enhancements; the sticky footer and the confidence column agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` adds a batch review; permanent otherwise.

#### 2026-11-27 — Batch review page: custom field values

- **Issue/PR**: #2880
- **Mock**: No such page in [`design-mocks/src/views/`](../../design-mocks/src/views/); the rows follow the field list of the 2026-11-25 Batch review page entry.
- **Reality**: The "N fields used" list of a product shows, after the item fields, one row per group custom field the scan read a value for, in the group's field order: the same `Checkbox`, the field's name as the label, the value (a select option by its label, yes/no in words) and the confidence. A field deleted since the scan has no row. "N fields used" counts the ticked custom fields too.
- **Why**: not present in mock. The issue asks for the custom field guesses as review rows with their confidence, as the single-item scan review shows them.
- **Approved by**: user (explicit) — pre-approved for #2880 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: Follow the mock if `inventario-design` adds a batch review; permanent otherwise.

#### 2026-11-25 — Views control on the items list toolbar

- **Issue/PR**: #2793 / #2839
- **Mock**: [`design-mocks/src/views/ItemsView.tsx`](../../design-mocks/src/views/ItemsView.tsx) has no saved views: its toolbar ends with the grid/list toggle.
- **Reality**: `frontend/src/features/saved-views/SavedViewControl.tsx` sits in the toolbar before the grid/list buttons, an outline `Button size="sm"` with a `Bookmark` icon and **Views**, opening a `DropdownMenu` like the toolbar's filter menus and the menus catalogued in `UIShowcaseView`. It saves the current filter, sort and layout through `SaveViewDialog` (name, a 16-icon picker built on the Radix radio group, so it takes one tab stop and the arrow keys choose, Sidebar / Dashboard / Share checkboxes), lists the member's views and links to the manage page. While a view is open (`saved_view=<id>` in the page URL) the button turns `secondary` and shows the view's icon and name, a `bg-primary` dot when the list no longer matches the view, and a `text-status-expiring` warning icon when the view names a deleted area, tag or seller (sellers are checked only once the group's sellers have loaded); the menu then offers **Save changes**, **Revert to saved** and **Close view**, and a notice lists what no longer exists. A view whose stored query cannot run, or holds a parameter this client cannot read, is a disabled menu entry with a warning icon and is never opened, by the menu or by Revert; while the page URL names one, the menu explains it and offers only **Close view**, and the page shows a destructive `Alert` (title, the parameter, **Close view**) in place of the items, as it does for an invalid query. While the saved views fail to load and none are cached, a page URL that names a view shows a destructive `Alert` with **Try again** and **Close view** in place of the items. The page passes the control through one `savedViews` slot of its toolbar.
- **Why**: not present in mock. #2793 asks for a Save view control on the items list; the changed marker, revert and the deleted-reference notice follow from the issue's "opening, editing and returning preserves context" and "show what no longer matches" requirements.
- **Approved by**: user (explicit) — pre-approved for #2793 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` draws saved views.

#### 2026-11-25 — Saved views page (`/g/:slug/views`)

- **Issue/PR**: #2793 / #2839
- **Mock**: none; the mock has no saved views.
- **Reality**: `frontend/src/pages/saved-views/SavedViewsPage.tsx` is a `Page width="narrow"` with one `Card` of rows (the row pattern of the dashboard lists): icon tile, the view name as a link, a **Personal** / **Shared** badge, the item count, the conditions as outline badges (`features/saved-views/QueryConditions.tsx`, a condition naming something deleted in the `status-expiring` tone and saying so in its text: "Deleted area", "Deleted seller", or "(deleted)" after a tag or an item type the group no longer has; a seller reads "Seller <name>", an item type by the group's name for it), ghost icon toggles for Sidebar (`PanelLeft`) and Dashboard (`LayoutDashboard`) that set the member's own placement on every row, shared views of others included, and a `MoreHorizontal` menu with Edit, Move up, Move down and Delete for the views the member may change. Reached from the Views menu and the gear on the sidebar section; it is not in the sidebar's nav lists.
- **Why**: not present in mock. A member needs one place to rename, reorder, unpin and delete views, including views that are on neither the sidebar nor the dashboard; the issue does not name the surface, so the page is agent-suggested.
- **Approved by**: agent-suggested; listed in the PR for the owner (the feature itself is pre-approved for #2793 by the 2026-11-24 goal to implement the open enhancements).
- **Reversion plan**: Follow the mock once `inventario-design` draws view management, or fold the page into Settings if the owner prefers.

#### 2026-11-25 — Brand and model on the item: inputs, suggestions, cards, item page, search

- **Issue/PR**: #2804 / PR #2840
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) Basics step puts Brand and Model side by side under Short name (L1042–L1049). `BrandInput` (L916–L958) suggests up to six names from the fixed `ALL_BRANDS` list that start with the typed text, and `ModelInput` (L960–L1002) suggests models of the chosen brand from `BRAND_MODELS`. [`ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) shows `{brand} · {model}` as the sheet description (L658–L660) and plain Brand / Model inputs in `ItemEditForm` (L468–L473). [`ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) grid card: `{brand} · {model}` as `CardDescription`, then `area | value` in `CardContent` (L454–L466); list row subtitle `{brand} · {area}` (L507–L509); search placeholder "Search items, brands…" (L226).
- **Reality**: `frontend/src/components/items/BrandModelFields.tsx` renders the two inputs, with the mock's grid, under Short name in the step dialog and under Name in the edit form, so the edit form now carries Brand and Model as the mock does, next to the Short name and Quantity it already had. `BrandInput.tsx` keeps the mock's popover classes but takes its suggestions from `GET /commodities/brands`: the brands the group's items carry that contain the typed text anywhere, ignoring case, most used first, at most six; it is a `combobox` with a `listbox`, and the arrow keys and Enter pick a suggestion. The edit form gets the same suggestions. Model has no suggestions. Grid cards follow the mock (brand · model as the description, area in the content row, with the existing purchase-date chip beside it); the items table, the area page's grid and list, and the item page header show brand · model as the line under the name. An item with neither shows its short name in that place; the photo cards of #2797 show the brand · model line above the area only when the item has either, and the item page keeps the short name and the type line around it. The search match line (#2800) now sits under the brand · model line. The items search placeholder reads "Search by name, brand, model, serial or part number, tag, notes or asset ID…". The AI scan review lists Brand and Model rows after Short name.
- **Why**: The issue asks for the fields, for "brand · model" on cards, and for brand suggestions from the brands the group already uses (the mock's fixed list is placeholder data). Matching anywhere in the brand, the suggestions in the edit form, the short-name fallback and keeping the list row's subtitle as brand · model (the table has its own area column) are agent-suggested. Model suggestions are left out: the issue asks only for brand suggestions, and a per-brand model list would need a second endpoint.
- **Approved by**: user (explicit) — pre-approved for #2804 by the 2026-11-24 goal to implement the open enhancements; substring matching, edit-form suggestions, keyboard selection and the short-name fallback agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Add model suggestions if the mock's `ModelInput` is wanted with real data; otherwise permanent. The short-name fallback stays while brand and model are optional.

#### 2026-11-25 — Items bulk bar: Edit menu, select all matching, result dialog

- **Issue/PR**: #2798 / PR (pending)
- **Mock**: Not present in mock. [`design-mocks/src/components/ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) has no bulk selection at all; the shared `BulkActionBar` is itself a recorded deviation (the 2026-06-05 entry below), and this extends it. Fallback: [`design-mocks/src/views/UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) (DropdownMenu with a label and separator, Dialog, Select, link Button) and the mock's tag palette (`ItemEditForm` in [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx)).
- **Reality**: The Items bar moved out of the list page into `frontend/src/components/items/CommodityBulkActions.tsx` (Print labels with it) and is wider (`max-w-3xl` instead of the shared `max-w-xl`) to fit one more control; the shared bar's action row now wraps, so the four buttons fit a phone. Between Move and Print labels an outline **Edit** `DropdownMenu` trigger (chevron) offers **Tags…**, **Type…**, a separator, a **Set status** label and the statuses In Use, Lost, Disposed and Written Off. **Tags…** opens `BulkTagsDialog` (`frontend/src/components/tags/`, shared with the Files bar): two `TagPalette`s, **Add tags** (with the new-tag input) and **Remove tags** (existing tags only, through a new `allowCreate={false}` prop); picking a tag on one side takes it off the other. **Type…** opens `BulkTypeDialog` with the edit form's `ItemTypeField` (the group's item types and **New type**, #2802); a type the server refuses because another member deleted it is named on the field. Lost, Disposed and Written Off reuse `StatusTransitionDialog` with a new optional `title` / `description` pair that speaks of N items; In Use is a confirm dialog. Once the whole page is selected, a link button next to the count offers **Select all N matching items**; then the count reads "All N matching items selected", a **Clear selection** link button follows it, and Print labels is hidden. Above 500 matching items a muted line says to narrow the filters instead. When some items fail, `BulkResultDialog` shows the counts in its description, a bordered scrolling list of the failed items (the name links to the item) with the reason, and **Close** / **Retry failed items**.
- **Why**: not present in mock. The issue asks for bulk tags, type and status (with the date and note dialog of a single change), for "Select all N matching" as an action separate from "Select this page", and for a report of completed, skipped and failed items with a retry of the failed subset. The grouping under one Edit menu, the wider bar, the link to each failed item, keeping the failed items selected, and leaving Sold out of the bulk statuses go beyond the issue text and are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2798 by the 2026-11-24 goal to implement the open enhancements; the Edit menu grouping, wider bar, failed-item links, kept selection and the Sold omission agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock once `inventario-design` adds a bulk-selection pattern to the items list; reconcile with the Files bar through the shared component.

#### 2026-11-25 — Seller on the item: picker with New seller, AI suggestion, items-list filter, Details row

- **Issue/PR**: #2804 / PR #2844
- **Mock**: No seller anywhere in the mock. The Purchase step of [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) has Purchase Date and Purchase Price only (L1158–L1180); `ItemEditForm` in [`ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) has Purchase Date (L516–L517) and the Details tab a `DetailRow` for it (L793). The [`ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) toolbar has Type and Status `DropdownMenu` filters (L234–L297).
- **Reality**: `frontend/src/components/sellers/SellerField.tsx` is a `Select` of the group's sellers under Purchase date, in the Purchase step and in the edit form's Purchase section, with **Clear seller** next to the label. The list ends with a `SelectSeparator` and **New seller** (a `Plus` icon), which opens `SellerFormDialog` over the form and selects the seller it created, the pattern of the Location picker (#2796). When the AI scan reads a seller the group does not have, a dashed box under the picker (`Sparkles` icon) names it with a **Create seller** button, or **Use {name}** when a seller with that name exists by then; nothing is created on its own. The scan review lists a Seller row after Purchase date. The items toolbar gets a **Seller** `DropdownMenu` of checkbox items, built like the Type filter, after Location; it shows once the group has a seller or the URL filters by one, and lists an unknown id as "Deleted seller" so it can be cleared. The Details tab shows a Seller row (`Store` icon) after Purchase date, linking to the items list filtered by the seller with inactive items shown. When the server refuses a new seller's name as taken, the dialog adds a small outline **Use {name}** button under the name error once the refreshed list has that seller, and picking it selects that seller. A picked seller that is no longer in the group's list (deleted by another member) shows a destructive line under the picker asking to pick another one.
- **Why**: not present in mock. #2804 asks for a seller per item, created on the fly from the form, a filter on the items list, and the AI scan filling the seller. The suggestion box instead of creating the scanned seller, the "Deleted seller" entry and the Details link are agent-suggested. The **Use {name}** offer and the deleted-seller line come from the #2844 review.
- **Approved by**: user (explicit) — pre-approved for #2804 by the 2026-11-24 goal to implement the open enhancements; suggestion box, "Deleted seller" entry and Details link agent-suggested, listed in the PR for the owner; the taken-name offer and the deleted-seller line asked for in the PR review.
- **Reversion plan**: Follow the mock once `inventario-design` adds a seller field.

#### 2026-11-25 — Item type picker with New type, the group's types in the Type filter

- **Issue/PR**: #2802 / PR #2863
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) Basics step has a **Category** `Select` over the fixed `CATEGORIES` list (L1051–L1057), and `ItemEditForm` in [`ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) the same `Select` (L475–L481). The [`ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) toolbar filter lists `CATEGORIES` as `DropdownMenuCheckboxItem`s with an icon each (L250–L262). There is no way to add a category.
- **Reality**: `frontend/src/components/itemTypes/ItemTypeField.tsx` keeps the mock's `Select`, filled from the group's item types (`GET /item-types`): each option shows the type's icon and its name, the built-in types by their translated default name until someone renames them. The list ends with a `SelectSeparator` and **New type** (a `Plus` icon), which opens `ItemTypeFormDialog` over the form and selects the type it created, the pattern of the Location and Seller pickers. When the name is taken, the dialog offers **Use {name}** to pick the existing type. A picked type that is missing from the cached list makes the field fetch the list once more, and a destructive line under the picker asks to pick another one only when a list fetched after that still lacks it (deleted by another member); a save the server refuses with 422 `item_type.unknown` shows "This type is not in the group." on the field and runs the same check. Without a group (the item form on the public landing page) the picker offers the six built-in types and no **New type**. The items toolbar's Type filter and the area page's filter list the group's types with their icons; a slug from the URL that the group does not have stays in the menu, by its slug, so it can be cleared. The AI scan review shows the type's name.
- **Why**: #2802 makes item types a per-group list with a name and an icon, created on the fly from the item form. The deleted-type line, the field error for an unknown type, the built-in types on the landing page and the unknown slug in the filter are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2802 by the 2026-11-24 goal to implement the open enhancements; deleted-type line, unknown-type field error, landing-page fallback and unknown filter slug agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock once `inventario-design` adds a create affordance to its pickers and a managed category list.

#### 2026-11-25 — Photo cards as the default Items list layout, compact cards kept as a third layout

- **Issue/PR**: #2797 / PR (pending)
- **Mock**: [`design-mocks/src/components/ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) draws the Items grid as `grid gap-4 sm:grid-cols-2 lg:grid-cols-3` cards with a 36px (`size-9`) icon tile beside the name, and a grid / list toggle of two icon buttons. There is no photo-forward card.
- **Reality**: The toolbar toggle has three buttons: **Photo cards** (`LayoutGrid`, the default), **Compact cards** (`LayoutList`) and **List** (`List`). Compact cards and the list are the mock's grid and table unchanged. A photo card (`frontend/src/components/items/CommodityPhotoCard.tsx`) puts the cover on top at a fixed 4:3 ratio, under a muted box that shows the type icon when the item has no photo or the photo does not load, with the selection checkbox over its top-left corner; below it the name, the area, the status, warranty, loan and service pills, up to three tags, and the purchase date and value. The photo grid runs from two columns on a phone to six on a wide window, by container queries on the width the grid gets (`@xl:grid-cols-3 @3xl:grid-cols-4 @5xl:grid-cols-5 @6xl:grid-cols-6`), so the card stays about 180 to 280 px wide whether the sidebar is open or not. Photos load lazily with a `srcset` of the small (150 px), medium (300 px) and large (600 px) thumbnails. Settings → Appearance → Default view offers the three layouts. The layout buttons carry `aria-pressed` and a `title`.
- **Why**: not present in mock. The issue asks for a photo-forward card, 4 to 6 columns on wide screens, and the current card kept as a compact variant. Making the photo cards the default, the area line on the card, and container queries instead of window breakpoints go beyond the issue text and are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2797 by the 2026-11-24 goal to implement the open enhancements; the default layout, the area line and the container queries agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock once `inventario-design` draws a photo card; the compact card stays the mock's card.

#### 2026-11-25 — Items per page choice (24 / 48 / 96) under the Items list

- **Issue/PR**: #2797 / PR (pending)
- **Mock**: [`design-mocks/src/views/ItemsView.tsx`](../../design-mocks/src/views/ItemsView.tsx) has no pager and no page size; the app's `Pagination` under the list follows [`UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx).
- **Reality**: When the list holds more than 24 items, a row under the list shows an **Items per page** `Select` (24, 48, 96; `size="sm"`, `w-20`) on the left and the pager on the right (stacked and centered on a phone). The size is the `per_page` URL parameter and is remembered on the device (`localStorage` key `commodities:pageSize`); changing it keeps the first item of the current page in view. An item opened from the list walks it with the same page breaks.
- **Why**: not present in mock. The issue asks for the 24 / 48 / 96 choice. Remembering it on the device and keeping the position go beyond the issue text and are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2797 by the 2026-11-24 goal to implement the open enhancements; the remembered size and the kept position agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` adds a pager to the Items view.

#### 2026-11-25 — Cover photo beside the details on the item page

- **Issue/PR**: #2797 / PR (pending)
- **Mock**: [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) opens the header with a 48px (`size-12`) icon tile beside the title; photos appear only in the Files tab.
- **Reality**: On the item page, an item with a cover shows it as a 4:3 panel (`frontend/src/components/items/CommodityCoverPanel.tsx`) left of the title and the pills (192px wide from `sm`, 224px from `lg`), and above them at full width on a phone; the action row stays below. With more than one photo, a chip in the corner says how many (`Images` icon, "3 photos"). The panel is a button with a focus ring: a click, Enter or Space opens the existing fullscreen `ImageViewer` on the cover, with Previous / Next through up to 48 of the item's photos. An item without a photo keeps the 48px type tile. The detail sheet shows the cover at 96px, without the viewer, and the 48px tile without a photo. The Files tab is unchanged.
- **Why**: not present in mock. The issue asks for a cover image or a small gallery beside the details in addition to the Files tab. The photo count chip and the 96px cover in the sheet go beyond the issue text and are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2797 by the 2026-11-24 goal to implement the open enhancements; the photo count chip and the sheet's 96px cover agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock once `inventario-design` draws a cover on the item page.

#### 2026-11-25 — New location / New area entries in the item's Location and Area pickers

- **Issue/PR**: #2796 / PR #2833
- **Mock**: The Location and Area `Select`s of [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) (L1074–L1091) and of `ItemEditForm` in [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) list only existing locations and areas; nothing in the mock creates one from an item. The create dialogs are the mock's [`LocationDialog.tsx`](../../design-mocks/src/components/LocationDialog.tsx) and [`AreaDialog.tsx`](../../design-mocks/src/components/AreaDialog.tsx).
- **Reality**: `frontend/src/components/locations/LocationAreaFields.tsx` is the one picker behind the item edit form, the Basics step of the edit-mode step dialog and the location quick edit on the Details tab. For admins and owners it ends the Location list with a `SelectSeparator` and a **New location** item, and the Area list with **New area**, each with a `Plus` icon muted like the icons of the Type select. Picking one opens the existing `LocationFormDialog` / `AreaFormDialog` over the form (stacked over the step dialog when that is open), selects what was created, and shows the Locations page's "Location created." / "Area created." toast. Users and viewers get the lists as before.
- **Why**: not present in mock. The issue asks for the entries in the pickers, for the existing create dialogs, and for the role gate. The toast and returning the focus to the select the dialog was opened from (a new optional `onCloseAutoFocus` prop on both dialogs) go beyond the issue text and are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2796 by the 2026-11-24 goal to implement the open enhancements; toast and focus return agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock once `inventario-design` adds a create affordance to its pickers. Item types (#2802) and sellers (#2804) take the same pattern when their pickers land.

#### 2026-11-25 — Delete confirmations say items and files go to the trash; Undo on the delete toast; restored event in the history

- **Issue/PR**: #2799 / PR #2835
- **Mock**: [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx), [`FileDetail.tsx`](../../design-mocks/src/components/FileDetail.tsx), [`FilePreviewDialog.tsx`](../../design-mocks/src/components/FilePreviewDialog.tsx), [`FileBrowserView.tsx`](../../design-mocks/src/views/FileBrowserView.tsx) and [`LocationPickerView.tsx`](../../design-mocks/src/views/LocationPickerView.tsx) word every delete confirmation as "will be permanently deleted. This cannot be undone."
- **Reality**: The item, bulk item, file, bulk file and "Delete everything" (location and area) confirmations say the entries move to the trash and can be restored; the success toasts say "moved to the trash". The item and bulk item delete toasts carry an **Undo** action that restores the items (`features/trash/useUndoItemDelete.ts`). The item history timeline labels the `deleted` event "Moved this item to the trash" and renders the new `restored` event with a `RotateCcw` icon, noting when the item came back without a location.
- **Why**: Deleting no longer removes data at once, so the mock's wording would be false. The Undo action goes beyond the issue text and is agent-suggested: it answers the wrong-click case without a trip to the Trash page.
- **Approved by**: user (explicit) — pre-approved for #2799 by the 2026-11-24 goal to implement the open enhancements; the Undo action agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Permanent for the copy while deletes go to the trash. Drop the Undo action if the owner prefers the Trash page alone.

#### 2026-11-24 — Label print page for items and areas (`/g/:slug/labels`)

- **Issue/PR**: #2807 / PR (pending)
- **Mock**: Not present in mock. `design-mocks/` has no label or QR surface; the issue notes that it needs a mock in `inventario-design` or a recorded deviation. Fallback: [`design-mocks/src/views/UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) (Select, Button, Input, Alert, Skeleton) and the toolbar pattern of the insurance report ([`design-mocks/src/views/InsuranceReportView.tsx`](../../design-mocks/src/views/InsuranceReportView.tsx)).
- **Reality**: `frontend/src/pages/labels/LabelPrintPage.tsx` mounts inside the Shell like the other print pages. Toolbar: Back, a layout `Select` (single 63.5 × 38.1 mm label, A4 3 × 7 Avery L7160, Letter 3 × 10 Avery 5160), a **Skip positions** number input on sheet layouts, a "N labels · N pages" summary and Print. Below it, a real-size preview of every sheet (`features/labels/LabelSheets.tsx`): white paper with black ink in both themes, a dashed outline on each label position on screen only, and per label a QR code (`qrcode.react`), the asset ID in bold mono and the item name, or the area name and its location for an area label. Physical sizes reach Tailwind as CSS custom properties (`w-(--label-w)`) because they come from the chosen format at run time, and the paper colors are the CSS keywords `white` / `black` in the page's scoped style block, following the `index.css` print block, since no theme token is meant to stay white in dark mode. The page is registered in [`design/18-print-and-export.md`](design/18-print-and-export.md).
- **Why**: not present in mock. The label must print at real size on die-cut sheets, which no existing surface does. **Skip positions** (reusing a partly used sheet) goes beyond the issue text and is agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2807 by the 2026-11-24 goal to implement the open enhancements; Skip positions agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Reconcile when `inventario-design` adds a label view; the formats and `LabelSheets` stay, the toolbar follows the mock.

#### 2026-11-24 — Asset ID badge and Print label button on the item page; asset ID in search results

- **Issue/PR**: #2807 / PR (pending)
- **Mock**: [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) has no asset ID and no label action; its pill row holds only status and warranty, and its action row has Edit, Insurance Report and Delete.
- **Reality**: `frontend/src/pages/commodities/CommodityDetailPage.tsx` shows the asset ID (`A-0042`) as the first pill, an outline `Badge` in mono, in page and sheet mode. Page mode adds an icon-only **Print label** button (`QrCode` icon) next to the existing Print button, linking to the label page. The search page's commodity card subtitle reads `A-0042 · <short name>`, and the items search placeholder (list page and area items panel) reads "Search by name, short name, or asset ID…".
- **Why**: not present in mock. The issue asks for the asset ID on the item page and for search by it, and the label action belongs next to the existing Print action.
- **Approved by**: user (explicit) — pre-approved for #2807 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` places the asset ID and the label action.

#### 2026-11-24 — Items bulk bar: Print labels

- **Issue/PR**: #2807 / PR (pending)
- **Mock**: [`design-mocks/src/components/ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) has no bulk label action.
- **Reality**: `frontend/src/pages/commodities/CommoditiesListPage.tsx` adds an outline **Print labels** button (`QrCode` icon) between Move and Delete in the bulk-action bar. It links to the label page with the selected item ids.
- **Why**: not present in mock, and beyond the issue text, which names one label and a sheet but no entry point for an arbitrary set of items. Agent-suggested: selecting items is how the list already acts on several at once.
- **Approved by**: agent-suggested, listed in the PR for the owner to confirm.
- **Reversion plan**: Drop the button if the owner prefers the item and area entry points only.

#### 2026-06-04 — Commodity detail SHEET drops the in-sheet tab strip; full detail behind a "View full details" CTA

- **Issue/PR**: #1965 / PR #2011
- **Mock**: [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) (line ~768) renders the slide-over item detail with a tab strip inside the panel — the mock had **4** tabs (Details / Warranty / Files + one more) sitting comfortably in the overlay.
- **Reality**: In **sheet** mode only (`variant="sheet"` in `frontend/src/pages/commodities/CommodityDetailPage.tsx`), the tab strip and the six non-Details tab bodies are no longer rendered. The sheet now shows a slim quick-peek: the existing header + status pills + action row (Edit / Insurance / Delete), the `DetailsTab` fields rendered directly (no tab strip, and the `CommodityHistoryTimeline` is dropped to keep the peek short), and a prominent outline "View full details" button (`data-testid="commodity-detail-view-full"`, `Maximize2` icon). That button navigates via `useNavigate()` to the **bare** detail href `/g/<slug>/commodities/<id>` with **no** `state.background`, so the router (`app/router.tsx`) mounts the full-page `CommodityDetailPage` with all 7 tabs. **Page** mode (`variant="page"`) is untouched — all 7 tabs stay exactly as before.
- **Why**: The app grew from the mock's 4 tabs to **7** (Details / Warranty / Files / Lend / Service / Supplies / Maintenance). Seven triggers overflow the narrow `sm:max-w-lg` Sheet — the right-hand tabs clip past the panel edge and become unclickable (the #1965 symptom). Rather than horizontally scroll or shrink the strip, the owner's preferred direction is to make the sheet a fast quick-peek and route users to the full tabbed page for everything beyond the Details fields, mirroring `FileDetailSheet`'s "open in new tab" affordance.
- **Approved by**: user (explicit) — issue #1965, owner-preferred direction stated in the task.
- **Reversion plan**: Reconcile if the upstream mock adopts a 7-tab overlay (e.g. a scrollable/segmented tab strip that fits the narrow panel). At that point restore `{<Tabs … variant="sheet" />}` + the per-tab body chain in sheet mode and drop the "View full details" button + its i18n key.

#### 2026-05-16 — Commodity-type marker is a Lucide icon, not an emoji

- **Issue/PR**: #1392 / PR (pending)
- **Mock**: [`design-mocks/src/data/mock.ts`](../../design-mocks/src/data/mock.ts) defines `CATEGORY_ICONS` as an emoji map (`appliance: "🏠"`, `electronics: "💻"`, `tool: "🔧"`, `furniture: "🪑"`, `vehicle: "🚗"`, `other: "📦"`) and [`design-mocks/src/components/ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) / [`ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) render those emoji as the per-item visual marker on cards / rows / detail header.
- **Reality**: `frontend/src/features/commodities/constants.ts` now exports `COMMODITY_TYPE_ICONS` as a `Record<CommodityTypeValue, LucideIcon>` using `Refrigerator` (white_goods), `Laptop` (electronics), `Wrench` (equipment), `Armchair` (furniture), `Shirt` (clothes), `Package` (other / fallback). `CommodityThumb`, the commodities list filter, the Add/Edit item dialog's type Select, the Areas panel list+grid, and the Commodity print header all render the Lucide icon component instead of the emoji glyph.
- **Why**: User-approved in the issue body itself — emoji render inconsistently across OS font fallbacks (Windows vs. macOS vs. Linux), don't inherit theme `currentColor` for dark mode / muted-foreground, and rasterize differently at thumbnail vs. detail-hero sizes. Lucide is already a dependency, so this is zero new bundle weight; it also unifies the commodity surface with the rest of the app, which is Lucide-only per [`devdocs/frontend/icons.md`](icons.md) and [`devdocs/frontend/imports-and-bans.md`](imports-and-bans.md). The backend enum (`white_goods/electronics/equipment/furniture/clothes/other`) stays as-is — this is a pure presentation change.
- **Approved by**: user (explicit) — issue #1392 spec calls out "Use **Phosphor or Lucide icons**, not emoji" with the same rationale, and selects Lucide for v1.
- **Reversion plan**: Permanent for the commodity-type marker. Group / location / area icons are still emoji-based via the `IconPicker` (`features/group/icons.ts`) — that's a per-instance user choice, not a type-derived enum, and stays out of scope.

#### 2026-05-10 — Add Item dialog: Tags surface as a tinted CTA card with empty-state suggestion chips

- **Issue/PR**: #1544 / PR #1621
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) L1281-L1306 renders the Extras-step Tags as a flat `<Input>` with a "+ Add" button on the right of the label and the picked tags as `<Badge>`s below. No empty-state CTA, no leading icon, no surrounding card.
- **Reality**: `frontend/src/components/items/CommodityFormDialog.tsx` wraps the Extras-step Tags input in a tinted `bg-muted/20 rounded-xl border` card with a small leading `<Tag>` icon-tile. When no tags are selected yet, a row of up to 5 ghost-styled "+ {slug}" suggestion chips renders below — pulled from `useTagAutocomplete("")` (top-by-usage). One tap drops the slug into the form value; the chip row hides as soon as `selected.length > 0`, after which the standard popover-on-focus autocomplete (TagsInput's existing path) takes over. Files-step per-file tags keep the flat / compact look (no card, no chips).
- **Why**: User-driven UX request — flat input read as just-another-field rather than a primary affordance for tagging. Suggestion chips give a one-tap-to-act CTA that's especially useful on mobile and during onboarding (no typing required to feel productive). Bounding the prominence to the empty state keeps the field calm once it's serving its normal function.
- **Approved by**: user (explicit) — "tags не являются CTA. А должны … 1+2".
- **Reversion plan**: Keep until upstream design adopts a similar pattern, or until first-class Tags entity (#1400) reframes how the empty state should look. The component (`TagsSuggestionChips`) is local to CommodityFormDialog.tsx; revert is one block-removal + drop the tinted-card wrapper to fall back to the flat input.
- **Update 2026-05-15 (#1628)**: chip candidates are now sourced from `useTagAutocomplete("", 8, { scope: "commodity" })` — the empty-state CTA used to surface file-only tags (e.g. `invoice`) because the autocomplete pool was merged. After #1628 the pool is scoped to commodity-only usage, so the chips reflect "tags I use on items" and never surface file-only labels. No behaviour change when no scoped data exists yet — the chip row stays hidden via the same `candidates.length === 0` guard.

#### 2026-05-10 — Add Item dialog: per-file & per-item tag input is focus-triggered autocomplete (not datalist)

- **Issue/PR**: #1544 / PR #1621
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) — Extras step's tags are a chip input with no live suggestions; the file step in the mock has no tag entry on the row at all.
- **Reality**: `frontend/src/components/files/TagsInput.tsx` ships an `autocomplete` prop. When set, the input uses a `<AutocompleteSink>` sub-component to call `useTagAutocomplete(draft)` (BE endpoint `/g/:slug/tags/autocomplete?q=`) and renders the results in a focus-triggered absolutely-positioned `<ul>` dropdown below the input. Empty draft surfaces the BE's usage-ranked top tags so the user sees options on first focus. Outside-click / Escape / Tab close the dropdown. Used in two places: per-file row inside the Files step (`compact` mode) and the per-item Tags field on the Extras step (default size). Helper copy is shared via `commodities:fields.tagsHelp`.
- **Why**: User-driven UX request — "А мы можем ещё давать дропдаун для выбора из существующих?". The BE-side autocomplete API was already in place from #1400's groundwork; surfacing it here meets the user's expectation and keeps free-form entry as the fallback. Picking via mouseDown + preventDefault (not onClick) keeps focus on the input so the user can chain multiple picks without re-clicking.
- **Approved by**: user (explicit) — direct request and refinements ("Когда на экране появляются новые элементы — это должно быть как-то плавно"; "После первого тага надо убрать CTA текст"; "Поле под Первый урл должно быть сразу показано").
- **Reversion plan**: Permanent. If the BE autocomplete API changes shape, only `useTagAutocomplete` needs updating; the dropdown UI is component-local.
- **Update 2026-05-15 (#1628)**: `TagsInput` now accepts a `scope?: "commodity" | "file"` prop that flows through to the autocomplete hook + the GET `/g/:slug/tags/autocomplete?scope=` query. The two consumers pass it explicitly: the per-item Extras-step input uses `scope="commodity"`, the per-file row in the Files step uses `scope="file"`. Strict scoping (BE drops tags with zero usage in the requested bucket) means the dropdown on the commodity input no longer surfaces a file-only `invoice` tag (and vice versa) — the previous merged-pool behaviour was the known limitation called out in #1628.

#### 2026-05-10 — Add Item dialog: Product URLs without per-row Label sub-input

- **Issue/PR**: #1544 / PR #1621
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) L1309-L1339 renders each URL row as **two** inputs side-by-side: a fixed-width "Label" (`w-28`) and a flex-1 `https://…` URL input, plus an `X` to remove. The mock's local state is `{ id, label, url }[]`.
- **Reality**: `UrlList` inside `CommodityFormDialog.tsx` renders one full-width URL input per row + the `X`. No Label sub-input. Empty list shows a single un-removable phantom row; clicking "+ Add" promotes the phantom and appends a second row, after which both have `X` until a remove brings the list back to one.
- **Why**: BE-blocked. `go/models/url.go` has `type URL net/url.URL` — only the URL string persists. To match the mock we'd need a BE schema change (`URLEntry { Label, URL }`), a JSONB migration, regenerated typegen, and an FE schema update. Out of scope for #1544; tracked as a follow-up. Phantom-row UX (always one input visible) was added so the user never has to click "+ Add" to find an empty input.
- **Approved by**: user (explicit) — labels acknowledged as BE-bound ("Единственное, что у урлов продуктов нет лейблов") and confirmed deferred. Phantom + reveal-vs-add UX explicitly walked through and signed off.
- **Reversion plan**: Resolve when a BE issue lands per-URL Label support — restore `Label` (`w-28`) as the second input on each row, change schema to `urls: z.array(z.object({ label, url }))`, regenerate types.

#### 2026-05-10 — Add Item dialog: Product URLs on Basics, reveal toggles for Extra serials / Part numbers on Extras

- **Issue/PR**: #1544 / PR #1621
- **Mock**: In [`AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) the Basics step holds Serial Number followed by chevron-down toggles for "This item has multiple serial numbers" and "Add part numbers" (L1103-L1139). Product URLs and Supply Links live on the Extras step (L1309-L1371).
- **Reality**: Our 5-step layout puts Serial Number on the Purchase step (price + serial), so the reveal toggles for Extra serials + Part numbers ride on the Extras step instead. Product URLs were moved onto the Basics step right after Short name — per direct user direction that "это важно" / users should see / fill URLs without paging deep into the wizard. Both reveal toggles use the mock's chevron-down + muted-foreground style verbatim.
- **Why**: User-driven priority shift. Product URLs on Basics surface the most-shared piece of identity (manufacturer / store / docs link) up-front. The serial / part-number reveals match the mock's affordance shape but live where the dependent fields naturally fall in our step ordering — same UX treatment, different parent step.
- **Approved by**: user (explicit) — "Вообще, product urls должно быть на первом шаге сразу после short name, потому что это важно."
- **Reversion plan**: If we ever realign step ordering with the mock (Serial on Basics), the reveal toggles relocate alongside it; URLs would stay on the first user-visible step regardless.

#### 2026-05-10 — Add Item dialog Files step: single dropzone + auto-category + per-file tags

- **Issue/PR**: #1544 / PR #1621
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) L1378-L1444 renders three categorized dropzone buckets (Photos / Receipts & Invoices / Documents) with bucket-specific accept-globs, hint copy, and accent tints. The user picks a category up-front and drops the file into the matching bucket; files inherit the bucket's `category` server-side.
- **Reality**: `frontend/src/components/items/CommodityFormDialog.tsx`'s `FilesStep` renders one universal dropzone above a flat list. Each picked file gets a row with the file name, size, a remove button, a category badge inferred from MIME (`categoryFromMime` → `images` / `documents` / `other`), and an inline `ChipInput` for free-form tags. At submit time, `uploadPendingFiles` POSTs each file, then PUTs the derived category + tags via `updateFile`.
- **Why**: User-requested deliberate deviation. Up-front bucket-picking forces the user to classify before they've seen what they're attaching — most uploads are obvious from extension, and a flat list lets them stage tags right there without re-opening the file detail later. The mock's three-bucket layout also collides with our actual `FileCategory` enum on the BE (`images` / `invoices` / `documents` / `other`), where most "uncategorisable" files (e.g. text notes, archives) had no home; the MIME-derived classifier is the same one already used by the file detail page so the two surfaces stay consistent. Per-file tags are surfaced inline because there is no other write-tags surface during commodity creation today.
- **Approved by**: user (explicit) — direct request: "Давай переделаем форму загрузки в диалоге (сознательное отступление от мока)."
- **Reversion plan**: Permanent unless the upstream mock unifies the bucket layout. If the BE later collapses `invoices` into `documents`, the only required change is removing the badge's "documents" branch — all other code paths stay valid.

#### 2026-05-09 — Add Item dialog: inert AI step + tracker note

- **Issue/PR**: #1544 / PR #1621 — full implementation tracked in [#1540](https://github.com/denisvmedia/inventario/issues/1540).
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) L274-L856. Step `-1` (AI) has three live phases — `offer` (two photo-type cards + dropzone with file picker), `scanning` (animated progress), `review` (extracted fields preview) — and a footer with `Fill manually` / `Scan photos` actions feeding into a real scanner.
- **Reality**: `frontend/src/components/items/CommodityFormDialog.tsx` ports the `offer`-phase markup verbatim (same two cards, same `bg-amber-500/10` Sparkles tile, same dropzone copy + hint), but renders it inert — no file input, no `cursor-pointer`, no scanner wiring. A single `text-xs text-muted-foreground` line under the dropzone hint tags it "AI photo-scan is on the roadmap — issue #1540". The AI-step footer is its own thing (not the standard `Back` / `Next` wizard footer): `Cancel` (ghost, mr-auto) + `Fill manually` (outline, jumps to Basics) + `Scan photos` (primary, Sparkles icon, disabled until #1540 lands the scanner). Hidden when not on the AI step. The `scanning` and `review` phases are not implemented.
- **Why**: The full AI vision service + scanning state machine + review phase land in #1540. Surfacing the offer-phase visual now (vs. waiting on the entire backend) gives users an honest preview of where the affordance is going while keeping the wizard usable today. The single inline tracker line is the minimum disclosure needed; styling it as a banner / Alert would have introduced its own raw-color palette and competed with the mock's clean offer-phase composition.
- **Approved by**: user (explicit) — direct request to add a placeholder step pointing to the tracker issue.
- **Reversion plan**: Resolve when the scanner backend + scanning/review phases land. The card + dropzone markup stays; the disclosure line gets dropped, the file picker + Sparkles click handler get wired to the real scan endpoint. Tracker reference updated 2026-05-16: see the entry below — #1540 closed-as-deferred, AI vision BE work tracked in [#1720](https://github.com/denisvmedia/inventario/issues/1720).
- **Resolved**: 2026-05-23, PR #1835 — back to 1:1; AI photo-scan now wired through the new backend service (issue #1720). `AiScanStep` ports the full four-phase state machine (`offer` / `scanning` / `review` / `error`) from the mock; the inert tracker line and `scanDisabledTitle` / `comingSoon` i18n keys are removed.

#### 2026-05-16 — Add Item dialog: AI photo-scan step formally deferred; #1540 closed, #1527 closed

- **Issue/PR**: #1540 / PR #1718 (typed `ServerErrorBanner` work; the AI photo-scan checklist item is the only outstanding piece left after this PR). Successor BE tracker: [#1720](https://github.com/denisvmedia/inventario/issues/1720).
- **Mock**: Same as the 2026-05-09 entry above — `design-mocks/src/components/AddItemDialog.tsx` step `-1` AI phase (offer → scanning → review).
- **Reality**: After PR #1718 ships the typed server-error banner and confirms the CurrencyCombobox swap, two of the three items on #1540's checklist are complete. The remaining item — the live AI photo-scan flow — has no shipping path until a BE vision/AI service exists. Rather than keep the umbrella audit issue (#1527) open indefinitely on a multi-week BE dependency, the audit is being closed-as-completed today: the AI work moves to a dedicated BE tracker (#1720) with the same offer-phase stub continuing to disclose the deferral in-product.
- **Why**: #1527's sub-issue list is now 14/14 resolved (12 shipped, 2 closed-with-deferral logged in this file — the Data & Storage backup/sync deferral on 2026-05-16 12:18Z and this AI photo-scan deferral). Keeping #1527 open until the vision BE lands would conflate "design audit done" with "every audited-but-BE-blocked feature shipped" — those are separate ownership cycles. The dedicated BE tracker (#1720) carries the multi-week scoping work; the in-product disclosure line in `CommodityFormDialog.tsx`'s `AiStep` already points users at the right place.
- **Approved by**: user (explicit) — selected "Deferral в design-deviations.md, закрыть оба (Recommended)" when offered the closure path for #1540 + #1527.
- **Reversion plan**: When #1720 lands the BE vision service, append the `- **Resolved**: YYYY-MM-DD, PR #NNNN — back to 1:1` line to the 2026-05-09 entry above (the FE wiring is the actual deviation; this entry is the closure note for the audit umbrella).

#### 2026-05-08 — Commodity detail "Originally purchased for {price}" line

- **Issue/PR**: #1553 / PR #1604
- **Mock**: [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) shows OriginalPrice / ConvertedOriginalPrice / CurrentPrice as three flat rows. No "originally purchased" subline anywhere.
- **Reality**: When `acquisition_price` AND `acquisition_currency` are both set on a commodity (i.e. the BE froze the pre-migration purchase amount per epic #202 §2 Case A), the OriginalPrice row gains a subdued `text-xs text-muted-foreground` second line: "Originally purchased for {formatCurrency(price, acquisition_currency)}". When either field is null, no extra line renders, so unmigrated groups look identical to the mock.
- **Why**: The currency-migration feature did not exist when the mock was authored. The data point is required by issue #1553 §"Commodity detail / edit": users must see the original purchase amount in the original currency after a migration. Inlining as a subline keeps the existing 2-col grid intact rather than introducing a fourth price row.
- **Approved by**: user (explicit) — issue spec carries the exact copy.
- **Reversion plan**: Permanent until/unless the upstream mock adopts a richer price block. Reconcile if the design team adds an "acquisition history" pattern.

#### 2026-05-09 — Terminal-status info card without date / note / sale_price metadata

- **Issue/PR**: #1530 (item 1) / PR #1610 — follow-up tracked in [#1611](https://github.com/denisvmedia/inventario/issues/1611).
- **Mock**: [`ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) lines 736–762 render a tinted info card carrying the terminal status name **plus** the `statusDate`, `statusNote`, and (for `sold`) `salePrice` captured during the transition, then a "Revert to In Use" affordance. The same flow's `StatusTransitionDialog` (lines 113–185) collects those fields in the first place.
- **Reality**: The card surfaces only the status name + a `TriangleAlert` icon + the "Revert to In Use" ghost button. No metadata rows. Forward transitions remain a simple `useConfirm` instead of the mock's metadata-capture dialog.
- **Why**: BE-driven. `models.Commodity` carries no `status_date` / `status_note` / `sale_price` columns; the Ptah migrations would need to land on the BE before a richer FE can persist the user's input. Building the dialog FE-only would silently drop the captured metadata, which is worse UX than the current confirm flow. Issue #1611 carries the full BE + FE plan and gets the deviation "Resolved: ..." line on merge.
- **Approved by**: agent-suggested-then-user-confirmed — scoped FE-only by the existing `CommodityDetailPage.tsx` BE-comment ("Adding the metadata is a follow-up that needs BE work first").
- **Reversion plan**: Resolve when [#1611](https://github.com/denisvmedia/inventario/issues/1611) lands the BE schema columns + FE `StatusTransitionDialog` — the metadata block then surfaces on this card.
- **Resolved**: 2026-05-17, PR #1727 — back to 1:1.

#### 2026-05-10 — Commodity grid card purchase-date chip

- **Issue/PR**: #1547 / PR #1631
- **Mock**: [`design-mocks/src/components/ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) grid-card top-right cluster (lines ~438–450) groups item-level chips — Draft / status / `WarrantyBadge`. `CardContent` (lines ~459–475) is strictly `area | currentValue` + tags. No purchase-date anywhere.
- **Reality**: When `commodity.purchase_date` is present, the top-right chip cluster gains an extra neutral outline badge `📅 9/12/24` (lucide `Calendar` at `size-2.5` + locale-short date) at the end of the cluster. The visible chip carries only the date — full copy `Purchased {{date}}` (i18n key `commodities:card.purchasedOn`) is exposed via `title` / `aria-label`. `CardContent` is left at strict mock fidelity (`short_name | price`). The chip is gated purely on `!!row.purchase_date` — so it's hidden whenever the field is unset (the typical case for drafts that never filled it in, and for pre-#1367 entries that predate the column), and it still renders on drafts that *did* record a purchase date, matching the rest of the cluster (Status / Lent / In Service / WarrantyBadge don't gate on `row.draft` either, and the card's `opacity-70 border-dashed` already de-emphasises drafts).
- **Why**: Not present in mock. Issue #1547 (spun off from the closed #189) asks for a compact surfacing of `purchase_date` on the card, and explicitly says "Skip the line entirely when `purchase_date` is empty (drafts / pre-#1367 entries)" — so the gate is the value, not the draft flag. Temporal metadata is the same conceptual layer as `WarrantyBadge`, so the mock-spirited home is the top-right chip cluster (not a new line in `CardContent`, which crowds the price row and truncates at `lg:grid-cols-3`). Neutral `border-border text-muted-foreground` styling keeps it visually subordinate to status chips that carry semantic color. Tooltip + `aria-label` preserve the "Purchased {date}" copy without the chip needing a text prefix. Locale-aware via the existing `formatDate` helper, no new "date format" settings plumbing.
- **Approved by**: user (explicit) — issue #1547 asks for a compact surfacing of `purchase_date` on the grid card ("below `area` or alongside `current_price`"), names the i18n key shape, and names the `formatDate` helper. The chip-in-top-right-cluster placement is an agent-chosen interpretation of "compact" that the user confirmed visually after two earlier iterations (standalone line, inline dot-separator) were rejected.
- **Reversion plan**: Permanent until the upstream mock adopts the same line; reconcile when it does.

#### 2026-06-05 — Items bulk-action bar adopts the Files fixed-bottom-overlay shape (shared `BulkActionBar`)

- **Issue/PR**: PR #2016
- **Mock**: [`design-mocks/src/components/ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) has no bulk-select affordance, and the design language doc ([`design/15-form-and-data-ux.md`](design/15-form-and-data-ux.md)) describes the multi-select bar as an _in-flow_ element that "shifts the page header down — doesn't overlay it".
- **Reality**: The Items list bulk bar (`data-testid="commodities-bulk-bar"`) moved from an in-flow `bg-primary/5` block (which reflowed the list on first selection) to the same `fixed bottom-6 left-1/2 -translate-x-1/2 z-40` `bg-popover` overlay the Files page already uses. Both pages now render the one shared `BulkActionBar` component (`frontend/src/components/ui/bulk-action-bar.tsx`): identical floating shell, slide-in animation, select-all checkbox + "N selected" cluster, and a destructive Delete. The move affordance stays page-specific (Items opens an area-picker dialog; Files uses an inline category `<select>`) because the destination sets differ. The Items bar dropped its separate "Cancel" button (the select-all checkbox now toggles the whole page off, matching Files).
- **Why**: User-requested unification — the two surfaces shipped visibly different bulk bars (inline tinted block vs. floating pill) and the floating overlay is the already-approved canonical shape (see the Files entry of 2026-05-16). Extracting one component removes the drift risk and supersedes the in-flow description in `15-form-and-data-ux.md` for the overlay treatment.
- **Approved by**: user (explicit) — asked to make the Items selection panel match the Files one.
- **Reversion plan**: Permanent unless the upstream mock adopts a richer mass-action pattern; reconcile both surfaces together via the shared component if it does.

#### 2026-11-24 — In-place item edit form: real fields, sticky actions, All fields

- **Issue/PR**: #2795 / PR #2825
- **Mock**: [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) `ItemEditForm` replaces the detail panel's content with a sticky "Editing" header (back arrow, item name) and five sections: Identity (Item Name, Brand, Model, Category, Serial Number), Location (Location, Area), Purchase (Purchase Date, Purchase Price, Current Value), Warranty (Expiry Date, Warranty Notes), Notes & Tags (Notes, a tag palette of toggle buttons with removable pills under it). Cancel and Save Changes sit after a Separator at the end of the form.
- **Reality**: `frontend/src/components/items/CommodityEditForm.tsx` keeps the layout, the section order, the element ids and the palette classes, and maps the mock's fields onto the commodity model: Brand and Model become Short name and Quantity (the model has neither brand nor model), Category is the item Type, Purchase Price gets the compact `CurrencyCombobox` beside it, and a foreign purchase currency adds the converted-price field the server requires. A bundle (quantity above 1) disables empty warranty fields, as the dialog does. The form is URL-driven (`/commodities/:id/edit`) in the page and in the sheet; on the full page it is a centered `max-w-2xl` column, and in the sheet its header keeps `pr-8` clear of the sheet's close button. The Separator and the Cancel / Save Changes row stick to the bottom of the view. Agent-suggested additions: an **All fields** ghost button in the header that opens the step-by-step dialog with the values typed so far (links, extra serial numbers, part numbers, status and draft are not on the mock's form); an alert with the same button when the server rejects a field the form does not show; a **Clear location** text button over the Location select; and a new-tag input with an Add button under the palette (`frontend/src/components/tags/TagPalette.tsx`), since the palette alone can only toggle tags the group already has.
- **Why**: The issue asks for the mock's form 1:1; the field mapping is a backend data reality. The issue also asks for Save and Cancel to stay visible on a long form, hence the sticky row. The agent-suggested parts keep every field of the record reachable from the form and let a user unassign an item or add a first tag without leaving it.
- **Approved by**: user (explicit) — pre-approved for #2795 by the 2026-11-24 goal to implement the open enhancements; All fields, the hidden-field alert, Clear location and the new-tag input are agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` adds these fields or controls; the field mapping is permanent while the model has no brand or model.
- **Resolved**: 2026-11-25, PR #2840 — in part: Brand and Model are on the form, next to Short name and Quantity (#2804).

#### 2026-11-24 — Item page: Previous / Next and Save and next over the originating list

- **Issue/PR**: #2795 / PR #2825
- **Mock**: Not present in mock. [`ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) shows one item at a time with no way to move to the next one from the panel or from `ItemEditForm`. Fallback: [`design-mocks/src/views/UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) outline icon buttons.
- **Reality**: An item opened from the Items list carries the list in `?from=` (`frontend/src/lib/list-context.ts`, `frontend/src/features/commodities/listContext.ts`). The shared `frontend/src/components/ListPager.tsx` (outline `icon-sm` chevrons around an "N of M" position, also used by the file edit page) appears next to Back to items on the full page, in a strip above the header in the sheet (`pr-8`, clear of the close button), and at the right end of the edit form's header. The edit form's footer gains **Save and next** as the primary button, with Save Changes turned outline. Back to items returns to the list on the page holding the item, and an item that has left the list's results shows a one-line note. The walk is `frontend/src/hooks/useListNavigation.ts` from #2814.
- **Why**: not present in mock. The issue asks for previous / next and "Save and next" following the originating list's filters and order.
- **Approved by**: user (explicit) — pre-approved for #2795 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` places list navigation on the item surfaces.

#### 2026-11-24 — Quick edits on the item Details tab

- **Issue/PR**: #2795 / PR #2825
- **Mock**: Not present in mock. The Details rows of [`ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) are read-only; the only way to change a field is the Edit button. Tags and notes rows are left out when empty. Fallback: [`design-mocks/src/views/UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) ghost `icon-xs` buttons and small Save / Cancel buttons.
- **Reality**: `frontend/src/pages/commodities/CommodityDetailPage.tsx` puts a ghost `icon-xs` pencil next to the Location (Area on the full page), Tags and Notes labels, in the page and in the sheet. A pencil opens an editor in place of the value: the Location / Area selects from the edit form, the tag palette, or a textarea, with Save (enabled once the value changes) and Cancel. Save writes only that field. The Tags and Notes rows are always shown, with a dash when empty, so their pencils are there to click. The "Place in location" banner opens the location editor instead of the dialog. The pencils are hidden while a currency migration locks the group.
- **Why**: not present in mock. The issue asks for quick edits of tags, location / area and notes on the item page.
- **Approved by**: user (explicit) — pre-approved for #2795 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` adds inline editing to the item details.

#### 2026-11-24 — Item edit dialog: every step open, Save on every step

- **Issue/PR**: #2795 / PR #2825
- **Mock**: The mock edits an item in place (`ItemEditForm`); its step-by-step dialog ([`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx)) is for adding an item, with Continue on every step and the save button on the last one only.
- **Reality**: `frontend/src/components/items/CommodityFormDialog.tsx` in edit mode (opened from the edit form's **All fields**) marks every step visited on open, so any stepper segment can be clicked straight away, turns Continue into an outline button and shows **Save changes** on every step. A failed save opens the first step with an invalid field. The stepper tooltips no longer catch the pointer, so a quick click on a thin segment is not lost while the tooltip slides in.
- **Why**: The issue asks for every step to be reachable in edit mode and for Save on every step.
- **Approved by**: user (explicit) — pre-approved for #2795 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Permanent while the dialog stays the full editor behind All fields.

#### 2026-11-25 — Search match line on item cards, list rows and search results

- **Issue/PR**: #2800 / PR #2826
- **Mock**: [`design-mocks/src/components/ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) grid card header holds the title and the area line only; the table name cell holds name and short name. The search page is not in the mock (its result rows follow the [`CommandPalette`](../../design-mocks/src/components/CommandPalette.tsx) title-and-subtitle row). None of them says why an item matched a search.
- **Reality**: With a search active, `frontend/src/components/items/SearchMatchHint.tsx` adds one muted `text-[11px]` truncated line under the area line of an items grid card, under the short name in the items table name cell, and under the short name in the area page's items grid and list (`AreaItemsPanel`). It reads `Serial number: SN-1234`, `Tag: Power tools` (the tag's label, not its slug) or a note excerpt. The search page's commodity subtitle shows the same text in place of `A-0042 · <short name>` when there is a match. Nothing is added when the name matched, since the title already shows it. The items search placeholder (items list and area items panel) reads "Search by name, serial or part number, tag, notes or asset ID…".
- **Why**: not present in mock. The issue asks that a result say which field matched, "so a hit on a serial number is not a mystery".
- **Approved by**: user (explicit) — pre-approved for #2800 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` shows match context on results.

#### 2026-11-25 — Items list: alert for a filter the server refuses

- **Issue/PR**: #2800 / PR #2826
- **Mock**: [`design-mocks/src/components/ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) has no error state for the list; the app shows a generic destructive `Alert` ("Could not load items") for any failed load.
- **Reality**: When `GET /commodities` answers 400 with `code: "query.invalid_parameter"` (a hand-edited or outdated link), `CommoditiesListPage` shows a destructive `Alert` titled "This filter is not supported" that names the parameter and carries an outline **Clear filters** button, instead of the generic load error. Fallback pattern: the destructive `Alert` in [`design-mocks/src/views/UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx).
- **Why**: not present in mock. The query contract of epic #2811, which #2800 implements, requires that unsupported filters fail clearly instead of being ignored; the page has to tell the user which part of the link it cannot apply and how to get back to a working list.
- **Approved by**: user (explicit) — pre-approved for #2800 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Permanent until the mock defines list error states.

#### 2026-11-25 — Items list: Tags filter menu with counts

- **Issue/PR**: #2792 / PR (pending)
- **Mock**: [`design-mocks/src/components/ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) toolbar has search, type and status filters and the view toggle; there is no tag filter.
- **Reality**: `frontend/src/components/tags/TagFilterMenu.tsx` adds a **Tags** toolbar button (same `Button size="sm"` outline/default shape and count `Badge` as the other filter dropdowns, with a `Tag` icon) that opens a `Popover` holding a `Command` list: a search box, an **All tags** / **Any tag** switch, a **No tags** row, then one row per item tag with a check/exclude mark, the tag's color dot, its label and its item count. A click requires a tag, a second click excludes it (crossed out, `Ban` mark), a third removes it; a footer says so and carries **Clear**. Counts load from `GET /commodities/tag-counts` when the menu opens. Fallback pattern: the `Popover` + `Command` combobox in [`design-mocks/src/components/CurrencyCombobox.tsx`](../../design-mocks/src/components/CurrencyCombobox.tsx).
- **Why**: not present in mock. #2792 asks for a Tags dropdown with a search box, color and count per tag, all/any, "No tags" and click-again-to-exclude, and says the dropdown needs a mock or a recorded deviation.
- **Approved by**: user (explicit) — pre-approved for #2792 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` draws a tag filter.

#### 2026-11-25 — Tags, area and type link to the filtered items list

- **Issue/PR**: #2792 / PR (pending)
- **Mock**: [`design-mocks/src/components/ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) grid cards and [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) draw item tags with `TagPill size="xs"` as plain spans; the area and the type on the item page are plain text.
- **Reality**: `frontend/src/components/tags/TagPill.tsx` follows the mock's pill (sizes, `#` glyph, `bg-*/15` and `border-*/30` tones, using the `tag-*` color tokens that `TagBadge` already uses for real tag colors) and renders a `Link` when given an `href`, with `hover:opacity-80` and a focus outline. A tag on an item card adds itself to the list's current query (other filters kept, back to page 1); the pill sits above the card-wide link (`relative z-10 pointer-events-auto`), like the selection checkbox. The item page's Details tab links each tag to `?inactive=1&tags=<slug>`, the area value to `?area=<id>&inactive=1` and the type under the item name to `?type=<type>&inactive=1`, the last two with `hover:underline`.
- **Why**: not present in mock. #2792 asks that a tag anywhere, and the type and area values on the item page, link to the items list filtered by them.
- **Approved by**: user (explicit) — pre-approved for #2792 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` shows interactive tags.

#### 2026-11-25 — Item page: Reminders card on the Details tab

- **Issue/PR**: #2805
- **Mock**: [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) has no reminders surface; its Details tab is the facts card only.
- **Reality**: The Details tab renders a **Reminders** card between the details card and the history timeline (`CommodityRemindersSection`, `data-testid="commodity-reminders"`). The card header carries the title, a one-line description and an outline **Add reminder** button; each row shows a `BellRing` icon, the title, a muted line with the repeat rule and lead times, the next date with "In N days" on the right, and ghost icon buttons for edit and delete. A one-off reminder whose date has passed keeps its row with an outline **Passed** badge. Create and edit use a dialog (`ReminderDialog`) with title, date, a comma-separated "Remind me (days before)" input and a Radix **Repeat** select that reveals an **Every (unit)** number input.
- **Why**: Not present in mock. Built from the [`UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) Card and the row anatomy of [`WarrantiesView.tsx`](../../design-mocks/src/views/WarrantiesView.tsx) (icon, two-line text block, date column on the right). The card lives on the Details tab instead of a new tab so the item page stays at seven tabs and the change is one self-contained component.
- **Approved by**: user (explicit) — pre-approved for #2805 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Reconcile when the upstream mock adds a reminders surface to the item page.

#### 2026-11-25 — Inbox page

- **Issue/PR**: #2794 / PR #2867
- **Mock**: none. `design-mocks/src/views/` has no inbox, review queue or list of drafts.
- **Reality**: `frontend/src/pages/inbox/InboxPage.tsx` at `/g/:slug/inbox`: a `PageHeader` ("Inbox", one line on what it holds), line `Tabs` **All (N)**, **Drafts (N)**, **Items to review (N)** whose counts come from the server and whose filter is the `reason` query parameter, and one `Card` list in the Upcoming page's row anatomy. A row has an icon (`FilePen` for a draft, `Package` for an item), the title, a secondary `Badge` per reason ("Draft", "Marked as draft"), muted meta text, and its action at the end. A draft row shows "Saved {relative time}" and the file count, with an outline small **Continue** that opens the Add item dialog over the inbox and a ghost `Trash2` icon button that discards after the confirm dialog. An item row's title opens the item sheet over the inbox; its outline small **Mark as reviewed** turns the item's draft switch off and shows a success toast with **Undo**; a refusal shows an error toast with **Open item**. Viewers see the rows without buttons. More than 50 rows page with the shared `Pagination`. The empty state is a muted `CircleCheck` with "Nothing needs attention". Under the list, a **Missing details** `Card` links **Items without a location** and **Items without tags** to the items list with those filters.
- **Why**: not present in mock. #2794 asks for one place for unfinished work where each row states its reason and offers the action that clears it, and for missing data to stay a separate, optional view. The tabs, list and card follow [`UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) and the Upcoming and Trash pages. The Missing details section, Undo on Mark as reviewed and the 50-row page are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2794 by the 2026-11-24 goal to implement the open enhancements; the Missing details section, Undo and the page size agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws an inbox.

#### 2026-11-25 — Missing filter on the items list toolbar

- **Issue/PR**: #2794 / PR (part 2 of #2794)
- **Mock**: [`design-mocks/src/views/ItemsView.tsx`](../../design-mocks/src/views/ItemsView.tsx) has no filter for missing details.
- **Reality**: `MissingFilterMenu` in `frontend/src/pages/commodities/CommoditiesListPage.tsx`, after the **No location** toggle: an outline small `DropdownMenu` button "Missing" with a `ListFilter` icon, a count `Badge` and a chevron, filled while a choice is on, built like the Warranty menu. Its `DropdownMenuCheckboxItem`s are **No photo**, **No purchase price** and **No purchase date**; they combine with AND and are kept in the page URL (`no_photo=1` and so on). Saved views show them as condition chips.
- **Why**: not present in mock. #2794 asks for missing photo, price and purchase date as optional quality views, separate from the inbox. One menu keeps the toolbar from growing by three toggles.
- **Approved by**: user (explicit) — pre-approved for #2794 by the 2026-11-24 goal to implement the open enhancements; grouping the three in one menu agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws these filters.

#### 2026-11-25 — Counts in the inbox's Missing details card

- **Issue/PR**: #2794 / PR (part 2 of #2794)
- **Mock**: none, as for the Inbox page above.
- **Reality**: The **Missing details** `Card` on the Inbox page lists five links (**Items without a location**, **without a photo**, **without a purchase price**, **without a purchase date**, **without tags**), each with a `Badge` that holds the number of items the link shows (secondary when above zero, outline at zero). The links and counts come from `GET /inbox/checks`; skeleton rows show while it loads and a retry row on failure.
- **Why**: #2794 asks for missing-data views that stay separate from the inbox count. The counts say which list is worth opening without adding to the inbox. The badges are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2794 by the 2026-11-24 goal to implement the open enhancements; the badges agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws an inbox.

#### 2026-11-25 — Review bar on an item opened from the inbox

- **Issue/PR**: #2794 / PR (part 2 of #2794)
- **Mock**: [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) has no review state and no strip under the header; the mock has no inbox.
- **Reality**: `frontend/src/components/items/InboxReviewBar.tsx` renders a bordered `bg-card` row on the item page and in the side panel, under the Previous / Next strip, when the item was opened from the inbox (`?from=/g/<slug>/inbox?reason=item_draft`), is marked as draft, and the member may edit: a `ListChecks` icon, "Item 2 of 4 to review" with the inbox's hint for items marked as draft, a ghost small **Skip** (only while a next item exists) and a primary small **Mark as reviewed**. Mark as reviewed clears the draft mark, shows the inbox's toast with Undo and opens the next item from the list as read after the save: the one that followed this one while the list still holds it, else the one now in this one's place, or the inbox when none is left. It stays on the item when a field, a dialog or a confirm was opened on it in the meantime. Both buttons are disabled while the list loads or the item saves, and Mark as reviewed also while a field of the Details tab is open (its tooltip says to save or cancel it). The back link reads "Back to inbox". Previous / Next and Save and next walk the inbox's Items to review list, reusing `useListNavigation`.
- **Why**: #2794 asks to walk the items to review one after another without going back to the inbox after each one. The bar keeps the review step next to the item's own editing surfaces (#2795). The bar's layout follows the Items page's inbox notice; Skip is agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2794 by the 2026-11-24 goal to implement the open enhancements; Skip agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws a review state for the item page.

#### 2026-11-25 — Review one by one on the inbox

- **Issue/PR**: #2794 / PR (part 2 of #2794)
- **Mock**: none, as for the Inbox page above.
- **Reality**: The Inbox page header carries a primary **Review one by one** button (`ListChecks` icon) while there are items to review and the member may edit. It loads the first page of the Items to review list and opens its first item over the inbox, with the list as the item's `?from=` context. Item rows on every tab carry the same context, on the Items to review page that holds the item; rows of the previous page, kept on screen while the next one loads, open the item without it.
- **Why**: #2794 asks for a way through the items to review without the list in between. The button is the entry point to the review bar above.
- **Approved by**: user (explicit) — pre-approved for #2794 by the 2026-11-24 goal to implement the open enhancements; the header button agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws an inbox.

#### 2026-11-25 — A continued draft opens on the step it still needs

- **Issue/PR**: #2794 / PR (part 2 of #2794)
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) always starts on the first step; it has no continued draft.
- **Reality**: A draft opened with **Continue** opens on the first step that still needs input instead of Basics, as the entry "Server drafts in the Add item dialog" above describes it: the first step with a field the form refuses, with that field marked as Next would mark it, else the step after the last one with values. The steps before it are marked visited on the stepper and stay one click away, and **Back** works as on any step.
- **Why**: #2794 asks that Continue does not repeat the wizard. The form keeps no record of the step a draft was saved on, so the values decide the step.
- **Approved by**: user (explicit) — pre-approved for #2794 by the 2026-11-24 goal to implement the open enhancements; the landing rule is asked for by #2794, marking the refused field agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws a continued draft.

#### 2026-11-25 — Inbox notice on the Items page instead of a Drafts filter

- **Issue/PR**: #2794 / PR #2867
- **Mock**: [`design-mocks/src/views/ItemsView.tsx`](../../design-mocks/src/views/ItemsView.tsx) has no draft filter and no notice above the toolbar. The issue text asks for a "Drafts" filter next to No location.
- **Reality**: `frontend/src/components/items/InboxNotice.tsx` renders a bordered row between the page header and the toolbar, only while the inbox holds drafts or items marked as draft: an `Inbox` icon, the summary ("2 drafts to finish · 1 item to review") and an outline small **Open inbox** button. The button opens the inbox on the Drafts or Items to review tab when only one kind is waiting, otherwise on All. The toolbar has no Drafts filter.
- **Why**: Since #2812 a draft of a new item is a server draft, not an item, so an item filter cannot list it, and a filter that showed only items marked as draft would disagree with the inbox's draft count. The inbox lists both kinds; the notice is the Items page's way there and replaces the Drafts card of #2812. Opening on the matching tab is agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2794 by the 2026-11-24 goal to implement the open enhancements; the tab choice agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Add a Drafts filter if the item query gains one that covers server drafts; otherwise permanent.

#### 2026-11-25 — Batches of files in the inbox

- **Issue/PR**: #2810 / #2869
- **Mock**: none. `design-mocks/src/views/` has no inbox and no batch intake.
- **Reality**: `frontend/src/pages/inbox/InboxPage.tsx` lists every batch of files that is not finished, after the drafts and the items to review, in the row anatomy of the other inbox rows: a `ScanText` icon, "Batch of N files" with the batch's state `Badge` (Scanning / To review / Done, shared with the Items page card), an "Added from files" reason `Badge`, and "Added {relative time} · summary" ("1 of 3 scanned", "2 products to review", "1 file unreadable") as the meta text. The row ends with an outline small **Review** (a batch to review, for members who can edit) or **Open** button that opens the batch's review page, and for a batch that is not scanning a ghost `Trash2` button that removes it after the confirm dialog. A fourth tab **From files (N)** filters them. While a batch on the page is being scanned, the page is read again every 3 seconds. The Items page's inbox line leaves batches out of its summary, since the Items page lists them in its own card; the dashboard card and the sidebar count include them.
- **Why**: #2794 asks the inbox to hold pending and failed intake next to the drafts, and #2810 says the results of a batch wait in the inbox. A batch whose file could not be read stays until a member retries or removes it, so a failure is not lost. Placing the batches after the items to review keeps the page of a review entry in the All list computable from the number of drafts. The polling, the remove button in the row and leaving batches out of the Items page line are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2810 and #2794 by the 2026-11-24 goal to implement the open enhancements; the order, polling, remove button and Items page line agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws an inbox.

#### 2026-11-26 — "From Paperless-ngx" on delivered drafts in the inbox

- **Issue/PR**: #2809 / PR pending
- **Mock**: none. `design-mocks/src/views/` has no inbox and no documents sent by another system.
- **Reality**: `frontend/src/components/items/DocumentSource.tsx` adds "From {system}" with a `FileInput` icon at the start of a draft row's meta text in `frontend/src/pages/inbox/InboxPage.tsx`, before "Saved {relative time}", when another system sent the document the draft was made from. The text links to the document in that system when its address is http or https, opening in a new tab with `rel="noreferrer noopener"` and an "opens in a new tab" note for screen readers; otherwise it is plain text. The name is the system's display name, or its id when it sent none.
- **Why**: not present in mock. #2809 asks that a delivered draft carries a "from {source}" marker and that the source reference can be found. The marker reuses the muted meta line of the inbox row (the row anatomy logged under "Batches of files in the inbox"). The icon and the link are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2809 by the 2026-11-24 goal to implement the open enhancements; the icon and the link agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws delivered documents; otherwise permanent.

#### 2026-11-26 — Source row on the item detail page

- **Issue/PR**: #2809 / PR pending
- **Mock**: [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) Details rows (L785–L820: Location, Quantity, Purchase Date, Purchase Price, Current Value, Serial Number) have no row for where the item came from.
- **Reality**: `frontend/src/pages/commodities/CommodityDetailPage.tsx` adds a **Source** row with a `FileInput` icon after the seller row, only for an item made from a document another system sent. The value is the system's name, linked to the document there in the primary color when its address is http or https and opening in a new tab. The row is read from `GET /intake/documents?commodity_id=…`; an item made in the app makes the same request and shows no row.
- **Why**: not present in mock. #2809 asks that the source reference stays discoverable from the item after the draft is finished. The row uses the existing `DetailRow` anatomy. Its place after the seller and the link are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2809 by the 2026-11-24 goal to implement the open enhancements; the row's place and the link agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws an item's source; otherwise permanent.

#### 2026-11-27 — Location filter on the items toolbar

- **Issue/PR**: #2897 / PR pending
- **Mock**: [`design-mocks/src/components/ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) filters the items by a text search only; it has no area or location filter.
- **Reality**: `frontend/src/pages/commodities/CommoditiesListPage.tsx` adds a **Location** `DropdownMenu` before the **Area** menu, with the same outline trigger, **All locations** first and one entry per location (`commodities-filter-location`). The page URL keeps it as `location=<id>` and the list sends `location_id`. While a location is chosen the **Area** menu lists only that location's areas, plus the chosen area if it is in another location, so it can still be cleared. Choosing a location clears an area of another location and turns off **No location**; turning on **No location** clears the location, because the server refuses the two together. A saved view keeps the location: the **Saved views** page names it on its condition badge, and a deleted location reads **Deleted location** in the `status-expiring` stale style and adds a line to the view's stale notice.
- **Why**: not present in mock. #2897 asks for "Show items" on locations in search, which needs a location filter on the items list. The menu follows the toolbar's Area menu.
- **Approved by**: user (explicit) — pre-approved for #2897 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: Follow the mock if `inventario-design` draws a location filter; otherwise permanent.

#### 2026-12-17 — Quick view and the full-page item editor

- **Issue/PR**: #3256, #3257, #3258, #3259, #3260
- **Mock**: [ItemDetail](../../design-mocks/src/components/ItemDetail.tsx) scrolls the entire sheet and replaces its contents with the editing form.
- **Reality**: The sheet keeps the title, status and Close above one scrollable area. **View full details** and **Edit** sit in that header for an item without a photo, and under the cover for one with a photo, in a row that sticks under the header as the area scrolls (see "Quick view leads with the cover and the other photos"). The header shrinks on short screens. An unplaced item's prompt wraps and has its own dismiss button. Opening full details or the editor replaces the preview in history. Item pages and the editor retain the originating URL without the generic pager or **Save and next** introduced by #2795. Only Inbox review advances through items.
- **Why**: Users can reach either destination immediately, edit on a full page, and return to the collection without reopening a preview. The editor asks before losing changes on Back.
- **Approved by**: user (explicit) for #3247
- **Reversion plan**: Reconcile the layout when the mock separates preview and editing. Keep the history behavior and the dedicated Inbox review controls.

### Dashboard / Overview

#### 2026-12-17 — Estimated value says which items it covers

- **Issue/PR**: #3303
- **Mock**: [DashboardView](../../design-mocks/src/views/DashboardView.tsx) shows **Estimated Value** with a fixed caption, and [UserProfileView](../../design-mocks/src/views/UserProfileView.tsx) shows **Est. value** with no caption. Neither says that the item count includes items marked as draft and items no longer in use while the value leaves them out.
- **Reality**: The value card's caption says how many items the total adds up ("Current value or purchase price of 3 items"), how many in-use items it leaves out for an unknown value, or why there is no number. With no known value the card shows **—** instead of a zero; a known zero still shows as **$0**. Under the stat cards a note in the Needs attention card's style (icon tile, text, buttons) counts the items to review and the items not in use, with **Review items** (inbox, items to review) and **Show items not in use** (All Items, inactive statuses). The profile's **Est. value** tile and an area's **Est. value** stat get the same caption and the same note (the area's **Show items not in use** lists that area's items; **Review items** opens the group's whole inbox). The overview tagline names items to review instead of drafts, the term the inbox and the Needs attention card use.
- **Why**: A group with one priced draft showed one item and a value of $0 with no reason, which read as a genuine zero. The note explains the gap between the two numbers and opens the records it is made of.
- **Approved by**: user (explicit), 2026-12-17, for the P2 acceptance criteria using the existing visual language.
- **Reversion plan**: Reconcile when the design mock adds a caption or an exclusion note to the value card.

#### 2026-12-17 — Covered today instead of Active warranties

- **Issue/PR**: #3288
- **Mock**: [DashboardView](../../design-mocks/src/views/DashboardView.tsx) shows **Active Warranties** with "N expiring soon" under it, but counts only warranties more than 60 days from their end. [WarrantiesView](../../design-mocks/src/views/WarrantiesView.tsx) has four summary cards and the tabs Expiring, Active, Expired and No Warranty, and [UserProfileView](../../design-mocks/src/views/UserProfileView.tsx) shows Active warranties and Expiring soon. A warranty with 27 days left therefore counted as zero active.
- **Reality**: The analytics page, the profile and an area's stats show **Covered today**: warranties that end today or later, those ending within 60 days included, with that part named under it. The analytics card opens a new **Covered** tab on the Warranties page, which lists every covered item in end date order with each row in its own tone; old `?tab=active` links open it. The Warranties page has three disjoint summary cards (**Covered today** with "N end within 60 days", **Expired**, **No end date**) instead of four, and the tabs read Covered, Ending soon, Expired and No end date. **Warranty health** keeps its four rows but labels them as non-overlapping date ranges (More than 60 days left, Ends within 60 days, Expired, No end date), with wider labels; the All Items warranty filter and the saved view chips use the same range names. Every warranty figure, the sidebar count included, counts only the items All Items lists by default (in use, not marked as draft), and the chart description says so.
- **Why**: A warranty that ends soon still covers the item, and a summary that called it inactive sent people to an empty tab. The chart and the filter keep the disjoint statuses so no item counts twice, and their labels say what each range contains.
- **Approved by**: user (explicit), 2026-12-17, for the P2 acceptance criteria using the existing visual language.
- **Reversion plan**: Reconcile when the design mock counts expiring warranties as active.

#### 2026-12-17 — All Items at group home, overview in reports

- **Issue/PR**: #3248, #3249
- **Mock**: [DashboardView](../../design-mocks/src/views/DashboardView.tsx) opens the group on statistics.
- **Reality**: The group index opens the canonical [items list](../../design-mocks/src/views/ItemsView.tsx). Its short summary links to active items without a location and those with expiring warranties. Reports & Analytics opens on tiles for the analytics page and the insurance report; the analytics page holds group totals, a breakdown by type, recent items, warranty cards and saved views.
- **Why**: People can search and add items immediately. Reports use the entire group and link back to equivalent filters.
- **Approved by**: user (explicit) for #3247, retaining the existing visual language.
- **Reversion plan**: Reconcile this surface when the upstream mock includes the same workflow.

#### 2026-11-26 — Warranty cards leave the dashboard while warranties are hidden

- **Issue/PR**: #1607
- **Mock**: [`design-mocks/src/views/DashboardView.tsx`](../../design-mocks/src/views/DashboardView.tsx) has four stat cards in `lg:grid-cols-4` (L112), two of them about warranties, then Expiring Warranties beside Recently Added (L133) and Warranty Health (L216).
- **Reality**: While the group hides warranties, the two warranty stat cards go and the remaining two sit in `lg:grid-cols-2`; Expiring Warranties and Warranty Health go and Recently Added takes the full width. The ready-made saved view suggestions leave out "Expiring warranties" while warranties are hidden and "Lent out" while loans are hidden.
- **Why**: The owner decision removes a hidden section from the dashboard. Filtering the saved view suggestions is agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #1607 by the 2026-11-26 owner decision on hideable sections; the saved view suggestions agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Permanent while sections can be hidden.

#### 2026-11-25 — Needs attention card on the dashboard

- **Issue/PR**: #2794 / PR #2867
- **Mock**: [`design-mocks/src/views/DashboardView.tsx`](../../design-mocks/src/views/DashboardView.tsx) goes from the stat cards to Expiring Warranties and Recently Added; it has no inbox card.
- **Reality**: `frontend/src/components/dashboard/NeedsAttentionCard.tsx` renders between the stat cards and the saved views, only while the inbox is not empty: a full-width bordered link row with an `Inbox` icon tile, "Needs attention: N" from the server's inbox count, the summary ("2 drafts to finish · 1 item to review") and "Open inbox" with a chevron. The four stat cards stay as the mock draws them.
- **Why**: not present in mock. #2794 asks for a "Needs attention: N" card. It is a row rather than a fifth stat card so the mock's four-card grid stays intact. Hiding it while the inbox is empty and the summary line are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2794 by the 2026-11-24 goal to implement the open enhancements; the placement, hiding at zero and the summary agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws the card.

#### 2026-11-25 — Error row on the dashboard's Needs attention card

- **Issue/PR**: #2794 / PR (part 2 of #2794)
- **Mock**: [`design-mocks/src/views/DashboardView.tsx`](../../design-mocks/src/views/DashboardView.tsx) has no inbox card, so no error state for one.
- **Reality**: When the inbox count fails to load, the place of the Needs attention card (entry above) holds the same bordered row, not a link and with `role="alert"`: an `AlertCircle` tile in destructive tones, "The inbox count could not be loaded.", an outline small **Retry** and a ghost small **Open inbox** link.
- **Why**: A hidden card looked the same as an empty inbox. The row is the card's own anatomy with the error copy; Retry and the link are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2794 by the 2026-11-24 goal to implement the open enhancements; Retry and the link agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws the card.

#### 2026-11-25 — Saved view cards and suggested views on the dashboard

- **Issue/PR**: #2793 / #2839
- **Mock**: [`design-mocks/src/views/DashboardView.tsx`](../../design-mocks/src/views/DashboardView.tsx) goes from the stat cards straight to Expiring Warranties and Recently Added; it has no user-defined cards.
- **Reality**: `frontend/src/components/dashboard/SavedViewsSection.tsx` renders between the stat cards and the two-up grid. Each view the member put on their own dashboard gets a `Card` in a `lg:grid-cols-2` grid, built like Recently Added: icon and name as the title, the item count as the description (the rows' own total once they load, the counts endpoint's until then), an **Open** ghost button as `CardAction`, and the first five items as rows that open the item sheet. While the member keeps no view of their own other than these, a **Start with a saved view** card lists ready-made views (Expiring warranties, Lent out, Without a location, Untagged), each with an **Add** button that saves it to the sidebar and the dashboard, and an `X` that dismisses the card for the group (localStorage).
- **Why**: not present in mock. #2793 asks for a dashboard widget whose count matches the sidebar and the opened list, and for a small useful initial set without dashboard building.
- **Approved by**: user (explicit) — pre-approved for #2793 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` draws dashboard widgets.

#### 2026-05-10 — Stat-card grid: 6 inventory metrics in a single `lg:grid-cols-3` block

- **Issue/PR**: #1544 / PR #1621
- **Mock**: [`design-mocks/src/views/DashboardView.tsx`](../../design-mocks/src/views/DashboardView.tsx) L53-L82 + L112 ships **4** stat cards (Total Items, Active Warranties, Expired Warranties, Est. Total Value) in a `grid-cols-2 gap-4 lg:grid-cols-4` block. The Active/Expired counters depend on `warrantyStatus(item)` rolled up across `MOCK_ITEMS`.
- **Reality**: `frontend/src/pages/Dashboard.tsx` ships **6** stat cards (Total Value, Avg Value, Total Items, Locations, Areas, Files) in a single `grid-cols-2 gap-4 lg:grid-cols-3` block. Mobile renders as a clean 3×2; desktop stays 3×2 (vs the mock's 1×4). Card composition uses the existing `<StatCard>` component, not the mock's inline `<Card>` + `<CardHeader>` shape.
- **Why**: Dual constraint. (1) The warranty status counts the mock's "Active Warranties" / "Expired Warranties" cards depend on require warranty rollups gated on #1367 / #1529 — neither has landed yet, so the cards literally have no data to show. (2) We already had the six Inventory metrics surfacing live data; the prior shipped layout was two grids of three (`lg:grid-cols-3`) which produced two awkward half-empty rows on mobile. Merging into a single 6-card grid is the smallest move that improves mobile without reaching for unimplemented BE rollups.
- **Approved by**: user (explicit) — "Доделай ещё свою главную задачу - дашборд."
- **Reversion plan**: When #1367 / #1529 land the warranty rollups, swap to the mock's 4-card layout (Active / Expiring / Expired / Total Value) by replacing the six `<StatCard>` calls with the four warranty-rooted ones and switching `lg:grid-cols-3` → `lg:grid-cols-4`. The Locations / Areas / Files counts then either move to a secondary surface (sidebar metric strip, or a "More stats" expander) or get folded into the relevant feature pages.

#### 2026-11-25 — Est. Total Value card says how many items it leaves out

- **Issue/PR**: #2813 / #2836
- **Mock**: [`design-mocks/src/views/DashboardView.tsx`](../../design-mocks/src/views/DashboardView.tsx) shows the Est. Total Value card with the fixed caption "current resale value"; every mock item has a value.
- **Reality**: `frontend/src/pages/Dashboard.tsx` keeps the card. While every in-use item has a value, the caption reads "Sum of current values or purchase prices" (`dashboard:stats.totalValueSub`), because an item without a current value counts at its purchase price. When some have neither, the caption reads "Excludes N items without a value" (`dashboard:stats.totalValueExcludes`), from the `unvalued_count` the values endpoint returns.
- **Why**: A purchase price or value can be unknown, and the total leaves such items out rather than counting them as zero. The issue asks every total to disclose how many items it excludes.
- **Approved by**: user (explicit) — pre-approved for #2813 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` shows valuation coverage on the card.

### Locations & Areas

#### 2026-11-26 — Area and location pages leave out warranty counts while the group hides warranties

- **Issue/PR**: #1607
- **Mock**: [`design-mocks/src/components/ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) has three stat cells, Items, Active warranties and Value, in a `grid-cols-3` strip (L204–L207). The area tiles of [`design-mocks/src/views/LocationPickerView.tsx`](../../design-mocks/src/views/LocationPickerView.tsx) show an "expiring" badge when an area holds items whose warranty expires soon (L617–L633).
- **Reality**: While the group hides warranties, the area page's stat strip has two cells, Items and Value, in a `grid-cols-2` strip, and the location page's area tiles show no expiring-warranty badge.
- **Why**: The owner decision removes a hidden section from the group's pages; a warranty count is a warranty surface.
- **Approved by**: user (explicit) — pre-approved for #1607 by the 2026-11-26 owner decision on hideable sections.
- **Reversion plan**: Permanent while sections can be hidden.

#### 2026-11-24 — Area header: Print labels menu

- **Issue/PR**: #2807 / PR (pending)
- **Mock**: The area view in [`design-mocks/src/views/LocationPickerView.tsx`](../../design-mocks/src/views/LocationPickerView.tsx) has no label action in its header.
- **Reality**: `frontend/src/pages/areas/AreaDetailPage.tsx` adds an outline **Print labels** `DropdownMenu` trigger (`QrCode` icon, chevron) before Edit and Delete, with two items: "Label for this area" and "Labels for this area and its items". The header's button row now wraps on narrow screens.
- **Why**: not present in mock. The issue asks for an area QR code that opens the area with its contents; the area page is where a box gets its label.
- **Approved by**: user (explicit) — pre-approved for #2807 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` places the action.

#### 2026-05-11 — Location & area cards use neutral icon tiles (no per-row emoji) — _resolved 2026-05-12_

- **Issue/PR**: #1531 (items 2 + 3, follow-up resolved by item 4) / PR _pending_
- **Resolution**: Resolved by item 4 of #1531. `models.Location` now carries `icon` (TEXT) + `description` (TEXT) and `models.Area` carries `icon` (TEXT) — see migration `1779500000_add_location_area_icon_description`. `LocationCard` / `AreaTile` swap their `MapPin` / `Package` glyph for the user-picked emoji whenever the field is non-empty, and `LocationCard` prefers `location.description` over `location.address` in the muted-subtitle slot per the Level 1 mock. The address field stays on `LocationDetailPage` (smaller, secondary line) since it's still a real BE concept distinct from the mock's `description`. Form dialogs gained an `IconPicker` field plus a description textarea on the location side.

#### 2026-05-11 — Locations list dropped the inline-areas accordion

- **Issue/PR**: #1531 (item 2) / PR _pending_
- **Mock**: [`design-mocks/src/views/LocationPickerView.tsx`](../../design-mocks/src/views/LocationPickerView.tsx) Level 1 (lines 546–600) shows each location as a single click-through card with stat chips — no areas listed inline. Areas appear only on Level 2 (the location detail).
- **Reality**: `frontend/src/pages/locations/LocationsListPage.tsx` previously rendered each `LocationCard` with a flat `<ul>` of area `<Link>`s inside `CardContent` and an inline "+ Add area" button. That block is removed; the card is now strictly the Level 1 tile (avatar + name + address + Areas / Items stat chips + dropdown menu + chevron). Add area moved into the card's dropdown menu (`data-testid="location-card-add-area"`) so the e2e flow stays single-click without surfacing the action visually outside hover.
- **Why**: Mock-fidelity. The inline accordion was a real-frontend invention from the Vue era. Dropping it makes the list scannable and matches the drill-in flow the mock prescribes (list → location detail → area detail). Add-area lives in the dropdown rather than the location detail page only because the e2e helper (`e2e/tests/includes/areas.ts`) had a single fast entry point that callers across the suite already use; rerouting every test was higher friction than keeping the action one menu-click away.
- **Approved by**: agent-suggested — fits the umbrella issue's "deeper drill-in pages" goal; user reviews this PR.
- **Reversion plan**: Permanent. If the upstream mock ever surfaces areas-inside-list again, restore the `<ul>` block beneath the card body and drop the "Add area" menu item.

#### 2026-05-11 — Multi-segment breadcrumb is inline, not a sticky top strip

- **Issue/PR**: #1531 (item 5) / PR _pending_
- **Mock**: [`design-mocks/src/views/LocationPickerView.tsx`](../../design-mocks/src/views/LocationPickerView.tsx) lines 459–498 render the breadcrumb as a `sticky top-0 px-6 py-4 border-b border-border bg-background z-10` strip — edge-to-edge background, sticks under the (mock's) top of the viewport while the list scrolls.
- **Reality**: `frontend/src/components/locations/LocationsBreadcrumb.tsx` ships the same content (optional ArrowLeft button + chevron-separated segments, current segment bold) inline at the top of the page content area, no sticky behaviour, no edge bleed.
- **Why**: The real app shell already owns the sticky top edge — `<TopBar>` lives there. Stacking a second sticky strip directly beneath it (a) competes with the TopBar for the viewport's top edge, (b) doubles the visual chrome on short pages, and (c) requires bleeding past the page's `p-6` padding with negative margins, which couples the breadcrumb component to the page wrapper's spacing token. Inline placement keeps the breadcrumb readable on first paint without colliding with existing chrome.
- **Approved by**: agent-suggested — the sticky strip is a self-contained mock pattern; the real shell makes it redundant.
- **Reversion plan**: Permanent unless the app ever loses its persistent TopBar. Reconciliation would mean adding a `sticky` variant to `LocationsBreadcrumb` and using it from `LocationDetailPage` / `AreaDetailPage` once the shell decision changes.

#### 2026-05-17 — LocationCard "more actions" trigger keeps the 3-dot `MoreHorizontal` glyph instead of the mock's `MoveHorizontal` alias

- **Issue/PR**: #1654 / PR (pending)
- **Mock**: [`design-mocks/src/views/LocationPickerView.tsx`](../../design-mocks/src/views/LocationPickerView.tsx) imports `MoveHorizontal as MoreHorizontal` (line 3) and renders the renamed component as the per-row "more actions" trigger (lines 577, 645). `MoveHorizontal` is the left-right arrow glyph (`↔`), not the 3-dot glyph the local name implies.
- **Reality**: `frontend/src/pages/locations/LocationsListPage.tsx` imports the real `MoreHorizontal` (3-dot `• • •`) from `lucide-react` and uses it on the per-row dropdown trigger.
- **Why**: The mock's alias is a typo — the canonical "more actions" affordance across the wider codebase, including [`design-mocks/CLAUDE.md`](../../design-mocks/CLAUDE.md)'s Dropdown Menu example, is `MoreHorizontal` (3 dots). Following the typo would diverge from every other "more actions" trigger in the app (`MembersPage.tsx`, `LocationDetailPage.tsx`'s `AreaTile`, the mock's own Dropdown Menu reference snippet) and substitute an arrow glyph that does not communicate "menu trigger". Per the issue body the user explicitly framed this as a typo to be ignored.
- **Approved by**: user (explicit) — issue body: "likely the three-dots `MoreHorizontal` is correct for a 'more actions' trigger and the mock alias is a typo".
- **Reversion plan**: Permanent unless the upstream `inventario-design` repo deliberately rewrites the affordance to use `MoveHorizontal`. If that happens, drop this entry and switch the import to `MoveHorizontal as MoreHorizontal` here and on every other "more actions" call-site.

#### 2026-05-10 — Per-area items panel ships v1 with two stats + simple list (no toolbar / files) — _resolved 2026-05-12_

- **Issue/PR**: #1531 (item 1) / PR _pending_
- **Resolution**: Resolved by the item-1 follow-up PR. `AreaDetailPage` now mounts a new `AreaItemsPanel` (`frontend/src/pages/areas/AreaItemsPanel.tsx`) that ports the mock's full Level-3 toolbar: search input, type / status / warranty filter dropdowns, sort, view-mode toggle (grid + list), hide-inactive switch, and pagination — all URL-state-backed so refresh + back / forward survive. The third "Active warranties" stat cell shipped alongside, sampled from the same page-level fetch that drives the list (so a single network round-trip powers both); partial counts past the page cap surface as `{N}+` with the same truncation cue the locations list uses. The Area Files panel landed under the items section once the BE's `linked_entity_type` enum was widened to include `"area"` (validators in `go/models/models.go:357` + `go/jsonapi/files.go` three sites); `EntityFilesPanel` + `UploadFilesDialog` now accept the `"area"` type union and a `files:entityPanel.dropOverlay_area` i18n key was added. Bulk select stays deliberately deferred — the area surface intentionally doesn't surface bulk actions (those belong to the global `/commodities` page); not tracked as a separate follow-up. The page wrapper stays at `max-w-4xl` (one bucket short of the mock's `max-w-5xl`) — a smaller drift than the embedded list would justify at `max-w-3xl`.

#### 2026-06-21 — Non-empty area/location delete uses a dedicated cascade/unlink choice dialog (#2137)

- **Issue/PR**: #2137 / PR _pending_
- **Mock**: No upstream mock exists. `design-mocks/src/views/LocationPickerView.tsx` shows only a single destructive "Delete" item in the per-row dropdown; there is no design for a delete that must offer the user a choice about the items inside.
- **Reality**: When the user deletes a **non-empty** area or location, instead of the binary `useConfirm()` we show a new `DeleteWithItemsDialog` (`frontend/src/components/locations/DeleteWithItemsDialog.tsx`) built from the shadcn `Dialog` + `RadioGroup` primitives. It offers two strategies: **Keep items, just remove the {area\|location}** (`unlink` — items survive but become un-located; for a location its areas are also removed) and **Delete everything** (`cascade` — items + their files are permanently removed). The choice maps to the BE's `?strategy=cascade\|unlink` query param. An **empty** container keeps the original binary `useConfirm()` dialog + copy unchanged. The dialog defaults to the safe `unlink` option on every open; the confirm button is `destructive`-styled only when `cascade` is selected.
- **Why**: Backend lifecycle feature (#2137) — the delete endpoints now require an explicit strategy for non-empty containers (absent ⇒ 422). `useConfirm()` is binary and cannot host a three-way choice, so a bespoke dialog was the only way to surface the cascade/unlink decision. No mock omission to reconcile because the underlying behaviour (strategy choice) didn't exist when the mock was authored.
- **Approved by**: agent-suggested (per the issue's explicit instruction to "build a NEW dialog component … and log any design deviation").
- **Reversion plan**: Permanent unless `inventario-design` adds a canonical pattern for choice-based destructive deletes, at which point reconcile `DeleteWithItemsDialog` to match.

#### 2026-11-25 — Area items panel: Est. value says how many items it leaves out

- **Issue/PR**: #2813 / #2836
- **Mock**: [`design-mocks/src/components/ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) shows the Est. value stat as a value and a label only.
- **Reality**: `frontend/src/pages/areas/AreaItemsPanel.tsx` adds a second muted line under the label, "Excludes N items without a value", when the area total leaves items out (`locations:areaDetail.items.statsValueExcludes`). Item rows show "—" for an unknown current value and a formatted zero for a known zero, as the mock does for a missing value.
- **Why**: Same reason as the dashboard card: an unknown value is left out of the total, and the total says so.
- **Approved by**: user (explicit) — pre-approved for #2813 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` shows valuation coverage in the stats strip.

### Files & Attachments

#### 2026-12-20 — Linked documents on items

- **Issue/PR**: #3428
- **Mock**: [ItemDetail.tsx](../../design-mocks/src/components/ItemDetail.tsx) shows uploaded files in the Files tab. It has no list of external documents.
- **Reality**: The **Linked documents** card follows the file collection. An outline action opens the address and title dialog. Each row opens the external document, names any other linked items, and offers a menu to members who can edit. The read-only list is also accessible from the item's row in Trash. The card, dialog, alert, and menu follow [UIShowcaseView.tsx](../../design-mocks/src/views/UIShowcaseView.tsx).
- **Why**: Items need a place to show shared document references alongside their files.
- **Approved by**: user (explicit), 2026-12-20.
- **Reversion plan**: Follow the mock when it includes external document links.

#### 2026-12-19 — Attach from the Attach existing preview

- **Issue/PR**: PR #3434
- **Mock**: No attachment picker in the mock, so no preview of a picker file either. The dialog footer in `design-mocks/src/views/UIShowcaseView.tsx` puts its actions on the right, with a primary `Button` for the main one.
- **Reality**: The preview opened from a picker card (`frontend/src/components/files/PickerPreview.tsx`) has a `DialogFooter` under the file with a primary **Attach** button, the card's label. For a file already attached to this item, location or area it shows the card's secondary **Attached** badge with a check mark instead. The card and the preview take "attached" from the same helper (`isLinkedTo`) and disable Attach under the same rules: while an attach runs, while the list refreshes and while offline. After an attach the preview stays open and **Attached** replaces the button. It takes the focus when the button had it; a focus elsewhere stays there (WebKit leaves it on the dialog after a mouse click). The footer stays at the bottom in the normal and the fullscreen preview, on a phone and on a desktop. The error state with **Try again** has no footer. The focus still starts on **Fullscreen**, so Enter on opening never attaches.
- **Why**: not present in mock. Users decide in the preview which file to attach, and closing it to find the same card again cost a step.
- **Approved by**: user (explicit), 2026-12-19.
- **Reversion plan**: Reconcile with the mock when it includes the picker and its preview.

#### 2026-12-17 — Original file metadata

- **Issue/PR**: #3275, part of #3247
- **Mock**: `design-mocks/src/components/FileDetail.tsx` lists the upload date and other Inventario properties. Its dialog edits those properties.
- **Reality**: The shared file detail sheet has an outline **Original file metadata** button above the filename. A read-only dialog uses the sheet's label and value rows and a separate **Show coordinates** action.
- **Why**: not present in mock. The file's embedded title and dates can differ from the editable record. The button and dialog follow `UIShowcaseView.tsx`.
- **Approved by**: user (explicit) for #3247.
- **Reversion plan**: Adopt the mock's embedded metadata layout when available and keep GPS opt-in.

#### 2026-12-17 — File preview controls and available height

- **Issue/PR**: #3266, #3267, #3268
- **Mock**: [FileDetail](../../design-mocks/src/components/FileDetail.tsx) uses a static preview. [PdfViewerView](../../design-mocks/src/views/PdfViewerView.tsx) starts at 100%.
- **Reality**: The sheet uses the space between the header, metadata and actions to fit each image or PDF page. Metadata scrolls separately. The small expand icon has a neutral background on hover, focus and touch. The full reader and preview share the page number. Photo previews and Open use the inline URL. Download keeps the original. Files without a browser view omit Open.
- **Why**: Users need to read a complete page on short screens and open a photo in a tab without starting a download.
- **Approved by**: user (explicit) for #3247.
- **Reversion plan**: Reconcile when the mock includes live previews and separate browser and download actions.

#### 2026-12-17 — Inspect a file before linking it and guide the first attachment

- **Issue/PR**: [#3271](https://github.com/denisvmedia/inventario/issues/3271), [#3274](https://github.com/denisvmedia/inventario/issues/3274), [#3284](https://github.com/denisvmedia/inventario/issues/3284)
- **Mock**: `FileBrowserView`, `FilePreviewDialog` and `EmptyStatesView` show the library, preview and first-use layouts. The mock omits the attachment picker and the upload or link menu for an empty place.
- **Reality**: The picker offers grid and list views with separate preview and attach buttons. A preview keeps the target visible when expanded. Empty locations and areas offer one Add files menu. The library and item tab hide empty filters and give examples. Filtered misses have a reset action.
- **Why**: Users can distinguish files before attaching them, reuse a single copy and upload a first file directly to the intended destination.
- **Approved by**: user (explicit, epic #3247)
- **Reversion plan**: Align with the mock when it includes the picker, attachment choices and empty sections.

#### 2026-12-16 — Browse and search every file in Attach existing

- **Issue/PR**: [#3272](https://github.com/denisvmedia/inventario/issues/3272), [#3273](https://github.com/denisvmedia/inventario/issues/3273)
- **Mock**: No attachment picker in the mock. The pagination example in `design-mocks/src/views/UIShowcaseView.tsx` shows arrows and numbered pages.
- **Reality**: The dialog uses the shared `Pagination` from the Files panel. It announces the result range and end, offers a retry on failure, and shows the filename under the title when they differ.
- **Why**: Users need to reach every match and recognize a file after editing its title.
- **Approved by**: user (explicit)
- **Reversion plan**: Reconcile with the mock when it includes the picker.

#### 2026-11-25 — "Added from files" link on the file detail

- **Issue/PR**: #2810 / #2869
- **Mock**: [`design-mocks/src/views/FileBrowserView.tsx`](../../design-mocks/src/views/FileBrowserView.tsx) has no "Linked to" list; the list itself is an earlier deviation.
- **Reality**: `frontend/src/components/files/FileLinksList.tsx` shows a file held by a batch of dropped files as "Added from files" with a `ScanText` icon, without a link and without the remove button: the batch holds the file until the batch is removed.
- **Why**: not present in mock. Files dropped for batch intake are ordinary files of the group, so the list has to name what holds them. Leaving out the remove button is agent-suggested: detaching the file would leave the purchase with nothing to scan.
- **Approved by**: user (explicit) — pre-approved for #2810 by the 2026-11-24 goal to implement the open enhancements; the missing remove button agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Permanent.

#### 2026-11-25 — Files bulk bar: Tags… button and dialog

- **Issue/PR**: #2798 / PR (pending)
- **Mock**: Not present in mock. [`design-mocks/src/views/FileBrowserView.tsx`](../../design-mocks/src/views/FileBrowserView.tsx) has no bulk selection; the bar itself is the recorded deviation of 2026-05-16 below. Fallback: [`design-mocks/src/views/UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) (outline Button with an icon, Dialog) and the mock's tag palette (`ItemEditForm` in [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx)).
- **Reality**: `frontend/src/pages/files/FilesListPage.tsx` adds an outline **Tags…** button (`Tag` icon, `data-testid="files-bulk-tags"`) between **Move to…** and **Delete selected**. It opens the items' bulk tag dialog, now `frontend/src/components/tags/BulkTagsDialog.tsx` with `kind="file"`: **Add tags** (with the new-tag input) and **Remove tags** (existing file tags only). The outcome is a toast; files that failed stay selected instead of opening a result dialog, so **Tags…** retries them. The shared `BulkActionBar` lets its action row wrap, which this third control needs on a phone.
- **Why**: not present in mock. The issue asks for bulk add and remove of file tags. Reusing the items dialog keeps the two surfaces alike; keeping failed files selected with a toast rather than the items' result dialog is agent-suggested, since a file failure carries no reason the user can act on beyond retrying.
- **Approved by**: user (explicit) — pre-approved for #2798 by the 2026-11-24 goal to implement the open enhancements; the toast-and-keep-selected outcome agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock once `inventario-design` adds a bulk-selection pattern to the file browser.

#### 2026-11-25 — Files page: "More tags" picker for any file tag

- **Issue/PR**: #2792 / PR (pending)
- **Mock**: [`design-mocks/src/views/FileBrowserView.tsx`](../../design-mocks/src/views/FileBrowserView.tsx) offers only the six curated `FILE_TAGS` pills in the toolbar.
- **Reality**: `FilesListPage` keeps the curated pills and adds, after them, one pressed pill (with an `X`) per selected tag that has no curated pill, and a **More tags** button that opens `TagFilterMenu` over the group's file tags (search box, color dot, label; no counts, exclusion, all/any or "No tags", since the files endpoint has none of them). Only file tags are listed; item tags stay in their own namespace (#1928).
- **Why**: not present in mock. #2792 asks that file browsing keep the curated tag shortcuts and also offer a searchable picker for any file tag, and that every condition in the URL stay visible.
- **Approved by**: user (explicit) — pre-approved for #2792 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` draws arbitrary file tag selection.

#### 2026-11-25 — File detail sheet: "Linked to" lists every attachment, each with Remove attachment

- **Issue/PR**: #2806 / PR #2827
- **Mock**: [`design-mocks/src/components/FileDetail.tsx`](../../design-mocks/src/components/FileDetail.tsx) shows one "Attached to" `DetailRow` with `file.attachedTo.name`; a file in the mock belongs to exactly one entity. The delete dialog says only that the file will be removed.
- **Reality**: `frontend/src/components/files/FileLinksList.tsx` renders the "Linked to" row of `FileDetailSheet` as a list: one line per item, location or area, with a type icon, the entity name linking to its page, and an icon-only **Remove attachment** button (`X`) that removes that link and nothing else. A file attached to nothing reads "Not attached to anything". The **Delete** confirmation names every place the file is attached to and points at Remove attachment for taking it off one place only. File cards and list rows show the first entity's name plus "+N" for the others.
- **Why**: The issue asks for "Linked to" with several entries in the file panel and for "remove attachment" and "delete file" as separate actions, with the delete action explaining the affected associations.
- **Approved by**: user (explicit) — pre-approved for #2806 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` models a file with several attachments.

#### 2026-11-25 — Files name the draft they are saved with

- **Issue/PR**: #2812 / #2861
- **Mock**: [`design-mocks/src/components/FileDetail.tsx`](../../design-mocks/src/components/FileDetail.tsx) "Attached to" names an item, a location or an area; the mock has no drafts.
- **Reality**: A link to an open draft reads "Draft: {name}" ("Draft" when the draft has no name) everywhere a file's attachments are named: the "Linked to" list of `FileLinksList.tsx`, where it has the `FilePen` icon and links to `/commodities/new?draft={id}`, the summary on file cards, list rows and the Attach existing file dialog, the Files tab of the Trash, and the Delete confirmation. The label comes from `useLinkName` in `frontend/src/features/files/labels.ts`. The server leaves out a link to a draft being discarded, so such a file reads "Not attached to anything" until the discard finishes.
- **Why**: not present in mock. A file saved with a draft is in the Files list; naming the draft lets the user find and continue it, and tells them that deleting the file takes it off the draft. The "Draft:" prefix keeps a draft from being taken for an item of the same name. Showing the draft rather than "Not attached to anything" is agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2812 by the 2026-11-24 goal to implement the open enhancements; the label agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws draft attachments.

#### 2026-11-25 — "Attach an existing file" on the item Files tab and the location/area files panel

- **Issue/PR**: #2806 / PR #2827
- **Mock**: [`design-mocks/src/components/ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) `ItemFilesTab` offers only the dashed upload zone; the mock has no way to attach a file that is already stored. Not present in mock; fallback [`design-mocks/src/views/UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) (Dialog, Input with a search icon, Badge, outline Button).
- **Reality**: The commodity Files tab (`frontend/src/components/files/CommodityFilesTab.tsx`) puts an outline **Attach an existing file** button (`Link2` icon) beside the upload zone; below `sm` it stacks under the zone. `EntityFilesPanel` (location and area pages) adds an outline **Attach existing** button before **Attach files**, icon-only below `sm`. Both open `AttachExistingFileDialog`: a search box over the group's files and a scrolling list where each row shows the title, where the file is attached already, and an **Attach** button, or an "Attached" badge when the file is attached to this entity. The dialog stays open so several files can be attached in a row.
- **Why**: not present in mock. The issue asks for "Attach an existing file" in an item's Files tab; the location and area panels get the same entry because files attach to them through the same links.
- **Approved by**: user (explicit) — pre-approved for #2806 by the 2026-11-24 goal to implement the open enhancements; the location/area entry point goes beyond the issue text and is agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock once `inventario-design` adds an attach-existing affordance.

#### 2026-11-25 — Upload dialog offers the file the group already holds

- **Issue/PR**: #2806 / PR #2827
- **Mock**: The upload flow in [`design-mocks/src/views/FileBrowserView.tsx`](../../design-mocks/src/views/FileBrowserView.tsx) has no duplicate check. Not present in mock; fallback [`design-mocks/src/views/UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) (muted inline notice, small outline and ghost Buttons).
- **Reality**: After each upload `UploadFilesDialog` asks the server for files with the same SHA-256 in the group. When there is one, the progress row grows a muted notice "Already in your files as …" with **Attach the existing file instead** (attaches the existing file to the dialog's item, location or area and deletes the new copy; a cover chosen on the new copy moves to the existing file) and **Keep both**. Without a linked entity the first button reads **Remove this copy** and only deletes the new upload.
- **Why**: The issue asks that a match within the group makes the upload dialog offer "attach the existing file instead". Remove this copy (uploads from the Files page, where there is nothing to attach to) and moving the cover are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2806 by the 2026-11-24 goal to implement the open enhancements; Remove this copy and the cover move agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock once `inventario-design` designs a duplicate prompt.

#### 2026-11-24 — File edit page: preview beside the form, list walk with "Save and next"

- **Issue/PR**: #2814 / PR #2821
- **Mock**: [`design-mocks/src/components/FileDetail.tsx`](../../design-mocks/src/components/FileDetail.tsx) `EditMetadataDialog` edits a file in a small modal over the detail sheet: name, category and a tag palette, with Cancel and Save. It shows no preview, and the mock has no way to move from one file to the next while editing.
- **Reality**: `/g/<slug>/files/<id>/edit` (`frontend/src/pages/files/FileEditPage.tsx`) is a wide page. On `lg` and up it is a five-column grid: the preview (`FilePreview` with `variant="pane"`, the same image, PDF and no-preview rendering as the sheet, plus Open and Download links) takes three columns, and the form (title, filename, category, description, tags) with the action bar takes two. Below `lg` the two halves are `Tabs` (Preview, Details) whose panels stay mounted, so typed values, PDF page and zoom survive a tab switch; the action bar sticks to the bottom of the screen. When the page is opened from the Files list it carries that list in a `from` URL parameter (`frontend/src/lib/list-context.ts`). The header then shows the position ("3 of 12") with previous and next icon buttons, and the action bar gets "Save and next" as the primary button (Save becomes outline). Back, Save and Cancel return to the same list query, on the page the walk reached, with the file's sheet open. Leaving with unsaved edits opens a Save / Discard / Keep editing dialog (`frontend/src/hooks/useUnsavedChangesGuard.tsx`). The walk itself is `frontend/src/hooks/useListNavigation.ts`, written to be reused by the item page (#2795) and the inbox (#2794).
- **Why**: The issue asks for exactly this. Correcting a batch of uploads means reading each file while editing it, and a modal over the sheet hides the preview and returns the user to the list after every save.
- **Approved by**: user (explicit) — pre-approved for #2814 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Permanent unless the upstream mock adds its own edit surface with a preview; the list walk then keeps working on whatever surface replaces this page.

#### 2026-05-31 — File detail panel keeps the real-frontend composition (title-first + metadata `<dl>`), not the mock's banner-first order

- **Issue/PR**: #1962 / PR (this branch)
- **Mock**: [`design-mocks/src/components/FileDetail.tsx`](../../design-mocks/src/components/FileDetail.tsx) `FileDetailSheet` composes the panel as: full-bleed preview banner at the very top → `SheetHeader` whose title is the **filename** (icon-tile + MIME·size) → an inline action-button row (View/Open/Download/Edit/Delete) → `Separator` → `DetailRow` metadata. There is no separate "File details" heading and no loading/error/`<dl>` machinery.
- **Reality**: `frontend/src/components/files/FileDetailSheet.tsx` keeps its existing structure: a `SheetHeader` whose title is the static `t("files:detail.metadataTitle")` ("File details") with the filename as the description → the preview → a `<dl>` metadata grid (filename / category / type / MIME / linked entity / uploaded / tags / description) → a `SheetFooter` action row. #1962 brought it into line with the mock on the two **layout** defects it enumerated — the body is now horizontally inset (`px-5`, content no longer flush to the edges) and the image preview deliberately breaks out to full-bleed (`-mx-5 w-[calc(100%+2.5rem)]`) — but did **not** re-order the panel into the mock's banner-first composition.
- **Why**: Scope + real-data constraints. The issue scopes the layout fix to "no horizontal padding / image edge-to-edge" and the three behavioural defects; it does not ask for a full recomposition. The real panel also carries machinery the mock has no concept of — a TanStack-Query loading skeleton + error `Alert`, the richer real metadata `<dl>` (linked-entity, description, tag-filter chip links), and a required Radix `SheetTitle` for dialog a11y — so a 1:1 banner-first port would be a much larger, higher-regression change than the defects warrant. The padding + full-bleed reconciliation captures the visible defect from the issue's screenshots; the heading/metadata composition stays as-is.
- **Approved by**: agent-suggested-then-user-confirmed — the user directed (via the session goal) that #1962's enumerated defects be fixed; the issue (authored by the maintainer) frames the layout reconciliation as the padding/full-bleed fix, not a recomposition, which scopes this decision.
- **Reversion plan**: A later pass can adopt the mock's banner-first order (filename as `SheetTitle`, action row above the metadata) once the loading/error/`<dl>` concerns are folded into that shape; tracked against #1962 follow-up. The padding + full-bleed change is permanent.

#### 2026-05-16 — Files page keeps the multi-select BulkBar; surfaces it as a fixed bottom overlay

- **Issue/PR**: #1659 / PR (this branch)
- **Mock**: [`design-mocks/src/views/FileBrowserView.tsx`](../../design-mocks/src/views/FileBrowserView.tsx) has no bulk-select affordance at all — file rows have no per-row checkbox, no select-all, no bulk action toolbar.
- **Reality**: `frontend/src/pages/files/FilesListPage.tsx` ships per-file checkboxes (both on `FileCard` and `FileListRow`) and a context-mode `BulkBar` with select-all, "Move to…" reclassification, and bulk delete (`data-testid="files-bulk-bar"`). Under this PR the bar shifts from an in-flow `bg-muted/40` row to a `fixed bottom-6 left-1/2 -translate-x-1/2 z-40` overlay on the `popover` token, animating in via `tw-animate-css` (`animate-in slide-in-from-bottom-4 fade-in-0 duration-200`) so the first selection no longer reflows the page.
- **Why**: Bulk operations (move, delete) are real product affordances on a page that can hold tens of thousands of files — dropping them to match the mock would be an unambiguous regression. The fixed-overlay shape follows the "context-mode toolbar" pattern (GMail/Drive/shadcn) so the bar stays visible across scroll without ever pushing the grid down. Using `bg-popover` (a token that already implies a floating-surface elevation) keeps us off bespoke `shadow-*` decoration per the design language.
- **Approved by**: user (explicit) — issue #1659 §9 "PRESERVE: file multi-select — but animate the bulk bar entry" lists the bar as a real product feature and asks for the fixed-overlay treatment as the preferred option.
- **Reversion plan**: Permanent unless the upstream mock adopts a richer mass-action pattern. The unrelated hidden-by-default checkbox UX (separate UX concern) is tracked in #1484; if that lands, this entry stays as-is (the BulkBar shape doesn't change) and the checkbox visibility note moves to its own entry.

#### 2026-05-16 — Files page shows three category tiles (no Invoices), invoice semantic lives on a tag (#1622)

- **Issue/PR**: #1622 / PR _pending_
- **Mock**: [`design-mocks/src/views/FileBrowserView.tsx`](../../design-mocks/src/views/FileBrowserView.tsx) and [`design-mocks/src/components/CategoryTiles.tsx`](../../design-mocks/src/components/CategoryTiles.tsx) render four category tiles — Images / Invoices / Documents / Other — each backed by a `FileCategory` enum value. Storage pie + the per-commodity Files tab chip-bar carry the same four buckets.
- **Reality**: We collapsed `FileCategoryInvoices` into `documents` on both sides; only three tiles ship (`images` / `documents` / `other`). The "invoice" semantic survives as a conventional tag (`FileTagInvoice` = `"invoice"`), surfaced via the existing toolbar tag pill on the Files page and via the still-present "Invoices" chip on the commodity Files tab (whose filter switched from `category=invoices` to `tags @> "invoice"`). The migration `1779553060_collapse_invoice_category` reclassifies legacy rows and auto-provisions the tag. (`getFileVisualMeta` in `frontend/src/features/files/constants.ts` from #1659 grew an `invoice`-tag short-circuit so the Receipt glyph + chart-1 palette still surfaces on invoice-tagged PDFs.)
- **Why**: The four-axis model didn't scale — every new document kind (warranty, manual, contract, receipt, certificate) wanted its own top-level bucket. Tags are the right axis for "what kind of document is this"; collapsing leaves three buckets that map to actual *handling* differences (thumbnailing, viewers, default sort). The receipt-icon glyph on rows now tracks the tag rather than the category, so users still spot invoices visually.
- **Approved by**: agent-suggested-then-user-confirmed (issue #1622 §"Suggested implementation" explicitly directs the collapse + tag conversion).
- **Reversion plan**: Permanent — the down migration restores `invoices` category for any row that still carries the `invoice` tag, but the FE wouldn't render a fourth tile without re-introducing the dropped enum value (intentional one-way ratchet).

#### 2026-05-09 — Curated tag pills match by lowercase tag name, not opaque tag id

- **Issue/PR**: #1538 (item 3) / PR _pending_
- **Mock**: [`design-mocks/src/views/FileBrowserView.tsx`](../../design-mocks/src/views/FileBrowserView.tsx) (lines ~645–673) renders six curated tag pills sourced from `FILE_TAGS` in [`design-mocks/src/data/mock.ts`](../../design-mocks/src/data/mock.ts) — each pill is `{ id: "t1", label: "Invoice", color: "text-chart-1" }` and matches `file.tags.includes("t1")`. Files in the mock dataset are tagged with the same opaque ids (`t1`, `t2`, …).
- **Reality**: The real BE stores `tags` as a free-form `string[]` (no Tags entity yet — that's #1400). The FE's curated pills mirror the mock's six labels (Invoice / Warranty / Manual / Photo / Certificate / Backup) but match against the lowercase tag name (`invoice`, `warranty`, …) so the toolbar pill toggles a recognisable string into `?tags=`. Custom user-supplied tags still render on the file cards/rows but don't appear as toolbar pills, and the freeform `TagsInput` is removed from the toolbar (it stays on the upload/edit forms only, per the issue spec).
- **Why**: The mock's opaque-id taxonomy doesn't exist on the BE — there's no Tags table to assign ids from. Using the lowercase label as the literal tag string keeps the pill flow round-trippable through `?tags=` and the BE's `tags @> $` filter without inventing an id space the BE doesn't enforce. The discoverability gap for custom tags is a deliberate trade — the issue explicitly notes "Likely coordinates with #1400" — and the curated taxonomy is the canonical surface until that lands.
- **Approved by**: agent-suggested-then-user-confirmed — issue #1538 §3 specifies replacing the freeform input with curated pills and notes the #1400 coordination.
- **Reversion plan**: Resolve when #1400 lands a proper Tags entity — pills then match by id again, and the i18n keys become tag-record labels.

#### 2026-12-16 — Confirm and restore a file attachment

- **Issue/PR**: #3270
- **Mock**: [File detail](../../design-mocks/src/components/FileDetail.tsx) shows the attached object's name. It has no flow for removing or restoring individual links.
- **Reality**: The × beside a link opens a confirmation that names the file and object and warns about a cover change. The file panel offers Reattach for each removed link while it stays open.
- **Why**: Detaching leaves the file and its other links in place. An inline action keeps recovery accessible after the toast disappears and avoids overwriting a newer cover.
- **Approved by**: user (explicit) for #3270 on 2026-12-16.
- **Reversion plan**: Follow the mock once it includes attachment recovery.

### Tags

#### 2026-12-17 — Linked usage counts on the Tags page

- **Issue/PR**: #3279
- **Mock**: [TagsView](../../design-mocks/src/views/TagsView.tsx) shows two sample item names, a remainder and actions on hover.
- **Reality**: The name and count form one link to the filtered items or files. Item counts include inactive items. The label wraps, the edit and delete buttons stay visible for editors, and the count moves below the label on a phone. An empty scope offers its own example. A filtered miss offers **Clear search**.
- **Why**: Sampling the first page of items hid associations and the preview pills wrapped unevenly. The server counts the entire group by kind.
- **Approved by**: user (explicit) for #3247
- **Reversion plan**: Keep the complete counts and adopt the mock once it supports both kinds and touch controls.

#### 2026-11-29 — Tag colors reach 4.5:1 on their tint

- **Issue/PR**: #3107 / PR _pending_
- **Mock**: The mock's `TagPill` draws a tag as `text-chart-N` or `text-status-*` on a `/15` tint (`MOCK_TAGS` in [`design-mocks/src/data/mock.ts`](../../design-mocks/src/data/mock.ts), L466–L486). The app colors tags with its six `--tag-*` tokens, which follow models.TagColor and have no counterpart in the mock.
- **Reality**: Light `--tag-amber` goes from `oklch(0.55 0.15 80)` to `oklch(0.505 0.104 80)`, `--tag-green` from `oklch(0.55 0.15 145)` to `oklch(0.485 0.15 145)`, `--tag-blue` from `oklch(0.55 0.15 240)` to `oklch(0.495 0.113 240)`, `--tag-orange` from `oklch(0.6 0.18 50)` to `oklch(0.51 0.134 50)` and `--tag-red` from `oklch(0.55 0.2 25)` to `oklch(0.515 0.2 25)`. `--tag-muted` and the dark values stay. On the `/15` tint over the page the label goes from 3.88 to 4.63 (amber), 3.61 to 4.61 (green), 3.65 to 4.64 (blue), 3.32 to 4.66 (orange) and 4.07 to 4.62 (red); dark mode stays at 5.41 or more. The color dot of `TagBadge` and the swatches of `TagColorPicker` use the same tokens and are darker in light mode. Amber and orange move closer, from 0.104 to 0.068 apart in OKLab, and still differ in hue (80 and 50).
- **Why**: `TagBadge` draws the label on a `/10` tint and `TagPill` on a `/15` one; on the `/15` tint the light colors reached 3.3:1 to 4.1:1, under 4.5:1. The chroma drops to the sRGB boundary where the darker color would leave it. `frontend/src/__tests__/token-contrast.test.ts` measures each color on both tints in both modes.
- **Approved by**: user (explicit) — the owner approved fixing #3106 to #3110 although the fix departs from the mock
- **Reversion plan**: Permanent while the tag palette is the app's own; if `inventario-design` adopts tag tokens, use its values once they reach 4.5:1.

#### 2026-11-25 — Tags page: tag names link to the filtered list

- **Issue/PR**: #2792 / PR (pending)
- **Mock**: [`design-mocks/src/views/TagsView.tsx`](../../design-mocks/src/views/TagsView.tsx) row label is plain text.
- **Reality**: `TagRow` renders the `# label` as a `Link` with `hover:underline`: an item tag opens the items list with `?inactive=1&tags=<slug>`, so the list matches the row's item count, and a file tag opens the Files page with `?tags=<slug>`.
- **Why**: not present in mock. #2792 asks that a tag in a row of the Tags page link to the list filtered by it.
- **Approved by**: user (explicit) — pre-approved for #2792 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` shows interactive tag rows.

#### 2026-05-15 — Tags page: full-shape TagFormDialog preserved alongside inline create

- **Issue/PR**: #1539 / PR _pending_
- **Mock**: [`design-mocks/src/views/TagsView.tsx`](../../design-mocks/src/views/TagsView.tsx) captures only a `label` string in its inline-create row (lines 150–199) and edit row (lines 109–146); the rendered tag pill displays the same string with a `#` glyph. There is no separate slug concept.
- **Reality**: `frontend/src/components/tags/TagFormDialog.tsx` exposes both a human-readable `label` (e.g. "Kitchen Supplies") and a kebab-cased `slug` (e.g. `kitchen-supplies`) as independent fields. The slug is the stable identifier referenced from `commodities.tags` / `files.tags` JSONB arrays on the BE — decoupling label from slug lets a user rename a tag without rewriting every reference (just the label column). The new inline "+ New tag" row on the Tags list page (port of the mock fast-path) only captures `label` and derives `slug` via `normaliseSlug()`; clicking the page-header "Add tag" button or any row's edit affordance still opens the full slug+label dialog.
- **Why**: BE-driven. Tag identity is the slug (`models.Tag.slug`, unique per group, immutable from the user's perspective once references exist); the label is purely display. The mock's single-field flow would force label-to-slug normalisation on every edit and silently break any commodity that referenced the prior slug. Keeping the dialog as the canonical edit surface preserves the BE contract; the inline create row is an additive fast path that auto-derives the slug for the common case where label and slug should match.
- **Approved by**: user (explicit) — issue #1539 §"PRESERVE" calls out the dialog and instructs the inline create to land as an additional fast path, not a replacement.
- **Reversion plan**: Permanent. If the BE ever exposes slug renames with reference fix-up (or drops slug entirely in favour of UUIDs), the dialog can collapse to label-only and the inline row would be the only path.

#### 2026-05-15 — Tags stats bar shows five tiles (tags + items + files split) where the mock shows three

- **Issue/PR**: #1539 / PR _pending_
- **Mock**: [`design-mocks/src/views/TagsView.tsx`](../../design-mocks/src/views/TagsView.tsx) lines 245–261 render three icon-headed stat tiles in a `grid-cols-3` row: "Total tags", "Tagged items", "Untagged items".
- **Reality**: `frontend/src/components/tags/TagsStatsBar.tsx` keeps the icon-headed mini-card pattern from the mock but renders five tiles in a `grid-cols-2 sm:grid-cols-3 lg:grid-cols-5` row — adding "Tagged files" and "Untagged files" alongside the items split. Values come from the BE `/tags/stats` endpoint (#1412), which already aggregates both surfaces.
- **Why**: The BE indexes tag adoption on both commodities *and* files (BE PR #1412); surfacing only the items half would hide half the picture on what is the canonical "how are tags being used?" page. The Files page exposes a tagged/untagged count in its own toolbar, but the Tags page is the natural home for the cross-surface roll-up. Mock styling (icon tile + label + value) is preserved per-tile.
- **Approved by**: agent-suggested — judgment call inside the issue's "broader visual representation drift (catch-all)" §4 latitude.
- **Reversion plan**: Drop the two file tiles to match the mock 1:1 if the file-tag rollout turns out to be noise on this page; the BE `/tags/stats` payload remains additive so back-and-forth doesn't require schema changes.

#### 2026-05-15 — Tags row item-preview chips aggregate client-side from a single commodities pull

- **Issue/PR**: #1539 / PR _pending_
- **Mock**: [`design-mocks/src/views/TagsView.tsx`](../../design-mocks/src/views/TagsView.tsx) lines 327–343 surface up to two item-preview chips per row plus a "+N" overflow, computed from `MOCK_ITEMS.filter(i => i.tags.includes(tag.id))`.
- **Reality**: `frontend/src/pages/tags/TagsListPage.tsx` calls `useCommodities({ perPage: 500, includeInactive: true })` once on mount and builds a `Map<slug, [{id, name}]>` (capped at two per tag) in a `useMemo`. Each `<TagRow>` reads its entry from the map and renders the same `≤2 + overflow` shape. Overflow count comes from `tag.usage.commodities` (the authoritative count from `/tags?include=usage`) minus the resolved-chip count, so the figure stays correct even if a tagged commodity sits past the 500-row window.
- **Why**: The BE does not expose a tag-filtered commodities index — same trade-off `#1531` made for area-counts on the Locations page. Client-side aggregation is acceptable for the page's expected scale (a group rarely exceeds a few hundred items); the chip data is a UX enrichment, not a primary read path, so the heavy fetch happens lazily and re-uses the existing `commodityKeys.list` cache.
- **Approved by**: agent-suggested — issue #1539 §1 calls out chips as "Effort M (chips need item-tag join)", signalling the maintainer expects a non-trivial path; client-side aggregation is the lowest-cost option.
- **Reversion plan**: If usage grows past the 500-row window often enough to be visibly wrong (chips empty even though `usage.commodities > 0`), expose a `/commodities?tags=<slug>` BE filter and switch the page to one query per visible tag (or batch via `/tags/{slug}/sample`). The map shape on the FE stays.

### Sellers

#### 2026-11-25 — Sellers page

- **Issue/PR**: #2804 / PR #2844
- **Mock**: none. The closest view is [`design-mocks/src/views/TagsView.tsx`](../../design-mocks/src/views/TagsView.tsx): a page header, a search box and a card of rows with an icon, a label, a usage line and edit / delete actions on hover.
- **Reality**: `frontend/src/pages/sellers/SellersListPage.tsx` at `/g/:slug/sellers` follows that view without its stats bar, inline create row and item chips: a `PageHeader` with **New seller**, a search box that filters by name on the client (`?q=`), and a card of `SellerRow`s with a `Store` icon, the name (a link to the items list filtered by the seller, inactive items shown), the website host as an external link, "N items · contact", the note, and edit / delete buttons on hover. `SellerFormDialog` takes name, website, contact and note. Deleting asks for confirmation and names the number of items that lose the seller.
- **Why**: not present in mock. #2804 asks for a page listing the sellers with their item counts, and for a confirmation naming the count before a seller is deleted.
- **Approved by**: user (explicit) — pre-approved for #2804 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` adds a sellers view.

### Item types

#### 2026-11-27 — Item type delete and Collection set removal: drafts counted

- **Issue/PR**: #2939
- **Mock**: No mock has item types or the Collection set; the dialogs follow the confirm dialog, as the 2026-11-25 Item types page and 2026-11-26 Collection set card entries record.
- **Reality**: `ItemTypeDeleteDialog` counts the drafts saved on the server (`draft_count`) with the items. With items and drafts, the description adds "N drafts have it too and move with them."; with drafts only, it reads "No item has the type X, but N drafts do. Pick the type they move to; then X is deleted.", the picker is labeled **Move the drafts to** and the button **Move drafts and delete**. A 409 refusal reads the draft count from its meta. In `CollectionSetRemoveDialog`, a type or field that stays because drafts use it names them after the items ("3 drafts have this type."), or alone when no item uses it.
- **Why**: not present in mock. Drafts name a type and hold field values, so a delete that ignored them left drafts that could not be saved or finished.
- **Approved by**: user (explicit) — pre-approved for #2939 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: Follow the mock if `inventario-design` draws these dialogs; otherwise permanent.

#### 2026-11-26 — Four more item type icons for the Collection set

- **Issue/PR**: #1607
- **Mock**: none; see the Item types page entry below.
- **Reality**: `frontend/src/features/itemTypes/icons.ts` gains `coins` (`Coins`), `stamp` (`Stamp`), `disc-3` (`Disc3`) and `layers` (`Layers`), so the Collection set's Coins, Stamps, Records and Cards types have icons of their own. The icon picker shows them with the hobby icons, after Music and Palette; it now has 42 icons.
- **Why**: not present in mock. The set's types need icons the picker lacked. The choice of icons is agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #1607 by the 2026-11-26 owner decisions; the icons agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock once `inventario-design` adds an item types view.

#### 2026-11-25 — Item types page

- **Issue/PR**: #2802 / PR #2863
- **Mock**: none. The closest view is [`design-mocks/src/views/TagsView.tsx`](../../design-mocks/src/views/TagsView.tsx): a page header, a search box and a card of rows with an icon, a label, a usage line and edit / delete actions on hover.
- **Reality**: `frontend/src/pages/itemTypes/ItemTypesListPage.tsx` at `/g/:slug/item-types` follows the Sellers page (#2804), which follows that view without its stats bar, inline create row and item chips: a `PageHeader` with **New type**, a search box that filters by the shown name on the client (`?q=`), and a card of `ItemTypeRow`s with the type's icon, its name (a link to the items list filtered by the type, inactive items shown), a secondary **Built-in** badge on the six built-in types, "N items · N in Trash", and edit / delete buttons on hover; the delete button is disabled on the group's last type. `ItemTypeFormDialog` takes a name and an icon from `ItemTypeIconPicker`, a grid of 38 Lucide icons as a radio group (`grid-cols-6 sm:grid-cols-8`, each a bordered icon tile, the selected one with a primary border and a `bg-primary/10` fill). A built-in type's name field starts empty with its translated name as the placeholder and a hint that an empty name keeps it. `ItemTypeDeleteDialog` replaces the confirm dialog: for a type no item has it confirms the delete; for a type items have, Trash included, it names the counts and asks, with a `Select` of the other types, where the items move, and its button reads **Move items and delete**. That is also how two types are merged.
- **Why**: not present in mock. #2802 asks for types managed like tags (rename, merge, delete with an in-use check), each with a name and an icon. The icon set and its picker, the Built-in badge, the separate Trash count and the empty-name rule for built-in types are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2802 by the 2026-11-24 goal to implement the open enhancements; icon picker, Built-in badge, Trash count and empty-name rule agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock once `inventario-design` adds an item types view.

### Custom fields

#### 2026-12-17 — First field in a group

- **Issue/PR**: #3283
- **Mock**: No custom fields view. [EmptyStatesView](../../design-mocks/src/views/EmptyStatesView.tsx) pairs an icon with primary and secondary actions.
- **Reality**: **Create field** and **Back to items** follow two examples. Viewers get the link only. After creation the list explains where to add a value. The pencil and trash icons stay visible for editors, and a search miss offers **Clear search**.
- **Why**: Not present in mock. New members need to see how a group field relates to an individual item.
- **Approved by**: user (explicit) for #3247
- **Reversion plan**: Follow the mock once it includes custom fields and the viewer role.

#### 2026-11-27 — Custom field delete: drafts counted

- **Issue/PR**: #2939
- **Mock**: No mock has custom fields; the dialog follows `ItemTypeDeleteDialog`, as the 2026-11-25 Custom fields page entry records.
- **Reality**: `CustomFieldDeleteDialog` counts the drafts with a value of the field (`draft_count`). With items and drafts, the description adds "N drafts have a value too; it is taken out of them."; with drafts only, it reads "No item has a value for this field, but N drafts do. Deleting the field takes the values out of them." The **Delete the values too** checkbox is required in both cases, and the confirmed count sent as `expected_values` includes the drafts.
- **Why**: not present in mock. A draft's value of a deleted field was lost unseen when the draft was finished.
- **Approved by**: user (explicit) — pre-approved for #2939 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: Follow the mock if `inventario-design` draws this dialog; otherwise permanent.

#### 2026-11-25 — Custom fields page

- **Issue/PR**: #2803 / #2865
- **Mock**: none. The closest view is [`design-mocks/src/views/TagsView.tsx`](../../design-mocks/src/views/TagsView.tsx): a page header, a search box and a card of rows with a label, a usage line and edit / delete actions on hover.
- **Reality**: `frontend/src/pages/customFields/CustomFieldsListPage.tsx` at `/g/:slug/custom-fields` follows the Item types page: a `PageHeader` with **New field**, a search box that filters by name on the client (`?q=`), and a card of `CustomFieldRow`s with the field's name, a secondary badge with its type, a usage line ("N options · N items · N in Trash") and edit / delete buttons on hover. `CustomFieldFormDialog` takes a name and a type (a `Select`, disabled with a hint when editing, since the type never changes) and, for a select field, a list of option inputs with **Add option** and a remove button each; an option in use shows its item count, and removing such options shows how many items lose their value on save. `CustomFieldDeleteDialog` confirms the delete of an unused field; for a field items have values for, Trash included, it states the count and enables **Delete field** only after the **Delete the values too** checkbox is ticked. A 409 from values written meanwhile shows the new count and asks again. The sidebar's Group section and the command palette list the page after Item types, with the `ListPlus` icon.
- **Why**: not present in mock. #2803 asks for group-defined fields with a fixed type and a delete that confirms with the usage count. The option usage counts, the removed-options warning, the checkbox confirmation and the icon are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2803 by the 2026-11-24 goal to implement the open enhancements; option usage counts, removed-options warning, checkbox confirmation and icon agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock once `inventario-design` adds a custom fields view.

#### 2026-11-25 — Custom fields in the item forms, on the item page and in the insurance report

- **Issue/PR**: #2803 / #2865
- **Mock**: `ItemEditForm` in [`ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) has the sections Identity, Location, Purchase, Warranty and Notes & Tags; [`AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) has the fixed Extras step; the item's Details tab and the insurance report's ItemReport list fixed fields. None has custom fields.
- **Reality**: when the group has custom fields, `CommodityEditForm` adds a **Custom fields** section after Notes & Tags and the step-by-step form adds a bordered **Custom fields** block at the end of its Extras step, both rendering `CustomFieldsEditor`: the fields the item has a value for, one input each (`Input`, `Textarea`, a `Select` for select and yes/no, a date input, an amount with a compact `CurrencyCombobox`, and for a link the `ItemLinkPicker`, a Popover + Command that searches the group's items like `CurrencyCombobox`), each with a ghost **×** that takes the field off the item; an **Add field** dropdown lists the group's other fields with their types, followed by a **Manage custom fields** link to the settings page. Values are checked as the server checks them, and a 422 under `custom_fields.<id>` shows under its field. The Details tab lists the fields the item has a value for as `DetailRow`s with the `ListPlus` icon, after the other fields; a link shows the linked item's name as a link, or its name with an outline "in Trash" badge and no link when it is in the Trash. The single-item insurance report adds the same values to its Item Details grid. The AI scan review lists the custom field values read as review rows named after the field.
- **Why**: not present in mock. #2803 asks for custom fields in the item form and on the item page, and covers AI scan and reports. Showing only the fields an item has a value for, with an add menu, the manage link, yes/no as a select (so "no" differs from no value), the "in Trash" badge, the insurance report rows and the AI review rows are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2803 by the 2026-11-24 goal to implement the open enhancements; the add menu, manage link, yes/no select, "in Trash" badge, insurance report rows and AI review rows agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock once `inventario-design` adds custom fields to the item views.

#### 2026-11-25 — Custom field filter, sort and columns on the items list

- **Issue/PR**: #2803 / #2866
- **Mock**: [`design-mocks/src/components/ItemsPanel.tsx`](../../design-mocks/src/components/ItemsPanel.tsx) toolbar has fixed filter dropdowns (`DropdownMenuCheckboxItem`s), a sort dropdown over the built-in fields, and a table with fixed columns. No custom fields.
- **Reality**: `CustomFieldFilterMenu` adds a **Fields** button after Tags, shown once the group has a field or the URL has a condition, styled like the other filter buttons (filled with a count badge when conditions are set). It opens a `Popover` (`w-80`) instead of a dropdown menu, because a condition needs a field `Select`, a comparison `Select` and a value (an `Input`, a date input, a yes/no `Select`, or option checkboxes): the conditions are listed on top as muted rows with a ghost **×** each, a condition on a deleted field in the warning tone with "Deleted field", and **Add condition** builds a new one. The sort dropdown lists the sortable custom fields under a "Custom fields" label after a separator, and its trigger shows the field's name. In the list layout, `CustomFieldColumnsMenu`, an outline **Columns** button with the `Columns3` icon next to **Views**, picks up to four fields as columns; the table adds a `w-28` column per field from `md` up, between Status and Value, with the value as muted text and "—" for none.
- **Why**: not present in mock. #2803 asks for custom fields as list columns, filters and sort. The popover, the four-column cap, the column placement and keeping the columns per device and group (localStorage) are agent-suggested.
- **Approved by**: the scope (custom field columns, filters and sort) user (explicit), pre-approved for #2803 by the 2026-11-24 goal to implement the open enhancements. The popover, the four-column cap, the column placement and the per-device columns agent-suggested, awaiting owner confirmation in the PR.
- **Reversion plan**: Follow the mock once `inventario-design` adds custom fields to the items list.

#### 2026-11-25 — Item types of a custom field, custom field chips of saved views

- **Issue/PR**: #2803 / #2866
- **Mock**: none for custom fields; the saved views page follows [`design-mocks/src/views/TagsView.tsx`](../../design-mocks/src/views/TagsView.tsx) rows (see the Saved views entries).
- **Reality**: `CustomFieldFormDialog` ends with an **Item types** fieldset (`CustomFieldTemplatesFieldset`): a hint, then a bordered, scrolling list of the group's types, each a `Checkbox` with the type's icon and name; a ticked type shows an indented **Default (optional)** input of the field's type below it, except for a link to an item. Picking a type in the item forms then shows the fields offered on it with their defaults. `QueryConditions` spells out each custom field condition as an outline badge ("Plate contains “AB”", "Fuel: Diesel, Petrol", "Odometer at least 1000"), one on a deleted field as "Deleted field" in the warning tone, and the sort badge names the field; the stale notice of the **Views** menu counts deleted fields.
- **Why**: not present in mock. #2803 asks for templates per item type with defaults and for saved views to keep the custom field filters. Putting the templates in the field's dialog rather than the item type's, and the condition wording, are agent-suggested.
- **Approved by**: the scope (templates per item type with defaults, saved views that keep custom field filters) user (explicit), pre-approved for #2803 by the 2026-11-24 goal to implement the open enhancements. The template placement in the field's dialog and the condition wording agent-suggested, awaiting owner confirmation in the PR.
- **Reversion plan**: Follow the mock once `inventario-design` adds templates to its item type or field views.

### Forms & Validation

#### 2026-11-27 — Icon pickers: an invalid state

- **Issue/PR**: #2983
- **Mock**: The icon grids of [`design-mocks/src/components/LocationDialog.tsx`](../../design-mocks/src/components/LocationDialog.tsx) (L102–L122) and [`AreaDialog.tsx`](../../design-mocks/src/components/AreaDialog.tsx) (L62–L82) have no error state. The mock has no group icon picker.
- **Reality**: When the server refuses the icon, the group icon picker (`frontend/src/components/groups/IconPicker.tsx`, on the create group and group settings pages) points its trigger's `aria-describedby` at the field's `FieldError`, and the trigger gets the destructive border and ring that an invalid `Input` has. The location and area picker (`frontend/src/components/locations/IconPicker.tsx`) puts `aria-describedby` on its tile row, now a `role="group"`; its look does not change.
- **Why**: not present in mock. `devdocs/frontend/forms.md` asks every control that failed to point at its error and to look invalid. `aria-invalid` is not valid ARIA on a button or a group, so the border comes from a class with the colors of the `aria-invalid` classes of `Input`.
- **Approved by**: user (explicit) — pre-approved for #2983 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: Follow the mock if `inventario-design` draws an error state for an icon picker; otherwise permanent.

#### 2026-11-26 — Create group page: what the group is for

- **Issue/PR**: #1607
- **Mock**: none for creating a group; the page follows the existing create form. The radio cards follow the scope picker of the API token dialog (`CreateAPITokenDialog`), which follows the `RadioGroup` of [`UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx).
- **Reality**: `frontend/src/pages/groups/CreateGroupPage.tsx` adds a **What is the group for?** field after the currency: two radio cards side by side from `sm` up, **Household items** (`Home` icon, the default) and **Collection** (`Library` icon), each with a one-line description, and the note "You can change this later in the group settings." below. **Collection** sends `collection_set` and `hidden_sections: ["warranties"]` with the create request. When the response says the set was not added, the page shows an error toast pointing to Sections in the group settings instead of the success toast, and still opens the new group.
- **Why**: not present in mock. Owner decision 4 on #1607 asks for two cards, Household items by default and Collection, with the note. The icons, the descriptions and the toast on a partial create are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #1607 by the 2026-11-26 owner decisions; the icons, descriptions and the partial-create toast agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock once `inventario-design` draws the create group page.

#### 2026-12-16 — First group currency and inventory type

- **Issue/PR**: #3295
- **Mock**: [NoGroupOnboardingView](../../design-mocks/src/views/EmptyStatesView.tsx) shows a create button. [CreateGroupDialog](../../design-mocks/src/views/MembersView.tsx) has a currency picker. The mock has no first-item handoff.
- **Reality**: The inline welcome form and the group form after starting an item use the same currency picker and Household items / Collection cards as the regular create page. Both omit the optional icon. The handoff suggests a name and currency. When a saved amount needs a different currency, a second card shows the previous amount and asks for its replacement using the labeled inputs and primary button from [UIShowcaseView](../../design-mocks/src/views/UIShowcaseView.tsx).
- **Why**: The first group needs an explicit currency choice before creation. Purchase currency can differ from the currency of current and converted values.
- **Approved by**: user (explicit), 2026-12-16.
- **Reversion plan**: Align with the mock when it covers these first-group and price review steps.

#### 2026-05-29 — Design-system "start": blessed FieldError + dropdown policy with annotated native-`<select>` exceptions

- **Issue/PR**: #1264 / PR (this branch)
- **Mock**: The mock renders field errors as inline `<p className="text-xs text-destructive">` per field and uses the shadcn `<Select>` (`design-mocks/src/views/SettingsView.tsx`) — plus a vendored `components/ui/native-select.tsx` primitive — for dropdowns. It has no single shared field-error component.
- **Reality**: A shared `<FieldError>` (`components/FieldError.tsx`) replaces the ad-hoc `<p>` across the migrated forms (EditProfile, CreateGroup, AreaForm, SetPassword), baking in the `field-error` class + i18n resolution. Form & settings dropdowns use the shadcn `<Select>`; an ESLint `no-restricted-syntax` guard bans raw native `<select>`. Six **utility** native `<select>`s (bulk-move bars on Files/Commodities lists, the mobile category-tile collapse in `CategoryTiles`, the Tags list sort, the file-edit + per-file-upload category pickers) are kept native — they have `selectOption`-based test coverage and native semantics are intentional there — each annotated with an inline `eslint-disable-next-line` + reason. We did **not** port the mock's `native-select.tsx` primitive (those raw selects stay ad-hoc pending a later pass).
- **Why**: #1264 is largely satisfied by the React rewrite (#1397); this is the roadmap's "#1264 start" slice (per #1651). Extracting `<FieldError>` is invisible visually but removes n copies of the same markup. The dropdown guard makes every remaining native `<select>` a conscious, documented choice ("pick one and stick with it") without a risky sweep of tested utility selectors. Converting those six is a deferred follow-up.
- **Approved by**: user (explicit) — chose scope "Roadmap «start»" + approach "primitives-direct + FieldError" when offered the options.
- **Reversion plan**: Permanent for `<FieldError>` + the lint guard. The six annotated native selectors are the explicit backlog: migrate them to `<Select>` (or a ported `native-select` primitive) and drop the disable comments in the post-launch design-system "finish" pass.
- **Resolved**: 2026-11-27, PR #2972 — back to 1:1 for the six native selects: they render through `components/ui/native-select.tsx`, ported from the mock, and no `eslint-disable` remains outside the primitive. The port adds a `wrapperClassName` prop, since the mock's wrapper is `w-fit` and four of the six fill their row. `<FieldError>` and the lint guard stay as described.

#### 2026-05-29 — Two intentional IconPicker components (popover vs. inline grid) kept separate

- **Issue/PR**: #1264 / PR (this branch)
- **Mock**: Location/area dialogs (`design-mocks/src/components/LocationDialog.tsx`, `AreaDialog.tsx`) render an inline emoji grid. The group surface is a different composition.
- **Reality**: Two components share the name `IconPicker` — `components/groups/IconPicker.tsx` (Popover + category tabs, sourced from `features/group/icons.ts`) and `components/locations/IconPicker.tsx` (inline grid, palette via prop). They are **not** merged: the audit for #1264 flagged a "name collision", but the two are genuinely distinct UX with different data sources and a11y trade-offs. Resolved by documenting (cross-ref comments in both files + a forms.md table) which to use, rather than collapsing them into one `mode`-switching component.
- **Why**: Merging would either bloat one component with a popover/inline `mode` switch (poor cohesion) or break mock fidelity (the dialogs want the inline grid; the group form wants the space-saving popover). The folder paths already disambiguate the imports.
- **Approved by**: agent-suggested — judgment call within the #1264 "dedup IconPicker" scope item; surfaced to the user as "not duplicates → document, don't merge".
- **Reversion plan**: Permanent unless the upstream mock unifies the two surfaces.

#### 2026-11-25 — Item purchase step: purchase date and prices are never required

- **Issue/PR**: #2813 / #2836
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) L1158-L1161 marks Purchase Date required for a non-draft item, with the hint "Required for non-draft items"; the Purchase Price hint reads "Original purchase currency".
- **Reality**: `frontend/src/components/items/CommodityFormDialog.tsx` drops the asterisk and `aria-required` from Purchase date and Original price on every item. Purchase date carries the hint "Leave blank if you don't know it." and Original price "Leave blank if you don't know it; enter 0 if it was free." The in-place edit form (`CommodityEditForm.tsx`) shows the same two hints. A blank field is saved as unknown and "0" as a known zero. The foreign-currency banner and its "converted price or current value" rule apply only when the purchase price is known.
- **Why**: A reviewed item may have an unknown purchase date or price (a gift, an inherited object), and unknown is distinct from zero. The hints tell the user how to record each case.
- **Approved by**: user (explicit) — pre-approved for #2813 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` updates the purchase step.

#### 2026-12-18 — Add item field errors are read with their field, not as alerts

- **Issue/PR**: #3397
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) L106–L113 draws each field error as `<p role="alert">` with an `AlertCircle` icon.
- **Reality**: `frontend/src/components/items/CommodityFormDialog.tsx` renders every field error of the Add item and edit item dialog with the shared `FieldError`, and the field points at it with `aria-describedby`; a URL row points at its own error. `BrandModelFields`, `SellerField` and `LocationAreaFields`, which the dialog and the item's edit form share, do the same. A failed Continue, **Add item** or **Save changes** puts the focus on the first field with an error, in the order the step shows them, opening its step first. The error line looks as before: `text-xs text-destructive`, without the mock's icon.
- **Why**: An alert is read the moment it shows. With validation on blur, leaving an empty Name read "Name is required." instead of the next field, and a failed save read the last alert ("Pick a type.") while the focus was on Name. Linked errors are read with the field that has the focus, as in every other form.
- **Approved by**: owner (explicit), 2026-12-18, instruction to finish #3397/#3398 without further questions
- **Reversion plan**: Permanent, unless `inventario-design` drops the alert role from its field errors.

#### 2026-11-27 — Send for service dialog: cost amount and currency

- **Issue/PR**: #2909
- **Mock**: The mock has no service dialog. Its money field is the purchase price row of [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) (L1173–L1195): one label, the amount with the currency symbol inside, and the `compact` `CurrencyCombobox` beside it.
- **Reality**: `frontend/src/components/services/SendForServiceDialog.tsx` draws the cost as that row: the "Cost (optional)" label, the amount with the symbol of the picked currency inside, and the `compact` `CurrencyCombobox` named "Currency". The picker starts on the group currency, and the currency is saved only with an amount. Each part shows its own `FieldError` under the row.
- **Why**: Not present in mock. #2909 asks for the currency picker every other currency field uses; the row copies the mock's money field.
- **Approved by**: user (explicit) — pre-approved for #2909 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: Follow the mock if `inventario-design` adds a service dialog.

#### 2026-12-17 — Editable field surfaces and price prefixes

- **Issue/PR**: #3261, #3262
- **Mock**: [UI Showcase](../../design-mocks/src/views/UIShowcaseView.tsx) uses transparent controls with a faint border. [ItemDetail](../../design-mocks/src/components/ItemDetail.tsx) pairs the purchase amounts in two columns.
- **Reality**: Shared text, numeric, select and multiline controls use field surface and border tokens. Read-only text has a dashed boundary and muted fill. Disabled controls have a muted fill and reduced opacity. The editor stacks price fields on small screens and centers each currency symbol within its own input.
- **Why**: Inputs stay recognizable in either theme. Wrapped help and validation messages no longer shift a neighboring prefix.
- **Approved by**: user (explicit) for #3247
- **Reversion plan**: Adopt equivalent mock tokens when available and retain coverage for long currency codes and narrow screens.

### Auth & Profile

#### 2026-12-18 — No placeholder in the sign-in password fields

- **Issue/PR**: #3399
- **Mock**: [AuthView](../../design-mocks/src/views/AuthView.tsx) gives the sign-in password field the placeholder "••••••••".
- **Reality**: The password fields of the sign-in page (`frontend/src/pages/auth/LoginPage.tsx`) and of the back-office sign-in (`frontend/src/pages/backoffice/BackofficeLoginPage.tsx`) have no placeholder, so an empty field shows only its lock icon and the eye button. The **Password** label above names the field. The other password fields keep their placeholders, which are words ("At least 8 characters", "Repeat your password"), not dots.
- **Why**: VoiceOver reads the empty field as "8 characters", a value that is not there. A placeholder cannot be hidden from a screen reader alone.
- **Approved by**: owner (explicit), 2026-12-18, instruction to finish #3399 without further questions
- **Reversion plan**: Permanent; the upstream mock can drop the placeholder too.

#### 2026-12-18 — "Service status" link under the sign-in screens

- **Issue/PR**: #2150
- **Mock**: [AuthView](../../design-mocks/src/views/AuthView.tsx) ends the sign-in form with "Don't have an account? Create one" and the sign-up form with "Already have an account? Sign in". No auth screen links outside the app.
- **Reality**: When the operator sets a status page (`--status-page-url`, served as `status_page_url` on the public `/feature-flags`), `frontend/src/components/auth/StatusPageLink.tsx`, rendered by `AuthLayout` under the content of every screen that uses it (sign-in, sign-up, forgot and reset password, email verification, a new verification link, magic link, invitation), shows a centered **Service status** link 24 px (`mt-6`) below the page content. It uses the style of the mock's **Forgot password?** link (`text-xs text-muted-foreground hover:text-foreground transition-colors`) with a trailing Lucide `ExternalLink` icon (`size-3`), opens in a new tab with `rel="noopener noreferrer"`, and its accessible name ends in "(opens in a new tab)". Without a status page, or while the flags load or after they fail, nothing renders and the screens match the mock. The back-office sign-in has its own layout and no link.
- **Why**: not present in mock. #2150: a user who cannot sign in has no way to tell whether the server is down. A small secondary link under the form reads as help, like the mock's other secondary links, and does not compete with the form.
- **Approved by**: user (explicit), 2026-12-18.
- **Reversion plan**: Reconcile if the upstream mock adds a status or help link to the auth screens.

#### 2026-12-17 — A new verification link from the verify page and from the sign-in error

- **Issue/PR**: #3343 / PR #3349
- **Mock**: [AuthView](../../design-mocks/src/views/AuthView.tsx) `VerifyEmailScreen` gives the expired state a primary **Request new link** button that leads nowhere, and the invalid state a primary **Back to sign in** button. The mock has no page that asks for a new verification link, and its sign-in form has no error state.
- **Reality**: The expired and the invalid state of `frontend/src/pages/auth/VerifyEmailPage.tsx` both show a full-width primary **Request new link** button with an `ArrowRight` icon above the existing **Back to sign in** text link. It opens `/resend-verification` (`frontend/src/pages/auth/ResendVerificationPage.tsx`), which copies the mock's forgot-password form: a **Back to sign in** link with `ArrowLeft`, the title "Get a new verification link", a muted subtitle, the Email field with the `Mail` icon and a full-width **Send link** button. A sent request shows the anatomy of the mock's `ForgotPasswordSent`: the `Mail` icon in a `bg-primary/10` circle, "Check your email", one neutral sentence naming the address in `font-medium text-foreground` ("If an account with the address … waits for its confirmation, we sent a new link to it. The link is valid for 24 hours."), the muted "Didn't get the email?" box with an outline **Send it again** button, and **Back to sign in**. A 429 shows a destructive `Alert`, "Too many requests from your network. Try again in an hour.", and any other failure a generic translated one. On `/login`, when sign-in is refused because the account is not active, the destructive `Alert` under the password field reads "This account is not active. It may still wait for its email confirmation or for an administrator, or an administrator deactivated it." and ends with an underlined link, **Send a new verification link**, that opens the same page with the address filled in. The sign-in form itself is unchanged.
- **Why**: not present in mock. #3343: an expired link was a dead end for an account that signed up without approval, and the docs promised a way to get a new link from the sign-in page. The server answers every address the same way, so the page shows one neutral confirmation, and sign-in already refuses every inactive account with the same answer, so the link appears for all of them.
- **Approved by**: user (explicit), 2026-12-17, for #3349.
- **Reversion plan**: Follow the mock when it draws a page for a new verification link or a sign-in error state.

#### 2026-12-17 — Sign-up form on phones and localized sign-up outcomes

- **Issue/PR**: #3290, #3291
- **Mock**: [AuthView](../../design-mocks/src/views/AuthView.tsx) puts the consent text in the shadcn `Label`, a flex row, and keeps **Create account** on one line. Its success screen after sign-up always reads "Check your email", and the verified screen's **Continue to app** opens the sign-in form.
- **Reality**: The consent label is a block of prose, so the sentence and both links wrap and stay separate focus stops. The form column can shrink to the screen, and **Create account** wraps at large text sizes. The sign-up success screen takes its copy from the server's `status`: **Check your email** with the verification step, **Waiting for approval** for a server that approves accounts, or **Account created** after an invitation. An unknown status keeps the server's message. The verified screen has a separate title for an address confirmed earlier, and its button reads **Sign in**.
- **Why**: In Russian the consent row outgrew a 360 px screen. The server's English message reached Czech and Russian screens. The button label has to name where it leads.
- **Approved by**: user (explicit), 2026-12-17, for the P2 acceptance criteria using the existing visual language.
- **Reversion plan**: Reconcile when the mock covers phone widths and the other sign-up outcomes.

#### 2026-12-17 — The password hint states the server's rule

- **Issue/PR**: #3355 / #3365; rule changed 2026-12-18
- **Mock**: [AuthView](../../design-mocks/src/views/AuthView.tsx) puts "Use 8+ characters with letters and numbers" under the strength bars of the sign-up password.
- **Reality**: `frontend/src/components/auth/PasswordStrengthMeter.tsx`, on the sign-up, password reset, change password and set password forms, shows "Use at least 8 characters. A few unrelated words are easy to remember and hard to guess." under an empty field. A form shows one `FieldError` when a password has fewer than 8 or more than 256 characters, or when the server refuses it as common, personal or a pattern. The layout is unchanged.
- **Why**: The server's rule (`models.ValidatePassword` in `go/models/password_rule.go`) is 8 to 256 characters of any kind that are not a common password, the account's email or name, or a simple pattern; it does not ask for letters and numbers. The mock's copy reads as a requirement for letters and numbers that the server does not have.
- **Approved by**: user (explicit), 2026-12-17; the rule itself, 2026-12-18.
- **Reversion plan**: Permanent while the server keeps the rule; the upstream mock can take the same copy.

#### 2026-11-26 — Profile plan badge, Upgrade link and `/plans` page hidden when plans are off

- **Issue/PR**: #1389 / #2923
- **Mock**: [`design-mocks/src/views/UserProfileView.tsx`](../../design-mocks/src/views/UserProfileView.tsx) (L93–L97) shows an outline "Free plan" badge and an outline **Upgrade** button beside the avatar; the button opens [`PlansView.tsx`](../../design-mocks/src/views/PlansView.tsx).
- **Reality**: With the deployment flag `plans` off (the default), `frontend/src/pages/ProfilePage.tsx` renders neither the badge nor the Upgrade link; the avatar row keeps only the avatar. `/plans` (`components/routing/PlansRoute.tsx`) redirects to the group home (`/g/<slug>` for the group in `?g=`, otherwise `/`) instead of showing its coming-soon page. With the flag on, the profile matches the mock and `/plans` is the coming-soon page as before.
- **Why**: The owner froze the plans feature; self-hosted installs must not show it. The redirect goes to the group home rather than the previous page: nothing links to `/plans` with the flag off, so a visit comes from an old link and usually has no previous page in the app.
- **Approved by**: user (explicit) — pre-approved for #1389 by the owner's decision of 2026-11-26 to hide the frozen plans feature behind a deployment flag that is off by default; the redirect target was agent-suggested and accepted in the review of #2923.
- **Reversion plan**: Back to the mock when the owner unfreezes plans and deployments turn the flag on.

#### 2026-11-24 — A third sign-in button for the operator's OpenID Connect provider

- **Issue/PR**: #2786 / PR (pending)
- **Mock**: [`design-mocks/src/views/AuthView.tsx`](../../design-mocks/src/views/AuthView.tsx) (the "or continue with" block) shows exactly two outline buttons, Google and GitHub, in a two-column grid. Settings has no Connected accounts mock.
- **Reality**: `frontend/src/components/auth/OAuthRow.tsx` also renders an `oidc` button when the server lists that provider. It is the same outline `Button` with the label the operator configured (for example "Authelia") and the Lucide `KeyRound` icon, since the brand is unknown. The grid rule is unchanged (one column for one provider, two for more), so with all three providers the OpenID Connect button sits alone on a second row. `ConnectedAccountsCard` uses the same icon for the `oidc` row.
- **Why**: not present in mock — the mock predates sign-in with a self-hosted OpenID Connect provider (#2786). Closest pattern: the existing provider button, with a Lucide icon in place of the brand glyph (`devdocs/frontend/icons.md`).
- **Approved by**: user (explicit) — asked for the OpenID Connect provider in #2786.
- **Reversion plan**: Reconcile if the upstream mock adds a generic single sign-on button or a three-provider layout.

#### 2026-11-24 — Edit profile "Photo" section gains a "Remove photo" link and lists WebP

- **Issue/PR**: #1382 / PR (pending)
- **Mock**: [`design-mocks/src/views/EditProfileView.tsx`](../../design-mocks/src/views/EditProfileView.tsx) (the "Photo" `Section`) draws the 64px tile with a hover camera overlay, one outline "Upload photo" button and the hint "JPG or PNG, max 2 MB". There is no way to remove a photo.
- **Reality**: `ProfilePhotoSection` in `frontend/src/pages/EditProfilePage.tsx` keeps that anatomy (tile, camera overlay, outline button, hint) and adds a small destructive text link, "Remove photo", under the hint once a photo is set; it asks for confirmation through `useConfirm`. The hint reads "JPG, PNG or WebP, max 2 MB".
- **Why**: #1382 accepts WebP uploads and requires that removing the photo falls back to the initials, which needs a control the mock does not draw.
- **Approved by**: user (explicit) — pre-approved for #1382 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Reconcile if the upstream mock adds a remove control or changes the hint.

#### 2026-11-24 — Edit profile "Photo" section sits in a card, and its button follows the upload state

- **Issue/PR**: #1382 / PR (pending)
- **Mock**: [`design-mocks/src/views/EditProfileView.tsx`](../../design-mocks/src/views/EditProfileView.tsx) lays the sections out flat, title column on the left, separated by `<Separator />`. The button always reads "Upload photo".
- **Reality**: The section uses the same title-column layout inside a `rounded-xl border bg-card p-5` card, like the profile and password forms already on `/profile/edit`. The button reads "Change photo" once a photo is set and "Uploading…" while an upload runs, and the tile shows the chosen file until the server answers. The camera overlay also appears on keyboard focus (`focus-visible:opacity-100`), not only on hover.
- **Why**: Agent-suggested. The page already draws its forms as cards, and a flat section above them would look like a different page. The button labels and the preview tell the user what the button will do and that something is happening; the focus rule makes the overlay usable without a mouse.
- **Approved by**: agent-suggested (listed in the #1382 PR for review)
- **Reversion plan**: Drop the card if `/profile/edit` moves to the mock's flat layout.

#### 2026-11-24 — Avatars show the profile photo where the mock draws initials

- **Issue/PR**: #1382 / PR (pending)
- **Mock**: Every avatar in the mock is an initials tile: the sidebar user menu ([`AppSidebar.tsx`](../../design-mocks/src/components/AppSidebar.tsx)), the account card in [`SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx), the identity card in [`UserProfileView.tsx`](../../design-mocks/src/views/UserProfileView.tsx) and the member rows in [`MembersView.tsx`](../../design-mocks/src/views/MembersView.tsx).
- **Reality**: All of them render `frontend/src/components/UserAvatar.tsx` (the vendored shadcn `Avatar`). It shows the user's photo, cropped to the tile's shape, and the initials tile when there is no photo or it fails to load. The admin user detail and admin group membership editor use it too, with the photo URL the admin API signs for the operator (#2894). The initials follow one rule everywhere: the first letters of the first two words of the name, else the first letter of the email.
- **Why**: #1382 adds profile photos and asks for them wherever a user is drawn. The mock's initials are the no-photo state.
- **Approved by**: user (explicit) — pre-approved for #1382 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Permanent.

### Layout & Page chrome

#### 2026-12-17 — Narrow page headers and item filters

- **Issue/PR**: #3248, #3249, #3250, #3253, #3276, #3277, #3280, #3284
- **Mock**: [ItemsPanel](../../design-mocks/src/components/ItemsPanel.tsx) presents filters inline. The desktop layout assumes room for actions beside the page title.
- **Reality**: Headers wrap actions before the title loses space. Phone inventory pages avoid a second horizontal inset. Below 640px the shared browser puts filters and sorting behind a disclosure, leaving search, clear and view controls reachable. Files uses the picker's short search hint with the full description as its accessible name. Inbox and warranty tabs wrap. Report rows stack the badge below the item on narrow containers.
- **Why**: At 320px translated actions overlapped the heading and several rows of controls pushed the first item off the screen.
- **Approved by**: user (explicit) for #3247, retaining the existing visual language.
- **Reversion plan**: Reconcile when the mock covers short and narrow translated layouts.


#### 2026-05-25 — Canonical page widths + PageHeader: two named tokens (narrow / wide) instead of the mock's case-by-case max-w-\*

- **Issue/PR**: #1889 / PR #1895
- **Mock**: Every view in `design-mocks/src/views/` rolls its own outer wrapper — `max-w-2xl` (`TagsView`, `GroupSettingsView`), `max-w-3xl` (`UserProfileView`, `MembersView`, admin/`UserDetailView`, admin/`GroupDetailView`), `max-w-4xl` (`SettingsView`, `WarrantiesView`, `BackupView`, `PlansView`, admin/`TenantsView`, admin/`GroupsView`, admin/`TenantDetailView`), `max-w-5xl` (`DashboardView`, `ItemsView`, `FileBrowserView`), with each page's H1 picking its own size + tracking too (`text-3xl scroll-m-20 tracking-tight` for list pages, `text-2xl tracking-tight` for detail pages, plus a few `text-2xl font-semibold` no-tracking outliers). There is no shared layout primitive in the mock — every view is self-contained.
- **Reality**: `frontend/src/components/ui/page.tsx` introduces `<Page width="narrow" | "wide" | "full">` + `<PageHeader size="page" | "detail">`. `narrow` = 48rem / 768px (`--container-page-narrow`), `wide` = 80rem / 1280px (`--container-page-wide`), `full` = no max-width. Width tokens live in `frontend/src/index.css` (`@theme { --container-page-narrow / --container-page-wide; }`). Every top-level route now composes with one of the three; ad-hoc `max-w-*` literals on top-level wrappers are forbidden by the convention guard at `frontend/src/pages/__tests__/page-layout-tokens.test.ts`. The UIShowcasePage gains a "Page" tab enumerating the canonical variants for design + dev review.
- **Why**: User-driven UX request — issue #1889 calls out that walking through routes produces an inconsistent "envelope" rhythm (Warranties vs. Lent Out is the cited example) and asks for "a small, named set of layout widths and apply them consistently". Standardising on 2+1 named widths (and a single PageHeader shape) eliminates the per-page-author drift the mock didn't lock down, while preserving the narrow-vs-wide distinction the mock implicitly used. The tokens sit slightly wider than the most-common mock widths (`wide` = 80rem vs. mock's frequent 5xl=64rem, `narrow` = 48rem vs. mock's variable 2xl/3xl) — chosen from the issue's recommended ranges of "~720–800px narrow" / "~1200–1280px wide" to give data-heavy pages more room before the next mock sync. List pages stick with the mock's `scroll-m-20 text-3xl font-semibold tracking-tight`; detail pages stick with `text-2xl font-semibold tracking-tight`.
- **Approved by**: user (explicit) — issue body specifies the named-tokens approach and the canonical PageHeader requirement, plus a lint guard.
- **Reversion plan**: Permanent. If the upstream mock ever ships its own layout primitive, swap the token values to match and drop this entry. Pages requesting an exemption (centered error/auth/empty-state cards, print pages) are listed in the convention guard's `SPECIAL_PURPOSE_PAGES` allow list — those stay bespoke by design.

### Settings & Preferences

#### 2026-12-20 — Group settings: scan documents from other systems

- **Issue/PR**: #3425
- **Mock**: GroupSettingsView has no scanning preference for external deliveries. UIShowcaseView shows a labeled Switch.
- **Reality**: The AI scanning section has a labeled Switch in a Card. It appears for group admins while the group has a scan provider, is off initially, and displays a save error inline.
- **Why**: The mock has no control for putting external deliveries in the group's scan queue.
- **Approved by**: user (explicit).
- **Reversion plan**: Mirror the upstream group settings view when it includes the control.

#### 2026-12-20 — Group settings: documents from other systems

- **Issue/PR**: #3426, #3430
- **Mock**: [GroupSettingsView.tsx](../../design-mocks/src/views/GroupSettingsView.tsx) has no document delivery setup.
- **Reality**: Group settings adds **Documents from other systems** for members who can add items. Cards contain the group-restricted token action, copyable webhook parameters including `asset_id`, and token activity. The token action reuses the API token dialog. The cards, alerts, inputs, and table follow [UIShowcaseView.tsx](../../design-mocks/src/views/UIShowcaseView.tsx).
- **Why**: Members need the group's exact URL and request parameters together with a token for that group.
- **Approved by**: user (explicit) on 2026-12-20.
- **Reversion plan**: Follow the mock when it includes document delivery setup.

#### 2026-12-13 — AI provider form: model suggestions and API key field

- **Issue/PR**: #3241
- **Mock**: the mocks have no AI provider form (see the group AI section entry below and the back office tenant AI tab entry).
- **Reality**: in `frontend/src/components/ai-vision/AIVisionSettingsForm.tsx` the **Model** field is a `SuggestInput` (`frontend/src/components/SuggestInput.tsx`, shared with `BrandInput`): a text input with a bordered list under it of the models **Load models** found. The whole list shows while the field is empty or holds a listed model; typing narrows it. The **API key** field is a text input drawn with dots (`-webkit-text-security: disc`) that asks password managers to skip it.
- **Why**: the model field used a `<datalist>`, and with the API key as a password field, browsers with a password manager took the form for a login and showed saved logins in place of the models.
- **Approved by**: user (explicit) — the 2026-12-13 report that the model list did not show and saved passwords did
- **Reversion plan**: Permanent while the form keeps a model list and an API key field.

#### 2026-12-13 — Group settings: AI section

- **Issue/PR**: #3169
- **Mock**: the group settings of [`design-mocks/src/views/GroupSettingsView.tsx`](../../design-mocks/src/views/GroupSettingsView.tsx) have no AI section; the mock has no per-group AI setting.
- **Reality**: `frontend/src/pages/groups/GroupSettingsPage.tsx` adds an **AI** entry (`Sparkles` icon) after **Sections** in the left rail, shown to admins and owners only. It renders `frontend/src/components/groups/GroupAISection.tsx`: a title and a muted subtitle, an `Alert` saying what a scan in the group uses now, then the form the back office's tenant AI tab uses (`AIVisionSettingsForm`): a `RadioGroup` of three modes (Use the organization's setting, Use this group's own providers, Off) in a bordered card, and in custom mode the ordered provider list with kind, model (with **Load models**), API key, endpoint and effort fields, **Test**, move and remove buttons, **Add provider**, **Discard** and **Save**. When the organization does not let groups choose, a muted line says so in place of the form.
- **Why**: not present in mock. #3169 asks for a group level that overrides the tenant's AI setting, set by the group's admin. Reusing the back office form keeps one editor for both levels.
- **Approved by**: user (explicit) — the 2026-12-13 request for a group level, set by the group admin, off until the organization allows it
- **Reversion plan**: Follow the mock if `inventario-design` draws a group AI setting; otherwise permanent.

#### 2026-11-27 — Storage card: what the usage counts

- **Issue/PR**: #2896 / PR #2975
- **Mock**: [`design-mocks/src/views/SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx) (Data & Storage) shows "Storage used", the amount of the quota, the bar and one muted line, "97.6 MB available on free plan". It does not say what the number counts.
- **Reality**: `frontend/src/features/storage/StorageCard.tsx` adds a muted `text-xs` line under the usage and the breakdown: "Counts each file at the size it was uploaded. The thumbnails made for photos are not counted."
- **Why**: The usage sums the size of the uploaded files. The three JPEG thumbnails rendered for each JPEG and PNG upload are stored apart with no file row, so neither the card nor the storage quota reminders count them. The issue asks for the usage to include them or for the card to say it counts originals only; counting them would need their sizes stored and a backfill over every existing thumbnail, so the card says what it counts.
- **Approved by**: user (explicit) — pre-approved for #2896 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: Remove the line if the usage starts counting thumbnails, or follow the mock if `inventario-design` words the card's scope.

#### 2026-11-26 — Account: "Download my data" card and the delete dialog's link to it

- **Issue/PR**: #2177 / PR #2925 (backend), UI PR stacked on it
- **Mock**: [`design-mocks/src/views/SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx) `AccountSection` (L125–L160) has the profile card and the name, email and member-since rows only. The closest surface is `DataSection` (L403–L452): a `rounded-xl border` card, a `divide-y` list card, and outline small buttons with a `Download` icon, "Export data (JSON)" and "Export data (CSV)". The mock's danger zone (L388–L397, in `PrivacySection`) is a sentence and a button; it has no delete-account dialog.
- **Reality**: `frontend/src/components/settings/PersonalDataExportCard.tsx` renders a `rounded-xl border p-4` card in Account settings between the account rows and the danger zone, with the `DataSection` anatomy: title "Download my data", a description that states the content, the `.tar.gz` format, the once-a-day limit, the retention in days and that it cannot be restored, and an outline small **Request a copy** button with the `Download` icon. While the daily limit holds the button is disabled and a muted line gives the date and time of the next allowed request. Below, a `divide-y` list card has one row per copy: "Requested {date}", a status `Badge` (outline with a spinner for waiting and preparing, secondary for ready, destructive for failed) and a muted line with the size and deletion date, the preparing note or the failure note; a ready row has an outline small **Download** button. The list polls every 5 seconds while a copy requested in the last two hours is being prepared, and a visually hidden polite live region announces a copy that becomes ready or fails. When the next allowed time comes, the button is enabled again and the list reloads. A download refused because the copy expired (404) or is not finished (409) reloads the list and says which in a toast. In the delete-account dialog the body no longer says "Export or back up anything first"; a line under the header asks "Want to keep a copy of your data?" with a link-variant button **Download my data first**, which closes the dialog, scrolls to the card and focuses its button.
- **Why**: not present in mock. The issue asks for a start button with the daily limit explained, a list of finished exports with size, expiry and download link, in-progress and failed states, and a delete-account dialog that points to the button. The card reuses the `DataSection` export button and list card rather than inventing a new pattern. Agent-suggested: placing the card in Account rather than Privacy & security, the 5-second polling and its two-hour cutoff, announcing a failed copy as well as a ready one, disabling the button with the next allowed time instead of answering the click with 429, and the scroll-and-focus behavior of the dialog link.
- **Approved by**: user (explicit) — pre-approved for #2177 by the owner's decisions comment of 2026-11-26; the agent-suggested parts are listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` adds a personal data export surface; otherwise permanent.

#### 2026-11-26 — Failed background jobs card in the group settings

- **Issue/PR**: #1307
- **Mock**: [`design-mocks/src/views/GroupSettingsView.tsx`](../../design-mocks/src/views/GroupSettingsView.tsx) has no list of background jobs; its Data card (L134–L156) holds the Members and Backup & Restore rows only.
- **Reality**: For admins and owners, the Data & storage section ends with `frontend/src/components/groups/FailedJobsCard.tsx`, a bordered card with a title, a subtitle and a `divide-y` list of the group's failed jobs, newest first. Each row has an outline `Badge` with the job type, the job's title, a muted line with the failure time and the attempt count, the last error in the destructive color (up to three lines; an intake scan's error code reads as the sentence the Inbox uses), and an outline **Retry** button (`RotateCcw` icon) for a type that can run again, or a muted note that says what to do instead: start a new restore or a new currency change, which an operator can dismiss. Nothing failed shows the empty-state block with a `CircleCheck` icon. The card lists the 50 newest and says how many more there are. Members without the admin role do not get the card.
- **Why**: not present in mock. The owner decision on #1307 gives group admins their group's failed jobs with a Retry button in the group settings; the card follows the Sections card anatomy and the empty-state block of the admin lists. The what-to-do-instead note is the owner's decision in the review of #2938. The 50-row cap with the count note and leaving the card out (rather than disabling it) for other roles are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #1307 by the owner's decisions of 2026-11-26, the note by the review of 2026-11-26; the row cap and leaving the card out for other roles agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws the card; otherwise permanent.

#### 2026-11-26 — Group settings "Plan & quota" card is a "Usage" card when plans are off

- **Issue/PR**: #1389 / #2923
- **Mock**: [`design-mocks/src/views/GroupSettingsView.tsx`](../../design-mocks/src/views/GroupSettingsView.tsx) (L31–L79) shows the Plan card: a `Zap` tile, "Pro Plan" with an **Active** badge, "Owner: …", an outline **Upgrade** button, three chips in the "9 / 500" form, and an info banner about the owner's subscription. [`design-mocks/src/views/SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx) (L138) puts a secondary "Free plan" badge under the name on the account card.
- **Reality**: With the deployment flag `plans` off (the default), `frontend/src/components/groups/PlanCard.tsx` renders the same card anatomy with a `Gauge` tile, the title "Usage" and the three chips showing only the current count or size (no "/ limit"); the plan name, Active badge, owner line, Upgrade button and banner are not rendered. The card shows its skeleton until the feature flags have loaded, and the skeleton has the shape of the card the flag gives: without the owner line, Upgrade button and banner when plans are off. While the flags are still loading the skeleton assumes plans are off, so only a deployment with plans on sees the card grow when it loads. The account card on Preferences (`SettingsPage.tsx`) leaves out the "Free plan" badge. With the flag on, both match the mock as before.
- **Why**: The owner froze the plans feature; self-hosted installs must not show it. Storage usage is not a plan feature and stays visible. The title is "Usage" because the card also counts items and locations, so "Storage" would not fit; the tile icon is `Gauge`; the owner line goes with the plan.
- **Approved by**: user (explicit) — pre-approved for #1389 by the owner's decision of 2026-11-26 to hide the frozen plans feature behind a deployment flag that is off by default; the title, the icon and dropping the owner line were agent-suggested and accepted in the review of #2923.
- **Reversion plan**: Back to the mock when the owner unfreezes plans and deployments turn the flag on.

#### 2026-11-26 — Sections card in the group settings

- **Issue/PR**: #1607
- **Mock**: [`design-mocks/src/views/GroupSettingsView.tsx`](../../design-mocks/src/views/GroupSettingsView.tsx) has no setting that hides parts of the app; its Notifications block (L118) is the nearest card with switches.
- **Reality**: The group settings rail gains a **Sections** entry after Info (`LayoutList` icon), and `frontend/src/components/groups/SectionsCard.tsx` renders a bordered card with a title, a subtitle and one row per section (Warranties, Maintenance and repairs, Loans, Upcoming): label, a muted description of what hiding removes, and a `Switch` that is on while the section shows. Members without the admin role see the same rows with the switches disabled and a muted note. While a save is in flight the switches show the requested state. `?section=<id>` on the settings URL opens a rail entry directly, which the hidden-section notice uses. The Notifications card leaves out the warranty alert row while the group hides warranties.
- **Why**: not present in mock. The owner decision asks for a per-group setting an admin changes for all members; the card follows the Notifications card anatomy. Read-only switches for other roles, the in-flight state, the `?section=` deep link and dropping the warranty alert row are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #1607 by the 2026-11-26 owner decision on hideable sections; read-only switches, the deep link and the warranty alert row agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws the setting; otherwise permanent.

#### 2026-11-26 — Collection set card in the group settings

- **Issue/PR**: #1607
- **Mock**: [`design-mocks/src/views/GroupSettingsView.tsx`](../../design-mocks/src/views/GroupSettingsView.tsx) has no ready-made set of item types or fields; the nearest anatomy is its bordered cards, and the confirmation follows the confirm dialog the item type delete uses.
- **Reality**: The **Sections** pane of the group settings shows `frontend/src/components/groups/CollectionSetCard.tsx` below the Sections card: a bordered card with a `Library` icon tile, a title, a subtitle, a state badge (**Not added**, **Partly added**, **Added**), the set's item types as outline badges with their icons and its custom fields as outline badges, a note on names and reuse, and for admins **Add the set** (or **Add what is missing**) and an outline **Remove the set**. A badge the group lacks (missing, or taken by a renamed set row) is muted with a dashed border, and each badge carries its state as screen-reader text and a `title` (added by the set, the group's own, not in the group, or not added because another set row has the name), so the state does not rest on color. A field that some of the set's types do not offer adds "not offered on N of the set's types" to that text, and a muted line under the lists says that some fields are not offered on all the types; the card then shows **Partly added**. `CollectionSetRemoveDialog` lists, in a scrolling body, what is deleted and what stays, each row with its kind and, for a row that stays, the reason (the group's own row, items using it with the count, Trash included, or the last type); with nothing to delete it says so and offers only **Close**. Opening it refetches the status: a muted "checking" line shows and **Remove the set** stays disabled until the fresh status arrives, and a failed check shows an error line and keeps it disabled. On confirm the dialog keeps the status it was confirmed on while it closes. Other members see the card without the buttons and a muted note. Results and failures show as toasts: the deleted rows by name, a warning naming the listed rows the server kept, and the item type and custom field limits named.
- **Why**: not present in mock. Owner decision 2 on #1607 asks for a set an admin adds and removes in the group settings, with a confirmation that lists what goes and what stays and why. Placing the card in the Sections pane, the state badge, the badge lists and the read-only view for other roles are agent-suggested. The dashed border and the state text, the check on open, the frozen dialog content and the toasts naming rows follow the #2933 review (2026-11-26), which asked that the confirmation bind what the server deletes and that the badge states not rest on color; the missing-link text and line follow the CodeRabbit review of #2933, which found the card showing **Added** while the set's fields were not on its types.
- **Approved by**: user (explicit) — pre-approved for #1607 by the 2026-11-26 owner decisions; the placement in the Sections pane, the state badge, the badge lists and the read-only view agent-suggested, listed in the PR for the owner; the review-driven parts asked for in the #2933 review.
- **Reversion plan**: Follow the mock if `inventario-design` draws the setting; otherwise permanent.

#### 2026-11-25 — Storage card: Trash bucket and note

- **Issue/PR**: #2799 / PR #2835
- **Mock**: [`design-mocks/src/views/SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx) (Data & Storage) shows used storage without a Trash share.
- **Reality**: On the storage card (Group settings → Data & storage), `frontend/src/features/storage/StoragePie.tsx` adds a **Trash** slice and legend row (warm gray `#8c8279`). When the group has bytes in Trash, `StorageCard.tsx` adds a line "N of this is in the trash. It is freed when the trash is emptied or the entries expire." with an **Open trash** link.
- **Why**: The issue asks to show the trash portion of storage so cleanup has a predictable effect. Trashed files still count toward the quota until they are purged.
- **Approved by**: user (explicit) — pre-approved for #2799 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock if `inventario-design` adds a storage breakdown with Trash.

#### 2026-11-24 — Personal API tokens: Privacy & security row, `/profile/api-tokens` page, create dialog with one-time reveal

- **Issue/PR**: #2808 / PR (pending)
- **Mock**: [`design-mocks/src/views/SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx) `PrivacySection` has three rows (Two-factor authentication, Active sessions, Login history) and the danger zone. The mock has no API tokens surface at all: no row, no list page, no create dialog.
- **Reality**: `frontend/src/pages/SettingsPage.tsx` adds a fourth `PrivacyRow` ("API tokens", `privacy-row-apiTokens`) under Login history, with an "N active" badge that counts unexpired tokens. It links to `frontend/src/pages/ApiTokensPage.tsx` at `/profile/api-tokens`, which copies the `SessionsPage` shape: `Page width="narrow"`, `PageHeader size="detail"` with the back link to Privacy & security, an action card with a `bg-primary/10` icon tile and a "New token" button, then one `rounded-xl border bg-card p-4` card per token (name, scope badge, destructive "Expired" badge, display prefix, group or "All your groups", last used or "Never used", expiry or "No expiry", created time, Revoke) and a confirm `Dialog` for revoke. `frontend/src/components/settings/CreateAPITokenDialog.tsx` is a shadcn `Dialog` with a name `Input`, a scope `RadioGroup` (bordered option cards, as in the showcase), a group `Select` and an expiry `Select`. When the account has a password it asks for it, and when MFA is active it asks for a TOTP or backup code with the same toggle as `MFADisableDialog`. On success the dialog switches to the reveal step: a warning `Alert`, a read-only monospace `Input` holding the token, an icon copy button and Done. While the token is shown, a click outside the dialog does not close it.
- **Why**: not present in mock. Composition falls back to the `SessionsPage` / `LoginHistoryPage` convention for `/profile/*` pages and to [`UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) for Dialog, RadioGroup, Select, Badge and Alert. The issue asks for name, optional expiry, scope, optional group, a one-time reveal, a list with last-used time, and revoke. These parts go beyond the issue text and are agent-suggested: expiry is a preset `Select` (30 days, 90 days, 1 year, no expiry; default 90 days) rather than a date picker; creating a token asks for the current password and the second factor; the Settings row shows an active-token badge; the reveal step cannot be dismissed by an outside click; the create and revoke buttons are disabled with an explanation while impersonating, matching the server's 403.
- **Approved by**: user (explicit) — pre-approved for #2808 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Reconcile when the upstream mock adds an API tokens surface: match its row, page and dialog anatomy and drop whatever this entry lists that the mock does not keep.

#### 2026-12-20 — Delivery-only API tokens

- **Issue/PR**: #3424
- **Mock**: The API tokens form and list are absent from [SettingsView.tsx](../../design-mocks/src/views/SettingsView.tsx). The radio group, group picker, and badges use the primitives from [UIShowcaseView.tsx](../../design-mocks/src/views/UIShowcaseView.tsx).
- **Reality**: The create form adds **Deliver documents only** to the existing scope radio group, requires a single group, and shows the scope in the existing list badge.
- **Why**: Paperless only needs to deliver documents. The form exposes that scope and identifies the group to which it can deliver.
- **Approved by**: user (explicit) — the requested form and list changes in #3424.
- **Reversion plan**: Reconcile the form and list against the upstream mock when it includes API tokens.

#### 2026-05-26 — Personal Preferences lands on Account, not Appearance

- **Issue/PR**: #1888 / PR (pending)
- **Mock**: [`design-mocks/src/views/SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx) L41 initialises `useState<SettingsSection>("appearance")` — opening the Preferences view lands on the Appearance tab.
- **Reality**: `frontend/src/pages/SettingsPage.tsx` initialises `useState<SectionId>("account")` so `/settings` lands on Account. All other sub-tabs (Appearance, Notifications, Privacy, Help) remain siblings reachable via the nav rail.
- **Why**: User-driven UX correction. Appearance is a low-traffic settings area (theme / density / locale). The high-traffic surfaces under Preferences — email, password, MFA, default group, profile — all live in Account, which is what most users open Preferences to find or change.
- **Approved by**: user (explicit) — issue #1888 ("Personal Preferences: default landing tab should be Account, not Appearance").
- **Reversion plan**: Permanent unless the upstream mock flips its own default. The change is a single-line `useState` initialiser — trivial to reconcile if the mock catches up.

#### 2026-05-08 — "Migrate currency…" CTA + 4-step wizard dialog

- **Issue/PR**: #1553 / PR #1604
- **Mock**: [`design-mocks/src/views/GroupSettingsView.tsx`](../../design-mocks/src/views/GroupSettingsView.tsx) shows "Default currency" as a single `<CurrencyCombobox>` row with a "Save changes" button. No reprice/migrate button, no wizard dialog.
- **Reality**: The currency input is read-only (immutable per BE contract since #1550) and gains an outlined "Migrate currency…" button to its right (admins only, disabled while a migration is in flight). Clicking opens `MigrateCurrencyDialog` — a 4-step wizard (target → rate → preview → confirm) built on shadcn/ui `Dialog` + the existing `CurrencyCombobox`. Step indicator follows the `WizardSteps` pattern from `ExportNewPage`, primitives all live in [`UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx).
- **Why**: Not present in mock. The currency-migration feature is the entire point of issue #1553; the mock predates epic #202. Reused the export wizard's step layout for visual coherence inside the app rather than inventing a new wizard chrome.
- **Approved by**: user (explicit) — issue #1553 §"MigrateCurrencyDialog wizard" §5.2 spells out the four steps and the components to use.
- **Reversion plan**: Permanent. Reconcile if the upstream mock gains a `MigrateCurrencyView` or similar.

#### 2026-05-12 — Group settings keeps submenu-split while adopting mock's chevron-row pattern within sections

- **Issue/PR**: #1537 / PR #1649
- **Mock**: [`design-mocks/src/views/GroupSettingsView.tsx`](../../design-mocks/src/views/GroupSettingsView.tsx) ships a single flat page. The "Data" card (lines 134–156) wraps a `divide-y` block where each row is a `<button>` with `<Icon> <label> <ChevronRight>` — used for Members + Backup links side by side under one heading. The mock also surfaces Plan + Notifications cards as siblings, plus a Group identity card with `name + description` (no submenu, no leave-group, no storage usage).
- **Reality**: `frontend/src/pages/groups/GroupSettingsPage.tsx` keeps the four-section submenu split shipped in PR #1637 (Info / Members / Data & Storage / Management), but adopts the mock's chevron-right divide-y row pattern **inside** the existing sections rather than consolidating: the Members section renders the members link as one row in a divide-y card (leave-group panel stays as its own card below); the Data section renders the Export-data link as one row in a divide-y card with `StorageCard` retained below. Plan / Notifications cards are not rendered yet — only `// TODO(#1389)` / `// TODO(#1648)` comment-stubs sit at the top of `GroupSettingsBody`. Description field is similarly stubbed in InfoSection (`// TODO(#1647)`).
- **Why**: The submenu split is a deliberate design decision from PR #1637 (mirrors the user Preferences sub-navigation pattern + relocates the per-group Storage + Export surfaces here). Consolidating back to the mock's flat layout would walk back that decision; the better trade is to keep the section shell and adopt the mock's row-level visual language inside each section. Plan + Notifications + group description are BE-blocked (per-group plan / quota in #1389, per-group notification prefs in #1648, `description` column on LocationGroup in #1647), so the in-source `TODO`s mark the slots where those cards land once the BE arrives without inventing inert UI today.
- **Approved by**: user (explicit) — direct request to keep the submenu split (#1637) and adopt mock's chevron-row pattern within sections, with BE-blocked surfaces parked behind tracker TODOs.
- **Reversion plan**: As #1389 / #1648 / #1647 land, fill in the stubbed cards in-place (Plan card before InfoSection's form, Notifications card as its own section or alongside Info, description Textarea below the icon picker). The chevron-row pattern stays.

#### 2026-05-09 — Group settings split into Info / Members / Data & Storage / Management sub-sections

- **Mock**: [`design-mocks/src/views/GroupSettingsView.tsx`](../../design-mocks/src/views/GroupSettingsView.tsx) is a single flat page: header, then "Plan" / "Group" / "Notifications" / "Data" (members + backup links) / "Danger zone" cards stacked vertically, no sub-navigation.
- **Reality**: `frontend/src/pages/groups/GroupSettingsPage.tsx` now uses the same two-pane shell as the user Preferences page (`SettingsPage`): a left rail (Info / Members / Data & Storage / Management) + a right content pane that swaps in one section at a time. Each section owns its own card stack — Info has the identity form + currency migration, Members has the members shortcut + leave-group, Data & Storage has `<StorageCard />` + the Export-data CTA (relocated from user Preferences, where they were group-scoped surfaces masquerading as personal ones), Management has the delete-group danger zone.
- **Why**: The mock predates the storage + exports surfaces and predates the Preferences sub-navigation pattern that ships in `SettingsPage`. Keeping the group page flat while the personal page is sectioned would diverge the two settings hubs from each other for no design payoff. User explicitly asked for the same pattern ("таким же образом, как это сделано в Preferences"). Storage usage and Export data are per-group, so they belong here, not on `/settings`.
- **Approved by**: user (explicit) — directly requested the four-section layout (Info / Members / Data & Storage / Management) and the relocation of Storage + Export.
- **Reversion plan**: Permanent until/unless the upstream mock adopts the sub-navigation pattern across both settings surfaces. Reconcile if a future mock revision aligns the two.

#### 2026-05-12 — Notification preferences live on the `settings` table, not a dedicated `notification_preferences` table

- **Issue/PR**: #1373 (rolled up under #1536) / PR-A on the way (sub-issue #1643)
- **Spec**: [#1373](https://github.com/denisvmedia/inventario/issues/1373) proposes a structured `notification_preferences (user_id, category, channel, enabled)` table with a unique index per row.
- **Reality**: The new toggles persist as individual rows on the existing `settings` table (one row per `(tenant_id, user_id, name)`), using new `SettingName` constants under the `notifications.*` namespace. The structured-table approach was abandoned in favour of reusing the already-shipped, RLS-protected, JSONB-backed settings store. Defaults stay in code (`go/services/notifications/preferences.go`), so adding a new category never needs a backfill.
- **Why**: A separate table would duplicate RLS policies, registries, migrations, and indexing for a payload that is structurally `(string, bool)`. The `settings` table already supports exactly that shape (`name` → JSONB `value`). The only thing we trade is the ability to query "all users that disabled X" without a full scan — a future need we'll address with a GIN index if it materialises.
- **Approved by**: user (explicit) — confirmed during PR-A planning when picking "full BE+FE implementation".
- **Reversion plan**: If the cross-user query pattern shows up, move just the notification rows into a structured table via a one-time data migration; the SettingsObject pointer fields can stay (mark them deprecated) until the FE catches up.

#### 2026-05-16 — `Data & Storage` section is on Group Settings, not user Preferences

- **Issue/PR**: #1536 item 3 / closure PR (relocation shipped earlier in PR #1637 + PR-A sub-issue #1643)
- **Mock**: [`design-mocks/src/views/SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx) L26-L33 lists `data` as the fifth nav entry inside the per-user Preferences left rail; the `DataSection` component (L402-L451) renders storage progress + automatic-backup / cross-device-sync toggles + Export-data (JSON / CSV) buttons as a personal-settings card.
- **Reality**: `frontend/src/pages/SettingsPage.tsx` `SECTIONS` ships five entries — `account / appearance / notifications / privacy / help` — with no `data` entry. The Storage card (`<StorageCard />`) and the Export-data CTA live on `GroupSettingsPage` instead, behind the group-scoped `/g/{slug}/settings#data` route. Backup automation and cross-device sync are not implemented (no BE).
- **Why**: Storage usage and Export are strictly per-group (RLS-scoped); surfacing them on a per-user page meant rendering against an implicit "active group" fallback. Relocating them to `GroupSettingsPage` (PR #1637) keeps the data-scope contract honest and consolidates per-group surfaces in one place — matches the 2026-05-09 + 2026-05-12 Group Settings deviation entries above. Automatic backup + cross-device sync stay deferred until the plan / quota model lands (#1389) and a real backup automation feature is scoped — the mock's standalone toggles would be inert today.
- **Approved by**: user (explicit) — selected the Data-section relocation in the #1643 PR-A scope question and confirmed during the #1637 group-settings refactor.
- **Reversion plan**: Permanent for the relocation. If automatic backup / cross-device sync ship in the future, they belong on `GroupSettingsPage` for the same RLS / per-group-scope reason, not in the user Preferences left rail.

#### 2026-05-12 — User-level "Preferred currency" selector is display-only (not yet wired to formatting)

- **Issue/PR**: #1536 item 4 / PR-A (sub-issue #1643)
- **Mock**: [`design-mocks/src/views/SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx) `AppearanceSection` renders a "Currency" row with `<CurrencyCombobox>` and the description "Used for item values throughout the app".
- **Reality**: `SettingsPage` exposes the row + persists the choice to `appearance.preferred_display_currency` on the user's settings, but the value is NOT consumed by commodity / total / export formatting yet — those continue to use the per-group currency. The help text in the row reflects this: "Stored values on items keep their per-group currency — this only affects display formatting once wired (follow-up)."
- **Why**: The product's commodity-currency model is per-group and immutable post-creation (#1550 / #202). A per-user display override needs (a) a conversion path or (b) a "display-as" override that is purely cosmetic; both are non-trivial and out of PR-A scope. The selector ships now so the design-audit row exists and the storage shape is decided before any UI wires up to it.
- **Approved by**: user (explicit) — selected "include Currency selector" in the PR-A scope question, with the explicit understanding that wiring is deferred.
- **Reversion plan**: Either remove the row (if the per-user override semantics aren't worth the maintenance) or write the wiring follow-up (track as its own issue when the BE/FE team picks it up).

#### 2026-05-12 — Help & Support "Contact support" row goes to a `mailto:` while a real ticketing surface is scoped

- **Issue/PR**: #1536 item 5 / PR-A (sub-issue #1643)
- **Mock**: [`design-mocks/src/views/SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx) `HelpSection` ships a "Contact support" row with chevron — destination not specified by the mock.
- **Reality**: Renders the row as a `mailto:support@inventario.app` external link. The other rows stay in-app routes; the support row is the only `<a>` in the section.
- **Why**: A real ticketing system / contact form is a larger surface. `mailto:` is the lowest-friction stand-in that doesn't depend on an in-app destination that doesn't exist yet.
- **Approved by**: agent-suggested.
- **Reversion plan**: Swap the href for a real `/support` route or a dialog when the support surface lands.
- **Resolution**: Resolved 2026-06-06 by #1387 / PR #2014 — the static `mailto:` row was folded into the in-app feedback entry point. The "Send feedback" row was relabelled "Contact support / share feedback" and now opens the existing `FeedbackDialog` (whose "Question" type doubles as the support channel); the `mailto:` row, its i18n keys, and the `HelpSection` external-link (`<a>`) render arm were removed. No `<a>`/`mailto` remains in the section.

#### 2026-05-08 — "Currency migrations" history list inside Danger Zone

- **Issue/PR**: #1553 / PR #1604
- **Mock**: [`GroupSettingsView.tsx`](../../design-mocks/src/views/GroupSettingsView.tsx) Danger Zone contains a single "Delete group" button.
- **Reality**: Danger Zone gains a second sub-section under a thin top divider: "Currency migrations" — a paginated list (server-capped at latest 10) showing per-row `from → to` + rate + timestamps + status pill. Empty state, loading skeleton, and the row layout follow the existing `RestoreHistoryList` (`frontend/src/components/exports/RestoreHistoryList.tsx`) — same shadcn/ui `Card`-less border + `divide-y` rhythm; same `Skeleton` + empty-state copy pattern.
- **Why**: Not present in mock. Issue #1553 §"Group settings" requires the history surface; we picked the existing restores list as the closest mock-aligned pattern (since `RestoreHistoryList` itself ships in production today against `BackupView`). No undo affordance per spec.
- **Approved by**: user (explicit) — issue #1553 §"Group settings" §5.1 names the placement and the row content.
- **Reversion plan**: Permanent until the design team explicitly adds a history pattern; if it lands, this list adopts the new chrome.

#### 2026-11-24 — Help & Support "What's new" badge is hidden on builds without a release number

- **Issue/PR**: PR #2790
- **Mock**: [`design-mocks/src/views/SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx) `HelpSection` always shows a version badge (`v1.2`) on the "What's new" row.
- **Reality**: The badge shows `v<Major.Minor>` of the version the build was given (`v0.2.2` shows `v0.2`). For a build with no release number, such as `dev` (a local build), `edge` (the master image) or `pr-123` (a PR image), the row renders without the badge.
- **Why**: The version now comes from the build (PR #2790), and those builds have no release number to show. Before, every build showed the `version` from `frontend/package.json`, which no release bumped, so every release showed `v0.1`. A made-up number or `vpr` would mislead the same way.
- **Approved by**: agent-suggested-then-user-confirmed — suggested in PR #2790, confirmed by the user on 2026-11-24.
- **Reversion plan**: Permanent. If the mock gains a state for non-release builds, follow it.

#### 2026-11-24 — Help & Support gains a "Restart product tour" row

- **Issue/PR**: #2787 / PR #2816
- **Mock**: [`design-mocks/src/views/SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx) `HelpSection` lists Documentation, Keyboard shortcuts, What's new, Send feedback and Contact support. It has no tour entry; the mock's only restart control is the `RestartTourButton` in the top bar of [`design-mocks/src/App.tsx`](../../design-mocks/src/App.tsx).
- **Reality**: `HelpSection` in `frontend/src/pages/SettingsPage.tsx` has a "Restart product tour" row after Documentation, with the chrome of the other rows (label, description, arrow). It calls the same restart as the user-menu entry, through `useOnboardingTourControls()`. While the tour cannot start, the row is a disabled button and its description says why: no active group, or a window below the mobile breakpoint.
- **Why**: Not present in mock. Before #2787 the only way back into the tour was the user menu, and nothing pointed to it. The row reuses the existing Help row pattern instead of a new primitive.
- **Approved by**: user (explicit) — the Help entry is one of the decisions for #2787.
- **Reversion plan**: Permanent unless the mock adds its own tour entry; follow the mock then.

#### 2026-11-25 — Settings → Notifications gains an "Item reminders" row

- **Issue/PR**: #2805
- **Mock**: [`SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx) `NotificationsSection` lists two rows under **Reminders**: Warranty expiry and Maintenance reminders.
- **Reality**: The **Reminders** subgroup has a fourth row, **Item reminders** (`data-testid="notification-row-item-reminder"`), after Loan reminders. Same row anatomy and Switch as its neighbors; default on.
- **Why**: Item reminders (#2805) send their own emails, and every reminder category has an opt-out toggle in this section.
- **Approved by**: user (explicit) — pre-approved for #2805 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Permanent; reconcile if the upstream mock adds the row.

#### 2026-11-25 — Settings → Notifications: "Days before" field under three reminder rows

- **Issue/PR**: #2805
- **Mock**: [`SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx) `NotificationsSection` rows are a label, a description and a Switch. The Warranty expiry description states fixed lead times ("60, 30, and 7 days before").
- **Reality**: The **Warranty expiry**, **Maintenance reminders** and **Loan reminders** rows show a **Days before** field under the description (`LeadTimeField` in `frontend/src/components/settings/LeadTimeField.tsx`, `data-testid="lead-times-{warranty,maintenance,loan}"`): a small label, an `h-8` Input holding comma-separated days, a link-style **Use default (…)** button while a custom value is stored, and a hint line that turns into the validation message. It saves on blur or Enter and is disabled while the row's Switch is off. The Warranty expiry description no longer lists fixed days, and the Maintenance description mentions the overdue email.
- **Why**: Not present in mock. Lead times became per-user settings in #2805. The field reuses the Input, Label and link Button from the UIShowcase forms section and keeps the row's existing anatomy, so the Switch stays in place.
- **Approved by**: user (explicit) — pre-approved for #2805 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Permanent; reconcile if the upstream mock adds lead-time controls.

#### 2026-11-26 — Help & Support "What's new" row opens the in-app page and carries an unread dot

- **Issue/PR**: #1386 / PR #2917
- **Mock**: [`design-mocks/src/views/SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx) `HelpSection` has a "What's new" row with a `v1.2` badge and no action (L458). Neither the row nor the section nav has an unread marker.
- **Reality**: The row is a link to `/whats-new` in the same tab. While the build has a release newer than the user's `whats_new.last_seen_version` setting, a `size-2 rounded-full bg-primary` dot follows the version badge (`help-row-whatsNew-unread`) and the **Help & support** entry of the section nav (`settings-nav-help-unread`). Each dot carries sr-only text ", new release".
- **Why**: The owner's decisions of 2026-11-26 on #1386: the row links to the in-app page, and a dot on the entry is the only notice of a new release. The nav dot marks the menu that leads to the row, so the notice is visible from any section. The dot follows the status dot of [`UserProfileView.tsx`](../../design-mocks/src/views/UserProfileView.tsx) (L188) in the primary color.
- **Approved by**: user (explicit) — pre-approved for #1386 by the owner's decisions of 2026-11-26; the dot on the section nav agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws an unread marker; otherwise permanent.

#### 2026-11-26 — What's new page

- **Issue/PR**: #1386 / PR #2917
- **Mock**: No What's new page; the only What's new surface is the Help row in [`SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx).
- **Reality**: `frontend/src/pages/WhatsNewPage.tsx` at `/whats-new` uses `Page width="narrow"` and `PageHeader`. Each release is a `Card`: the `CardTitle` is an `h2` "v0.2.2", the `CardDescription` the long date, and the `CardContent` lists each section under a small semibold `h3` with a disc list. Inline code uses the muted code chip of the typography showcase, bold stays bold, and links are primary-colored and open in a new tab. The Operators section renders only for system administrators, with a muted note "Shown to system administrators only."; a release with nothing else shows other users "This release changed only how the server is installed and run." A development build shows a default `Alert` with the `Info` icon above the list, and a build without releases shows a dashed empty box.
- **Why**: not present in mock. The page, its content and the Operators rule are the owner's decisions of 2026-11-26 on #1386. The layout falls back to the `Card`, `Alert` and typography sections of [`UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) (inline code at L1339). The development-build alert, the Operators note, the "only how the server is installed" line and the empty state are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #1386 by the owner's decisions of 2026-11-26; the alert, the two notes and the empty state agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws the page.

### Navigation & App shell

#### 2026-12-19 — Sidebar sections fold with motion

- **Issue/PR**: PR #3436
- **Mock**: The [showcase](../../design-mocks/src/views/UIShowcaseView.tsx) Collapsible, vendored in [`design-mocks/src/components/ui/collapsible.tsx`](../../design-mocks/src/components/ui/collapsible.tsx), opens and closes at once. Only the [accordion](../../design-mocks/src/components/ui/accordion.tsx) animates its height (`animate-accordion-down` and `animate-accordion-up`, 200 ms ease-out). [AppSidebar](../../design-mocks/src/components/AppSidebar.tsx) has no folding sections.
- **Reality**: When the member opens or closes **Catalog** or **Group** with its label, `frontend/src/components/AppSidebar.tsx` animates the height of the rows with the tw-animate-css `animate-collapsible-down` and `animate-collapsible-up` keyframes, 200 ms ease-out, and the chevron turns in the same 200 ms. The rows are clipped only while a section opens or closes, so the focus rings of the rows show in full once it is open. A section restored open on load, one that opens for the current page and the sections the icon rail opens change at once. Under `prefers-reduced-motion: reduce` nothing moves (the animation and the clipping use `motion-safe:`, since a `motion-reduce:animate-none` loses to the `data-[state=…]` variants on specificity).
- **Why**: The owner found the folding abrupt next to the sliding panels and asked for motion.
- **Approved by**: user (explicit), 2026-12-19.
- **Reversion plan**: Follow the mock if `inventario-design` animates its Collapsible or draws folding sidebar sections.

#### 2026-12-19 — Tighter sidebar sections

- **Issue/PR**: PR #3433
- **Mock**: [AppSidebar](../../design-mocks/src/components/AppSidebar.tsx) uses the shadcn sidebar groups vendored in [`design-mocks/src/components/ui/sidebar.tsx`](../../design-mocks/src/components/ui/sidebar.tsx): `p-2` on each `SidebarGroup`, `gap-2` between groups and a 32 px `SidebarGroupLabel` with no space below it. The last row of a section ends 24 px above the next label, and two labels with no rows between them are 56 px apart.
- **Reality**: `frontend/src/components/ui/sidebar.tsx` gives `SidebarGroup` `px-2 py-1.5`, `SidebarGroupLabel` a height of `max(1.5rem, 24px)` (and the same negative margin in the icon rail), `SidebarGroupContent` `pt-1`, and centers `SidebarGroupAction` on the shorter label. `AppSidebar.tsx` has no gap between its sections. At the default density rows keep their 36 px step, the last row of a section ends 12 px above the next label, a label is 24 px tall with 4 px to its first row, and folded sections such as Catalog and Group stack 36 px apart. The rail has 16 px between its groups of icons instead of 24 px. The primitive changed, not the app's classes, because only the app sidebar uses these parts and the label height, the rail margin and the action offset depend on each other.
- **Why**: The owner found the gaps too large: the folded Catalog, Group and Personal labels read as empty space, and a section break was wider than anything else in the list. The 24 px floor keeps the labels that fold Catalog and Group a WCAG 2.5.8 target at the Cozy and Compact densities, where 1.5rem is 22.5 and 21 px.
- **Approved by**: user (explicit), 2026-12-19.
- **Reversion plan**: Follow the mock if `inventario-design` changes the spacing of its sidebar groups.

#### 2026-12-17 — Skip link to the main content

- **Issue/PR**: #3320
- **Mock**: [App](../../design-mocks/src/App.tsx) and [AppSidebar](../../design-mocks/src/components/AppSidebar.tsx) have no skip link. The first Tab stops are the sidebar's group switcher, Add item and links, then the top bar, about 20 on the Items page before its search box.
- **Reality**: `frontend/src/components/SkipLink.tsx` is the first Tab stop of the app shell (`app/Shell.tsx`) and of the back office shell (`app/AdminShell.tsx`). It sits above the top edge of the screen until it has the focus, then shows in the top left corner as a small default [button](../../design-mocks/src/views/UIShowcaseView.tsx) (`size="sm"`, primary fill, the buttons' focus ring) that reads **Skip to main content**. Enter moves the focus to the start of the page's `<main id="main-content">`, which draws no outline, so the next Tab goes to the page's first control.
- **Why**: Without it a keyboard user passes every control of the sidebar and the top bar on each page before reaching the page, which fails WCAG 2.4.1 (Bypass Blocks).
- **Approved by**: user (explicit), 2026-12-17, for the #3320 skip link.
- **Reversion plan**: permanent, unless `inventario-design` adds a skip link of its own.

#### 2026-12-17 — Sidebar sections for records, follow-up work and setup

- **Issue/PR**: #3301
- **Mock**: [AppSidebar](../../design-mocks/src/components/AppSidebar.tsx) has three open sections: **Inventory** (Dashboard, Locations, All Items, Warranties), **Manage** (Tags, Files, Members, Backup, Settings) and **Personal** (Profile, Preferences). The user menu offers Profile and Preferences. The list scrolls without a hint.
- **Reality**: `frontend/src/features/navigation/destinations.ts` defines the rows and sections for the sidebar and the command palette. **Inventory** holds All Items, Locations, Files and Reports & Analytics. **Follow-up** holds Inbox, Upcoming, Warranties, Maintenance, Lent out and In service, with the saved views below them. **Catalog** (Tags, Sellers, Item types, Custom fields) and **Group** (Members, Backup, Group settings, Trash) fold behind their labels with the [showcase](../../design-mocks/src/views/UIShowcaseView.tsx) Collapsible pattern. They start closed, keep the member's choice in local storage, open for a page that belongs to them and stay open in the icon rail. **Personal** keeps Profile and Preferences, and the user menu offers both as in the mock. The group's settings link reads **Group settings** in place of **Settings**. The scrolling part fades the edge where rows are hidden. A small **More** button on the lower edge scrolls it, except in the rail. When another row becomes current, it is scrolled into view clear of the fade and kept there while the list loads, until the member scrolls. Opening a section or a new query string leaves the list where it is. Help and the user menu stay in the fixed footer.
- **Why**: At 1366 × 840 the previous order put Files and the follow-up pages below catalog and group administration, often under the fold, and gave no sign that the list scrolled. Two rows named Settings and Preferences did not say which was the group's and which the member's.
- **Approved by**: user (explicit), 2026-12-17, for the P2 acceptance criteria using the existing visual language.
- **Reversion plan**: Follow the mock when `inventario-design` draws the follow-up pages, catalog setup and group administration in its sidebar.

#### 2026-12-17 — Command palette pages follow the sidebar

- **Issue/PR**: #3294
- **Mock**: [CommandPalette](../../design-mocks/src/components/CommandPalette.tsx) lists a fixed **Navigate** group with a description per row, above the recent records, whatever the query.
- **Reality**: `frontend/src/components/CommandPalette.tsx` builds its **Pages** group from the same destinations and rules as the sidebar (group, hidden sections, no group), plus Search, so neither list can offer a page the other lacks. Saved views are item lists and stay out of it. Each row other than Search and Help names the sidebar section it belongs to in place of a description. With nothing typed, the pages follow the recent records. When the query names a page by the start of its label or of a word in it, ignoring case and accents, the **Pages** group moves above the search handoff and the records, and Enter opens the best match. Otherwise the pages, loose matches included, follow the records.
- **Why**: The palette listed a hand-written subset that had drifted from the sidebar and left out Inbox, Upcoming, Maintenance, Lent out, In service and Reports. With a page typed by name, the search handoff came first and Enter searched records instead of opening the page.
- **Approved by**: user (explicit), 2026-12-17, for the P2 acceptance criteria using the existing visual language.
- **Reversion plan**: Follow the mock if `inventario-design` changes its palette's navigation group.

#### 2026-12-17 — Location context and work waiting for review

- **Issue/PR**: #3254, #3277, #3278, #3248
- **Mock**: [AppSidebar](../../design-mocks/src/components/AppSidebar.tsx) links to a separate dashboard and omits the tracking totals.
- **Reality**: All Items comes first. The sidebar, tour and command palette point to Reports & Analytics. Areas keep Locations current. Inbox, Warranties, Lent out and In service show group counts. On phones the sticky header keeps both rows above the content and list and report pages use a single horizontal inset.
- **Why**: The current section stays clear. Pending work and deadlines are visible before opening a page. A single inset leaves room for search and actions on narrow screens.
- **Approved by**: user (explicit) for #3247, retaining the existing visual language.
- **Reversion plan**: Reconcile this surface when the upstream mock includes the same workflow.

#### 2026-12-16 — Two rows for the top bar on narrow screens

- **Issue/PR**: #3287
- **Mock**: [The app header](../../design-mocks/src/App.tsx) keeps navigation, title and search in one row. It has no group and role controls in that row.
- **Reality**: In a narrow header, the group selector, role, density and theme occupy a second row. The selector shortens the visible label and the open menu wraps the full name. On phones the All Items actions sit below the page heading.
- **Why**: Long translated labels used to push the title and controls off screen and widen the phone layout, including the Add item dialog.
- **Approved by**: user (explicit) for #3287 on 2026-12-16.
- **Reversion plan**: Follow the mock when it includes a responsive group and role cluster.

#### 2026-11-26 — Sidebar, command palette and routes follow the group's hidden sections

- **Issue/PR**: #1607
- **Mock**: [`design-mocks/src/components/AppSidebar.tsx`](../../design-mocks/src/components/AppSidebar.tsx) always lists Warranties (L62) and the state entries such as Maintenance (L88); [`design-mocks/src/components/CommandPalette.tsx`](../../design-mocks/src/components/CommandPalette.tsx) always offers Warranties.
- **Reality**: The sidebar leaves out Upcoming, Warranties, Maintenance, Lent out and In service while the active group hides the matching section, and the command palette leaves out Warranties. The pages behind them (`/warranties`, `/maintenance`, `/in-service`, `/lent`, `/upcoming`) are wrapped in `SectionRoute`, which keeps the URL and renders a notice in place of the page: the empty-state anatomy with an `EyeOff` icon, "<Section> is hidden in this group", a line saying the data is kept, a primary **Open group settings** button (to the Sections card) and an outline **Go to dashboard** button. The Upcoming page also drops the tabs and rows of hidden kinds.
- **Why**: The owner decision removes a hidden section from the navigation. The notice instead of a redirect keeps a bookmark or an emailed link explaining itself; it follows the empty-state pattern in [`UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx). The notice and the Upcoming kind filtering are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #1607 by the 2026-11-26 owner decision on hideable sections; the notice page and the Upcoming kind filtering agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Permanent while sections can be hidden.

#### 2026-11-25 — Inbox entry with a count in the sidebar

- **Issue/PR**: #2794 / PR #2867
- **Mock**: [`design-mocks/src/components/AppSidebar.tsx`](../../design-mocks/src/components/AppSidebar.tsx) lists Dashboard then Locations in the Inventory group, with no per-row counts.
- **Reality**: `frontend/src/components/AppSidebar.tsx` adds **Inbox** (`Inbox` icon) after Dashboard, linking to `/g/:slug/inbox`, with a `SidebarMenuBadge` holding the server's count of records that need attention (`GET /inbox/count`). The badge is hidden while the count is zero or loading, and in the collapsed icon rail, as the primitive does. The label resolves through `lib/nav-labels.ts` (`common:nav.inbox`).
- **Why**: not present in mock. #2794 asks for an Inbox entry in the sidebar with a counter.
- **Approved by**: user (explicit) — pre-approved for #2794 by the 2026-11-24 goal to implement the open enhancements; the position after Dashboard agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Move the row if `inventario-design` places the inbox elsewhere.

#### 2026-11-25 — Saved views section in the sidebar

- **Issue/PR**: #2793 / #2839
- **Mock**: [`design-mocks/src/components/AppSidebar.tsx`](../../design-mocks/src/components/AppSidebar.tsx) has fixed groups (Inventory, Group, Reports, Personal) and no per-row counts.
- **Reality**: `frontend/src/features/saved-views/SidebarSavedViews.tsx` adds a **Saved views** `SidebarGroup` between Inventory and Group, listing the views the member pinned to their own sidebar (placement is per member; sharing pins a view for nobody else) in the group's order, each with its icon and a `SidebarMenuBadge` count (the shadcn primitive the mock vendors in [`design-mocks/src/components/ui/sidebar.tsx`](../../design-mocks/src/components/ui/sidebar.tsx) but does not use). A `SidebarGroupAction` gear opens the saved views page. The row is active while the items list shows that view. A view whose stored query cannot run is an `aria-disabled` row with a warning icon instead of a link. The group is left out while no view is pinned.
- **Why**: not present in mock. #2793 asks for views in the sidebar with a count that matches the opened list.
- **Approved by**: user (explicit) — pre-approved for #2793 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` draws saved views in its sidebar.

#### 2026-11-25 — Item types entry in the sidebar and the command palette

- **Issue/PR**: #2802 / PR #2863
- **Mock**: [`design-mocks/src/components/AppSidebar.tsx`](../../design-mocks/src/components/AppSidebar.tsx) lists Tags then Files (L66–L67), and [`design-mocks/src/components/CommandPalette.tsx`](../../design-mocks/src/components/CommandPalette.tsx) has no Item types entry.
- **Reality**: `frontend/src/components/AppSidebar.tsx` adds **Item types** (`Shapes` icon) after Sellers in the Group section, linking to `/g/:slug/item-types`. `CommandPalette.tsx` lists the same entry after Sellers. Both resolve the label through `lib/nav-labels.ts` (`common:nav.itemTypes`).
- **Why**: not present in mock. #2802 asks for a page that manages the group's item types.
- **Approved by**: user (explicit) — pre-approved for #2802 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` adds an item types view.

#### 2026-11-25 — Sellers entry in the sidebar and the command palette

- **Issue/PR**: #2804 / PR #2844
- **Mock**: [`design-mocks/src/components/AppSidebar.tsx`](../../design-mocks/src/components/AppSidebar.tsx) lists Tags then Files (L66–L67), and [`design-mocks/src/components/CommandPalette.tsx`](../../design-mocks/src/components/CommandPalette.tsx) has no Sellers entry.
- **Reality**: `frontend/src/components/AppSidebar.tsx` adds **Sellers** (`Store` icon) after Tags in the Group section, linking to `/g/:slug/sellers`. `CommandPalette.tsx` lists the same entry after Tags. Both resolve the label through `lib/nav-labels.ts` (`common:nav.sellers`).
- **Why**: not present in mock. #2804 asks for a page listing the sellers.
- **Approved by**: user (explicit) — pre-approved for #2804 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Move the row if `inventario-design` places sellers elsewhere.

#### 2026-11-25 — Trash entry in the sidebar and the command palette

- **Issue/PR**: #2799 / PR #2835
- **Mock**: [`design-mocks/src/components/AppSidebar.tsx`](../../design-mocks/src/components/AppSidebar.tsx) and [`design-mocks/src/components/CommandPalette.tsx`](../../design-mocks/src/components/CommandPalette.tsx) have no Trash entry.
- **Reality**: `frontend/src/components/AppSidebar.tsx` adds **Trash** (`Trash2` icon) as the last row of the Group section, after Settings, linking to `/g/:slug/trash`. `CommandPalette.tsx` lists the same entry after Settings. Both resolve the label through `lib/nav-labels.ts` (`common:nav.trash`).
- **Why**: not present in mock. The issue asks for a Trash page in the sidebar.
- **Approved by**: user (explicit) — pre-approved for #2799 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Move the row if `inventario-design` places Trash elsewhere.

#### 2026-05-08 — Persistent "currency migration in progress" banner in Shell

- **Issue/PR**: #1553 / PR #1604
- **Mock**: The mock has no app-shell banner pattern beyond the existing pending-invites banner (rendered as `InviteBanner` in `frontend/src/components/InviteBanner.tsx`).
- **Reality**: A new `CurrencyMigrationBanner` mounts directly under `TopBar` in `frontend/src/app/Shell.tsx`. It reads the active group's `currency_migration_id` from `GroupContext`; when set, an amber strip surfaces "Currency migration in progress for {group}." with a small spinning loader. No dismiss affordance — the banner is the lock indicator and must stay until the worker terminates the migration.
- **Why**: Not present in mock. The lock UX (issue #1553 §5.4) requires a persistent surface so the user understands why commodity / restore CTAs across the app are disabled. Patterned on `InviteBanner` (same `flex items-center gap-3 border-b px-4 py-2.5` chrome, same role="status") so it slots into the shell rhythm without inventing a new banner system.
- **Approved by**: user (explicit) — issue #1553 §5.4 calls for "persistent banner at top of layout".
- **Reversion plan**: Permanent until the upstream mock adopts a richer banner taxonomy; if it does, this banner adopts the new chrome.

#### 2026-05-08 — Lock-state disabled CTAs across commodity + restore surfaces

- **Issue/PR**: #1553 / PR #1604
- **Mock**: The mock has no concept of a per-group lock; all commodity write CTAs (Add/Edit/Delete/Bulk-move/Bulk-delete/Status-transition) and the export-restore Start CTA always render enabled.
- **Reality**: When the active group has `currency_migration_id` set, those CTAs render disabled with a `title={t("errors:lockedDuringMigration")}` tooltip and `aria-disabled` set. The disabling reads from a single `useGroupMigrationLock()` selector that wraps `useOptionalCurrentGroup()`; the disabled state itself uses each component's existing `disabled` prop (button/link Button asChild) — no new visual treatment is introduced.
- **Why**: Not present in mock. Required by issue #1553 §5.4 to keep the BE 423 from surfacing as an unexplained failure. We chose disabling over hiding to preserve the user's mental model of the page (everything's still there, just paused).
- **Approved by**: user (explicit) — issue #1553 §5.4.
- **Reversion plan**: Permanent. The lock is BE-driven and non-negotiable while a migration runs.

#### 2026-05-20 — Admin layout shell: breadcrumb + secondary-nav strip

- **Issue/PR**: #1752
- **Mock**: The admin surface mocks ([`design-mocks/src/views/admin/`](../../design-mocks/src/views/admin/) — `TenantsView`, `TenantDetailView`, `UserDetailView`, `GroupsView`, `GroupDetailView`, `admin-shared.tsx`) have **no layout shell**: each admin view is self-contained, navigates via a state string in the mock's `App.tsx`, and uses an `AdminBackButton` (ArrowLeft ghost button) for back-navigation. There is no breadcrumb and no secondary nav anywhere in the admin mock.
- **Reality**: `frontend/src/pages/admin/AdminLayout.tsx` is a real layout route that supplies a breadcrumb (`Admin → <section>`, reusing the shared `LocationsBreadcrumb` primitive) and a secondary-nav strip (Tenants / Groups underline-tab pills) with the section pages rendered through `<Outlet />`. The strip carries no `Users` pill — there is no cross-tenant user list; users are reached through a tenant (the tenant-detail Users tab) and the per-user page lives at `/admin/users/:id`.
- **Why**: Not present in mock. The frontend uses `react-router-dom`, not the mock's `view`-state machine — multiple admin pages need a shared chrome and a way to move between sub-sections, which issue #1752 explicitly mandates ("layout shell — breadcrumbs, secondary nav"). The layout reuses existing design-language tokens (overline breadcrumb, `border-b-2` active-tab treatment) and the existing `LocationsBreadcrumb` component rather than inventing new chrome.
- **Approved by**: agent-suggested-then-user-confirmed — issue #1752 spec calls for the layout shell directly.
- **Reversion plan**: Permanent until/unless the upstream design adds an admin layout; if it does, this layout adopts the mock's chrome.

#### 2026-05-20 — Admin sidebar section is a single top-level link

- **Issue/PR**: #1752 / PR #1773
- **Mock**: [`design-mocks/src/components/AppSidebar.tsx`](../../design-mocks/src/components/AppSidebar.tsx) renders an `Admin` `SidebarGroup` with **two** entries — `Tenants` and `Groups` — both always visible (the mock has no auth/permission model).
- **Reality**: `frontend/src/components/AppSidebar.tsx` renders the `Admin` section with a **single** top-level entry → `/admin/tenants`, and only when `useIsSystemAdmin()` is true. Sub-section navigation (Groups) lives in the `AdminLayout` secondary nav instead of the sidebar.
- **Why**: Issue #1752 specifies "a new 'ADMIN' section … Top-level link → `/admin/tenants`" — one sidebar entry, with the AdminLayout owning sub-navigation. The conditional render is required because the mock has no permission gating; non-admins must not see the section.
- **Approved by**: agent-suggested-then-user-confirmed — issue #1752 spec dictates both the single-link shape and the conditional render.
- **Reversion plan**: Permanent — the single-link + secondary-nav split is the intended IA for the React app.

#### 2026-11-24 — Onboarding tour skips steps without a target and waits for a group

- **Issue/PR**: #2787 / PR #2816
- **Mock**: [`design-mocks/src/components/OnboardingTour.tsx`](../../design-mocks/src/components/OnboardingTour.tsx) always walks all seven steps. A step whose `data-tour` target is missing falls back to a centered card over a full-screen dim. The mock has no notion of a user without a group or of a breakpoint.
- **Reality**: `frontend/src/components/OnboardingTour.tsx` shows only the steps whose target is in the DOM (the centered welcome card needs none) and counts only those in its dots and progress bar. When no step with a target is left, it renders nothing and closes without marking the tour as seen. `frontend/src/app/Shell.tsx` does not auto-launch the tour without an active group or below the mobile breakpoint, and leaves "Restart product tour" out of the user menu in both cases.
- **Why**: Without a group the sidebar has no Add item button and no group sections, so every step fell back to a centered card about an element the user could not see, and finishing that tour marked it as seen before the user had a group (#2787). Below the breakpoint the sidebar is a closed sheet, which is the same situation.
- **Approved by**: user (explicit) for skipping steps and for launching once a group is active (#2787 decisions), and for the narrow-screen gate with the user-menu entry left out (2026-11-24, after #2816 merged: a guided tour of a collapsed sidebar on a phone has no good shape).
- **Reversion plan**: Permanent for the no-group behavior. If the tour gains a mobile variant (for example one that opens the sidebar sheet first), drop the narrow-screen gate.

#### 2026-11-25 — TopBar search entry on narrow screens

- **Issue/PR**: #2801 / PR (pending)
- **Mock**: The header in [`design-mocks/src/App.tsx`](../../design-mocks/src/App.tsx) has a "Search…" button with a `⌘ K` `KbdGroup` and an "Open command palette" tooltip. It is `hidden sm:flex`, so below the `sm` breakpoint the header has no way into the palette.
- **Reality**: `frontend/src/components/HeaderSearch.tsx` renders the mock's button from `sm` up. Below `sm` it renders an outline icon `Button` (`size="icon"`, `Search` icon, accessible name "Search") in the same place, so phones and touch devices can open the palette.
- **Why**: The issue asks for a search entry that works by click and touch, on narrow screens too. The mock's button does not fit next to the group switcher and the toggles at phone width.
- **Approved by**: user (explicit) — pre-approved for #2801 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` gives the header a narrow-screen search entry.

#### 2026-11-25 — TopBar search entry: shortcut label and focus

- **Issue/PR**: #2801 / PR (pending)
- **Mock**: The header search button in [`design-mocks/src/App.tsx`](../../design-mocks/src/App.tsx) always shows `⌘` and has no focus style.
- **Reality**: `HeaderSearch` shows `⌘ K` on Apple platforms and `Ctrl K` elsewhere (the same detection the shortcuts dialog uses), sets `aria-keyshortcuts`, and has the `focus-visible` ring of the other outline controls. Closing the palette returns focus to the entry that opened it.
- **Why**: The shortcut is Ctrl+K on Windows and Linux, so `⌘` there names a key the keyboard does not have. The issue asks for a keyboard-accessible entry, and a control without a focus style is not.
- **Approved by**: agent-suggested — listed in the PR for confirmation
- **Reversion plan**: Permanent unless the mock adopts its own platform label and focus style.

#### 2026-11-25 — Command palette lists search results by kind

- **Issue/PR**: #2801 / PR (pending)
- **Mock**: [`design-mocks/src/components/CommandPalette.tsx`](../../design-mocks/src/components/CommandPalette.tsx) shows fixed groups (Navigate, Recent Items, Recent Files, Locations) filtered on the client by cmdk; item and file rows end in a category `Badge`.
- **Reality**: `frontend/src/components/CommandPalette.tsx` searches the active group through `GET /search` from two characters on. Under the "Search …" row that opens the search page it lists Items, Locations, Areas, Files and Tags, each only when it has matches, then the Navigation group. Rows keep the mock's anatomy (`size-7` muted icon box, medium title, muted `text-xs` subtitle); the subtitle carries the matched field, the asset ID, the address, the path or the tag kind instead of a category badge. The Items group ends in an "All matching items (N)" row that opens the items list with the same query. Area and tag rows have a second option, "Show items" (or "Show files" for a file tag), next to the row. With an empty query a Recent group lists the results opened from the palette or the search page. A status line under the input says to type more, that the search runs, or that nothing matched.
- **Why**: The issue asks for results grouped by kind, a "show its items" action for tags and areas, recent results, and a way to all results. Locations get no "show items" action because the item list has no location filter yet.
- **Approved by**: user (explicit) — pre-approved for #2801 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock if `inventario-design` draws a palette with live results.

#### 2026-11-25 — Search page: tags group, item links and recent results

- **Issue/PR**: #2801 / PR (pending)
- **Mock**: The search page is not in the mock. Its result rows follow the [`CommandPalette`](../../design-mocks/src/components/CommandPalette.tsx) title-and-subtitle row.
- **Reality**: `frontend/src/pages/SearchPage.tsx` lists matching tags (label, and "Item tag" or "File tag") instead of the "not available yet" card. Area and tag cards carry a ghost "Show items" (or "Show files") button at their right edge that opens the item or file list filtered by that area or tag; those cards drop the chevron. Opening a result records it, so the recent list on the empty page fills, and each recent row names its kind (Item, Location, Area, File, Tag).
- **Why**: not present in mock. The issue asks for the same grouping and "show its items" action as the palette, and the page's recent list stayed empty because nothing recorded a visit.
- **Approved by**: user (explicit) — pre-approved for #2801 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` adds a search page.

#### 2026-11-25 — "Upcoming" sidebar entry

- **Issue/PR**: #2805
- **Mock**: [`design-mocks/src/components/AppSidebar.tsx`](../../design-mocks/src/components/AppSidebar.tsx) has no Upcoming entry.
- **Reality**: The **Inventory** group gains **Upcoming** (lucide `BellRing`) between **All Items** and **Warranties**, linking to `/g/:slug/upcoming`.
- **Why**: Not present in mock. The Upcoming page is the group-wide list the issue asks for; it sits next to the per-kind pages it merges.
- **Approved by**: user (explicit) — pre-approved for #2805 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Reconcile when the upstream mock adds the entry.

#### 2026-11-26 — Unread dot on the sidebar Help entry

- **Issue/PR**: #1386 / PR #2917
- **Mock**: [`design-mocks/src/components/AppSidebar.tsx`](../../design-mocks/src/components/AppSidebar.tsx) has no Help entry, so it has no marker on one either. The app's footer Help row links to Settings → Help & support.
- **Reality**: While the build has a release the user has not seen, the `SidebarMenuBadge` slot of **Help** shows the `size-2 rounded-full bg-primary` dot (`sidebar-help-unread`), and the link carries sr-only ", new release". It is the slot the Inbox count uses.
- **Why**: Help leads to Settings → Help & support, where the What's new row is. The task for the owner's decisions of 2026-11-26 on #1386 asks for the dot on the entry and on the menu that leads to it.
- **Approved by**: user (explicit) — pre-approved for #1386 by the owner's decisions of 2026-11-26
- **Reversion plan**: Follow the mock if `inventario-design` draws an unread marker; otherwise permanent.

#### 2026-11-27 — "Show items" on locations, and result rows at phone width

- **Issue/PR**: #2897 / PR pending
- **Mock**: [`design-mocks/src/components/CommandPalette.tsx`](../../design-mocks/src/components/CommandPalette.tsx) rows put the title and the subtitle side by side and have no second action. The search page is not in the mock.
- **Reality**: Location rows in `frontend/src/components/CommandPalette.tsx` and location cards in `frontend/src/pages/SearchPage.tsx` get the "Show items" action that area and tag rows have (`palette-location-items-<id>`, `result-location-items-<id>`); it opens the items list filtered by `location=<id>`, and its accessible name is "Show items in {name}". Below the `sm` breakpoint a palette row stacks the subtitle under the title (`flex-col`, `sm:flex-row`), and the "Show items" / "Show files" action of the palette and the search page shows its icon only, with the label in `title` and the accessible name, so the title keeps the row's width at 360 px.
- **Why**: #2897 asks for the action on locations, which #2801 left out because the items list had no location filter, and for result titles that a 360 px screen does not cut to a few letters.
- **Approved by**: user (explicit) — pre-approved for #2897 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: Follow the mock if `inventario-design` draws a palette with live results.
#### 2026-11-27 — Group switcher and role badge in the top bar

- **Issue/PR**: #1258 / #2910
- **Mock**: The header in [`design-mocks/src/App.tsx`](../../design-mocks/src/App.tsx) (L258–L302) holds the page title, search and the toggles, with no group or role control. The group switcher is only in the sidebar ([`design-mocks/src/components/LocationGroupSwitcher.tsx`](../../design-mocks/src/components/LocationGroupSwitcher.tsx)). A role is always the `RoleBadge` of [`design-mocks/src/views/MembersView.tsx`](../../design-mocks/src/views/MembersView.tsx) (L410–L419).
- **Reality**: `frontend/src/components/GroupRoleCluster.tsx` puts a compact group switcher (an `h-7` outline trigger with the group name and `ChevronsUpDown`) and the caller's role between the search and the toggles. The role is the shared `frontend/src/components/RoleBadge.tsx` that the Members page and the admin pages draw: the mock's icon, tint and translated `members:roles.*` label, here at the trigger's `h-7`, `rounded-md` and `text-xs` so the pair reads as one unit. Both switchers go through `useSwitchGroup` (`frontend/src/features/group/useSwitchGroup.ts`): a switch opens `/g/<slug>` and saves the group as the user's default group.
- **Why**: Not present in mock. #1258 asks for the active group and the caller's role side by side in the header, so a member sees which group and which rights a page shows while the sidebar is collapsed to icons or closed on a phone. #2910 asks for one badge and one switch handler.
- **Approved by**: user (explicit) — pre-approved for #2910 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: Remove the cluster if the owner decides the sidebar switcher is enough, or follow the mock if `inventario-design` draws a group control in its header.

### i18n & Formatting

#### 2026-05-16 — Dashboard hero: K/M/B compact-notation fallback at ≥1e7

- **Issue/PR**: #1684 / PR (this change)
- **Mock**: [`design-mocks/src/views/DashboardView.tsx`](../../design-mocks/src/views/DashboardView.tsx) `formatCurrency()` uses `Intl.NumberFormat(..., { maximumFractionDigits: 0 })` only — full digit groups regardless of magnitude. Hard-coded to `en-US` + USD in the mock; doesn't model low-denomination currencies.
- **Reality**: `frontend/src/lib/intl.ts`'s `formatCurrency` now accepts `notation?: "standard" | "compact"`. `frontend/src/pages/Dashboard.tsx`'s hero call site switches to `notation: "compact"` once `data.totalValue >= 1e7`, otherwise keeps `compact: true` (no cents). So `$329,849` reads the same as it did post-#1678 for a typical group, while a HUF 100,000,000 inventory renders as "HUF 100M" instead of clipping. Per-item / detail / list surfaces never see compact-notation — they keep full precision via the default path.
- **Why**: PR #1678 dropped cents (`compact: true`), which handles six-figure totals fine but still clips at 8–9 digits — common in HUF / IDR / VND / KRW / IRR. The threshold-based hybrid (#1684 "Option 2") keeps the current production reading for the vast majority of groups and only kicks in at the edges where width pressure is otherwise unsolvable without truncation or a separate font-size hack.
- **Approved by**: user (explicit) — issue spec walked through the two options and noted Option 2 preserves the current "$329,849" reading; pre-authorized via the goal-message instruction to implement #1684.
- **Reversion plan**: If a future hero design reflows to give the totals card more horizontal room (full-width hero strip), or if Intl ever ships a "narrow currency" mode that's locale-aware and width-aware, drop the threshold and revert to `compact: true` everywhere on the hero. The `notation` option on `formatCurrency` stays — its existence is orthogonal to whether the dashboard uses it.

### Tables & Lists

#### 2026-11-26 — Admin Failed jobs page

- **Issue/PR**: #1307
- **Mock**: [`design-mocks/src/views/admin/`](../../design-mocks/src/views/admin/) has no page for background jobs; the nearest list is [`GroupsView.tsx`](../../design-mocks/src/views/admin/GroupsView.tsx).
- **Reality**: `frontend/src/pages/admin/AdminFailedJobsPage.tsx` at `/admin/failed-jobs`, reached from a third **Failed jobs** pill in the `AdminLayout` secondary nav. It follows `AdminGroupsPage`: the icon tile (`TriangleAlert`), title and subtitle, a row of two `Select` filters (job type, tenant), a bordered `Table` and `AdminPagination`. The columns are the job (type `Badge`, title, id in mono), the tenant with the group below it, the last error (muted, up to three lines), the failure time, the attempt count, and outline **Retry** (`RotateCcw`, only for a type that can run again) and **Discard** (`ArchiveX`, only for a `platform_admin`; a support agent may retry but not discard) buttons. Discard opens a `Dialog` that asks first and names the job in a muted bordered block: type `Badge`, title, tenant · group, id in mono. The filters and the page round-trip through `?type`, `?tenantID` and `?page`. With filters on, the empty state says that nothing matches them.
- **Why**: not present in mock. The owner decision on #1307 gives system admins a Failed jobs page in the back office with type and tenant filters; the page reuses the admin list anatomy so it reads like its siblings. Discard for platform admins only and the job named in the dialog are the owner's decisions in the review of #2938. The discard confirmation, the job id in the row (the CLI takes it) and the filtered empty state are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #1307 by the owner's decisions of 2026-11-26, the role split and the named job by the review of 2026-11-26; the confirmation, the id and the filtered empty state agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws an admin jobs view; otherwise permanent.

#### 2026-11-27 — Admin Failed jobs bulk discard

- **Issue/PR**: #2946
- **Mock**: [`design-mocks/src/views/admin/`](../../design-mocks/src/views/admin/) has no page for background jobs and no bulk action of this kind; the header button follows **New tenant** in [`TenantsView.tsx`](../../design-mocks/src/views/admin/TenantsView.tsx).
- **Reality**: For a `platform_admin`, the header of `frontend/src/pages/admin/AdminFailedJobsPage.tsx` gets an outline **Discard older…** button (`CalendarX`) on the right, as **New tenant** sits on the Tenants page. It opens `AdminFailedJobsBulkDiscardDialog.tsx`: the title and a body that says what a discard does, a muted bordered block that names the job type and tenant of the page's filters ("All job types" and "All tenants" without them), a **Failed before** date input (`Input type="date"`, at most today in UTC) with a hint that the day starts at 00:00 UTC, and a live line with the dry-run count. The destructive confirm button names the count ("Discard 12 jobs") and stays disabled until a day is picked and the count is above zero. A support agent does not get the button.
- **Why**: not present in mock. #2946 asks for a bulk discard in the back office; the dialog takes the page's filters so the operator sees which jobs it takes, and confirms a count the server counted for that filter. The header placement, the date input instead of a date-and-time picker and the count in the confirm button are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #2946 by the 2026-11-27 goal to work through the backlog.
- **Reversion plan**: Follow the mock if `inventario-design` draws an admin jobs view; otherwise permanent.

#### 2026-11-26 — Admin tenant detail drops the Plan tile when plans are off

- **Issue/PR**: #1389 / #2923
- **Mock**: [`design-mocks/src/views/admin/TenantDetailView.tsx`](../../design-mocks/src/views/admin/TenantDetailView.tsx) (L87) has a Plan stat among four tiles.
- **Reality**: With the deployment flag `plans` off (the default), `frontend/src/pages/admin/AdminTenantDetailPage.tsx` renders three tiles (Users, Groups, Created) in a `sm:grid-cols-3` grid; with the flag on it renders the Plan tile with the raw `plan_id` as before (see "Tenant detail header has no Plan-name lookup"). The tenant list already has no Plan column ("Admin Tenants list drops the mock's `Plan` column").
- **Why**: The owner froze the plans feature; self-hosted installs must not show it, the admin pages included.
- **Approved by**: user (explicit) — pre-approved for #1389 by the owner's decision of 2026-11-26 to hide the frozen plans feature behind a deployment flag that is off by default.
- **Reversion plan**: Back to the four tiles when the owner unfreezes plans and deployments turn the flag on.

#### 2026-12-13 — Admin tenant detail: AI tab and the group permission switch

- **Issue/PR**: #3169 (#3230, #3240)
- **Mock**: [`design-mocks/src/views/admin/TenantDetailView.tsx`](../../design-mocks/src/views/admin/TenantDetailView.tsx) (L108–L119) has two tabs, Users and Groups, and no AI settings.
- **Reality**: `frontend/src/pages/admin/AdminTenantDetailPage.tsx` adds an **AI** tab rendering `frontend/src/pages/admin/TenantAIVisionTab.tsx`, which wraps the shared `frontend/src/components/ai-vision/AIVisionSettingsForm.tsx`: an `Alert` saying which providers a scan of the tenant uses now, a bordered card with a `Switch` **Let groups set their own AI providers** and a hint line, a `RadioGroup` of three modes, and in custom mode the ordered provider list with its fields, **Test**, **Load models**, move and remove buttons, **Add provider**, **Discard** and **Save**. With tenant providers turned off on the server, a muted line replaces the form.
- **Why**: not present in mock. #3169 asks for per-tenant AI providers set in the back office, and the group level needs a per-tenant permission, off by default.
- **Approved by**: user (explicit) — the 2026-12-12 request for per-tenant providers and the 2026-12-13 request for a group level, off until the organization allows it
- **Reversion plan**: Follow the mock if `inventario-design` draws AI settings for a tenant; otherwise permanent.

#### 2026-11-25 — Trash page (`/g/:slug/trash`)

- **Issue/PR**: #2799 / PR #2835
- **Mock**: Not present in mock. `design-mocks/` has no Trash or recycle-bin view; the issue notes that it needs a mock in `inventario-design` or a recorded deviation. Fallback: [`design-mocks/src/views/UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) (Table in a bordered rounded container, line Tabs, Button, the empty-state block) and the shared `BulkActionBar`.
- **Reality**: `frontend/src/pages/trash/TrashPage.tsx` uses the standard `PageHeader` (title, a subtitle that states the retention in days from the list response) with a destructive **Empty trash** button for admins and owners. Line tabs split **Items (n)** and **Files (n)**. Each tab (`components/trash/TrashedItemsTab.tsx`, `TrashedFilesTab.tsx`) is a table with a selection checkbox, the name, the files that went to Trash with the item (count and size) or the places a file was attached to, the deletion date with the member who deleted it, the date it is deleted for good, and per-row **Restore** and **Delete now** buttons (both outline, Delete now in the destructive color; an outline button keeps its own background, so the red text keeps its contrast on a hovered row). Selecting rows opens the `BulkActionBar` with the same two actions. Viewers see the lists without actions; users restore; admins and owners also delete for good. Restoring an item whose area is gone shows a warning toast with an **Open** action. An empty tab shows the empty-state block with a `Trash2` icon.
- **Why**: not present in mock. The issue asks for restore, delete now and empty trash.
- **Approved by**: user (explicit) — pre-approved for #2799 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Reconcile when `inventario-design` adds a Trash view; the data layer in `features/trash/` stays.

#### 2026-05-20 — Admin Tenants list is a divide-y card list, not a `<Table>`

- **Issue/PR**: #1752 / PR #1773
- **Mock**: [`design-mocks/src/views/admin/TenantsView.tsx`](../../design-mocks/src/views/admin/TenantsView.tsx) renders the tenant list with the shadcn `<Table>` primitive (TableHeader/TableBody/TableRow/TableCell) and a shadcn `<Pagination>` control below it.
- **Reality**: `frontend/src/pages/admin/AdminTenantsPage.tsx` renders the tenant list as a `divide-y divide-border` card list of rows (the established frontend convention — see `LoginHistoryPage`, `SessionsPage`). The header card + stat tiles + search input + status-badge palette all match the mock. The search box is wired to the server: the debounced input feeds `?q` (the BE matches it against name/slug/domain) via `features/admin/api.ts` + `keys.ts`, so search stays correct across pages. The remaining pagination params (`page`/`per_page`/`sort`) are plumbed through the data layer but no `<Pagination>` UI ships in this foundation issue.
- **Why**: The frontend has **no `table.tsx` or `pagination.tsx` shadcn primitive** yet. Pulling two new primitives in a foundation issue widens the blast radius beyond the issue's scope; the `divide-y` card list is the pattern every other list page in `frontend/` already uses, so it's the lower-drift choice. The pagination data layer is ready for a later sub-issue to add the UI.
- **Approved by**: agent-suggested — foundation-issue scope decision; the visual rhythm (cards, tokens, badges) still matches the mock.
- **Reversion plan**: When a later admin sub-issue needs the full table/pagination treatment, add `table.tsx` + `pagination.tsx` via the shadcn CLI and port `TenantsView` 1:1. Resolve this entry then.
- **Resolved**: 2026-05-21, PR #1774 — back to 1:1. `#1753` added `frontend/src/components/ui/table.tsx` + `pagination.tsx` (ported from the mock's shadcn primitives) and rebuilt `AdminTenantsPage` as the mock's `<Table>` + `<Pagination>` layout. The list is now a sortable, server-paginated table matching `TenantsView.tsx`.

#### 2026-05-21 — Admin Tenants stat row shows one tile (Tenants), not four

- **Issue/PR**: #1753 / PR #1774
- **Mock**: [`design-mocks/src/views/admin/TenantsView.tsx`](../../design-mocks/src/views/admin/TenantsView.tsx) renders a 4-up stat grid above the table — Tenants, Active, Total users, Total groups — each computed by reducing over the full `MOCK_TENANTS` array.
- **Reality**: `frontend/src/pages/admin/AdminTenantsPage.tsx` renders a single "Tenants" tile, fed by the server-provided `meta.total`.
- **Why**: Backend constraint. The list endpoint is paginated — Active / Total users / Total groups cannot be computed correctly from one page, and the BE exposes no platform-wide aggregate endpoint. Showing a per-page sum would be misleading. The total-tenants count is the one figure the pagination envelope (`meta.total`) makes correct. (This carries forward the same decision the #1752 foundation took.)
- **Approved by**: agent-suggested — backend-shape constraint, same rationale as the #1752 foundation.
- **Reversion plan**: Restore the 4-up grid when a BE aggregate endpoint (platform-wide active-tenant / user / group totals) lands.

#### 2026-05-21 — Tenant detail header has no Plan-name lookup; row navigation replaces mock callbacks

- **Issue/PR**: #1753 / PR #1774
- **Mock**: [`design-mocks/src/views/admin/TenantDetailView.tsx`](../../design-mocks/src/views/admin/TenantDetailView.tsx) shows the Plan stat as a human label via `TENANT_PLAN_CONFIG[tenant.plan].label` ("Business", "Enterprise", …) and the Users tab carries a `Role` column + per-user avatar initials; navigation is via `onSelectUser` / `onSelectGroup` prop callbacks.
- **Reality**: `frontend/src/pages/admin/AdminTenantDetailPage.tsx` renders the raw `plan_id` string in the Plan tile, drops the Users-tab `Role` column and the avatar-initials chip, and navigates with `react-router-dom` (`/admin/users/{id}`, `/admin/groups/{id}`).
- **Why**: Backend shape. `jsonapi.AdminTenantListItem` carries `plan_id` (an opaque identifier), not a resolved plan name, and there is no plan-catalog endpoint to map it — so the raw id is shown until one exists. `jsonapi.AdminUserListItem` has **no `role` field** (role is per-group-membership, not tenant-wide) and **no avatar field**, so the Role column and initials chip are omitted rather than faked. Router navigation replacing the mock's prop callbacks is the standard mock→frontend translation, not a visual deviation.
- **Approved by**: agent-suggested — backend-shape constraints; the column omissions track missing data, not a design choice.
- **Reversion plan**: Restore the Plan label when a plan-catalog lookup ships; the Users `Role` column stays out unless the BE adds a tenant-scoped role to the user list item.

#### 2026-05-21 — Admin Tenants list / detail page naming follows the `Admin*Page` convention

- **Issue/PR**: #1753 / PR #1774
- **Mock**: The mock view files are `TenantsView.tsx` / `TenantDetailView.tsx`; issue #1753's text proposed `TenantsListPage.tsx` / `TenantDetailPage.tsx`.
- **Reality**: The list upgrades `AdminTenantsPage.tsx` in place and the detail page is `AdminTenantDetailPage.tsx`.
- **Why**: Code-organisation choice, not a visual deviation. The #1752 foundation established the `Admin*Page` convention (`AdminTenantsPage`, `AdminUsersPage`, `AdminGroupsPage`, `AdminLayout`, `AdminForbiddenPage`); the issue text predates that foundation. Logged here only for traceability — there is no visual drift.
- **Approved by**: agent-suggested — follows the established codebase convention.
- **Reversion plan**: Permanent.

#### 2026-05-21 — Admin Tenants list drops the mock's `Plan` column

- **Issue/PR**: #1753 / PR #1774
- **Mock**: [`design-mocks/src/views/admin/TenantsView.tsx`](../../design-mocks/src/views/admin/TenantsView.tsx) renders a `Plan` `TableHead` + per-row cell, showing the plan as a human label via `TENANT_PLAN_CONFIG[tenant.plan].label` ("Business", "Enterprise", …).
- **Reality**: `frontend/src/pages/admin/AdminTenantsPage.tsx` omits the `Plan` column entirely — the table is Name / Domain / Status / Users / Groups / Created.
- **Why**: Backend shape. `jsonapi.AdminTenantListItem` carries only `plan_id` — an opaque identifier — and there is no plan-catalog endpoint to resolve it to a name. The tenant **detail** tile has the same constraint (logged in "Tenant detail header has no Plan-name lookup" above), where it falls back to the raw id; the list column is a separate surface, so dropping it outright (rather than showing a column of opaque ids) is the lower-noise choice for a wide table. Logged separately from the detail-tile entry because it is its own surface.
- **Approved by**: agent-suggested — backend-shape constraint; same `plan_id`-is-opaque rationale as the detail tile.
- **Reversion plan**: Restore the `Plan` column when a plan-catalog lookup ships and `plan_id` can be resolved to a label.

#### 2026-05-21 — Admin Tenants list + detail add controls (search, filters, pagination, sortable headers) the mock lacks

- **Issue/PR**: #1753 / PR #1774
- **Mock**: [`design-mocks/src/views/admin/TenantDetailView.tsx`](../../design-mocks/src/views/admin/TenantDetailView.tsx) renders the tenant-detail Users / Groups tabs as plain static `<Table>`s — no search box, no filter dropdown, no pagination footer. [`design-mocks/src/views/admin/TenantsView.tsx`](../../design-mocks/src/views/admin/TenantsView.tsx) renders the tenant-list table with plain (non-sortable) column headers.
- **Reality**: `frontend/src/pages/admin/AdminTenantDetailPage.tsx` adds a debounced search box + tri-state `isActive` filter + pagination footer to the Users tab, a status filter + pagination footer to the Groups tab; `frontend/src/pages/admin/AdminTenantsPage.tsx` adds sortable column headers (Name / Status / Created) with `aria-sort`.
- **Why**: Issue #1753 mandates these controls — the issue text predates the mock, which was vendored before the admin surface grew its server-side list semantics. The lists are server-paginated/-searched/-sorted (the BE endpoints accept `?q`, `?sort`, `?order`, `?page`, `?per_page`, `?is_active`, `?status`), so the UI must surface the controls that drive those params. This entry exists so the doc is honest that the shipped admin tables are not 1:1 with the mock's static tables — the divergence is issue-mandated, not a taste call.
- **Approved by**: user (explicit) — issue #1753 acceptance criteria mandate the search / filter / sort / pagination controls.
- **Reversion plan**: Permanent — the controls are load-bearing for the server-side list endpoints. If the upstream mock adds equivalent controls, this entry is resolved by reconciling visual details.

#### 2026-05-21 — Tenant-detail Users / Groups rows link to `/admin/users/:id` and `/admin/groups/:id` (forward reference)

- **Issue/PR**: #1753 / PR #1774
- **Mock**: [`design-mocks/src/views/admin/TenantDetailView.tsx`](../../design-mocks/src/views/admin/TenantDetailView.tsx) drills into a user / group via `onSelectUser` / `onSelectGroup` prop callbacks (the mock is a `view`-state machine with no router).
- **Reality**: `frontend/src/pages/admin/AdminTenantDetailPage.tsx` navigates row clicks to `/admin/users/{userID}` and `/admin/groups/{groupID}` with `react-router-dom`. Those routes have **no element in `src/app/router.tsx` yet** — they are delivered by sibling sub-issues #1754 (admin user detail) and #1755 (admin group detail) of the same umbrella #1744, landing next in order. Until #1754 / #1755 merge, clicking such a row falls through the `/admin/*` subtree to the top-level `*` catch-all route and renders the standard `NotFoundPage` (`src/pages/NotFound.tsx`) — no crash, no blank screen.
- **Why**: Issue #1753 explicitly mandates these link targets; the route components are a deliberate forward reference to #1754 / #1755. The link targets are committed now so the detail page is feature-complete per its spec and the sibling issues only need to add the route entries.
- **Approved by**: user (explicit) — issue #1753 spec mandates the `/admin/users/:id` and `/admin/groups/:id` link targets.
- **Reversion plan**: Resolved when #1754 / #1755 add the `users/:userId` and `groups/:groupId` route entries under `/admin` in `router.tsx`; the links then resolve to real detail pages.

#### 2026-12-17 — Back office: a state for an account that waits for its email confirmation

- **Issue/PR**: #3344 / PR #3349
- **Mock**: [`design-mocks/src/views/admin/admin-shared.tsx`](../../design-mocks/src/views/admin/admin-shared.tsx) `AccountStateBadge` has two states, **Active** (`status-active`) and **Blocked** (`status-expired`). [`UserDetailView.tsx`](../../design-mocks/src/views/admin/UserDetailView.tsx) offers **Block user** for an active user and **Unblock user** for a blocked one.
- **Reality**: `AccountStateBadge` in `frontend/src/pages/admin/admin-shared.tsx` has a third state, **Waiting for email confirmation**, with the same dot-and-label anatomy in the `status-expiring` (amber) colors. It shows in the tenant's Users table and in the header of `frontend/src/pages/admin/AdminUserDetailPage.tsx`. For such an account the user page offers an outline **Activate without confirmation** button (`CircleCheck`) and the destructive outline **Block user**, not **Unblock user**. Activation opens the existing reason dialog titled "Activate this account?", which says the person can then sign in without confirming the address, with an **Activate account** button; the block dialog says that a blocked account stays inactive even if the address is confirmed later. The disabled **Impersonate** button's hint asks to activate the account first. The Users tab filter's **Blocked only** reads **Inactive only**, because it lists these accounts too.
- **Why**: #3344: such an account looked like one an administrator blocked, and the only action offered did not say that it skips the email confirmation.
- **Approved by**: user (explicit), 2026-12-17, for #3349.
- **Reversion plan**: Follow the mock when it draws a third account state.

#### 2026-05-21 — Admin user detail Sessions section is a count summary, not a per-session table

- **Issue/PR**: #1754 / PR #1776
- **Mock**: [`design-mocks/src/views/admin/UserDetailView.tsx`](../../design-mocks/src/views/admin/UserDetailView.tsx) renders a Sessions section as a shadcn `<Table>` with one row per active session — columns Device, IP address, Location, Last active — driven by a per-session `user.sessions[]` array in `mock.ts`.
- **Reality**: `frontend/src/pages/admin/AdminUserDetailPage.tsx` renders the Sessions section as a single count summary — an icon-headed block reading "N active sessions" — with the centred icon + muted-text empty state when the count is 0. No per-session table.
- **Why**: Backend shape. `GET /api/v1/admin/users/{id}` (`jsonapi.AdminUserDetail`) returns only `active_session_count` — an integer derived from unrevoked refresh tokens — and exposes **no per-session detail** (no device / IP / location / last-active list). There is no admin endpoint that lists another user's sessions, so the table cannot be populated; rendering a count is the honest representation of the data the API provides.
- **Approved by**: agent-suggested-then-user-confirmed — the issue #1754 brief explicitly calls out this BE limitation and instructs the count-summary substitution plus this log entry.
- **Reversion plan**: If a future admin endpoint returns per-session detail for an arbitrary user, replace the count summary with the mock's `<Table>` layout (Device / IP / Location / Last active) and resolve this entry.

#### 2026-05-21 — Admin user detail block/unblock confirm uses `Dialog`, not `AlertDialog`

- **Issue/PR**: #1754 / PR #1776
- **Mock**: [`design-mocks/src/views/admin/UserDetailView.tsx`](../../design-mocks/src/views/admin/UserDetailView.tsx) wraps the block confirmation in the shadcn `<AlertDialog>` primitive (AlertDialogContent / AlertDialogAction / AlertDialogCancel).
- **Reality**: `frontend/src/pages/admin/AdminUserDetailPage.tsx` hosts the block/unblock confirmation in the generic shadcn `<Dialog>` primitive with a `<Textarea>` for the required `reason` and inline typed-error banner.
- **Why**: Two constraints. (1) The frontend has no `alert-dialog.tsx` primitive — only `dialog.tsx` is vendored; the established codebase confirmation pattern (`hooks/useConfirm.tsx`) deliberately uses `Dialog`, not `AlertDialog`. (2) The issue brief points at the `ConfirmProvider`/`useConfirm` pattern, but that provider only renders a title + description and cannot host a `<textarea>`; the required free-form `reason` field forces a bespoke dialog. Using `Dialog` keeps it consistent with the in-repo confirmation convention. Visual anatomy (header, description, footer, destructive confirm button) still matches the mock's confirmation shape.
- **Approved by**: agent-suggested-then-user-confirmed — the issue #1754 brief instructs the agent to build a dedicated dialog if `ConfirmProvider` cannot host a textarea and to explain the choice.
- **Reversion plan**: If `alert-dialog.tsx` is later vendored via the shadcn CLI, the confirmation can be ported to `<AlertDialog>` for closer 1:1 with the mock. The textarea-hosting requirement remains regardless.

#### 2026-05-21 — Admin user detail group memberships render as a link list, not a `<Table>`

- **Issue/PR**: #1754 / PR #1776
- **Mock**: [`design-mocks/src/views/admin/UserDetailView.tsx`](../../design-mocks/src/views/admin/UserDetailView.tsx) renders the user's group memberships as a shadcn `<Table>` — one row per group with column headers (Group, Role, Joined).
- **Reality**: `frontend/src/pages/admin/AdminUserDetailPage.tsx` renders group memberships as a vertical link list — each row is an icon-headed card (`<Link>` to `/admin/groups/{id}`, or a non-interactive `<div>` when `group_id` is absent) with the group name, relative join time, and a `RoleBadge`. No tabular header row.
- **Why**: Component-composition choice. The membership row's primary affordance is navigation to the group-detail page; a clickable link-list row communicates that affordance more directly than a `<Table>` row, and the section is a short, scannable list (a user typically belongs to a handful of groups) rather than a sortable/paginated dataset. The link-list also degrades gracefully when `group_id` is missing — the row simply becomes non-interactive — whereas a `<Table>` row would still look like tabular data. Visual anatomy (group name, role badge, join time) still matches the mock's information set.
- **Approved by**: agent-suggested-then-user-confirmed — flagged in the #1754 code review (N5) with an explicit instruction to log the deviation.
- **Reversion plan**: If the memberships section grows sorting / pagination / multi-column needs, port it to the shared admin `<Table>` primitives used by `AdminTenantsPage` / `AdminTenantDetailPage`.

#### 2026-05-21 — Admin user detail page naming follows the `Admin*Page` convention

- **Issue/PR**: #1754 / PR #1776
- **Mock**: The issue text proposes `UserDetailPage.tsx`; the mock view file is `design-mocks/src/views/admin/UserDetailView.tsx`.
- **Reality**: The page ships as `frontend/src/pages/admin/AdminUserDetailPage.tsx`.
- **Why**: Code-organisation choice, not a visual deviation. The #1752 foundation established the `Admin*Page` convention (`AdminTenantsPage`, `AdminTenantDetailPage`, `AdminUsersPage`, `AdminGroupsPage`, `AdminLayout`, `AdminForbiddenPage`); the issue text predates that foundation. Logged for traceability — there is no visual drift.
- **Approved by**: agent-suggested-then-user-confirmed — same rationale as the #1753 `AdminTenantDetailPage` naming entry above.
- **Reversion plan**: Permanent — the `Admin*Page` convention is the established pattern for this subtree.

#### 2026-05-21 — Admin Groups list / detail page naming follows the `Admin*Page` convention

- **Issue/PR**: #1755 / PR #1775
- **Mock**: [`design-mocks/src/views/admin/GroupsView.tsx`](../../design-mocks/src/views/admin/GroupsView.tsx) and [`GroupDetailView.tsx`](../../design-mocks/src/views/admin/GroupDetailView.tsx) are named `*View` per the mock's `view`-state-machine convention.
- **Reality**: `frontend/src/pages/admin/AdminGroupsPage.tsx` and `AdminGroupDetailPage.tsx` follow the `Admin*Page` naming the #1752 foundation established for this subtree (AdminTenantsPage / AdminTenantDetailPage / AdminUsersPage).
- **Why**: Codebase convention — `pages/admin/*` are routed React Router pages, not mock `view` states. Consistent with the prior admin entries in this log.
- **Approved by**: agent-suggested — same rationale as the #1753 AdminTenants naming entry.
- **Reversion plan**: Permanent; this is a frontend↔mock structural difference, not a visual one.

#### 2026-05-21 — Admin Groups list + detail add controls (search, filters, sortable headers, pagination) the mock lacks

- **Issue/PR**: #1755 / PR #1775
- **Mock**: `GroupsView.tsx` filters/paginates a client-side `MOCK_ADMIN_GROUPS` array (search + tenant Select + status Select + numbered pager, no sortable headers). `GroupDetailView.tsx` has no URL state.
- **Reality**: `AdminGroupsPage.tsx` drives every control server-side via `?q`, `?tenantID`, `?status`, `?sort`, `?order`, `?page` on the URL — debounced search, sortable column headers (name/slug/created_at/status, the BE-supported `?sort` set), windowed `AdminPagination`, and out-of-range page recovery. The mock's table has no sortable headers; the frontend adds the asc/desc affordance to match the rest of the admin surface (AdminTenantsPage).
- **Why**: Backend reality — `GET /admin/groups` is a real paginated/sortable/searchable endpoint, not a static array. URL-persisted state is an issue #1755 acceptance criterion. The sortable-header mechanism mirrors the canonical AdminTenantsPage pattern.
- **Approved by**: user (explicit) — issue #1755 spec mandates URL-persisted filters + sortable columns.
- **Reversion plan**: Permanent; the controls reflect the live BE contract.

#### 2026-05-21 — Admin Groups list adds a dedicated sortable Slug column

- **Issue/PR**: #1755 / PR #1775
- **Mock**: `GroupsView.tsx` shows six columns — Group, Tenant, Status, Currency, Members, Created — with the slug not surfaced as its own column (the mock row shows only the group name).
- **Reality**: `AdminGroupsPage.tsx` shows only the group name in the Group cell (matching the mock) AND adds a separate, sortable `Slug` column. Seven columns total — one more than the mock.
- **Why**: Issue #1755 explicitly requires sortable headers for the full BE-supported `?sort` set, which includes `slug`. A sortable header needs a column to attach to; the dedicated Slug column is the affordance for the `slug` sort.
- **Approved by**: agent-suggested — the issue mandates `slug` sortability without specifying the column; a dedicated column is the minimal, consistent way to expose it.
- **Reversion plan**: If `slug` sort is dropped from the BE or deemed redundant, remove the Slug column and the `slug` entry from the page's `SORTABLE` set; the Group cell stays name-only as in the mock.

#### 2026-05-21 — Admin Groups tenant filter is fetched as one large page (per_page=100)

- **Issue/PR**: #1755 / PR #1775
- **Mock**: `GroupsView.tsx` maps the in-memory `MOCK_TENANTS` array directly into the tenant-filter `<Select>` — no pagination, every tenant is always available.
- **Reality**: `AdminGroupsPage.tsx` populates the tenant-filter `<Select>` from `useAdminTenants({ page: 1, perPage: 100, sort: "name" })` — a single first page at the BE's `per_page` cap. A deployment with more than 100 tenants would not list tenants 101+ in the dropdown.
- **Why**: Backend reality — tenants come from a paginated endpoint. A searchable combobox would be the fully-correct fix but is heavier than #1755's scope; one 100-row page covers every realistic deployment today. A deep-linked `?tenantID` still filters correctly even when that tenant is absent from the dropdown options (the filter value round-trips through the URL independently of the option list).
- **Approved by**: agent-suggested — pragmatic scoping for #1755; flagged here for a future combobox upgrade.
- **Reversion plan**: Swap the `<Select>` for a `cmdk`-backed searchable combobox with server-side tenant search when a >100-tenant deployment appears, or when umbrella #1744 adds a shared admin tenant-picker.

#### 2026-05-21 — Admin Group detail: Members panel is a placeholder; soft-delete confirm uses `useConfirm`, not `AlertDialog`

- **Issue/PR**: #1755 / PR #1775
- **Mock**: `GroupDetailView.tsx` renders a full Members panel — add-member dialog, per-row role `<Select>`, remove-member `AlertDialog` — and the Danger-zone soft-delete confirm is a shadcn `AlertDialog`.
- **Reality**: `AdminGroupDetailPage.tsx` renders the Members panel as a clearly-labelled **placeholder** card (dashed border, `Users` glyph, "Member management ships in a follow-up update.") — the real add/remove/role editor is a later sub-issue of umbrella #1744, out of #1755's scope. The Danger-zone soft-delete confirm uses the codebase's `useConfirm()` primitive (a root-mounted `Dialog` exposing a promise-based `confirm()`), not a per-call `AlertDialog`.
- **Why**: (1) Members editor — scoped out of #1755 by the issue text; shipping a placeholder keeps the page coherent without pre-empting the follow-up. (2) `AlertDialog` — the frontend has **no `AlertDialog` primitive**; `frontend/src/hooks/useConfirm.tsx` is the established destructive-confirm pattern (see its own header comment) and is already mounted by Shell's `ConfirmProvider`. The confirm body still explains the two-phase async purge as the issue requires.
- **Approved by**: user (explicit) — issue #1755 spec mandates the Members placeholder and a soft-delete confirm dialog; the `useConfirm` substitution follows the documented codebase convention.
- **Reversion plan**: Members placeholder is replaced by the real editor in the follow-up sub-issue. The `useConfirm` choice is permanent unless the codebase adopts a shadcn `AlertDialog` primitive repo-wide.
- **Resolved**: 2026-05-21, PR #1783 — the Members placeholder is replaced by the real `<MembershipEditor>` in #1756 (see the entry below). The `useConfirm`-not-`AlertDialog` decision still stands.

#### 2026-05-21 — Admin Group detail: membership editor uses `useConfirm` for the remove confirm; add-member dialog resolves email → userID instead of free-text name+email

- **Issue/PR**: #1756 / PR #1783
- **Mock**: `GroupDetailView.tsx`'s Members section is a `<Table>` (Member / Role / actions) with an inline role `<Select>` per row, an "Add member" button, a per-row dropdown carrying "Remove from group", a remove-confirmation `AlertDialog`, and an Add-member `Dialog` with a **free-text Full name + Email** pair plus a role picker — the mock fabricates a member from whatever strings are typed.
- **Reality**: `frontend/src/components/admin/MembershipEditor.tsx` replicates the `<Table>` markup/classNames 1:1 (the inline role `<Select>`, the `Ellipsis` per-row dropdown, the "Add member" button, the icon-headed Add dialog). Two behavioural divergences: (1) the remove confirmation uses the codebase's `useConfirm()` primitive (a root-mounted `Dialog`), not a per-call shadcn `AlertDialog` — same rationale as the #1755 Danger-zone confirm. (2) The Add-member dialog has **no free-text name field**: the BE's `POST .../members` takes a resolved `userID`, so the dialog debounces a tenant-scoped `?q=<email>` lookup (`listAdminTenantUsers`) as the operator types, confirms the resolved user's name/email inline, and only enables Add once exactly one exact email match is found. A no-match shows an inline "no user with that email in this tenant" notice.
- **Why**: (1) `useConfirm` — the frontend has no `AlertDialog` primitive; `useConfirm` is the established destructive-confirm pattern and is already mounted app-wide. (2) Email-lookup add — the mock has no real backend and can mint a member from arbitrary strings; the real BE requires a `userID` for an *existing* account. Scoping the lookup to the group's owning tenant also structurally prevents cross-tenant adds from the UI (a `admin.member.tenant_mismatch` 422 is still mapped defensively per the issue AC). A free-text name field would let the operator type a name that isn't backed by any real user.
- **Approved by**: user (explicit) — issue #1756 spec mandates the membership editor, an email-lookup-based Add dialog ("Do NOT add a free-text name field that isn't backed by a real user"), and typed inline error banners; the `useConfirm` substitution follows the documented codebase convention.
- **Reversion plan**: The email-lookup Add UX is permanent — it is dictated by the BE contract. The `useConfirm`-not-`AlertDialog` choice is permanent unless the codebase adopts a shadcn `AlertDialog` primitive repo-wide.

#### 2026-11-25 — Upcoming page

- **Issue/PR**: #2805
- **Mock**: No Upcoming view exists in `design-mocks/src/views/`.
- **Reality**: `/g/:slug/upcoming` (`data-testid="page-upcoming"`) follows [`WarrantiesView.tsx`](../../design-mocks/src/views/WarrantiesView.tsx): a page header, a line tab strip (**All / Reminders / Warranties / Loans / Maintenance**) with outline count badges, and one `Card p-0` list whose rows carry a kind icon, the item name, a muted "kind · title" line, and the date with days left on the right. Overdue rows use `text-destructive`, rows due within seven days `text-primary`. The header's actions slot holds a Radix **Period** select (30 days / 90 days / 12 months). The summary cards of the warranties view are left out.
- **Why**: Not present in mock. The warranties view is the closest dated-list pattern; the period select replaces its summary cards because the list mixes four kinds whose counts already sit on the tabs.
- **Approved by**: user (explicit) — pre-approved for #2805 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Reconcile when the upstream mock adds an Upcoming view.

#### 2026-12-19 — Warranties page: Expired holds the last 90 days, with a line for older ones

- **Issue/PR**: PR #3437
- **Mock**: [`WarrantiesView.tsx`](../../design-mocks/src/views/WarrantiesView.tsx) lists every expired item on the Expired tab, counts all of them on the tab's badge and on the Expired summary card, and ends the list with the last row. Its summary cards add up to every item.
- **Reality**: The Expired tab, its badge and the Expired summary card hold only the warranties that expired at most 90 days ago (`WARRANTY_RECENT_EXPIRED_DAYS` in `features/commodities/constants.ts`, counted from the UTC day). The card's label reads **Expired in the last 90 days** and the empty tab reads "No warranty expired in the last 90 days.". When older expired warranties exist, one line in `text-sm text-muted-foreground` follows the list, or sits in the empty state under its text: "N more warranties expired more than 90 days ago." with the link **See all expired warranties in All Items**, styled as the `link` button variant of the showcase (`text-primary underline-offset-4 hover:underline`, as on All Items' summary line). It opens All Items with the Expired warranty filter (`?warranty=expired`), which lists every expired warranty. The summary cards no longer add up to every item when such warranties exist.
- **Why**: Not present in mock. An expired warranty stops needing attention after a while, and a long Expired list buried the recent ones. The owner chose the window, the counters that follow it, and the link for the rest.
- **Approved by**: user (explicit), 2026-12-19.
- **Reversion plan**: Reconcile when the upstream mock limits the Expired tab or adds a link to older warranties.

#### 2026-12-19 — Warranties page: Items card views instead of the row list

- **Issue/PR**: PR #3414
- **Mock**: [`WarrantiesView.tsx`](../../design-mocks/src/views/WarrantiesView.tsx) draws the summary cards, the line tab strip, and under each tab one `Card p-0` list whose rows carry a status icon, the item name, a muted area line, and the date with days left on the right.
- **Reality**: The summary cards and the tabs are drawn as the mock draws them. Under the tabs the page uses the shared Items views (`components/items/ItemCollection.tsx`): photo cards by default, compact cards, or a list table, chosen with the same three-button toggle as All Items in the page header and kept per page in `localStorage` (`warranties:viewMode`). Each card and each list row shows the item's cover photo (or its item type icon), the name, the short name when it differs from the name (under the name in the list's item cell), the area, the warranty status icon, and the end date with "N days left" or "N days ago" in the row's tone. A card or the item name opens the item's Warranty tab, as a row did. The toggle is hidden before the group has its first item.
- **Why**: The owner asked for the Follow-up pages to show items the way All Items does, with photos and a choice of layout. A photo identifies an item faster than its name in a row list.
- **Approved by**: user (explicit), 2026-12-19, at their request.
- **Reversion plan**: Reconcile when the upstream mock draws the warranties list with item photos or a layout toggle.

#### 2026-12-19 — Follow-up pages the mock does not draw: Items card views

- **Issue/PR**: PR #3414
- **Mock**: No view for the Inbox, Upcoming, Maintenance, Lent out or In service pages exists in `design-mocks/src/views/`. The earlier entries here built them from the warranties row list or a `<Table>`.
- **Reality**: The Lent out page, which the mock does not draw, now uses the Items card views, and so do the Inbox, Upcoming, Maintenance and In service pages. Each keeps its header, tabs, counts, filters, pagination and row actions, and puts the shared `ItemCollection` below them: photo cards by default, compact cards, or a list table with a 36 px photo before the item name, chosen with the All Items toggle in the page header and kept per page in `localStorage` (`inbox:viewMode`, `upcoming:viewMode`, `maintenance:viewMode`, `loans:viewMode`, `services:viewMode`). Cards carry each page's facts (borrower and loan dates, provider and service dates, schedule and due dates, kind and date with days left, inbox reasons) and its status badge; the Inbox keeps its row buttons in every layout, and a draft or a batch of files shows its own icon in place of a photo. In the list layout, Maintenance, Lent out and In service keep the columns of their old tables. The Inbox and Upcoming had row lists, not tables, so their list layout puts the facts of a row in columns: Reason, Details and the row buttons on the Inbox; Kind, Title, Date and Due on Upcoming. A card's link is described by its facts and status, so a screen reader's list of links tells apart two cards of the same item, which Upcoming can show. The toggle is hidden while a page has nothing to lay out: before Maintenance, Lent out or In service has its first record, while the inbox is empty, and while nothing is due in the chosen Upcoming period. An empty tab of a page that has records keeps it.
- **Why**: Not present in mock. The owner asked for the Lent out page, then every Follow-up page, to list items like All Items does, with photos and a choice of layout; one shared component keeps the six pages and All Items alike.
- **Approved by**: user (explicit), 2026-12-19, at their request.
- **Reversion plan**: Reconcile when the upstream mock adds these views.

### Empty / Error / Loading states

#### 2026-12-17 — Welcome page without sample figures, with an invitation hint

- **Issue/PR**: #3296
- **Mock**: [NoGroupOnboardingView](../../design-mocks/src/views/EmptyStatesView.tsx) shows the hero, the create card and, under "or accept an invite", a card per pending invite with Decline and Accept. It has no stats strip.
- **Reality**: Above the create card the page matches the mock: no figures and no stats strip. Under the divider, which reads "or join with an invitation", one muted card with a mail icon says to open the invitation link and choose Accept invitation, because no endpoint lists a user's pending invites. The description mentions joining with an invitation, and the arrow in the Create group button is hidden from screen readers.
- **Why**: Example figures on this page read as the user's own inventory, and a user with no group has no figures yet. Invited users need to know that the link, not a new group, is their way in.
- **Approved by**: user (explicit), 2026-12-17, for the P2 acceptance criteria using the existing visual language.
- **Reversion plan**: Replace the hint with the mock's pending-invite cards when an endpoint lists a user's invites.

#### 2026-12-17 — First records, clear filters and read-only alternatives

- **Issue/PR**: #3280
- **Mock**: [EmptyStatesView](../../design-mocks/src/views/EmptyStatesView.tsx) shows first use without the full set of roles, tabs and query states.
- **Reality**: Items, places, sellers, item types and warranties omit idle search or summaries on first use. Empty tabs in Trash name the collection and link back to its source. Backup offers writes only to owners and administrators. Inbox and Upcoming let a member leave a filter with no results.
- **Why**: An empty tab can coexist with records elsewhere. Members need a usable next step even when they cannot create a record. See the [coverage checklist](empty-states.md).
- **Approved by**: user (explicit) for #3247, retaining the existing visual language.
- **Reversion plan**: Reconcile the corresponding first-use and filtered states when they reach the upstream mock.

#### 2026-12-17 — Only actionable checks and first-use guidance for tracking

- **Issue/PR**: #3276, #3278, #3280, #3281
- **Mock**: [EmptyStatesView](../../design-mocks/src/views/EmptyStatesView.tsx) provides a page-level pattern without dedicated tracking histories or Inbox checks.
- **Reality**: A first loan or repair starts from Open items. Tabs keep group totals when a filter has no matches, with Show all to restore the history. The Inbox omits empty optional checks and keeps their loading and retry states.
- **Why**: Members can distinguish an empty history, an empty tab and a failed request.
- **Approved by**: user (explicit) for #3247, retaining the existing visual language.
- **Reversion plan**: Reconcile this surface when the upstream mock includes the same workflow.

#### 2026-05-20 — Admin 403 page reuses the 404 empty-state pattern

- **Issue/PR**: #1752 / PR #1773
- **Mock**: [`design-mocks/src/views/EmptyStatesView.tsx`](../../design-mocks/src/views/EmptyStatesView.tsx) ships `NotFoundView` (404), `NoLocationGroupView`, `NoGroupOnboardingView`, `NoLocationView`, `NoAreaView`, `MaintenanceView` — but **no 403 / "access denied" surface**.
- **Reality**: `frontend/src/pages/admin/AdminForbiddenPage.tsx` (shown in-place by the `RequireSystemAdmin` guard for a signed-in non-admin) replicates the `NotFoundView` anatomy exactly — concentric muted circles + centred Lucide glyph (`ShieldAlert` instead of `SearchX`), `403` overline, bold heading, muted lede, single primary action — swapping only the glyph and copy.
- **Why**: Not present in mock. Issue #1752 requires a "403-style page (NOT a crash, NOT a silent redirect)". The closest analogue in the mock is the 404 empty state, so the page ports that pattern verbatim per the design-mock-fidelity fallback rule.
- **Approved by**: agent-suggested-then-user-confirmed — issue #1752 spec mandates the 403 page; the showcase-fallback pattern is the documented recipe for mock-silent surfaces.
- **Reversion plan**: If the upstream design adds a dedicated 403/forbidden empty state, port it and resolve this entry.

### Cross-cutting (theme, density, a11y, performance)

#### 2026-11-29 — Status colors reach 4.5:1 as text

- **Issue/PR**: #3106 / PR _pending_
- **Mock**: `--status-active`, `--status-expiring`, `--status-expired` and `--status-none` in [`design-mocks/src/index.css`](../../design-mocks/src/index.css) (L114–L117, `.dark` L164–L167). `WARRANTY_STATUS_CONFIG` in [`design-mocks/src/data/mock.ts`](../../design-mocks/src/data/mock.ts) (L583–L586) draws them as text on a `/10` tint of the same color; the dashboard's warranty breakdown draws them as bars.
- **Reality**: `frontend/src/index.css` sets light `--status-active` from `oklch(0.72 0.17 145)` to `oklch(0.475 0.149 145)`, `--status-expiring` from `oklch(0.78 0.18 75)` to `oklch(0.525 0.11 75)`, `--status-expired` from `oklch(0.65 0.22 25)` to `oklch(0.535 0.217 25)` and `--status-none` from `oklch(0.6 0 0)` to `oklch(0.52 0 0)`. In dark mode `--status-active` goes from `oklch(0.62 0.17 145)` to `oklch(0.65 0.17 145)`, `--status-expired` from `oklch(0.62 0.22 25)` to `oklch(0.65 0.22 25)` and `--status-none` from `oklch(0.5 0 0)` to `oklch(0.63 0 0)`; `--status-expiring` keeps the mock's value. The hue stays, and the chroma drops only where the darker color would leave sRGB. Text on its own tint over the page, the worst case, goes in light mode from 1.99 to 4.68 (active), 1.83 to 4.61 (expiring), 3.03 to 4.63 (expired) and 3.39 to 4.64 (none); in dark mode from 4.23 to 4.64 (active), 4.14 to 4.62 (expired) and 2.82 to 4.64 (none), with expiring at 6.24. The same tokens fill the Warranty health bars, the admin status dots and the maintenance dot. Against the `bg-muted` track the bars go from 1.74–3.36 to 4.68–5.33 in light mode and from 2.63–6.23 to 4.40–6.23 in dark mode.
- **Why**: The status colors are text in 67 places (warranty, export, file and admin badges, the dashboard and warranty stats) and a fill in a few. As text they reached 1.8:1 to 4.0:1 in light mode, under the 4.5:1 that [accessibility.md](accessibility.md) asks for text. A separate text token would give every badge two colors to keep in step, and the darker fill also clears the 3:1 a bar needs. `frontend/src/__tests__/token-contrast.test.ts` measures each status on the card, the page, a popover and its tint in both modes, and keeps the four at least 0.08 apart in OKLab.
- **Approved by**: user (explicit) — the owner approved fixing #3106 to #3110 although the fix departs from the mock
- **Reversion plan**: Bring these values into `inventario-design`'s `src/index.css`; this entry is then resolved.

#### 2026-11-29 — Destructive red reaches 4.5:1 on its tint

- **Issue/PR**: #3109 / PR _pending_
- **Mock**: `--destructive: oklch(0.577 0.245 27.325)` in [`design-mocks/src/index.css`](../../design-mocks/src/index.css) (L106). [`BackupView.tsx`](../../design-mocks/src/views/BackupView.tsx) draws the failed chip as `text-destructive` on `bg-destructive/10` (L140) and the error line as `text-destructive` (L340).
- **Reality**: Light `--destructive` is `oklch(0.532 0.217 27.325)` in `frontend/src/index.css`; dark keeps the mock's `oklch(0.704 0.191 22.216)`. In light mode the red goes from 4.76 to 5.86 on the card, from 4.56 to 5.61 on the page, from 4.18 to 5.13 on the danger zone's `/5` tint, from 3.83 to 4.68 on a `/10` tint over the page, and from 4.52 to 5.39 as the description of a destructive `Alert` (the red at 90%). White text on a destructive button or badge goes from 4.76 to 5.86. In dark mode the same surfaces stay at 5.10 or more.
- **Why**: The red is error text, danger-zone text, failed chips and destructive menu items; on its own tint it fell to 3.8:1. The chroma drops to the sRGB boundary at the new lightness, so the measured color is the one every display shows.
- **Approved by**: user (explicit) — the owner approved fixing #3106 to #3110 although the fix departs from the mock
- **Reversion plan**: Bring the value into `inventario-design`'s `src/index.css`; this entry is then resolved.

#### 2026-11-29 — Focused destructive menu item keeps the `/10` tint in dark mode

- **Issue/PR**: #3132 / PR _pending_; upstream `denisvmedia/inventario-design#19`
- **Mock**: `DropdownMenuItem` in [`design-mocks/src/components/ui/dropdown-menu.tsx`](../../design-mocks/src/components/ui/dropdown-menu.tsx) (L77) draws a focused `variant="destructive"` item as `text-destructive` on `focus:bg-destructive/10`, and on `dark:data-[variant=destructive]:focus:bg-destructive/20` in dark mode. `context-menu.tsx` (L129) and `menubar.tsx` (L104) do the same.
- **Reality**: `frontend/src/components/ui/dropdown-menu.tsx` drops the `dark:data-[variant=destructive]:focus:bg-destructive/20` class, so the focused item takes the `/10` tint in both modes. In dark mode the red label on the popover goes from 4.31 to 5.10; light mode stays at 4.88. The frontend has no context menu or menubar primitive, and no other primitive in `src/components/ui` tints a focused item with destructive.
- **Why**: 4.31 is under the 4.5:1 that [accessibility.md](accessibility.md) asks for text. The other fix, a lighter dark `--destructive`, would change every destructive surface in dark mode for one state. `frontend/src/__tests__/token-contrast.test.ts` reads every `focus:bg-destructive/NN` class from the ui primitives and measures the red on that tint over the popover in the modes the class applies to; the `/g/:groupSlug/views` case "focused destructive menu item" of `e2e/tests/a11y-routes.spec.ts` focuses Delete in a saved view's menu and scans the focused item with axe in both themes.
- **Approved by**: user (explicit) — the owner approved the `/10` fix for #3132 although the mock keeps `/20`
- **Reversion plan**: The deviation goes away once `inventario-design` fixes the dark tint in its menu primitives (`denisvmedia/inventario-design#19`) and the mirror is synced; this entry is then resolved.

#### 2026-11-29 — Red menu items take the destructive variant

- **Issue/PR**: #3141 / PR _pending_; upstream `denisvmedia/inventario-design#21`
- **Mock**: Sign out in [`design-mocks/src/components/AppSidebar.tsx`](../../design-mocks/src/components/AppSidebar.tsx) (L278), Revoke and Remove in [`MembersView.tsx`](../../design-mocks/src/views/MembersView.tsx) (L228, L400), Remove in [`admin/GroupDetailView.tsx`](../../design-mocks/src/views/admin/GroupDetailView.tsx) (L242) and the dropdown example of [`UIShowcaseView.tsx`](../../design-mocks/src/views/UIShowcaseView.tsx) (L854) are default `DropdownMenuItem`s with `className="text-destructive focus:text-destructive"`. Focused or hovered, such an item takes the default `focus:bg-accent` of [`dropdown-menu.tsx`](../../design-mocks/src/components/ui/dropdown-menu.tsx) (L77), so the red label sits on the amber accent. The icon has no color of its own and stays `text-muted-foreground`.
- **Reality**: Sign out in `frontend/src/components/AppSidebar.tsx`, Remove in `components/admin/MembershipEditor.tsx`, Remove and Revoke in `pages/groups/MembersPage.tsx`, and Delete in the area menu of `pages/locations/LocationDetailPage.tsx` and the location card menu of `pages/locations/LocationsListPage.tsx` take `variant="destructive"` and drop the two color classes; Sign out keeps `gap-2` and the `dropdown-item--logout` hook that the e2e specs click. The label stays red, and focused the item sits on the variant's `bg-destructive/10` tint instead of the accent: 4.88:1 in light mode and 5.10:1 in dark mode (with the `/10` dark tint of the entry above), up from 3.65:1 and 1.14:1. The icon turns red, as the variant colors it. The two location menus are not in the mock; they copied the same classes.
- **Why**: 3.65:1 and 1.14:1 are under the 4.5:1 that [accessibility.md](accessibility.md) asks for text; in dark mode a keyboard user can barely read the focused label. The primitive already has the variant for this, and the saved views menu uses it. `frontend/src/__tests__/token-contrast.test.ts` ("red menu items") parses every component and fails on a menu, select or command item that holds a `text-destructive` class without being a `variant="destructive"` `DropdownMenuItem`.
- **Approved by**: user (explicit) — the owner approved the variant for #3141 although the mock keeps the classes
- **Reversion plan**: The deviation goes away once `inventario-design` uses the variant on these items (`denisvmedia/inventario-design#21`) and the mirror is synced; this entry is then resolved.

#### 2026-12-17 — A check mark on a highlighted option takes the option's text color

- **Issue/PR**: #3148 / PR #3334
- **Mock**: The group switcher in [`design-mocks/src/components/LocationGroupSwitcher.tsx`](../../design-mocks/src/components/LocationGroupSwitcher.tsx) (L70) marks the active group with `<Check className="size-4 text-primary shrink-0" />` inside a `DropdownMenuItem`, which highlights on `focus:bg-accent`. `SelectItem` in [`design-mocks/src/components/ui/select.tsx`](../../design-mocks/src/components/ui/select.tsx) (L112, L122) draws its check mark without a class, so the item's `[&_svg:not([class*='text-'])]:text-muted-foreground` colors it muted, on the accent too.
- **Reality**: The check marks of the sidebar group switcher (`frontend/src/components/GroupSelector.tsx`), the header group switcher next to the role badge (`GroupRoleCluster.tsx`) and the currency picker (`CurrencyCombobox.tsx`) keep `text-primary` at rest and add `in-data-[highlighted]:text-current`, or `in-data-[selected=true]:text-current` in the currency picker's `CommandItem`. The check mark of `SelectItem` in `components/ui/select.tsx` takes `text-muted-foreground in-data-[highlighted]:text-current`. On a highlighted option the check mark turns `text-accent-foreground` with the label: in dark mode it goes from 1.75:1 (primary) and 1.28:1 (muted) to 8.02:1 on the accent, in light mode from 9.73:1 and 3.76:1 to 10.87:1. At rest nothing changes. The two other pickers are not in the mock: the header switcher is a logged deviation (#1258) and the mock's currency picker has no check mark; both copied the switcher's.
- **Why**: The check mark shows which option is selected, so it needs the 3:1 of WCAG 1.4.11; on the dark accent it all but disappeared. A select opens with its selected option highlighted, so every select in the app showed its check mark at 1.28:1 in dark mode. `frontend/src/__tests__/token-contrast.test.ts` measures the check mark at rest and on the accent in both modes, and fails on a `Check` or `CheckIcon` with a text color inside a menu, select or command item that does not follow the item's text when highlighted. The mock has the same defect in `LocationGroupSwitcher.tsx` L70 and in its `SelectItem`; it has to be reported to `inventario-design`.
- **Approved by**: user (explicit), 2026-12-17, for the #3148 contrast fix, including the `SelectItem` check mark.
- **Reversion plan**: The deviation goes away once `inventario-design` makes these check marks follow the item's text and the mirror is synced; this entry is then resolved.

#### 2026-12-17 — Secondary text and icons on a highlighted item take the item's text color

- **Issue/PR**: #3335 / PR #3346
- **Mock**: The item primitives mute an icon without a text class (`[&_svg:not([class*='text-'])]:text-muted-foreground`) and keep it muted on the accent: `DropdownMenuItem` and `DropdownMenuSubTrigger` in [`design-mocks/src/components/ui/dropdown-menu.tsx`](../../design-mocks/src/components/ui/dropdown-menu.tsx) (L77, L214), `SelectItem` in [`ui/select.tsx`](../../design-mocks/src/components/ui/select.tsx) (L112) and `CommandItem` in [`ui/command.tsx`](../../design-mocks/src/components/ui/command.tsx) (L150); `DropdownMenuShortcut` (L187) and `CommandShortcut` (L166) are muted too. Content with a muted or primary class stays that color on a highlighted item: the user menu icons in [`AppSidebar.tsx`](../../design-mocks/src/components/AppSidebar.tsx) (L269, L273), the subtitles and the arrow of the command palette rows in [`CommandPalette.tsx`](../../design-mocks/src/components/CommandPalette.tsx) (L92, L94, L116, L146), the group icon and description in [`LocationGroupSwitcher.tsx`](../../design-mocks/src/components/LocationGroupSwitcher.tsx) (L63, L67), the role icon and description of the invite role select in [`MembersView.tsx`](../../design-mocks/src/views/MembersView.tsx) (L276, L279), the role icons in [`admin/GroupDetailView.tsx`](../../design-mocks/src/views/admin/GroupDetailView.tsx) (L225, L332), the count in [`FileBrowserView.tsx`](../../design-mocks/src/views/FileBrowserView.tsx) (L576), and the `text-foreground` check mark of [`ui/combobox.tsx`](../../design-mocks/src/components/ui/combobox.tsx) (L175).
- **Reality**: `DropdownMenuItem`, `DropdownMenuSubTrigger` and `SelectItem` in `frontend/src/components/ui/` add `focus:[&_svg:not([class*='text-'])]:text-current`, the sub-trigger also `data-[state=open]:[&_svg:not([class*='text-'])]:text-current`, and `CommandItem` `data-[selected=true]:[&_svg:not([class*='text-'])]:text-current`, so an icon without a text class turns `text-accent-foreground` with the label; the shortcuts follow the item the same way. Muted or colored content adds `in-data-[highlighted]:text-current`, or `in-data-[selected=true]:text-current` in a `CommandItem`: the user menu icons (`AppSidebar.tsx`), the page section and result subtitles of `CommandPalette.tsx`, the symbol and name of `CurrencyCombobox.tsx`, the field type of `CustomFieldsEditor.tsx`, the Attach existing description of `EntityFilesPanel.tsx`, the group icon of `GroupSelector.tsx`, the role icons of `admin/MembershipEditor.tsx` and the invite dialog of `pages/groups/MembersPage.tsx`, the unknown seller of `CommoditiesListPage.tsx`, the counts of `tags/TagFilterMenu.tsx`, and the warning icon of a saved view (`SavedViewControl.tsx`). The include and exclude marks of `TagFilterMenu.tsx` give their icons `text-current`, so they take the mark's own text color at rest instead of the primitive's muted one. Three custom rows on the accent follow the same rule: the header group switcher (`GroupRoleCluster.tsx`) sets `text-accent-foreground` while open and its chevron follows on hover and while open, the page numbers of the PDF viewer's thumbnail rail (`PdfFullViewer.tsx`) take `text-accent-foreground` on hover, and the item type icon picker (`ItemTypeIconPicker.tsx`) hovers in `text-accent-foreground` instead of `text-foreground`. On a highlighted row muted text goes from 1.28:1 to 8.02:1 in dark mode and from 3.76:1 to 10.87:1 in light mode; the group icon goes from 1.65:1 to 8.51:1 in dark mode. At rest nothing changes, except that the tag filter's include mark icon goes from 2.59:1 (light) and 2.24:1 (dark) to 14.93:1 and 13.01:1, and the exclude mark icon from 1.03:1 and 1.12:1 to 5.87:1 and 2.89:1; white on the dark red of the exclude mark stays under 3:1, which the mark's own colors decide.
- **Why**: Text needs 4.5:1 and an icon 3:1 (WCAG 1.4.3, 1.4.11). The currency picker's name and symbol, the palette's subtitles and the invite role descriptions all but disappeared on the dark accent. `frontend/src/__tests__/token-contrast.test.ts` measures muted text at rest and the followed text on the accent in both modes, and scans every menu, select and command item (with the components defined in the same file) for content with a color of its own that does not follow the highlight, for an icon without a text class on an opaque tile, and the primitives for a state that sets the accent without letting icons follow. Content on an opaque tile of its own, such as the `bg-muted` icon tile of a palette result, keeps its color. The mock has the same defect in the files listed above; it has to be reported to `inventario-design`.
- **Approved by**: user (explicit), 2026-12-17, for the #3335 contrast fix, including the tag filter marks, the header group switcher, the PDF thumbnail rail and the item type icon picker.
- **Reversion plan**: The deviation goes away once `inventario-design` lets the content of a highlighted item follow its text and the mirror is synced; this entry is then resolved.

#### 2026-12-17 — Selected file rows, the picker's selected file, ghost button hover and the exclude mark keep their contrast

- **Issue/PR**: #3347 / PR _pending_
- **Mock**: The file list in [`design-mocks/src/views/FileBrowserView.tsx`](../../design-mocks/src/views/FileBrowserView.tsx) (L716, L741) puts a selected row on `bg-accent` and keeps the colors of its content: the title, the muted attachment, date and size, the `FILE_COLORS` icon, the category chip and the tag pills. On the dark accent the title is 2.25:1, the muted text 1.28:1 and the colors 1.0:1 to 1.4:1; in light mode the muted text is 3.76:1 and the colors 3.3:1 to 3.9:1. The ghost variant of [`ui/button.tsx`](../../design-mocks/src/components/ui/button.tsx) (L20) hovers on `dark:hover:bg-accent/50` with `hover:text-accent-foreground`, 2.82:1 on the page and 3.20:1 on a popover in dark mode. Its red ghost buttons, in [`TagsView.tsx`](../../design-mocks/src/views/TagsView.tsx) (L314), [`FilePreviewDialog.tsx`](../../design-mocks/src/components/FilePreviewDialog.tsx) (L156), [`ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) (L371) and [`LocationPickerView.tsx`](../../design-mocks/src/views/LocationPickerView.tsx) (L305), need a dark text color too once the variant sets one. The mock has no attachment picker and no tag filter (see their entries); the picker's `bg-accent/40` and the exclude mark's `bg-destructive text-white` are the frontend's.
- **Reality**: `frontend/src/components/files/FileListRow.tsx` marks both row layouts with `data-selected` and sets `data-[selected=true]:bg-accent data-[selected=true]:text-accent-foreground`. The title follows the row, and the leading icon, the attachment, the tags, the date and the size add `in-data-[selected=true]:text-current`. The category chip and the mobile leading tile follow as well, since their `/10` tints let the accent through; the opaque `bg-muted` tile of an uncategorized or other file keeps its muted color (4.87:1). The row keeps the mock's full accent, and its content is 7.43:1 to 8.02:1 in dark mode and 9.36:1 to 10.87:1 in light mode; colored icons, the chip and the tags lose their color while the row is selected. `PickerFile.tsx` keeps `bg-accent/40` in light mode (muted text 4.86:1) and takes `dark:bg-accent/15` in dark mode, where muted text goes from 2.82:1 to 4.88:1; `ring-2 ring-primary` marks the selected file in both modes. The ghost variant in `components/ui/button.tsx` adds `dark:hover:text-foreground`, so its text and icons go from 2.82:1 to 6.42:1 on the page, 6.00:1 on a card, 5.65:1 on a popover and 5.41:1 on muted; light mode is unchanged. That class outranks a call site's `hover:text-destructive` in dark mode, so the 14 red ghost buttons add `dark:hover:text-destructive` next to `dark:hover:bg-destructive/10` and stay red on hover. The exclude mark of `components/tags/TagFilterMenu.tsx` takes `dark:bg-[color-mix(in_oklab,var(--destructive)_60%,var(--popover))]`, the destructive button's dark fill (`dark:bg-destructive/60` over the popover) mixed opaque: its white icon goes from 2.89:1 to 5.99:1, at rest and on a highlighted option. A translucent `/60` would let the accent of a highlighted option through (2.81:1).
- **Why**: Text needs 4.5:1 and an icon 3:1 (WCAG 1.4.3, 1.4.11). On a file row a lighter accent tint fails in dark mode above 10% (muted text 4.44:1 and the category chips 4.17:1 at 15%), and at 10% it hardly differs from the row's `hover:bg-muted/40`; so the selected row keeps the full accent and its content follows, the rule of a highlighted menu row (#3335). The picker's ring already marks the selection, so a lighter tint is the smaller change there. `frontend/src/__tests__/token-contrast.test.ts` measures each pair in both modes, reading the ghost classes from `buttonVariants` and the picker tint and the exclude mark from their sources. It fails on an element that sets `bg-accent` without `text-accent-foreground` in the same state, on content of a `data-[...]:bg-accent` row that keeps its own color, and on a red ghost button without the dark red text. `components/files/__tests__/FileListRow.test.tsx` checks the classes a selected row renders for each kind of file, including the colors that come from the file config. The mock has the same defects in the files listed above; they have to be reported to `inventario-design`.
- **Approved by**: user (explicit), 2026-12-17, for the #3347 contrast fix.
- **Reversion plan**: The deviation goes away once `inventario-design` fixes the selected file row and the ghost hover and the mirror is synced; this entry is then resolved.

#### 2026-12-18 — Outline buttons keep their label readable on hover in dark mode

- **Issue/PR**: #3352
- **Mock**: The outline variant of [`ui/button.tsx`](../../design-mocks/src/components/ui/button.tsx) (L16) hovers on `dark:hover:bg-input/50` with `hover:text-accent-foreground`, the near-black text of the amber accent. In dark mode the label on hover is 1.17:1 on the page, 1.29:1 on a card or the sidebar, 1.42:1 on a popover and 1.53:1 on muted. The red outline trigger of [`FileDetail.tsx`](../../design-mocks/src/components/FileDetail.tsx) (L302) sets `hover:text-destructive` and stays red on hover; the one in [`ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) (L705) and Delete account in [`SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx) (L393) take the variant's hover text.
- **Reality**: The outline variant in `frontend/src/components/ui/button.tsx` adds `dark:hover:text-foreground`, as the ghost variant does (#3347). On hover its label is 15.40:1 on the page, 14.04:1 on a card or the sidebar, 12.74:1 on a popover and 11.79:1 on muted; light mode is unchanged (10.87:1 on the accent). That class outranks a call site's `hover:text-destructive` in dark mode, so the seven red outline triggers that turn red on hover (the item, location and area pages, the file detail sheet, the trash table and the admin user and tenant pages) add `dark:hover:text-destructive`. They stay red on hover: 5.98:1 on the page, 5.46:1 on a card and 4.95:1 on a popover on the variant's dark tint, and 4.68:1 to 4.88:1 on their `/10` red tint in light mode. Delete account and Delete group in the danger zones do not turn red on hover in either mode, as in the mock; in dark mode their label takes the foreground on hover.
- **Why**: Text needs 4.5:1 (WCAG 1.4.3); the label of every outline button all but disappeared on hover in dark mode. `frontend/src/__tests__/token-contrast.test.ts` reads the hover classes of the ghost and outline variants from `buttonVariants` and measures them in both modes, measures red text on the hover tints of both variants, and fails on an outline button that turns red on hover without `hover:bg-destructive/10` and `dark:hover:text-destructive`. The mock has the same defect in `ui/button.tsx`; it has to be reported to `inventario-design`.
- **Approved by**: user (explicit), 2026-12-18
- **Reversion plan**: The deviation goes away once `inventario-design` sets the dark hover text of the outline variant and the mirror is synced; this entry is then resolved.

#### 2026-12-18 — The focus ring on a selected file row takes the row's text color

- **Issue/PR**: #3352
- **Mock**: The file list in [`FileBrowserView.tsx`](../../design-mocks/src/views/FileBrowserView.tsx) (L716, L741) selects a row by a click on it; its rows take no keyboard focus and have no checkbox (see "Files page keeps the multi-select BulkBar" under Files & Attachments). A selected row sits on `bg-accent`. The mock's focus color is `--ring` ([`index.css`](../../design-mocks/src/index.css) L111, L162), and its checkbox primitive rings the focused box with `focus-visible:ring-ring/50` ([`ui/checkbox.tsx`](../../design-mocks/src/components/ui/checkbox.tsx) L17). On the accent `--ring` is 1.01:1 in dark mode and 2.04:1 in light mode, `ring/50` 1.00:1 and 1.40:1.
- **Reality**: In `frontend/src/components/files/FileListRow.tsx` the desktop row draws the focus ring of its button: `ring-inset` and `has-[>button:not([role=checkbox]):focus-visible]:ring-2`, in `ring-ring`, and in `data-[selected=true]:ring-accent-foreground` on a selected row. The ring frames the whole row, inside its edges. The mobile button sits inside its row's padding and keeps its ring, which takes `in-data-[selected=true]:ring-accent-foreground`. The checkbox of a selected row takes `focus-visible:ring-accent-foreground` with a 2 px `ring-offset-accent` gap. On a selected row the button's and the checkbox's rings go from 1.01:1 and 1.00:1 to 8.02:1 in dark mode, and from 2.04:1 and 1.40:1 to 10.87:1 in light mode. An unselected row keeps `ring-ring`: 3.27:1 on the card and 3.07:1 on its hover tint in light mode, 7.29:1 and 6.91:1 in dark mode.
- **Why**: A focus indicator needs 3:1 against the colors next to it (WCAG 1.4.11); on a selected row a keyboard user could not see which control had the focus. The row's content already takes accent-foreground (#3347). No color reaches 3:1 on both the dark accent and the dark card (accent-foreground on the card is 1.11:1), so the ring of the desktop button, which is as tall as its row, is drawn inside the row on the row's own background. The checkbox's fill is as dark as its ring, and the gap keeps the ring apart from the box. `frontend/src/__tests__/token-contrast.test.ts` reads the ring colors from `FileListRow.tsx` and measures them on a selected and an unselected row in both modes; `components/files/__tests__/FileListRow.test.tsx` checks the classes a selected row renders, and that the checkbox of an unselected row keeps the primitive's.
- **Approved by**: user (explicit), 2026-12-18
- **Reversion plan**: Permanent while the mock's file list has no keyboard focus or checkbox; reconcile if it gains them.

#### 2026-12-18 — A checked checkbox on a selected file row takes the row's text color in dark mode

- **Issue/PR**: #3352
- **Mock**: The checkbox primitive in [`ui/checkbox.tsx`](../../design-mocks/src/components/ui/checkbox.tsx) (L17) fills a checked box with `bg-primary` and draws the check in `primary-foreground`. The mock's file list has no checkbox (see "Files page keeps the multi-select BulkBar" under Files & Attachments). On the dark accent of a selected file row the light amber fill is 1.75:1; the check is 13.01:1 on its fill.
- **Reality**: A selected row in `frontend/src/components/files/FileListRow.tsx` gives its checkbox `dark:data-[state=checked]:bg-accent-foreground dark:data-[state=checked]:border-accent-foreground dark:data-[state=checked]:text-primary`; `cn` drops the primitive's `dark:data-[state=checked]:bg-primary`. In dark mode the box goes from 1.75:1 to 8.02:1 on the accent, with the primary check at 14.03:1 on the dark fill. Light mode keeps the primitive's dark brown fill, 9.73:1 on the accent with the check at 14.93:1. The checkbox does not change anywhere else, an unselected row included; the unchecked border (`border-input`, 1.35:1 on the card in light mode and 1.40:1 in dark mode) is out of this change.
- **Why**: The edge of a control needs 3:1 (WCAG 1.4.11); in dark mode only the check showed where the box was. On the dark amber row the fill has to be dark, and the row's own text color is the darkest token. `frontend/src/__tests__/token-contrast.test.ts` measures the fill on the accent and the check on the fill in both modes, with the classes of the selected row in `FileListRow.tsx` over the primitive's; `components/files/__tests__/FileListRow.test.tsx` checks that a selected row's checkbox renders them in place of the primitive's.
- **Approved by**: user (explicit), 2026-12-18
- **Reversion plan**: Permanent while the mock's file list has no checkbox; reconcile if it gains one.

#### 2026-11-29 — Chart colors as text take a `-foreground` shade

- **Issue/PR**: #3108 / PR _pending_
- **Mock**: The mock draws chart colors as text: the file category tiles and file icons of [`FileBrowserView.tsx`](../../design-mocks/src/views/FileBrowserView.tsx) (L79–L95, L119, L156, L162–L164), the `#tag` labels of `FILE_TAGS` in [`mock.ts`](../../design-mocks/src/data/mock.ts) (L466–L470), and the User role badge `bg-chart-3/10 text-chart-3` of [`MembersView.tsx`](../../design-mocks/src/views/MembersView.tsx) (L61).
- **Reality**: `frontend/src/index.css` adds `--chart-1-foreground` to `--chart-4-foreground` (registered as `--color-chart-N-foreground`); `--chart-1` to `--chart-5` keep the mock's values, so the `bg-chart-N/10` tints do not change. Light values: chart-1 `oklch(0.535 0.112 75)` for the mock's `oklch(0.7 0.16 75)`, chart-2 `oklch(0.515 0.14 145)` for `oklch(0.65 0.14 145)`, chart-3 `oklch(0.485 0.088 220)` for `oklch(0.6 0.14 220)`, chart-4 `oklch(0.515 0.127 55)` for `oklch(0.75 0.18 55)`. Dark values: chart-1 `oklch(0.75 0.158 75)` and chart-4 `oklch(0.72 0.178 55)` (the mock's colors pulled into sRGB), chart-2 the mock's `oklch(0.62 0.17 145)`, chart-3 `oklch(0.655 0.119 220)` for `oklch(0.6 0.15 220)`. The file category tiles, `#tag` labels and file icons in `frontend/src/features/files/constants.ts`, the User role badge in `RoleBadge.tsx` and the tag icon and file chip of `CommodityFormDialog.tsx` use the `-foreground` shade. On their own `/10` tint over the card the labels go in light mode from 2.49 to 4.80 (chart-1), 2.77 to 4.80 (chart-2), 3.23 to 5.52 (chart-3) and 2.18 to 5.40 (chart-4), and in dark mode from 4.63 to 5.42 (chart-3); dark chart-1, chart-2 and chart-4 stay at 6.86, 4.82 and 6.08. The category badge of a file card without a thumbnail goes from 1.87 to 4.65 (chart-4) and 2.85 to 4.64 (chart-3) in light mode. That badge sits on the card's fallback tile, which `FileCard.tsx` draws straight on the card, as the mock does; `bg-muted` stays under the preview only while a thumbnail loads.
- **Why**: A chart color is a fill for data. As text it reached 1.9:1 to 3.6:1 in light mode, under 4.5:1. Darker chart colors would wash every tint and chart darker; a text shade fixes the labels and leaves the fills. `frontend/src/__tests__/token-contrast.test.ts` measures each label on the surfaces it sits on, and fails on any `text-chart-N` in `src/` without `-foreground`.
- **Approved by**: user (explicit) — the owner approved fixing #3106 to #3110 although the fix departs from the mock
- **Reversion plan**: Add the four `-foreground` tokens to `inventario-design` and use them where it draws a chart color as text; this entry is then resolved.

#### 2026-11-27 — Delete triggers: one red outline or ghost trigger, with the label and size of their neighbors

- **Issue/PR**: #2914
- **Mock**: On a detail surface the delete trigger is an icon-only `variant="outline" size="sm"` button with `text-destructive hover:bg-destructive/10` ([`ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) L705; [`FileDetail.tsx`](../../design-mocks/src/components/FileDetail.tsx) L302 adds `hover:text-destructive`). On a row it is a ghost button, icon-only `size-7` in [`TagsView.tsx`](../../design-mocks/src/views/TagsView.tsx) L314, labeled `size="sm"` in [`FilePreviewDialog.tsx`](../../design-mocks/src/components/FilePreviewDialog.tsx) L153. The mock has no header delete on a location or area page (delete sits in the card menu) and no maintenance, supplies or reminders surface.
- **Reality**: Every delete trigger listed in `devdocs/frontend/components.md` → Delete triggers takes `text-destructive hover:bg-destructive/10 hover:text-destructive`, the item page's included. The location and area headers keep the labeled default-size outline button, the size of Insurance report and Edit next to it. The file detail sheet's footer keeps its labeled `sm` outline button next to the labeled Edit. The maintenance schedule card keeps its labeled ghost `sm` button next to I did this and Edit. The supplies and reminders rows keep their `size="icon"` ghost button next to the same-size Edit.
- **Why**: The triggers match the mock's variant and colors for their place. The label and size follow the buttons beside each trigger, so a row or header does not mix icon-only and labeled actions or two heights.
- **Approved by**: user (explicit) — pre-approved for #2914 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: Move the location and area delete into a menu if `inventario-design` draws one for those headers; otherwise permanent.

#### 2026-11-26 — Long-form dialogs fill the screen below `sm`

- **Issue/PR**: #1627 / PR #2904
- **Mock**: Every dialog in the mock is the shadcn centered card at every width: [`design-mocks/src/components/ui/dialog.tsx`](../../design-mocks/src/components/ui/dialog.tsx) keeps a 16px margin on each side below `sm` and opens with a fade and zoom. [`AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx), [`LocationDialog.tsx`](../../design-mocks/src/components/LocationDialog.tsx) and [`AreaDialog.tsx`](../../design-mocks/src/components/AreaDialog.tsx) have no phone layout of their own.
- **Reality**: `frontend/src/components/ui/dialog.tsx` adds `variant="fullscreen-mobile"` to `DialogContent`. Below 640px the dialog covers the screen edge to edge (`100dvh`, no border, radius or shadow) and scrolls inside; `DialogHeader` sticks to the top with a bottom border and carries its own close button, the first control, so it takes the focus on open; `DialogFooter` sticks to the bottom with a top border and pads itself by `env(safe-area-inset-bottom)`. The dialog slides up from the bottom on open and down on close (a fade under reduced motion). From 640px up it is the centered card, which with this variant is never taller than the screen minus 2rem and scrolls as a whole (a phone held sideways). The variant is used by the item create/edit dialog (every step, the AI scan step included), location, area, custom field, seller, currency change, add from files, upload files, attach an existing file, restore from export, lend, edit loan, send for service, maintenance schedule, reminder, create API token and feedback dialogs. Confirmations and short dialogs stay centered cards at every width and open above a full-screen dialog. The on-screen keyboard, the back gesture and toasts: see "Full-screen dialogs on phones: keyboard, back gesture, toasts" below.
- **Why**: The owner approved the full-screen layout for every long-form dialog on 2026-11-26 (#1627): on a 375–412px phone the card loses 32px of width to its margins and a tall dialog's top runs off the screen.
- **Approved by**: user (explicit) — owner decision of 2026-11-26 on #1627.
- **Reversion plan**: Follow the mock if `inventario-design` adds a phone layout for dialogs; otherwise permanent.

#### 2026-11-26 — Full-screen dialog header below `sm`: left-aligned, 44px close button

- **Issue/PR**: #1627 / PR #2904
- **Mock**: [`design-mocks/src/components/ui/dialog.tsx`](../../design-mocks/src/components/ui/dialog.tsx) `DialogHeader` is `text-center sm:text-left`, so below `sm` the title and description are centered; the only close button is the 16px icon in the corner of the card.
- **Reality**: In the `fullscreen-mobile` variant the header text is left-aligned at every width, and below `sm` the header holds a 44px square close button at its right edge; the title keeps 56px clear of it.
- **Why**: A centered title collides with the close button that sits in the same row of the sticky header. 44px is the tap-target minimum of [14-accessibility.md](design/14-accessibility.md).
- **Approved by**: agent-suggested; accepted in the review of PR #2904 (2026-11-26).
- **Reversion plan**: Follow the mock if `inventario-design` adds a phone layout for dialogs.

#### 2026-11-26 — Full-screen dialog footer below `sm`: one row

- **Issue/PR**: #1627 / PR #2904
- **Mock**: [`design-mocks/src/components/ui/dialog.tsx`](../../design-mocks/src/components/ui/dialog.tsx) `DialogFooter` is `flex-col-reverse sm:flex-row sm:justify-end`, so below `sm` the buttons stack in a column.
- **Reality**: In the `fullscreen-mobile` variant the footer lays its buttons out in a row at every width, aligned to the end, and wraps to a second row when they do not fit.
- **Why**: The footer stays pinned to the bottom of the screen; stacked, three or four buttons would take a fifth of a phone screen.
- **Approved by**: agent-suggested; accepted in the review of PR #2904 (2026-11-26).
- **Reversion plan**: Follow the mock if `inventario-design` adds a phone layout for dialogs.

#### 2026-11-27 — Write actions left out for a role the server refuses

- **Issue/PR**: #2886, #3038
- **Mock**: Every view draws every action for one all-powerful member: [`AppSidebar.tsx`](../../design-mocks/src/components/AppSidebar.tsx) and [`DashboardView.tsx`](../../design-mocks/src/views/DashboardView.tsx) (Add item), [`ItemsView.tsx`](../../design-mocks/src/views/ItemsView.tsx) (Add item, the bulk bar), [`ItemDetail.tsx`](../../design-mocks/src/components/ItemDetail.tsx) (Edit, Delete, Change status, Add Supply Link), [`FileBrowserView.tsx`](../../design-mocks/src/views/FileBrowserView.tsx) (Upload, selection), [`LocationPickerView.tsx`](../../design-mocks/src/views/LocationPickerView.tsx) (add location and area, edit, delete) and [`TagsView.tsx`](../../design-mocks/src/views/TagsView.tsx) (create, rename, delete). The mock has no read-only or role-limited state.
- **Reality**: A page offers a write action only when `useGroupPermissions()` (`frontend/src/features/group/roles.ts`) says the caller's role passes the server's gate for it. A viewer gets no Add item (sidebar, Dashboard, Items list), no bulk move, edit or delete (Print labels stays), no Edit, Delete, Change status, quick edit, upload or attach on an item's page, no upload, selection, Edit, Delete or Remove attachment on the Files page and in the file sheet wherever it opens, no create, rename or delete on the Tags, Sellers, Item types and Custom fields pages, no attach or drop zone on the location and area pages, and no add location, add area, edit or delete. The item page's Lend, Service, Supplies and Maintenance tabs and its reminders give a viewer no Lend, Send for service, Add link, Add schedule or Add reminder, and no action on a loan, service, supply link, schedule or reminder; a supply link keeps Open, and a paused schedule keeps its Paused badge without the switch. Their empty states tell a viewer only the state ("Not currently lent.", "No supply links yet."), without the line that asks to add one. The item page also drops Revert to In Use and the prompt to assign a location (#3038). A member with the user role gets everything except the location and area writes. The actions are left out, not shown disabled: a card or row whose only actions are refused loses its menu, and an empty state loses its create button. A link to a create or edit route (`/locations/new`, `/locations/:id/edit`, `/areas/:id/edit`, `/commodities/new`, `/commodities/:id/edit`) opens no dialog or form. While the role is unknown (the member list loading or failed) the actions stay hidden.
- **Why**: not present in mock. The server refuses these writes with 403 (`structuralWriteGate` and `contentWriteGate` in `go/apiserver/apiserver.go`), so an offered action ends in an error after the member has filled in a form. Leaving the action out follows the app's existing role-limited surfaces (the Drafts card, the Inbox, Trash, the Failed jobs card); a disabled button with a reason would need a tooltip per action and still invites the click.
- **Approved by**: user (explicit) — pre-approved for #2886 and #3038 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: Follow the mock if `inventario-design` draws a read-only state for viewers.

#### 2026-12-17 — A page heading that takes the focus draws no outline

- **Issue/PR**: #3098
- **Mock**: The mock never moves the focus to a heading, so it has no style for a focused `h1`.
- **Reality**: When an action removes the control that had the focus (a page change from a link, a wizard button, a command palette result or the menu on a phone, a form replaced by what it saved, a dialog whose opener is gone), `frontend/src/components/ui/focus-recovery.ts` focuses the page's heading, and `pageHeading()` in `dialog-focus.ts` gives it `tabindex="-1"` and the `outline-none` class, as the item page already does with the item's name. Browsers would otherwise draw their own focus outline around the heading, because a focus moved by script counts as keyboard focus. The next Tab goes to the first control after the heading.
- **Why**: Without a place to land, the focus fell to `<body>`: the next Tab started again at the top of the sidebar and a screen reader said nothing. The heading is a starting point, not a control, so it gets no ring, matching the item page.
- **Approved by**: user (explicit), 2026-12-17, for the #3098 keyboard pass.
- **Reversion plan**: permanent, unless `inventario-design` defines a focus style for headings.

#### 2026-12-18 — A wizard's step change moves the focus to the step's name

- **Issue/PR**: #3398
- **Mock**: [`design-mocks/src/components/AddItemDialog.tsx`](../../design-mocks/src/components/AddItemDialog.tsx) L521–L530 shows "Step n of 5 — Label" as the dialog's description and never moves the focus there. The mock has no New export wizard (see Backup & Restore below).
- **Reality**: Continue, Back and a click on a stepper segment in the Add item dialog, and Next and Back on the New export page, focus the element that names the new step (`frontend/src/hooks/useStepFocus.ts`): the dialog's description, and the export step list's entry for the step shown. Both take `tabindex="-1"` and `outline-none`. A screen reader reads an export step entry as "Step 2 of 2 — Confirm" from a visually hidden line, with the number and title on screen hidden from it; the list is named "Export steps" and its current entry has `aria-current="step"`. On the last step of the Add item dialog the focus goes to the step line, no longer to **Add item**. Nothing changes on screen.
- **Why**: Continue left the focus on itself and a screen reader said nothing; Next on New export dropped the focus to the page heading, which read the same as on step 1. A focus move is read by every screen reader, and VoiceOver drops a live region that speaks while the focus moves. The step name is a starting point, not a control, so it gets no ring, like a page heading.
- **Approved by**: owner (explicit), 2026-12-18, instruction to finish #3397/#3398 without further questions
- **Reversion plan**: Permanent, unless `inventario-design` defines focus for step indicators.

#### 2026-11-27 — Every dialog card is never taller than the screen

- **Issue/PR**: #2988
- **Mock**: `design-mocks/src/components/ui/dialog.tsx` gives `DialogContent` no maximum height; the mock's `AddItemDialog.tsx` adds `max-h-[90vh] overflow-y-auto` at its call site.
- **Reality**: `DialogContent` is never taller than the screen minus 2rem (`max-h-[calc(100dvh-2rem)]`) and scrolls as a whole (`overflow-y-auto`) in both variants; below `sm` the `fullscreen-mobile` variant still fills the screen. A dialog whose content fits looks as in the mock. The full-screen file viewers (the image viewer, the PDF preview, and the PDF readers of the file panel and the file review page) pass `max-h-none overflow-visible`, as they pass `max-w-none`.
- **Why**: A dialog taller than the window is centered with `translate-y-[-50%]`, so without a limit its top and bottom are off-screen and cannot be scrolled to; the bulk tags dialog loses its Apply button with about 25 tags at 1280x720. The limit in the primitive covers every dialog instead of one call site at a time.
- **Approved by**: user (explicit) — pre-approved for #2988 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: permanent; the limit belongs in the mock's primitive upstream.

#### 2026-11-27 — Full-screen dialogs on phones: keyboard, back gesture, toasts

- **Issue/PR**: #2931
- **Mock**: The mock has no phone layout for dialogs (see "Long-form dialogs fill the screen below `sm`" above), so it has no keyboard handling, no history entry for an open dialog, and its Sonner toaster ([`design-mocks/src/components/ui/sonner.tsx`](../../design-mocks/src/components/ui/sonner.tsx)) keeps Sonner's default 16px / 24px bottom offset at every width.
- **Reality**: Below `sm` a `fullscreen-mobile` dialog follows `window.visualViewport`: while the on-screen keyboard is open it sets its own `top` and `height` to the visible part of the screen, so the sticky footer sits right above the keyboard (not under a pinch zoom). While it is open it pushes a history entry with the same URL; a step back (the Android back gesture, the iOS edge swipe, the Back button) pops it and closes the dialog through a hidden `DialogClose`, the same path as the close button, so an unsaved-changes question asks first; when the dialog stays open the entry is pushed again. A close by any other means takes the entry off, and a page the app opens as the dialog closes takes the entry's place, so no extra step back is left. Toasts shown while it is open sit above its footer and the keyboard: the dialog sets `--fullscreen-dialog-toast-inset` on `<html>` and the toaster adds it to its bottom offsets. From `sm` up nothing changes: Back leaves the page and toasts keep their place.
- **Why**: On a phone the keyboard hid the Save button while a field had the focus, the back gesture left the page under the dialog and lost the form, and an error toast covered the footer for seconds. The issue offered `interactive-widget=resizes-content` for the keyboard; it works on Android only and resizes every page, so the dialog follows the visual viewport instead, which also covers iOS.
- **Approved by**: user (explicit) — pre-approved for #2931 by the 2026-11-27 goal to work through the backlog
- **Reversion plan**: Follow the mock if `inventario-design` adds a phone layout for dialogs; otherwise permanent.

#### 2026-12-17 — Tab panels show keyboard focus

- **Issue/PR**: #3289 / PR #3312
- **Mock**: `TabsContent` in [`design-mocks/src/components/ui/tabs.tsx`](../../design-mocks/src/components/ui/tabs.tsx) is `flex-1 outline-none`. Radix gives the panel `tabIndex={0}`, so Tab from the selected tab lands on it with nothing to show it.
- **Reality**: `TabsContent` in `frontend/src/components/ui/tabs.tsx` adds `rounded-md focus-visible:ring-[3px] focus-visible:ring-ring/50`, the ring of the buttons and tab triggers, and uses `outline-hidden` instead of `outline-none`, so forced-colors mode, which drops the ring's shadow, still draws an outline. It shows for keyboard focus only; a click inside the panel draws nothing.
- **Why**: A focus stop without a visible indicator fails WCAG 2.4.7. #3289 asks that the arrow keys keep working on the item tabs, and Tab past the strip is the next step of that keyboard path. Every page that uses `TabsContent` gets the ring; none of them styles the panel's focus itself.
- **Approved by**: user (explicit), 2026-12-17, for the tab-panel focus ring raised in review of PR #3312.
- **Reversion plan**: permanent; the ring belongs in the mock's primitive upstream.

#### 2026-12-18 — Density sets the root font size in three steps

- **Issue/PR**: #3379
- **Mock**: "Interface density" in [`design-mocks/src/views/SettingsView.tsx`](../../design-mocks/src/views/SettingsView.tsx) (L224–L241) is a slider from 12px (Compact) to 18px (Comfortable) in 1px steps, starting at 14px. It holds the value in component state and applies it nowhere.
- **Reality**: The app keeps its three options, Comfortable, Cozy and Compact, in the top bar's density menu and the Appearance section of Preferences. `DensityProvider` sets the root font size on `<html>` to 100%, 93.75% or 87.5%, which is 16px, 15px and 14px at the browser's default text size, and Comfortable stays the default. Percentages keep a larger text size set in the browser in effect. Text, spacing and controls sized in rem shrink together; the `text-[10px]` and `text-[11px]` labels stay in px. Below `md` the `Input` and `Textarea` primitives use `text-[length:max(1rem,16px)]` instead of the mock's `text-base` (16px at Comfortable either way), so iOS Safari does not zoom into a focused field at Cozy or Compact; a field that sets a smaller size sets it from `md` up (`md:text-sm`, `md:text-xs`), so it keeps the 16px floor on a phone too. The close button of a `fullscreen-mobile` dialog is `size-[max(2.75rem,44px)]`, so it stays a 44px touch target at every density. Print resets the root to 100%.
- **Why**: The setting was stored and changed nothing. The owner chose to scale the interface the way the mock's slider describes, with the three steps the app already has and no size above the 16px default, so the default look does not change.
- **Approved by**: user (explicit), 2026-12-18
- **Reversion plan**: permanent unless `inventario-design` turns its slider into a working control; then follow its range and steps.

#### 2026-12-18 — Focus rings are solid, and the light ring is darker

- **Issue/PR**: #3383
- **Mock**: The primitives ring a focused control with `focus-visible:ring-[3px] focus-visible:ring-ring/50`: [`ui/button.tsx`](../../design-mocks/src/components/ui/button.tsx) (L8), [`ui/badge.tsx`](../../design-mocks/src/components/ui/badge.tsx) (L8), [`ui/checkbox.tsx`](../../design-mocks/src/components/ui/checkbox.tsx) (L17), [`ui/radio-group.tsx`](../../design-mocks/src/components/ui/radio-group.tsx) (L30), [`ui/switch.tsx`](../../design-mocks/src/components/ui/switch.tsx) (L18), [`ui/tabs.tsx`](../../design-mocks/src/components/ui/tabs.tsx) (L67) and [`ui/scroll-area.tsx`](../../design-mocks/src/components/ui/scroll-area.tsx) (L21). An invalid control takes `aria-invalid:ring-destructive/20` and `dark:aria-invalid:ring-destructive/40` ([`ui/input.tsx`](../../design-mocks/src/components/ui/input.tsx) L13, [`ui/textarea.tsx`](../../design-mocks/src/components/ui/textarea.tsx) L10, [`ui/select.tsx`](../../design-mocks/src/components/ui/select.tsx) L40, [`ui/native-select.tsx`](../../design-mocks/src/components/ui/native-select.tsx) L22, and the button, badge, checkbox and radio above), and the destructive button and badge `focus-visible:ring-destructive/20` and `/40` (button L14, badge L16). The light `--ring` and `--sidebar-ring` are `oklch(0.65 0.08 75)` ([`index.css`](../../design-mocks/src/index.css) L111, L132). On the page, a card, a popover, muted and the sidebar the 50% ring is 1.60:1 to 1.71:1 in light mode and 2.62:1 to 2.74:1 in dark mode, the red ones 1.43:1 to 1.46:1 and 1.95:1 to 2.00:1, and even a solid light `--ring` is 2.78:1 on muted and just under 3:1 on the sidebar.
- **Reality**: Every focus ring and outline in `frontend/src` is a solid color; width and shape are unchanged. The primitives above draw `focus-visible:ring-ring`, and so do the copies of that ring outside `components/ui` (the saved view icon choices, the group switcher button of the role cluster, the header search, the group and item type icon pickers, the item cover, the AI scan drop zone and its item choices, the Add item step bar and Files drop zone, the resume pill, the profile and landing cards); the tag pill and the location, area and report card links draw `focus-visible:outline-ring`. An invalid control takes `aria-invalid:ring-destructive` (also the currency picker, and the group icon picker and the product URL rows of the item form when invalid), 4.98:1 to 5.86:1 in light mode and 5.47:1 to 6.76:1 in dark mode. The destructive button and badge take the amber ring of the other variants: a solid red ring merges with their red fill in light mode, so the focused button only looks 3 px larger. The light `--ring` and `--sidebar-ring` in `frontend/src/index.css` go to `oklch(0.6 0.08 75)`; dark mode keeps the mock's values. The ring is now 3.82:1 on the page, 3.99:1 on a card and a popover, 3.40:1 on muted and 3.66:1 on the sidebar in light mode, and 7.78:1, 7.29:1, 6.73:1, 6.29:1 and 7.29:1 in dark mode. The fields, which drew a solid `ring-ring` since #3261, take the darker light ring too. This replaces the `ring-ring/50` named in "Add item dialog: the Files step drop zone shows the keyboard focus" (Items) and "Tab panels show keyboard focus" (above).
- **Why**: A focus indicator needs 3:1 against the colors next to it (WCAG 1.4.11, the intent of 2.4.11); with the translucent ring a keyboard user could hardly see which control had the focus. Changing the ring classes once in the primitives keeps the width and shape of the mock; the token change covers muted and the sidebar, where the mock's solid ring is under 3:1. `frontend/src/__tests__/token-contrast.test.ts` measures `--ring`, `--sidebar-ring` and `--destructive` on the five surfaces in both modes, and scans every string in the source for a focus ring or outline color: it fails on a translucent one and on a solid one under 3:1 on any of the five surfaces.
- **Approved by**: user (explicit), 2026-12-18
- **Reversion plan**: The deviation goes away once `inventario-design` makes its focus rings solid and darkens the light `--ring` and the mirror is synced; this entry is then resolved.

#### 2026-12-18 — Unchecked checkboxes and radio buttons take the field border

- **Issue/PR**: #3383
- **Mock**: [`ui/checkbox.tsx`](../../design-mocks/src/components/ui/checkbox.tsx) (L17) and [`ui/radio-group.tsx`](../../design-mocks/src/components/ui/radio-group.tsx) (L30) draw the box and the circle with `border-input`, the light gray of `--border`, over a `dark:bg-input/30` fill. The edge is 1.29:1 on the page and 1.35:1 on a card and a popover in light mode, and 1.50:1 to 1.61:1 in dark mode (1.40:1 on a card for the border alone, without the box's own fill under it). A selected radio button keeps that edge around its dot.
- **Reality**: Both primitives draw `border-field-border`, the edge of the fields (#3261): 3.23:1 on the page and 3.37:1 on a card and a popover in light mode, 4.74:1, 4.44:1 and 4.10:1 in dark mode. The checked box keeps `data-[state=checked]:border-primary` and its primary fill (15.59:1 on a card in light mode, 12.65:1 in dark mode), an invalid one `aria-invalid:border-destructive` (5.86:1 and 6.33:1), a disabled one `opacity-50`, and the checkbox of a selected file row the classes of "A checked checkbox on a selected file row takes the row's text color in dark mode" (above). On a full `--muted` surface the light field border is 2.87:1; no checkbox or radio button in the app sits on one, and on the muted tints over a card that some sit on (`/20` to `/50`) it is 3.11:1 or more.
- **Why**: The edge of a control needs 3:1 (WCAG 1.4.11); at 1.35:1 an unchecked box could hardly be seen at all. The field border is the edge the text fields already use, so every control at rest has the same boundary. `frontend/src/__tests__/token-contrast.test.ts` reads the border and fill from the primitives and measures the edge on the page, a card and a popover in both modes, and measures the checked fill, the check and the invalid border.
- **Approved by**: user (explicit), 2026-12-18
- **Reversion plan**: The deviation goes away once `inventario-design` gives its checkbox and radio button a 3:1 edge and the mirror is synced; this entry is then resolved.

#### 2026-12-18 — An off switch takes the field border

- **Issue/PR**: #3383
- **Mock**: [`ui/switch.tsx`](../../design-mocks/src/components/ui/switch.tsx) (L18) has a transparent border and an off track of `bg-input`, `dark:bg-input/80` in dark mode: 1.29:1 on the page and 1.35:1 on a card in light mode, 1.25:1 and 1.30:1 in dark mode. In light mode the white thumb is 1.29:1 on that track.
- **Reality**: The switch in `frontend/src/components/ui/switch.tsx` adds `data-[state=unchecked]:border-field-border`, so the off track has the edge of the fields: 3.23:1 on the page and 3.37:1 on a card and a popover in light mode, 4.74:1, 4.44:1 and 4.10:1 in dark mode. The track fill, the thumb and the on state (primary, 15.59:1 on a card in light mode) are the mock's. The state variant outranks `focus-visible:border-ring`, so a focused off switch keeps the gray edge inside its ring. The light thumb stays 1.29:1 on the off track; the edge shows the control and the light or dark track shows the state.
- **Why**: Same check as the checkbox: the off switch failed WCAG 1.4.11 in both modes, and the owner asked for the switch to be checked with it. `frontend/src/__tests__/token-contrast.test.ts` measures the edge of the off track on the page, a card and a popover in both modes, and the on track.
- **Approved by**: user (explicit), 2026-12-18
- **Reversion plan**: The deviation goes away once `inventario-design` gives its off switch a 3:1 edge and the mirror is synced; this entry is then resolved.

#### 2026-12-19 — Links show the hand, buttons the arrow

- **Issue/PR**: PR #3432
- **Mock**: The mock's buttons keep the browser's arrow (Tailwind v4 preflight) and its links the hand, but several of its links do not show it: `DropdownMenuItem` and `CommandItem` in [`ui/dropdown-menu.tsx`](../../design-mocks/src/components/ui/dropdown-menu.tsx) (L77) and [`ui/command.tsx`](../../design-mocks/src/components/ui/command.tsx) (L150) set `cursor-default`, which overrides the hand of an item rendered as a link. The mock pages in memory, so it has no pager that is a link.
- **Reality**: The cursor follows what a control does. The base layer of `frontend/src/index.css` gives `a[href]` the hand, `button` and `[role="button"]` the arrow and text fields the I-beam, so Firefox and WebKit show what Chromium shows. A menu or command item that is a link shows the hand (`[&[href]]:cursor-pointer` in both primitives); an item that acts keeps the arrow. The pagers of All Items, the inbox, Files and the back office tables are links to their pages, as are a file card or row on Files, Open and Review of a batch of files, and a saved view in the views menu. Command palette rows, history Back, Start review in the inbox, the group settings and new group entries of the group switcher and View on the invite banner show the hand without being links, because they run a step first or have no address. Controls that act in place lose the hand they had: the sidebar section toggles, the Files category tabs, tag suggestions, tag color swatches, a location's more-actions menu, and a file card or row that opens a panel without changing the address. The mock's own hands on drop zones, the onboarding overlay, the wizard steps and the Save as draft label stay.
- **Why**: Some controls that open a page showed the arrow and some buttons that act in place showed the hand, side by side on one screen. The owner asked for the desktop convention: links show the hand, buttons the arrow. `e2e/tests/cursor.spec.ts` checks it on the items list; the rule is in [components.md](components.md#cursor-links-show-the-hand-buttons-the-arrow).
- **Approved by**: user (explicit)
- **Reversion plan**: Bring the `[&[href]]:cursor-pointer` items into `inventario-design`'s primitives; the rest is app behavior the mock does not cover.

### Backup & Restore

#### 2026-12-18 — Restore form waits for an uploaded backup to be checked

- **Issue/PR**: #3394
- **Mock**: [`design-mocks/src/views/BackupView.tsx`](../../design-mocks/src/views/BackupView.tsx) L198-L214 adds an imported backup as `completed` at once, and the Restore dialog (L538-L614) opens only from a completed row, so the mock has no restore surface for an export that is still being checked or that failed. Its rows show progress with a spinning `Loader2` and a failure with `XCircle` and the error in the destructive color (L311-L343).
- **Reality**: `frontend/src/pages/exports/ExportRestorePage.tsx` reads the export's status. While it is pending or in progress, a default `Alert` with `role="status"` and a spinning `Loader2` sits above the options: "Checking the backup file" for an uploaded backup, "The export is not finished yet" otherwise. The options stay editable and the submit button stays disabled, described by the alert, until `useExport` polls the export to completed; a visually hidden polite status line then says "The backup is ready. You can start the restore." A failed export replaces the options with a destructive `Alert` (`XCircle`, "The file did not pass the check" or "The export did not finish", the server's `error_message` and a hint), followed by outline buttons **Import backup** (uploaded backups only) and **Backup & Restore**.
- **Why**: not present in mock. An uploaded backup is created pending and the import worker completes or fails it after verifying the signature and reading the manifest; the server refuses a restore of an export that is not completed. The states reuse the showcase `Alert` (UIShowcaseView L612-L633) and the mock's row icons, with no new visual language. Agent-suggested: the variant for a regular export that is not finished, the editable options while waiting, and the announcement when the check passes.
- **Approved by**: owner (explicit), 2026-12-18, instruction to finish #3394 without further questions
- **Reversion plan**: Follow the mock if `inventario-design` adds a pending or failed import state to the restore dialog; otherwise permanent.

#### 2026-12-17 — Backup wizard names the group and the real scope

- **Issue/PR**: #3300
- **Mock**: [`design-mocks/src/views/BackupView.tsx`](../../design-mocks/src/views/BackupView.tsx) L238-L243 and L498-L536: the Create Export dialog lists "Full Database" ("All locations, areas, items, and files") and three whole-class types, with no group name, no attachments switch and no list of exclusions. The page header (L269-L275) has a generic subtitle, and the rows (L122) label the type "Full Database".
- **Reality**: `frontend/src/pages/exports/ExportNewPage.tsx` puts the group in the page subtitle ("Back up “Family”.") and the scope legend ("What to back up from “Family”"), labels the scope **Full group backup**, and replaces the "Include attached files" checkbox with a `rounded-md border bg-muted/20 p-4` box (the summary box of step 2) that says what the chosen scope holds, which files, and what no backup holds (Trash, item history, saved views, other groups), with an external link to the user guide section (`ScopeDocsLink`, `docsPageUrl`). Step 2's summary lists Group, Scope, Files, Drafts of new items and Never included, and the description hint shows the default name the server will give, built from the group, scope and current UTC minute. `ExportDetailPage.tsx` adds Group and File contents rows (the latter from `binary_data_size`, not `include_file_data`) and a muted note on standalone files and drafts with the same link. `ExportsListPage.tsx` names the group in the subtitle. Row labels read "Full group backup" through `exports:scope.full_database`.
- **Why**: The issue asks to identify the group and the full or partial scope before Create export, after completion and later, and to say which files, drafts and exclusions each choice brings, checked against the exporter. The checkbox goes because the `.inb` exporter ignores `include_file_data` and always bundles every file in scope; the mock has no such control either. Agent-suggested: the docs link pointing at the docs of the running release (edge for other builds), the File contents row read from the archive size, and the download name built on the server.
- **Approved by**: user (explicit), 2026-12-17, for the P2 acceptance criteria using the existing visual language.
- **Reversion plan**: Follow the mock if `inventario-design` adds group naming and scope details to the export dialog. Bring back a file switch only together with an exporter that honors it.

#### 2026-11-26 — Restore upload names a personal data export

- **Issue/PR**: #2177 / UI PR stacked on PR #2925
- **Mock**: [`design-mocks/src/views/BackupView.tsx`](../../design-mocks/src/views/BackupView.tsx) has no file validation messages on the restore upload.
- **Reality**: `frontend/src/pages/exports/ExportImportPage.tsx` refuses a file named `inventario-personal-data-*.tar.gz` before uploading, with the inline error "This is a personal data export, a copy of one person's data. It cannot be restored. Choose a group backup (.inb) file.", and shows the same text when the server answers 422 `restore.personal_data_export` for one renamed to `.inb`. The error uses the existing inline file-error line and the existing error `Alert`.
- **Why**: The issue asks the restore path to refuse a personal data export clearly. A user who downloaded one from Account settings may well take it for a backup. Agent-suggested: the client-side check by file name.
- **Approved by**: user (explicit) — pre-approved for #2177 by the owner's decisions comment of 2026-11-26; the file-name check is agent-suggested and listed in the PR.
- **Reversion plan**: Permanent.

#### 2026-05-12 — Standalone `/exports/:id/restore` page preserved alongside the in-context Restore dialog

- **Issue/PR**: #1534 / PR #1641
- **Mock**: [`design-mocks/src/views/BackupView.tsx`](../../design-mocks/src/views/BackupView.tsx) L538-L614 surfaces restore exclusively as an in-context `Dialog` launched from the Restore CTA on each completed export row. There is no standalone page.
- **Reality**: `frontend/src/pages/exports/ExportRestorePage.tsx` is preserved as a standalone route (`/exports/:id/restore`). Both surfaces share `frontend/src/components/exports/RestoreOptionsForm.tsx` so the strategy cards, risk pills, dry-run switch, and destructive warning render identically.
- **Why**: The standalone URL is shareable (e.g. for support contexts or post-incident playbooks) and already shipped before #1534; ripping it out in favour of a dialog-only flow would break inbound links. The shared form keeps drift cost at zero.
- **Approved by**: user (explicit) — selected "Full mock-style + share form" when asked how the standalone page should adopt the dialog visuals.
- **Reversion plan**: Permanent unless the upstream mock adds an equivalent shareable surface, at which point the page becomes redundant.

#### 2026-05-12 — Restore dialog exposes an "Include attached files" switch that the mock omits

- **Issue/PR**: #1534 / PR #1641
- **Mock**: The mock's `RestoreDialog` (L538-L614) only surfaces strategy radios + a dry-run switch + a description-less footer. There is no toggle for whether to restore attachments.
- **Reality**: Both `RestoreOptionsForm` and `RestoreDialog` render an `Include attached files` switch (mock-style, `bg-muted/40` row), bound to `RestoreOptions.include_file_data`.
- **Why**: The BE has shipped `include_file_data` on `RestoreOptions` for some time, and the existing standalone page already exposed it as a checkbox. Dropping it from the dialog-only flow would silently change behaviour (attachments would always be restored), so the option is surfaced as a Switch instead.
- **Approved by**: user (explicit) — confirmed the standalone page and dialog should stay visually aligned via the shared form, which keeps the existing option in place.
- **Reversion plan**: Remove the switch (and pass `include_file_data: true` unconditionally) if the upstream mock adds a different mechanism or the BE field is deprecated.
- **Resolved**: 2026-12-17, PR #3339 — back to 1:1. The restore never read the option and always restored the archive's files, so the switch, the `include_file_data` restore option and its catalog keys are gone; the backend ignores the attribute when an older client sends it.

#### 2026-05-12 — Destructive warning only renders when `full_replace` is paired with a non-dry-run

- **Issue/PR**: #1534 / PR #1641
- **Mock**: L584-L591 of `BackupView.tsx` shows the destructive warning whenever `restoreStrategy === "full_replace"`, regardless of the dry-run state.
- **Reality**: `RestoreOptionsForm` only shows the destructive warning when `strategy === "full_replace" && !dry_run` (preserving the pre-#1534 behaviour from `ExportRestorePage`).
- **Why**: Dry-run with `full_replace` does not actually delete anything, so flashing a "this will permanently delete all current data" warning is misleading. Existing tests (`ExportRestorePage.test.tsx`) also encode the gated behaviour.
- **Approved by**: agent-suggested — keeps behaviour-truth over mock-fidelity on a strictly-better-UX call; user invited to revert if visual parity matters.
- **Reversion plan**: Drop the `&& !dry_run` guard and update the test if upstream insists on always-on warning.

#### 2026-05-16 — "New export" stays a dedicated page (`/exports/new`), not a Dialog

- **Issue/PR**: #1661 / PR (this branch)
- **Mock**: [`design-mocks/src/views/BackupView.tsx`](../../design-mocks/src/views/BackupView.tsx) L498-L536 opens the "Create Export" CTA as a single-step `Dialog` (RadioGroup of types → submit footer).
- **Reality**: `frontend/src/pages/exports/ExportNewPage.tsx` is preserved as a standalone two-step wizard route (`/g/{slug}/exports/new`): step 1 picks scope + the optional `selected_items` set, step 2 confirms with an optional description and the synthesised-default hint.
- **Why**: The wizard's step 1 carries the `SelectedItemsPicker` tree (locations → areas → commodities) which is too tall for a dialog on mobile and benefits from a dedicated URL that survives accidental nav-aways and is shareable in support contexts. Step 2's description field + summary pane also wants room. The page surface predates the mock and the wizard's two-step shape was deliberately chosen on the previous polish pass.
- **Approved by**: user (explicit) — issue #1661 acceptance criterion 5 ("PRESERVE — no Dialog (intentional)").
- **Reversion plan**: Permanent unless the upstream mock adopts a wizard-shaped Dialog. The component is the only consumer of `/exports/new`; ripping it out requires a Dialog scaffold plus moving `SelectedItemsPicker` into the dialog body.

#### 2026-05-30 — Import file input accepts `.inb` (signed archive), not the mock's `.xml`

- **Issue/PR**: #534 / PR (this branch)
- **Mock**: [`design-mocks/src/views/BackupView.tsx`](../../design-mocks/src/views/BackupView.tsx) L488 wires the restore/import file `<input>` with `accept=".xml"` — the mock predates the backup-format migration and still assumes an XML envelope.
- **Reality**: `frontend/src/pages/exports/ExportImportPage.tsx` sets `accept=".inb,application/x-inventario-backup,application/octet-stream"` and adds a pre-upload client-side guard that rejects any chosen file whose name does not end (case-insensitive) in `.inb`, surfacing the new `exports:errors.invalidFileType` copy ("Choose a backup (.inb) file."). The import copy (`importView.dropHint` / `importView.intro`) and the export-wizard summary (`wizard.summary.includeFileDataYes` → "Included in archive") were rewritten from XML / "Inline base64" wording to the `.inb` signed-archive model. The download path needs no FE change — the browser uses the BE's `Content-Disposition` filename, which the format-agnostic backend now emits as `.inb`.
- **Why**: Backend migration (#534) — backups moved from a hand-rolled XML envelope to a signed `.inb` archive (a tar of `payload.tar.gz` + `payload.tar.gz.sig`, MIME `application/x-inventario-backup`). The extension is the real gate because browsers rarely set the custom MIME on a picked file. The signature-verification badge + public-key UI are **deferred** as a follow-up — the `Export` model carries no signature/verification fields yet, so there is nothing to surface; this entry covers only the upload/accept + copy slice.
- **Approved by**: user (explicit) — issue #534 scope brief instructs the `.inb` accept change, the guard, and the copy rewrite, and to log this deviation.
- **Reversion plan**: Permanent — the XML format is gone. If `inventario-design` re-syncs `BackupView.tsx` to `accept=".inb"`, drop this entry. When the signature/verification badge + public-key surface lands (follow-up), add its own entry rather than amending this one.

### Other

#### 2026-12-17 — First maintenance schedule

- **Issue/PR**: #3282
- **Mock**: No inventory maintenance page or tab. The [showcase empty state](../../design-mocks/src/views/UIShowcaseView.tsx) pairs an explanation with a button.
- **Reality**: A calendar icon and **Open items** point to the current group’s items. The item tab places one **Add schedule** action next to a filter example when allowed. Viewers and ineligible items get guidance. The group table includes paused schedules and page controls for more than 100 rows.
- **Why**: Not present in mock. The group overview needs a route to the item where a schedule starts. The absence of upcoming work alone says nothing about existing schedules.
- **Approved by**: user (explicit) for #3247
- **Reversion plan**: Align with the mock when it covers the group overview and the item tab.

#### 2026-05-17 — Maintenance reminders surface (#1368) has no design mock

- **Issue/PR**: #1368 / PR (this branch)
- **Mock**: There is no `design-mocks/src/views/MaintenanceView.tsx` — the maintenance reminders feature was filed after the design mock was vendored, and the closest analog is `WarrantiesView.tsx` (group-wide list of things expiring soon). The Settings notification toggle for "Maintenance reminders" exists in `SettingsView.tsx`, but no per-commodity tab or list page exists in the mock.
- **Reality**: `frontend/src/components/maintenance/MaintenanceTab.tsx` mounts as a new tab on the commodity detail page (alongside Details / Warranty / Files / Lend / Service); `frontend/src/pages/maintenance/MaintenanceListPage.tsx` is the dedicated group-wide list at `/g/:slug/maintenance`, sidebar entry next to Warranties (Lucide `CalendarClock` icon). Both surfaces follow the existing Card-based table layout used by `LoansListPage` / `WarrantiesListPage` for visual parity.
- **Why**: Mock-omission. The feature is a natural sibling of warranty tracking (one-shot → recurring), and the simplest path that ships a usable surface is to reuse the warranty/loan patterns the mock already established.
- **Approved by**: agent-suggested as part of the #1368 implementation; reviewable here for follow-up alignment with a future maintenance mock.
- **Reversion plan**: When `inventario-design` ships a maintenance mock, replace the per-tab card layout + the list page with the mock-matched components and remove this entry.

#### 2026-05-15 — Tags settings page: All / Item / File scope tabs above the flat list

- **Issue/PR**: #1628 / PR (this branch)
- **Mock**: [`design-mocks/src/views/TagsView.tsx`](../../design-mocks/src/views/TagsView.tsx) renders a single flat list with a search input and seed-from-items CTA. No tabs, no per-scope filtering.
- **Reality**: `frontend/src/pages/tags/TagsListPage.tsx` renders three Radix Tabs (`All` / `Item tags` / `File tags`) directly under the stats bar. The active tab maps to the BE `?scope=` query via `useTags({ scope })` — `commodity` / `file` strictly filter to tags with usage in that bucket; `All` omits the param and returns every tag, matching the legacy ranking. Tab state survives back/forward via `?tab=` on the URL.
- **Why**: Required by #1628 acceptance criteria — the existing flat list mixed commodity and file tags in one namespace, which was confusing once the autocomplete pool was scoped. Tabs were chosen over a sidebar filter because Tabs is the dominant scope-affordance pattern in this app (Files page, Warranties page, Loans page) and the existing Tabs primitive is well-tested.
- **Approved by**: user (explicit) — issue request.
- **Reversion plan**: Remove the `Tabs` block + the `urlTab` / `scopeForTab` derivations + the `scope` option from `listOpts`. Revert i18n keys under `tags:tabs`. Page falls back to the merged flat list.

#### 2026-05-21 — Impersonation FE keeps only the impersonated user's id, not an `admin_return_token`

- **Issue/PR**: #1757 / PR (this branch)
- **Mock**: Not a visual deviation. The issue text for #1757 proposed an `admin_return_token` localStorage slot — the frontend would cache the admin's access token before starting impersonation and restore it when the session ended.
- **Reality**: `frontend/src/lib/auth-storage.ts` persists only `inventario_impersonation` = `{ targetUserId }` — the impersonated user's id. It does NOT store the admin's token. `POST /admin/impersonation/end` returns the admin's freshly minted `access_token` / `csrf_token` in the response body, so the frontend simply adopts those. The stored target id exists solely so the End flow (and the auto-expiry recovery) can route back to `/admin/users/{thatId}`.
- **Why**: Backend design changed after the issue was written. The final BE keeps the admin's "return slot" server-side (jti-keyed) plus an httpOnly marker refresh cookie; `end` self-validates and hands the admin tokens back. A frontend-cached admin token would be redundant and a security liability (a long-lived admin credential sitting in localStorage during an impersonation session). Relatedly, auto-expiry recovery (`recoverFromImpersonationExpiry` in `lib/http.ts`) does NOT restore a cached admin token — it calls `POST /admin/impersonation/end` with the now-expired impersonation token, which the BE deliberately tolerates, and adopts the admin tokens from that response.
- **Approved by**: agent-suggested-then-user-confirmed — the issue brief explicitly instructed this deviation and required it logged here.
- **Reversion plan**: Permanent. The `admin_return_token` approach is incompatible with the shipped backend contract; it would only return if the BE dropped the server-side return slot.

#### 2026-11-26 — Admin Tenants page: New tenant button and create dialog

- **Issue/PR**: #1037
- **Mock**: [`design-mocks/src/views/admin/TenantsView.tsx`](../../design-mocks/src/views/admin/TenantsView.tsx) is a read-only list: the header has the title and subtitle only (L64–L75), and there is no way to add a tenant.
- **Reality**: For a `platform_admin`, `frontend/src/pages/admin/AdminTenantsPage.tsx` puts a small primary **New tenant** button (`Plus` icon) at the right of the header, the header-action pattern of [`MembersView.tsx`](../../design-mocks/src/views/MembersView.tsx) (L121–L133). It opens `TenantFormDialog` (`frontend/src/pages/admin/AdminTenantDialogs.tsx`): a `Dialog` with Name, Slug (mono, optional, with a hint that it is generated from the name) and Custom domain fields, field errors under each field, and Cancel / **Create tenant** buttons. The created tenant opens on its detail page. A `support_agent` gets the page without the button.
- **Why**: not present in mock. The owner decision on #1037 adds tenant create to the back office; the dialog follows the form dialogs of the mock's `MembersView` invite dialog. Hiding the button from a `support_agent`, whom the API refuses, is agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #1037, 2026-11-26; hiding the actions from a `support_agent` agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws tenant creation; otherwise permanent.

#### 2026-11-26 — Admin tenant detail: Edit, Suspend / Reactivate and a Danger zone with a type-the-slug delete

- **Issue/PR**: #1037
- **Mock**: [`design-mocks/src/views/admin/TenantDetailView.tsx`](../../design-mocks/src/views/admin/TenantDetailView.tsx) shows the tenant header card and the Users / Groups tabs with no actions.
- **Reality**: For a `platform_admin`, `frontend/src/pages/admin/AdminTenantDetailPage.tsx` ends the header card with a `Separator` and an action row: outline **Edit** (`Pencil`), and outline **Suspend** in the destructive color (`Ban`) for an active tenant or **Reactivate** (`CircleCheck`) for a suspended or inactive one, the identity-card actions of [`admin/UserDetailView.tsx`](../../design-mocks/src/views/admin/UserDetailView.tsx). Edit opens `TenantFormDialog` with the current name, slug and domain (the status is not on the form). Suspend and Reactivate open a dialog with a required reason `Textarea` and a character counter, as Block and Unblock do on the user page. Below the tabs, a Danger zone card, the anatomy of the one in [`admin/GroupDetailView.tsx`](../../design-mocks/src/views/admin/GroupDetailView.tsx) (L258–L285), holds **Delete tenant**; its dialog asks the operator to type the tenant's slug into a mono `Input` and keeps the destructive **Delete tenant** button disabled until the typed value equals the slug. The server suspends the tenant and deletes it in the background, so on success a toast says the deletion has started and the tenant stays suspended until it is gone, and the page returns to the Tenants list. Typed server refusals show as a destructive `Alert` in the dialog. A `support_agent` sees the page read-only, without the action row or the Danger zone.
- **Why**: not present in mock. The owner decision on #1037 asks for these actions on the tenant pages and for a delete that makes the operator type the slug, the confirmation `inventario tenants delete` asks for. Keeping the status off the edit form, so that it changes only with a reason, and hiding the actions from a `support_agent` are agent-suggested.
- **Approved by**: user (explicit) — pre-approved for #1037, 2026-11-26; the status-only-through-Suspend/Reactivate split and the role gating agent-suggested, listed in the PR for the owner.
- **Reversion plan**: Follow the mock if `inventario-design` draws tenant actions; otherwise permanent.

### Reports

#### 2026-12-19 — Reports & Analytics opens on tiles

- **Issue/PR**: PR #3435
- **Mock**: Not present in mock. `design-mocks/` has no reports landing; the overview follows [DashboardView](../../design-mocks/src/views/DashboardView.tsx) and the report follows [InsuranceReportView](../../design-mocks/src/views/InsuranceReportView.tsx). Fallback: the `Card` and two-column grid patterns of [UIShowcaseView](../../design-mocks/src/views/UIShowcaseView.tsx).
- **Reality**: `frontend/src/pages/reports/ReportsLandingPage.tsx` shows the page header and a grid of tiles, one column on a phone and two from `sm`: **Analytics**, then **Insurance Report**. Each tile is a `Card` with a primary-tinted icon box, a chevron, the title and a one-line description; a link covers the whole card, so the card opens in a new tab on a middle click, and it lifts on hover. **Analytics** opens `/g/:slug/reports/analytics` (`ReportsAnalyticsPage.tsx`): the overview, in its own lazily loaded chunk, under a `PageHeader` titled **Analytics** with a **Back to reports** link. The insurance report stays at `/g/:slug/reports/insurance`. The sidebar row Reports & Analytics stays current on all three pages.
- **Why**: not present in mock. A single page that held the report card and the whole overview read as a mix of unrelated parts; the owner asked for tiles that each open their own page, starting with Analytics and the Insurance Report.
- **Approved by**: user (explicit), 2026-12-19, in chat.
- **Reversion plan**: Follow the mock once `inventario-design` draws a reports landing.

#### 2026-12-17 — Insurance report on phones

- **Issue/PR**: #3292, #3293
- **Mock**: [InsuranceReportView](../../design-mocks/src/views/InsuranceReportView.tsx) pads the sheet and its header band by 40 px, puts the Generated date to the right of the title and keeps the value and summary cards in two and three columns at every width. Below `sm` its Print button shows a short visible "Print" label.
- **Reality**: Below `sm` the sheet and band use 20 px of padding. The band and the grids switch on the width of the sheet, not the screen (Tailwind container queries), because the sidebar leaves a 768 px tablet a narrower sheet than a 700 px screen without it. The Generated date sits under the title in a band narrower than 32rem; the item's value cards and each item's financial details use two columns from 28rem; the location summary cards share a row from 39rem, with Total Items only as wide as its label, and stack below. A4 paper (about 638 px of sheet) keeps the date beside the title, both value cards and the summary row. Every amount stays on one line, and a card's amount size follows the card, up to the mock's `text-2xl`, so 9,999,999.99 with a currency code fits; on A4 the summary totals print at about 16 to 19 px. Below `sm` the Print button shows only its icon, with the full localized "Print / Save PDF" name kept as screen reader text.
- **Why**: At 390 px the header clipped the date and the two cards left almost no room for an amount. Three equal summary cards on A4 leave 160 px for a total that needs 180 px at `text-xl`, and a total broken across two lines reads as a smaller number. The icon-only button had no accessible name.
- **Approved by**: user (explicit), 2026-12-17, for the P2 acceptance criteria using the existing visual language.
- **Reversion plan**: Reconcile when the mock covers phone widths.

#### 2026-12-17 — Insurance report thumbnails

- **Issue/PR**: #3269
- **Mock**: [InsuranceReportView](../../design-mocks/src/views/InsuranceReportView.tsx) uses a three-column square photo grid.
- **Reality**: Both report modes use an adaptive grid of uncropped photos up to 300 CSS pixels wide. Print uses two columns and waits for higher-resolution images where available.
- **Why**: A small square crop can hide the ends of an item or cut off its label. The largest thumbnail preserves detail on dense displays and paper without loading each original.
- **Approved by**: user (explicit) for #3247.
- **Reversion plan**: Reconcile when the mock includes adaptive thumbnails and print sizes.

#### 2026-12-16 — Wait for the selected item's photo list before printing

- **Issue/PR**: #3285 / PR #3304
- **Mock**: [Insurance report](../../design-mocks/src/views/InsuranceReportView.tsx) shows an already loaded sheet.
- **Reality**: The selector includes the current draft or inactive item. The sheet and Print action wait for its photo list. A failed request shows the standard alert and Try again button.
- **Why**: A report prepared for an insurance claim must not silently omit the item's photos or borrow them from a different item.
- **Approved by**: user (explicit) for P1 user interface fixes on 2026-12-16.
- **Reversion plan**: Follow the mock when it covers unavailable report data.

#### 2026-11-29 — Insurance report header labels at 70%

- **Issue/PR**: #3110 / PR _pending_
- **Mock**: [`InsuranceReportView.tsx`](../../design-mocks/src/views/InsuranceReportView.tsx) draws the Generated label and the item count of the report header with `opacity-60` on the primary band (L111, L249, L251).
- **Reality**: `frontend/src/features/reports/components/ItemReport.tsx` and `LocationReport.tsx` draw the Generated and Total Items labels with `opacity-70`. `primary-foreground` at that opacity on `primary` goes from 4.34 to 5.90 in dark mode and from 6.26 to 8.00 in light mode. Under the same issue the location address on the location page and the seller note in the sellers list lose their `/80` fade (`text-muted-foreground`): the address goes from 3.73 to 5.77 on the page in light mode and from 4.22 to 6.03 in dark mode, the note from 3.84 to 6.03 on the card in light mode and from 4.05 to 5.65 in dark mode. Neither is drawn in the mock, so that part has no mock to diverge from.
- **Why**: At 60% the labels reached 4.34:1 in dark mode, under the 4.5:1 for text; 70% clears it with a margin. `frontend/src/__tests__/token-contrast.test.ts` measures the labels and muted text in both modes.
- **Approved by**: user (explicit) — the owner approved fixing #3106 to #3110 although the fix departs from the mock
- **Reversion plan**: Use `opacity-70` in `inventario-design`'s report header; this entry is then resolved.

#### 2026-05-30 — Insurance report (#1370)

- **Issue/PR**: #1370 / PR #1950
- **Mock**: [`design-mocks/src/views/InsuranceReportView.tsx`](../../design-mocks/src/views/InsuranceReportView.tsx) ships an insurance report with two modes (Item + Location) toggled in a toolbar via a `ToggleGroup`, a subject `Select`, a thumbnail/full-size photo `ToggleGroup`, a Print button, and a footer (group name + generated timestamp). The mock renders as a fullscreen takeover, hardcodes USD, titles each item `{brand} {name}` with a `{model}` subtitle, classifies via a `category` field, and renders a full per-item photo gallery in both modes.
- **Reality**: `frontend/src/pages/reports/InsuranceReportPage.tsx` (+ `features/reports/components/{ItemReport,LocationReport,PhotoSection}.tsx`) follows the mock's two-mode layout, toolbar, subject selector, photo-size toggle, Print button, and footer, but adapts to the real app's data model and chrome via the following divergences: (1) **Scope** — only the mock's Item + Location modes ship; the GitHub issue's broader full-inventory / filtered-report scope was NOT built. (2) **Title** — `name` + `short_name` replace the mock's `{brand} {name}` / `{model}`; the brand/model rows are omitted (no such BE columns). (3) **Classification** — the mock's `category` becomes the real `type` enum, rendered via the existing `commodities:type.*` catalogue (no report-side category map). (4) **Currency** — uses the group currency + converted prices, not hardcoded USD: item purchase = `original_price` in `original_price_currency`, estimated value = `current_price` (group currency), location purchase total sums `converted_original_price` (group currency). (5) **No color / B&W toggle** — neither the mock nor `CommodityPrintPage` has one; the thumb/full photo toggle is kept. (6) **Mounted inside the Shell** — chrome is hidden via a global `@media print` block in `frontend/src/index.css` (see `devdocs/frontend/design/18-print-and-export.md`), not the mock's fullscreen takeover — matches the `CommodityPrintPage` precedent. (7) **Location-mode photos** use the per-item cover thumbnail (from the list endpoint's `meta.covers`, surfaced as `useAllCommodities().covers`) instead of a full per-item gallery — the list endpoint carries covers, not full galleries; item mode still renders the full gallery from the unified `/files` surface. (8) **No `ToggleGroup` primitive** in the app, so the mode + photo toggles are a small segmented-button group (`role="tablist"` / `role="group"`) rather than the mock's `ToggleGroup`.
- **Why**: Backend data-model constraints (no brand/model columns, `type` not `category`, per-group immutable currency from #202/#1550, covers-not-galleries on the list endpoint), missing shadcn primitives (`ToggleGroup`), and the established `CommodityPrintPage` precedent (Shell-mounted print route, chrome hidden via `@media print`). The issue's broader full-inventory / filtered scope was deliberately deferred to match the design mock's two-mode shape.
- **Approved by**: agent-suggested-then-user-confirmed.
- **Reversion plan**: Permanent for the data-model-bound divergences (brand/model, category→type, currency, covers). The `ToggleGroup` segmented-button substitution resolves to 1:1 if/when a `toggle-group.tsx` primitive is vendored. The issue's full-inventory / filtered report scope is a future follow-up if requested.
- **Resolved**: 2026-11-25, PR #2840 — divergence (2) back to 1:1: the title is `{brand} {name}` (the name alone when it already starts with the brand) and the subtitle the model, falling back to the short name for an item without a model (#2804).

#### 2026-11-25 — Seller row in the insurance reports

- **Issue/PR**: #2804 / PR #2844
- **Mock**: [`design-mocks/src/views/InsuranceReportView.tsx`](../../design-mocks/src/views/InsuranceReportView.tsx) item details and the location report's item sections have no seller.
- **Reality**: `features/reports/components/ItemReport.tsx` adds a Seller detail (`Store` icon) after Purchase Date, and `LocationReport.tsx` a Seller row after Purchase Date in each item section; an item without a seller shows the same dash as the other empty values. When the sellers cannot be loaded, the seller of an item that has one stays empty with a small muted "Could not load the seller." line (`UnavailableNote`, hidden in print), and the rest of the report renders.
- **Why**: not present in mock. #2804 asks for the seller in the insurance report. A failed sellers request should not take the whole report down (review of #2844).
- **Approved by**: user (explicit) — pre-approved for #2804 by the 2026-11-24 goal to implement the open enhancements; the empty cell with a note asked for in the #2844 review
- **Reversion plan**: Follow the mock once `inventario-design` adds a seller to the report.

#### 2026-11-25 — Location report totals leave unknown prices out and say so

- **Issue/PR**: #2813 / #2836
- **Mock**: [`design-mocks/src/views/InsuranceReportView.tsx`](../../design-mocks/src/views/InsuranceReportView.tsx) L224-L277 sums `purchasePrice ?? 0` and `currentValue ?? 0` into the Total Purchase and Est. Total Value cards, so a missing price counts as zero.
- **Reality**: `frontend/src/features/reports/components/LocationReport.tsx` sums only the known amounts (`features/reports/aggregate.ts`). Under each total card a muted line reads "Excludes N items without a purchase price" or "… without a value" when items are left out. The purchase total and each item's purchase row use the purchase price in the group currency: the price itself when it was paid in the group currency, otherwise its converted amount. The Est. Total Value card, each item's value row and the item report's Estimated Value use the dashboard's rule (the current value, else that purchase price), so one item has one estimated value everywhere. Item rows and the item report show "—" for an unknown price and a formatted zero for a known zero.
- **Why**: An unknown price is not a zero, and the issue asks report totals to disclose what they exclude. A price paid in the group currency has no converted amount, so summing the converted column alone dropped it.
- **Approved by**: user (explicit) — pre-approved for #2813 by the 2026-11-24 goal to implement the open enhancements
- **Reversion plan**: Follow the mock once `inventario-design` shows coverage on the report cards.

#### 2026-11-28 — Item print page: brand, model, seller and custom fields

- **Issue/PR**: [#3086](https://github.com/denisvmedia/inventario/pull/3086)
- **Mock**: the mock has no single-item print page. Its print layout, [`design-mocks/src/views/InsuranceReportView.tsx`](../../design-mocks/src/views/InsuranceReportView.tsx), titles the item `{brand} {name}` with the model below and has no seller or custom fields.
- **Reality**: `frontend/src/pages/commodities/CommodityPrintPage.tsx` keeps its own layout and adds what the item page shows: a "brand · model" line under the name (`brandModelText`, as in the item page header), a Seller row after Purchase date in the Purchase section, and one row per custom field the item has a value for at the end of Basics, in the group's order, formatted by `CustomFieldValue`. A brand, model, seller or custom field the item does not have is left out. A seller that cannot be found shows a dash, as on the item page. The page waits for the sellers and custom fields lists when the item uses them, so a print started right away has the values.
- **Why**: not present in mock. The print page has to carry what the item page shows, and its header follows the item page rather than the insurance report so the two pages of one item read the same.
- **Approved by**: agent-suggested-then-user-confirmed (the maintainer merged #3086 on 2026-11-28)
- **Reversion plan**: Follow the mock if `inventario-design` adds a single-item print page.

---

## #1966 — Commodity Files tab: unified grid/list, diverging from the mock

**Date:** 2026-05-31

**Mock:** `design-mocks/src/components/ItemDetail.tsx` (`<TabsContent value="files">`) renders the commodity Files tab as a chip-bar + a square-thumbnail **photo grid** (`grid-cols-3`) **plus** a separate **non-photo row list**, shown simultaneously, with per-row View/Open/Download CTAs and inline delete. No grid/list toggle.

**Reality (owner-requested, #1966):** the commodity Files tab now renders the chip-filtered set through the **shared `FileCard` (grid) / `FileListRow` (list)** components with a **grid/list toggle**, identical to the global Files page (`FilesListPage`) and the location/area `EntityFilesPanel`. The bespoke `PhotoGrid` + `NonPhotoList` split is gone; a file looks and behaves the same on every surface. The per-category chip filter is retained; clicking a file still opens the in-place `FilePreviewDialog` (the user stays on the commodity detail page).

**Why the divergence:** the mock produced three different file-list presentations across the app (Files page toggle, 3-col entity grid, commodity chip + photo-grid + row-list). #1966 converges them for consistency. `design-mocks/` is a read-only mirror of upstream `inventario-design`, so it is intentionally **not** edited; this entry records the deliberate drift.

**Behaviour notes:**
- The per-photo **cover star** is available in **grid view only** (`FileCard`); `FileListRow` has no star. Photos were only ever a grid concept, so this is not a regression — set a cover from grid view.
- Per-card inline **delete** and the **View/Open/Download** CTAs are removed (now consistent with the main Files page); delete/download happen from inside `FilePreviewDialog`.
- The grid/list choice persists in `localStorage` under `files:entityViewMode` (shared with `EntityFilesPanel`; default **grid** — entity-detail surfaces are photo-first), distinct from the global Files page's `files:viewMode` (default list).

**Approved by:** @denisvmedia (repo owner) — requested both the commodity-tab unification and the EntityFilesPanel convergence during the #1966 / PR #1984 review.

**Reversion plan:** Revert PR #1984. Concretely: restore `CommodityFilesTab`'s bespoke `PhotoGrid` + `NonPhotoList` from git history, delete `FileCollection` / `FileViewToggle` / `useFilesViewMode`, and re-point `EntityFilesPanel` and `FilesListPage` back at their inline `FileCard`/`FileListRow` renderers. That returns every surface to the per-surface layouts defined in `design-mocks/src/components/ItemDetail.tsx` and `design-mocks/src/views/FileBrowserView.tsx`.
