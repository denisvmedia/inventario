---
title: Reports & Analytics
description: See group totals and warranty dates, open the items behind the numbers and generate a printable insurance report.
---

Choose **Reports & Analytics** in the sidebar. The page opens with one
tile for each report: **Analytics** opens the group overview, and
**Insurance Report** opens the printable report. Each tile is a link, so
you can also open it in a new tab.

![Reports & Analytics with the Analytics and Insurance Report tiles](../../assets/screenshots/reports-landing.png)

## Explore the group overview

The **Analytics** tile opens the group overview. **Back to reports** above
its title returns to the tiles.

![The Analytics page with group totals, warranty cards and recently added items](../../assets/screenshots/reports-analytics.png)

The item count includes items marked as draft, inactive items and items
without a location.
Totals cover all pages in the group.

- Open **Total items** to see the complete list with inactive items shown.
  Select a type under **Items by type** to see just those items.
- **Estimated total value** covers reviewed items in use, the items All
  Items lists by default; open the card to see them. It leaves out items to
  review (items marked as draft) and items no longer in use. It uses each
  item's current value or, if missing, its purchase price in the group
  currency. Under the total, the card says how many items it adds up or,
  when some items in use have neither amount, how many it leaves out. A known zero still counts and
  shows as **$0**. When no item has a known value the card shows **—** and
  says why: no items in use yet, or no value known for the items in use.
- When items to review or items no longer in use (sold, lost, donated and
  so on) exist, a note under the cards counts them, for example "Not in the
  estimated value: 1 item to review · 2 items not in use". **Review items**
  opens the items to review in your [Inbox](../inbox/); marking one as
  reviewed adds its value to the total. **Show items not in use** opens the
  others in All Items.
- **Covered today** counts the warranties that end today or later, and says
  how many of them end within 60 days. Like every warranty figure, it counts
  only reviewed items in use, the items All Items lists by default; see
  [Warranties](../warranties-loans-maintenance/). Select it to open the same
  items on the Warranties page. The expired count includes every expired
  warranty and opens **All Items** with the **Expired** warranty filter; the
  Warranties page's **Expired** tab lists only the last 90 days. The **Expiring
  warranties** list shows the next five warranties that end within 60 days. **Warranty health** splits
  the items into date ranges that do not overlap, so each item counts once.
  Groups that hide Warranties also hide these cards.
- Open a recently added item, follow **Needs attention** to your
  [Inbox](../inbox/), or revisit a [saved view](../items/#saved-views).
  The overview appears once the group has an item.

## The Insurance Report

The report opens with a toolbar at the top and the report "sheet" below it. The toolbar is where you choose what the report covers — it never appears on the printed page, so only the report itself lands on paper.

In the toolbar you'll find:

- A **back arrow** (**Back to reports**) to return to Reports & Analytics.
- A **mode toggle** with two buttons: **Item** and **Location**.
- A **selector** for picking which item or location to report on.
- A **photo size** toggle: **Thumbnails** or **Full size**.
- A **Print / Save PDF** button. On a phone it shows only the printer
  icon, and the photo size buttons show only their icons.

Every report sheet ends with a footer showing your group name and the date the report was generated.

On a phone, or on a tablet with the sidebar open, the generation date
moves under the report title and the amount cards stack, so long names
and large amounts stay readable. The printed page keeps the date beside
the title and the cards side by side. Amounts never break across lines;
a large total in a narrow card is shown in a smaller size.

## Single-item report

Use this when you need a detailed write-up of one thing — a laptop, a watch, a bike.

1. In the toolbar, choose **Item**.
2. Pick the thing you want from the **Select item…** dropdown.
3. Check that the selected name matches the report heading. The link keeps your selection, so you can reload the page or use your browser’s Back button to return to the previous report. **Print / Save PDF** becomes available once the item and its photo list have finished loading.

If you open a draft or an inactive item from its own page, the selector includes it while you view that report. If the item is unavailable, choose another item to continue. Inventario never substitutes a different item for the one in the link.

If the photo list fails to load, choose **Try again**. You can print a report for an item with no photos once Inventario confirms the list is empty.

![A single-item insurance report showing value cards, item details, warranty status, and photos](../../assets/screenshots/insurance-item.png)

A single-item report shows:

- **A header** with the item's brand and name, and under it the model (or, for an item without a model, its short name if different from the name), labeled **Item Insurance Report**, plus the date it was generated.
- **Two value cards:**
  - **Purchase Price** — what you paid, in the currency you recorded the purchase in. The purchase date appears beneath it if you set one.
  - **Estimated Value** — the item's current value, in your group's currency. When you haven't entered one, the purchase price in your group's currency stands in for it.
- **Item Details** — **Type**, **Serial Number**, **Purchase Date**, **Seller**, and **Location** (shown as "Location · Area"). If the group's sellers can't be loaded, the **Seller** stays empty with a short note on screen, and the rest of the report still shows; the note isn't printed.
- **Warranty Status** — a colored badge reading **Active**, **Expiring Soon**, **Expired**, or **No Warranty**, with the expiry date and any warranty notes you've added.
- **Photographs** — the image files attached to the item (see [Files & photos](../files-and-photos/)).
- **Notes** — the item's comments, if it has any.

:::note
Any field you haven't filled in shows a dash (—) rather than being left blank, so the report always reads cleanly.
:::

:::tip
To get the most out of a single-item report, fill in the item's brand, model, price, purchase date, serial number, and warranty details, and attach a clear photo or two. See [Items](../items/) and [Warranties, loans & maintenance](../warranties-loans-maintenance/).
:::

## Whole-location report

Use this when you want one document covering everything in a place — a flat, a garage, a storage unit. This is the **default** view when you first open the report.

1. In the toolbar, choose **Location**.
2. Pick the place from the **Select location…** dropdown.
3. The report lists every item stored in that location's areas, with running totals.

![A whole-location insurance report with summary cards and a section per item](../../assets/screenshots/insurance-location.png)

A location report shows:

- **A header** labeled **Location Insurance Report**, with the location name (and icon), your group name, the generation date, and the **Total Items** count.
- **Three summary cards:**
  - **Total Items** — how many items are included.
  - **Total Purchase** — the combined purchase price of the items, in your group's currency. For an item bought in another currency it uses the converted original price.
  - **Est. Total Value** — the combined estimated value of the items, in your group's currency. An item's estimated value is its current value, or its purchase price when the current value is unknown, the same rule the group overview uses.

  Each total adds up only the items whose amount is known. When it leaves items out, a line under it says how many, for example "Excludes 2 items without a purchase price".
- **A section per item**, each with its type and area, brand and name, model, warranty badge, purchase price, estimated value, serial number, purchase date, seller, any warranty note, and the item's cover photo.

Items are grouped by **location**, which is made up of its **areas**. An item only appears in the report if it's been placed in an area belonging to the selected location — see [Locations & areas](../locations-and-areas/). If a location has no items, the report says **No items found for this location.**

## Photo size: thumbnails vs full

The **photo size** toggle in the toolbar controls how images appear in the report:

- **Thumbnails** — shows each whole photo in a grid that adapts to the available width. Print uses larger copies when available and keeps each photo together on the page.
- **Full size** — larger, stacked images. Best when the detail matters.

This setting applies to both modes. If an item has no photos, its photo block is simply left out.

:::note
In the **single-item** report, the photo block shows all of the item's attached images. In the **location** report, each item shows only its **cover photo** (the image marked as the item's cover), to keep the document a sensible length.
:::

## Print or save as PDF

The report is designed to print beautifully — the toolbar disappears and only the report sheet remains.

1. Set up the report the way you want it (mode, item/location, photo size).
2. Click **Print / Save PDF**. The report waits for the photos before opening the print dialog.
3. Your browser's print dialog opens. From here you can:
   - Send it to a printer, or
   - Choose **Save as PDF** (or "Print to PDF") as the destination to keep a digital copy.

A few tips for a clean result:

- Inventario tries to keep each item's section from being split across a page break, so items stay readable.
- Use **Thumbnails** if you want the report to take fewer pages; use **Full size** when photo detail is important.

## Good to know

- **Currencies.** Totals and estimated values are shown in your **group currency**. An item's purchase price is shown in the currency you recorded it in. You set your group currency when you create a group, and change it later via **Group settings → Info** — see [Groups & sharing](../groups-and-sharing/).
- **Estimated value** is the item's current value, separate from what you originally paid; the purchase price stands in only while the current value is unknown. Keeping it up to date makes the report more useful at claim time.
- **Unknown prices.** An item whose price you don't know shows **—** for it, and a free item shows a zero. Totals leave out unknown prices instead of counting them as zero; see [Unknown is not zero](../items/#unknown-is-not-zero).
- **Items you no longer have** (sold, lost, disposed, written off, donated, or stolen) are left out of the location report and of every total, which only cover items you currently own. They are omitted from the regular list of choices, but the **Insurance Report** button on such an item's page still opens its single-item report with the item's details, prices, warranty and photos. That report does not show the item's status, its date or its note.
- **Share a report.** Saving as a PDF (above) is the simplest way to hand a copy to an insurer. To export your underlying data instead, see [Backup & restore](../backup-and-restore/).
- **More report types** can appear on Reports & Analytics over time as new tiles; today it offers Analytics and the Insurance Report.
