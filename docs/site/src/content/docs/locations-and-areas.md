---
title: Locations and areas
description: Model where your items physically live, file and un-file them, and delete containers safely.
---

Locations and areas are how Inventario maps your inventory to the real world. A **location** is a physical place you keep things — a house, a flat, a garage, a storage unit, a vehicle. An **area** is a subdivision inside a location — a Kitchen, a Garage, an Office, a specific shelf. Items live inside areas, so the hierarchy is always **location → area → item**.

This page walks you through creating and editing both, placing items, the "No location" state, and what happens when you delete a container that still holds things.

![The Locations list showing each location as a card with its icon, name, description, and area and item counts](../../assets/screenshots/locations-list.png)

## How the hierarchy works

- A **location** can hold any number of **areas**.
- An **area** belongs to exactly one location, and is where items actually live — an item is filed under an area, never directly under a location.
- An item's location is derived from its area: pick the area, and Inventario knows which location it's in.

Open **Locations** in the sidebar to see every location in your current group. Each location is a card showing its icon, name, a one-line description (or address), and stat chips for how many **areas** and **items** it holds. Click a card to open the location, where you'll see its areas laid out as tiles and a Files panel underneath. Click an area tile to open the area, which shows the items inside it with the same search, filters, sorting, and three layouts as **All Items**.

To see every item of a location at once, across its areas, choose the location in the **Location** filter on **All Items**, or use **Show items** next to the location in [search](../getting-started/#find-anything). See [The All Items page](../items/#the-all-items-page-search-filter-sort).

:::note
The item counts on cards and tiles leave out inactive items (drafts and items in an end status). On large groups they are sampled, so a very full location may show a count like **12+** or a dash (**—**) rather than an exact number. Open the area itself for the precise total.
:::

Only owners and administrators can add, edit, and delete locations and areas. Members with the **User** or **Viewer** role see the same pages without those buttons; a **User** can still attach files to a location or area (see [Members and roles](../groups-and-sharing/#members-and-roles)).

## Create a location

1. Go to **Locations** in the sidebar.
2. Click **Add location**.
3. In the **Add location** dialog, fill in:
   - **Icon** (optional) — pick an emoji to make the location easy to spot.
   - **Name** (required) — for example "Main House", "Garage", or "Cottage".
   - **Description** (optional) — a short note shown as the muted subtitle under the name.
   - **Address** (optional) — a street address, a room, or any free-text note.
4. Click **Add location** to save.

The new location appears in the list straight away. A location with no areas yet shows a **No areas yet** prompt when you open it.

![A location detail page with its areas shown as tiles and a Files panel below](../../assets/screenshots/location-detail.png)

## Create an area

You can add an area from a few places:

- On the **Locations** page, open a location's **⋯** menu and choose **Add area**.
- Inside a location, click **Add area** in the **Areas** section header.

Then:

1. In the **Add area** dialog, fill in:
   - **Icon** (optional).
   - **Name** (required) — for example "Kitchen", "Living Room", or "Workshop".
   - **Parent location** — which location the area belongs to. This picker only appears when you have **more than one** location; with a single location the area is filed there automatically. If you started from a specific location, that location is pre-selected.
2. Click **Add area** to save.

The area shows up as a tile on its location's page. Click the tile to open the area and start adding items.

Choose **Add item** above the search box to file a new item directly in
this area. Switch between **Photo cards**, **Compact cards**, and **List**
as on [All Items](../items/#the-all-items-page-search-filter-sort).
The area stays fixed when you clear filters, follow a tag, or select all
matching items for a bulk edit. The item and **Covered today** counts follow
the filters; covered includes warranties that end within 60 days. Estimated
value covers the whole area and reads like the group total in
[Reports & Analytics](../reports/#explore-the-group-overview): **—** until an
item in the area has a known value, a line that says which items it adds
up, and a note naming the area's items to review and items not in use. The
note's links open your Inbox to review items and the area's items that are
no longer in use.

Select a card or row for **Quick view**, or choose **Details** to open the
item page. Browser Back returns to this area with its search and page intact.

![An area with compact cards, item counts, search, filters, and layout choices](../../assets/screenshots/area-detail.png)

To save a floor plan or a room photo, open the **Files** panel and click
**Add files**. Choose **Upload from device** for a new file or
[**Choose from Files**](../files-and-photos/#attach-a-file-you-already-have)
to link an existing one. Both options appear directly in the panel once
it has an attachment.

## Create a place from an item

Owners and administrators don't have to leave an item to add the place it belongs in. The **Location** and **Area** pickers on the item's edit form, in its **All fields** dialog, and in the location quick edit on the **Details** tab end with **New location** and **New area**:

1. Choose **New location** in the **Location** picker, or **New area** in the **Area** picker. The **Add location** or **Add area** dialog described above opens over the item.
2. Fill it in and click **Add location** or **Add area**. The new location or area is selected in the picker. A new area goes under the location selected in the picker, unless you choose another **Parent location** in the dialog.
3. Save the item as usual.

To put an item in a new area of a new location, add the location first. It is selected, and **New area** then adds the area under it.

Whatever else you typed in the item stays as it was. If the location or area can't be created, the dialog stays open with what you typed and shows the reason. **Cancel** goes back to the item without adding anything.

Users and viewers don't see these entries, because only owners and administrators can create locations and areas (see [Members and roles](../groups-and-sharing/#members-and-roles)).

## Print area labels

Open an area and click **Print labels**, then choose:

- **Label for this area** — one label with the area name, its location, and a QR
  code. Scanning it opens the area page, which lists everything stored there.
- **Labels for this area and its items** — the area label followed by a label
  for each active item in the area, in asset-ID order.

Stick the area label on the box or shelf and the item labels on the items. For
the layouts and printing tips, see
[Asset IDs and QR labels](../items/#asset-ids-and-qr-labels).

## Edit a location or area

**To edit a location:** open it and click **Edit**, then update the icon, name, description, or address and click **Save changes**.

**To edit an area:** open the area and click **Edit**, or use an area tile's **⋯** menu and choose **Edit**. You can change the icon and name, and — from the **Parent location** picker — move the area (and everything in it) to a different location. Click **Save changes** when you're done.

## Assign an item to an area

When you create an item from **All Items**, you can save it and place it later (see [Items](../items/) for the full add flow). You file an item into an area from its **Edit** form, or from the pencil next to **Location** on its **Details** tab:

1. Open the item and click **Edit**, or click the pencil next to **Location**.
2. Use the paired **Location** and **Area** pickers:
   - Choose a **Location** first.
   - The **Area** picker stays disabled (showing **Pick a location first**) until you do; once a location is chosen it lists only that location's areas. Choose one.
3. Save the item. It now appears on that area's page and counts toward the location's stats.

:::tip
If you pick a different **Location**, the **Area** selection clears so you can choose a fresh one — areas can't span locations.
:::

## The "No location" state and un-assigning

An item that hasn't been filed into an area is shown as **No location**. This is a perfectly valid state — items don't need a location to exist, and you can leave them un-located indefinitely.

- **Spotting un-located items:** on the Items list you can filter by **No location** to find everything that still needs a home.
- **The placement nudge:** right after you create an item (and any time it has no area but your group has at least one location), its detail page shows a **Place this item in a location?** banner. Click **Place in location** to pick the location and area right on the **Details** tab, or close it with the **×** button. It comes back the next time you open the item while the item has no area.
- **Un-assigning an item:** open the item, click **Edit**, and use **Clear location** to remove its area. The item stays in your inventory but goes back to **No location**.

Deleting a location or area (below) can also leave items un-located in bulk.

## Delete a location or area

How deletion behaves depends on whether the container holds items. Inactive items count; items in the [Trash](../trash/) do not.

- **No items** — you get a simple confirmation. Click **Delete** to remove it. Deleting a location also deletes its areas, and the confirmation says how many.
- **Items inside** — Inventario shows a dedicated dialog that makes you choose what happens to them. This protects you from wiping out a populated location by accident. The dialog counts inactive items too, and says how many of the items are inactive, so its number can be higher than the counts on the cards and tiles.

To start a delete:

- **A location:** open its **⋯** menu on the Locations page and choose **Delete**, or open the location and click **Delete**.
- **An area:** use an area tile's **⋯** menu and choose **Delete**, or open the area and click **Delete**.

### The cascade-vs-unlink choice

When the container still holds items, the **Delete** dialog offers two options. The safe option is selected by default:

- **Keep items, just remove the area** / **Keep items, just remove the location** (the default) — the items stay in your inventory but become **un-located**. Only the container is removed. For a location this also removes its areas, but the items inside those areas survive — they just lose their area assignment.
- **Delete everything** — moves the items inside, with their attached files, to the [Trash](../trash/) and deletes the container. A file that is also attached to something you keep stays there.

Choose an option, then click **Delete**. If you change your mind, **Cancel**, press Escape, or click outside the dialog.

![The delete dialog for a non-empty location, offering "Keep items" versus "Delete everything"](../../assets/screenshots/location-delete-choice.png)

:::caution
The container itself, and the files attached directly to it, are deleted for good. The items can be restored from the [Trash](../trash/) for 30 days, but they come back without a location, because their area no longer exists. When in doubt, keep the default and re-file the items later.
:::

:::tip
Un-located items show up under the **No location** filter on the Items list, so nothing is ever truly lost when you choose to keep items — you can re-file them into a new area whenever you like.
:::

## Related guides

- [Items](../items/) — adding, editing, and finding the things you store.
- [Files & photos](../files-and-photos/) — locations and areas have their own Files panels, too.
- [Reports & Analytics](../reports/) — generate an insurance report scoped to a single location.
- [Tags](../tags/) — flexible labels that work across items, independent of where they're stored.
- [Backup & restore](../backup-and-restore/) — back up a whole group or just selected locations, areas, or items.
