---
title: Tags
description: Label, organize, and filter items and files with flexible tags.
---

**Tags** are flexible labels you stick on things to group them however you like — "fragile", "electronics", "to sell", "insured". They don't depend on where something is stored, so you can use them to cut across your inventory in ways that locations and areas can't.

Inventario keeps **item tags** and **file tags** as two completely separate sets. A tag you put on items doesn't show up when you tag files, and vice versa — they're managed side by side on the same page but never mixed.

![Tags page showing the item-tags list with a color dot, name, and usage count on each row](../../assets/screenshots/tags-list.png)

## Item tags vs file tags

Tags come in two kinds, and they're kept apart on purpose:

- **Item tags** are labels you attach to your [items](../items/) — a laptop, an appliance, a tool.
- **File tags** are labels you attach to your [files](../files-and-photos/) — receipts, manuals, photos, certificates.

Because the two sets are independent, you can reuse the same name in both — an "invoice" file tag and an "invoice" item tag are two different tags. At the top of the Tags page a switcher lets you flip between them:

- **Item tags** — labels for items.
- **File tags** — labels for files.

:::note
There is no combined "All" view — you're always looking at exactly one kind at a time. The page remembers which one you were last on, so it reopens where you left off.
:::

## Open the Tags page

1. Click **Tags** in the **Catalog** section of the sidebar (click **Catalog**
   to unfold it when it is folded).
2. The page opens on **Item tags** by default. Use the switcher near the top to change to **File tags** whenever you need to.

If your group has no tags of that kind, choose **Create tag** to get started. Viewers can open items or files to browse them.

Once you have tags, the three totals show how many tags you have, how many items or files have at least one tag and how many have none. A tag you create here appears right away with a count of zero until you use it.

## Apply a tag to an item or file

You don't have to create tags up front on the Tags page — most of the time you just type them where you need them, and they start showing up once they're in use.

**On an item:**

1. While adding an item, go to the **Extras** step. In the tags field, type a label and press **Enter** (or comma) to add it as a chip. As you type, Inventario suggests matching item tags you've used before.
2. Save the item.

When you edit an item, **Tags** under **Notes & Tags** lists your group's item tags. Click a tag to add it and click it again to remove it. To add a new tag, type it in the **New tag…** box and press **Enter** or click **Add**, then save the item.

To change only an item's tags, click the pencil next to **Tags** on its **Details** tab. The same tag list opens right there; click **Save** to keep the change or **Cancel** to drop it. See [Quick edits](../items/#quick-edits).

**On several items at once:** select them on **All Items** and choose
**Edit → Tags…** in the bulk-action bar. You pick tags to add and tags to
remove; the items keep their other tags. See [Select and change items in
bulk](../items/#select-and-change-items-in-bulk).

**On a file:**

1. Edit the file — open its detail panel and choose **Edit metadata** (or set tags while uploading, in the **Adjust** step) — and find its tags field.
2. Type a label and press **Enter** (or comma) to add it; **Backspace** on an empty field removes the last chip. Suggestions here are drawn from your file tags.
3. Save your changes.

**On several files at once:** select them on the Files page and choose
**Tags…** in the bar that appears. As for items, you pick tags to add and tags
to remove, and the files keep their other tags. See [Files &
photos](../files-and-photos/#the-files-page).

See [Items](../items/) and [Files & photos](../files-and-photos/) for the full add/edit flows.

## Tag names in any language

Write tags in whatever language you use — "Kitchen", "Kuchyně", "Кухня", and "書類" all work, and you can mix scripts in one tag, as in "USB кабель". Inventario shows a tag under the name you first typed for it, on item cards, item pages, files, and the Tags page.

Each tag also has a **slug**, the identifier Inventario stores on the items or files that carry the tag. The slug is made from the name: letters are lowercased, every run of spaces, punctuation, or emoji becomes a single dash, and dashes at either end are dropped.

| You type | Slug |
| --- | --- |
| Kitchen | `kitchen` |
| На продажу | `на-продажу` |
| USB кабель | `usb-кабель` |
| Front office! | `front-office` |

Two names that produce the same slug are the same tag. Typing "front office" on one item and "Front-Office" on another puts both items under one tag, shown with the name typed first. To change how a tag is shown, [edit its label](#edit-a-tag).

## Create a tag

You can also create a tag directly on the Tags page — handy when you want to set its color, or get it ready before you start tagging.

:::caution
A new tag is created for whichever kind the switcher is currently on, so flip to **Item tags** or **File tags** first.
:::

### Quick add (inline)

1. Once you have a tag, click **New tag** at the bottom of the list.
2. Type the tag's name, optionally pick a color, and press **Enter** or click the check to save.
3. The row stays open so you can add another tag right away. Press **Escape** or click the cancel button to close it.

With the quick adder, the identifier (the **slug**) is generated from the name for you.

### Full create dialog

For more control — including a custom slug — use the dialog:

![Create tag dialog with Label, Slug, and Color fields plus a live preview](../../assets/screenshots/tag-create.png)

1. Click **Create tag**.
2. Fill in:
   - **Label** — the display name, for example "Kitchen". Up to 64 characters.
   - **Slug** — the lowercase, dash-separated identifier (for example `kitchen` or `на-продажу`). It's filled in from the label automatically; edit it only if you want a different identifier. Letters and digits in any script, in lowercase, with single dashes between words. Up to 64 characters.
   - **Color** — pick one of the available colors (Amber, Blue, Green, Muted, Orange, Red). A live **Preview** shows how the tag will look.
3. Click **Create tag**.

:::note
If a tag with the same slug already exists for that kind, Inventario tells you and the tag isn't created — pick a different name or slug.
:::

## Edit a tag

1. Click the pencil beside the tag.
2. Change the **Label**, **Slug**, or **Color**.
3. Click **Save changes**.

Renaming a tag updates it everywhere it's used — every item or file that carries it picks up the new name and color automatically.

## Delete a tag

1. Click the trash icon beside the tag.
2. Confirm:
   - If the tag isn't used anywhere, you get a simple **Delete tag?** prompt. Click **Delete**.
   - If the tag is still attached to items or files, you get a **Tag is in use** warning that tells you how many items and files reference it. Choosing **Force delete** removes the tag from those items and files first, then deletes it.

:::caution
Deleting a tag can't be undone. Force-deleting only strips the tag — your items and files themselves are untouched.
:::

## Find and sort your tags

When you have a lot of tags, the toolbar above the list helps you narrow down:

- **Search** — start typing in the **Filter tags…** box to show only tags whose name matches. Clear it with the **X** to see everything again. (This searches within the kind you're viewing.)
- **Sort** — reorder the list with the **Sort** dropdown:
  - **A → Z** / **Z → A** — alphabetical by name.
  - **Most used** — the tags on the most items or files first.
  - **Newest** — most recently created first.

Each row shows the tag’s color, full label and count. Select the label or count to open all matching items or files. Item counts include inactive items and items to review. Neither count includes records in Trash. For more than 100 tags, use the page numbers below the list. If the search finds no matches, choose **Clear search**.

## Filter by tag

Tags are most useful when you turn them into a filter.

Click a tag's name on this page to open the list it filters: an item tag opens [All Items](../items/) showing every item with that tag, inactive ones included, and a file tag opens [Files](../files-and-photos/) showing the files with it.

### Files

On the [Files](../files-and-photos/) page there's a row of tag-filter pills in the toolbar (such as **Invoice**, **Warranty**, **Manual**, **Photo**, **Certificate**, and **Backup**). Click a pill to show only files carrying that tag; click more than one to combine them. For any other file tag, click **More tags**, find the tag by name, and click it; it then shows as a pill of its own. **Clear all** removes the tag filters. Only file tags are offered here.

### Items

On the [Items](../items/) list, each item shows its tags as colored pills. Click a pill to add that tag to the list's current filters; the search and the other filters stay. On an item's page, clicking a tag opens the list of every item with that tag. The **Tags** button in the toolbar filters by one or more tags, excludes tags, or shows items without tags, with a count next to each tag; see [Filtering by tag](../items/#filtering-by-tag). Only item tags are offered there.

## Related

- [Items](../items/) — add tags on the **Extras** step.
- [Files & photos](../files-and-photos/) — tag files and filter by tag pills.
- [Locations & areas](../locations-and-areas/) — organize by where things live.
- [Getting started](../getting-started/) — the big-picture overview.
