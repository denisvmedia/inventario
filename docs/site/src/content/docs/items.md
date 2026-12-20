---
title: Items
description: Add, edit, and organize the things you own — fields, adding from files, drafts, status, prices, the detail page, and bulk actions.
---

An **item** is anything you want to keep track of — an appliance, a laptop, a
piece of furniture, a tool. This page covers everything about items: adding
them (manually, with AI, or many at once from files), every field on the form, the item detail page and
its tabs, editing an item, the status lifecycle, prices and currencies, the cover photo, and
how to find, sort, and bulk-edit items on the **All Items** page.

![The All Items page showing a grid of inventory items with search and filter controls](../../assets/screenshots/items-list.png)

**All Items** is the starting page for each group. Its count follows the
current filters. In the default view, select the number without a location
or with a warranty expiring soon to open the matching items. These links
appear only when there are matches. The warranty link also depends on the
group showing Warranties. Use **Clear location** beside a selected location
to include every location and unplaced items again, keeping your search.

On a phone, the search box, **Filters**, **Views** and a sort and layout
menu sit above the list, so the first items show without scrolling. See
[On a phone](#on-a-phone). The same controls, except **Views**, work inside an area.

## Add an item

1. Click **Add item** in the sidebar or on **All Items**.
2. The **Add item** dialog opens. If AI scanning is enabled on your server, it
   starts on the **Fill with AI** screen; otherwise it opens straight on the
   form.
3. Choose how to start:
   - **Fill with AI** — drop in a photo or a receipt/invoice PDF and let AI
     pre-fill the form (see [The Add item dialog, step by step](#the-add-item-dialog-step-by-step)).
   - **Fill manually** — type the details yourself.
4. Fill in **Basics**. For a simple item the name, type and quantity are
   enough: click **Add item** to save it right away. To record a purchase,
   a warranty, extras or files first, click **Continue** instead; **Add item**
   is on every step. Your new item opens so you can review it, with the
   focus on its name.

To add several items from a pile of receipts or photos at once, see
[Add items from files](#add-items-from-files).

:::tip
To file an item as you add it, open its [area](../locations-and-areas/)
and choose **Add item** above the area's search box. You can also add an
item from **All Items** and assign a location later.
:::

## The Add item dialog, step by step

The dialog has five numbered steps, shown as a segmented progress bar at the
top: **Basics → Purchase → Warranty → Extras → Files**. Use **Continue** and
**Back** to move between them, or click a segment you've already visited to jump
straight to it. A group that hides Warranties has no **Warranty** step, unless the item already
holds a warranty, for example a resumed draft that had one.

**Add item** is on every step and saves what all the steps hold, including the
files you added on **Files**. It checks every step first: a required field
that is empty, or a value that needs fixing on a step you already filled in,
such as a purchase date in the future or a custom field value, opens that
step with the field marked instead of being skipped. Pressing Enter in a
field moves on to the next step; on **Files**, the last step, it saves.

**Continue**, **Back** and a click on a segment put the focus on the line
under the dialog's title that names the step, such as "Step 2 of 5 —
Purchase", so a screen reader reads it out and Tab goes on into the step.
When **Continue** or **Add item** finds a field to fix, the focus goes to the
first such field, and a screen reader reads its error with it.

When you close the dialog with **Cancel**, Escape or the close button, the
focus goes back to the **Add item** button you opened it with: the one in the
sidebar, on the **Analytics** page of Reports & Analytics on a phone, or on the page. When you opened the dialog from its
web address, the focus goes to the **Add item** button on **All Items**.

The same dialog edits an existing item when you click **All fields** on the
item's edit form (see [Edit an item](#edit-an-item)). Its title then reads
**Edit item**, every segment can be clicked from the start, and **Save changes**
is on every step, so you can change one field and save without going through
the rest.

![The Add item dialog open on the Basics step with the segmented progress bar at the top](../../assets/screenshots/add-item-dialog.png)

### Fill with AI

AI scanning works when your group has an AI provider: the group's own, set up
by a group administrator (see [Choose the group's AI scanning](../groups-and-sharing/#choose-the-groups-ai-scanning)),
the organization's own, set up by an administrator in the back office, or the
server's. When it has none, or AI scanning is turned off for the group,
the dialog opens straight on the form, with a short note below the **Basics**
fields that AI scanning is not available, and you fill in the item yourself.

If AI vision is available:

1. On the **Fill with AI** screen, drop in your files or click to browse.
   Supported formats: **JPG, PNG, WEBP, HEIC/HEIF or PDF — up to 5 files**. A
   clear photo of the item plus its label, or a receipt/invoice PDF, works
   best.
2. Click **Scan files**. AI reads them and, on the **Review extracted details**
   step, shows each value it found with a confidence indicator.
3. Untick anything that looks wrong, then click **Use these values** to
   pre-fill the form.
4. The files you scanned are attached to the item automatically — manage them
   on the **Files** step.

A scan never replaces what you entered unless you ask it to. When a field
already holds your value, the review shows both, **Yours** and **Scan**, and
the field starts unticked; tick it to take the scan's value. Tags work the
same way, except that ticked scanned tags are added to your tags instead of
replacing them. This holds when you scan again later, too: a value an earlier
scan filled in counts as yours. The currency a new item starts with is not
your value, so the scan's currency starts ticked. Neither is the short name
the form makes from the name you typed, nor a
[custom field](../custom-fields/) that still holds the default its item type
gives it. When you edit an item, its saved values count as yours.

The scan also suggests a tag and a title for each file you scanned, and the
review says how many files got one. On the **Files** step the suggested tag
shows on the file as a chip with a sparkle: an invoice or a receipt gets the
**Invoice** tag, a manual **Manual**, a warranty card **Warranty**, and a
photo of the product **Photo**. Remove the chip if the tag is wrong. A
suggested title, such as "Bosch invoice, March 2024", replaces the file name
in the title field and is marked with the same sparkle; type over it to change
it. What you set yourself stays: a file you gave a title keeps it, a file
that already has one of those four tags gets no other, and a scan does not
put back a tag you removed, however many scans suggested it. Once you change
a suggested title, also back to the file name, later scans leave the title
alone. A tag you add back by hand is yours and shows without the sparkle.

When you finish a saved draft, a file the draft holds already, under **Saved
with this draft**, is not added again, whether you scan it again or pick it
on the **Files** step. It keeps the title and tags it was saved with; the
scan's suggestions for it are not applied, so change them on its row if you
want to.

A few things to know:

- If AI finds more than one product, it asks you to **Choose which item to
  add** and pre-fills that one. Add the others separately afterwards.
- If AI vision isn't enabled, you'll see a message saying so — click **Fill
  manually** to continue.
- Scanning is rate-limited, so you may occasionally be asked to wait a moment.

See [Files & photos](../files-and-photos/) for more on attachments.

## Add items from files

If AI vision is enabled on your server, you can hand it a batch of receipts,
invoices and product photos and get a [draft](#drafts-of-a-new-item) for each
product you want to keep. The scan runs on the server, so you can close the
page, or continue on another device, while it works.

1. On the **All Items** page, drag the files onto the page, or click **Add from
   files** and pick them. The button and the drop target are there for members
   who can edit items.
2. The **Add items from files** dialog lists the files. It says how many files a
   batch takes, how large each may be, and how many scans run per hour. A file
   it cannot send stays in the list with the reason and is left out: a type the
   scan does not read (it reads JPEG, PNG, WebP and PDF), a file that is too
   large, or one over the batch limit. A HEIC photo, the format iPhones use by
   default, is not read either: save it as JPEG and add it again.
3. By default each file is a separate purchase. A receipt that lists several
   products gives one product per line. If all the files show one item (a
   photo of the item, its label and its receipt, say), turn on **All files show
   one item**: they are scanned together and give one product.
4. Click **Scan N files**. The files are uploaded one by one, then the batch is
   queued and its review page opens.

### Review a batch

The review page lists each purchase with its status: waiting in the queue,
waiting for the hourly scan limit, scanning, the products found, or why the
file could not be read. Scans over the hourly limit wait in the queue and start
by themselves; they are not dropped.

![The review page of a batch of two files: three products found on an invoice and one on a photo, all ticked, with Create 4 drafts at the bottom](../../assets/screenshots/batch-review.png)

For each product the page shows the name, brand and model, and the amount of
that product line on the receipt, never the receipt total. A line of several
identical units (two cups for 24.00) shows a **Quantity** of 2 with the amount
of the whole line.

- Tick the products you want to keep. Every product starts ticked.
- Change the **Quantity** if the scan read it wrong.
- Open **N fields used** to see each value the scan read, with its confidence,
  then the values it read for your group's
  [custom fields](../custom-fields/#custom-fields-read-by-ai) under each
  field's name. A value read with a confidence under 30% starts unticked.
  Untick a value to leave that field empty in the draft. A value the scan did
  not read stays empty too: an unknown price is not a price of 0. See
  [Unknown is not zero](#unknown-is-not-zero).
- Click **Create N drafts**. Each ticked product gets exactly one draft, and the
  products you did not tick are marked **Left out**. If none is ticked, the
  button reads **Leave all out**. A choice you just made that is still being
  saved reaches the server first, so the drafts always get it.

Each draft gets the files of its purchase, so one receipt is attached to every
item made from it: the same file, not a copy. A seller the scan read and your
group already has is set on the draft; any other seller is offered on the
**Purchase** step of the draft, where you can create it. Click **Continue** next
to a product to open its draft in the **Add item** dialog and finish the item.

What you choose is saved on the server, so the review looks the same on every
device. Clicking **Create N drafts** again, after a lost connection or on
another device, never makes a second draft for a product that has one.

Other actions on the review page:

- **Stop scanning** stops the files still waiting in the queue. Drafts already
  created stay.
- **Retry unfinished** puts the files that failed or were stopped back in the
  queue. Files already scanned are not scanned again, so opening the page or
  retrying never repeats a scan.
- **Rescan** scans one file again and replaces its products. It is offered
  while the file is not waiting or being scanned and none of its products has
  a draft, and it is disabled while the drafts are being created. If a draft
  was made that the page did not show yet (the answer to **Create N drafts**
  was lost), or the file is still being scanned after **Stop scanning**, the
  page says so and scans nothing; it then shows the drafts.
- The trash button removes the batch. Drafts made from it stay; its files that
  nothing else uses go to the [Trash](../trash/).

Batches are listed in an **Added from files** card at the top of the **All
Items** page, with a summary such as "2 drafts created, 1 file unreadable".
**Review** opens a batch that waits for you, and **Open** opens any other. The
trash button removes a batch that is not being scanned.

The [Inbox](../inbox/#finish-a-batch-of-files) lists every batch that is not
finished: files still waiting or being scanned, products waiting for your
decision or for their draft, or a file that could not be read.

A file you dropped is an ordinary file of the group: you find it on the
[Files](../files-and-photos/) page, where its detail says it was **Added from
files**. If you close the dialog before the batch is queued (after an upload
failed, for example), the files it already uploaded go to the
[Trash](../trash/).

The scan also suggests a type and a title for each file, and sets them on the
file once the file is scanned:

- The type becomes a tag: an invoice or a receipt gets the **Invoice** tag, a
  manual the **Manual** tag, a warranty card the **Warranty** tag, and a photo
  of the product the **Photo** tag. Any other file gets no tag.
- The title is short and readable, such as "Bosch invoice, March 2024", in the
  language of the document. The file name does not change.

What you set yourself stays. The scan changes a file only while the file is as
the upload left it: its title is still the file name without the extension,
and it has none of the **Invoice**, **Manual**, **Warranty** and **Photo**
tags. A file you renamed, or gave one of those tags, before the scan finished
keeps what you gave it, and gets neither suggestion; any other tag does not
stop the suggestions. A suggestion the scan is unsure of is
left out. A **Rescan** leaves a file alone once the scan has changed it. A
file [another system sent](../documents-from-other-systems/) is not scanned,
so it keeps the title it came with.

A file gets its new title and tag in the same step that marks it scanned, so
the batch page shows them as soon as the file is scanned, without a reload.
To check or change them, open the draft: its files are on the **Files** step,
under **Saved with this draft**.

## All the fields

The form is split across the five steps. Only a handful of fields are required
(marked with an asterisk in the app).

### Basics

| Field | Notes |
| --- | --- |
| **Name** * | The full name, e.g. "Bosch SMV6ZCX42E dishwasher". |
| **Short name** * | A 1–40 character label used in compact lists. On a new item it follows the name as you type, cut to whole words of up to 20 characters, until you type a short name of your own. |
| **Brand** | Who made it, e.g. "Bosch". Up to 100 characters. As you type, the brands already used in your group are suggested, most used first; pick one with a click or with the arrow keys and Enter. |
| **Model** | The model name or number, e.g. "SMV6ZCX42E". Up to 100 characters. Compact cards, list rows, and the item page show "Brand · Model" under the item's name; an item with neither shows its short name there. Photo cards show "Brand · Model" under the name when the item has either. |
| **Product URLs** | Links to the product page, support, or docs. Add as many as you like. |
| **Type** * | One of your group's [item types](../item-types/). A new group starts with **Appliance**, **Electronics**, **Equipment**, **Furniture**, **Clothes**, and **Other**. Choose **New type** at the end of the list to add one without leaving the form. |
| **Quantity** * | How many you own (see [Quantity and bundles](#quantity-and-bundles)). |
| **Location** / **Area** | The pickers appear when you edit. Adding an item from an area's own list files it there automatically. Where the item lives: pick a location first, then an area. Both are optional. Owners and administrators can also add a new location or area from the pickers. See [Locations & areas](../locations-and-areas/). |
| **Status** | Only when you edit an item, and only shown: change it with **Change status** on the item page (see [Status lifecycle](#status-lifecycle)). A new item starts as **In Use**. |

### Purchase

| Field | Notes |
| --- | --- |
| **Purchase date** | When you bought it. Can't be in the future. Leave it blank if you don't know it. |
| **Seller** | The shop or person you bought it from, picked from your group's [sellers](../sellers/). Choose **New seller** at the end of the list to add one without leaving the form. |
| **Original price** | What you paid, in the original purchase currency. Leave it blank if you don't know it; enter **0** if it was free. |
| **Current value** | Current resale / insurance value, in the group currency. Leave it blank if you don't know it. |
| **Serial number** | Found on the device label or packaging. |

If the original price is in a different currency from your group, an extra field
appears for the **converted original price** in the group currency — see
[Prices and currencies](#prices-and-currencies).

### Warranty

| Field | Notes |
| --- | --- |
| **Warranty expires on** | Leave empty if there's no warranty. Inventario emails you 60, 30, and 7 days before this date, unless you chose other days under **Preferences → Notifications**. |
| **Warranty notes** | Registration number, extended plan, contact, etc. |

A live status pill previews how the warranty will show on the list —
**Active**, **Expiring Soon**, or **Expired**. For the full warranty workflow,
see [Warranties, loans & maintenance](../warranties-loans-maintenance/).

### Extras

| Field | Notes |
| --- | --- |
| **Notes** | Maintenance tips, filter models, anything useful. |
| **Tags** | Pick from the list or type your own and press Enter or comma. See [Tags](../tags/). |
| **Extra serial numbers** | For multi-component products that carry several. |
| **Part numbers** | Manufacturer part numbers, useful when reordering parts. |
| **Custom fields** | Your group's own fields, when it has any. Pick **Add field** to fill one in. See [Custom fields](../custom-fields/). |

### Files

Attach anything related to the item — photos, receipts, manuals. Drop files on
the dropzone or click to browse. Inventario sorts each file into **Images**,
**Documents**, or **Other** based on its type; you can change a file's category
later from its detail page. Files are always optional and can be added at any
time. More in [Files & photos](../files-and-photos/).

Each file has a title and tags. The title starts as the file name without its
extension (`receipt` for `receipt.pdf`); type over it to name the file
differently. A tag and a title marked with a sparkle were suggested by
[Fill with AI](#fill-with-ai). In **Add item**, the files and their titles are
kept with the rest of the form, so a reload does not lose them. Files you add
while editing an item are not kept: after a reload, add them again.

The files already saved with a draft are listed under **Saved with this
draft**, each with its title and tags, such as the ones a
[batch of files](#add-items-from-files) gave it. Change them there: a tag is
saved as soon as you add or remove it, a title when you leave the field. A
title you clear goes back to the file name.

When you click **Add item**, the files are uploaded first, one at a time, and
the item is created only once all of them are uploaded. The dialog stays open
while this runs: the button counts the uploads (**Uploading 1 of 3…**), and
each file shows whether it is uploading, uploaded, or failed. Until it ends you
cannot change the form or close the dialog. If you leave the page while the
files upload, for example with the browser's Back button, the upload stops
after the file in progress and no item is created. The next time you open
**Add item**, the form has what you entered, and **Add item** goes on from
there with the files still missing. Once the files are uploaded and the item is
being created, leaving the page does not stop it, and the item may be created
anyway. Look for it in the items list before you add it again.

- If a file fails to upload, no item is created. The dialog names the file,
  marks it **Upload failed**, and keeps everything you entered. The files that
  made it move to the **Saved with this draft** list. **Try again** goes on
  from there: it uploads only the files still missing, then creates the item. You
  do not pick the files again.
- A file is uploaded a second time when its first upload reached the server
  but the answer did not, for example over a dropped connection. The first
  copy then stays on the [Files](../files-and-photos/) page without an item;
  you can delete it there.
- If the files are uploaded but the item cannot be created, the dialog says
  so and **Try again** creates it with the files already uploaded.
- For a new item, the files wait in a draft until the item is created, so a
  failed **Add item** leaves that draft in the [Inbox](../inbox/). If you
  close the dialog with **Discard**, that draft is deleted and the files the
  dialog uploaded go to the [Trash](../trash/), and so does a file you remove
  from the list after it was uploaded. A draft you saved yourself since, from
  the Inbox or on another device, stays.
- When you are finishing a saved draft, a failed **Add item** leaves the
  draft's values as they were last saved. The files it uploaded stay with the
  draft, under **Saved with this draft**, where you can remove them;
  **Discard changes** does not take them off.

When you click **Save changes** while editing an item, the new files are
uploaded first, one at a time, and attached to the item; your changes are
saved once all of them are on it. The dialog stays open while this runs and
shows each file's state, as for **Add item**.

- If a file fails, your changes are not saved yet. The dialog names the file,
  marks it **Upload failed**, and keeps what you entered. The files that made
  it are on the item already and leave the list. **Try again** goes on with
  the files still missing, then saves your changes.
- A file that was uploaded but could not be attached to the item goes to the
  [Trash](../trash/) when you close the dialog without retrying, or remove the
  file from the list.
- While files are uploading and the edit is being saved, **Back** within
  Inventario keeps the editor open. If a save fails, **Discard** leaves any
  files that were already attached on the item.

## Quantity and bundles

Quantity must be at least **1**. When you set quantity greater than 1, the item
becomes a **bundle**, and per-unit tracking is turned off.

:::caution[Bundles can't be tracked per unit]
Bundles don't support **warranty**, **lending**, or **service** tracking. If
you need any of those for individual units, split the bundle into separate
items.
:::

## Prices and currencies

Inventario tracks two prices: the **Original price** (what you paid, in its own
currency) and the **Current value** (resale or insurance value, in your group's
currency).

When the original price is in a currency other than the group currency, the form
shows a banner — *"The group uses [currency]…"* — and asks you to enter at least
one of:

- **Converted original price** — what you paid, expressed in the group currency.
- **Current value** — in the group currency.

:::note
Supplying one of these makes the item reportable in your group currency, which
matters for [Reports & Analytics](../reports/). Your group's currency is set
in [Groups and sharing](../groups-and-sharing/#the-group-currency).
:::

### Unknown is not zero

Every price and the purchase date can be left blank, on a finished item as well
as on a draft. A blank field means you don't know the value. **0** means you
know it was zero.

- A **gift** or an inherited object: leave the purchase date and the original
  price blank. If you know what it is worth, enter only the **Current value**.
- A **free** item: enter **0** as the original price.
- A price in another currency asks for a converted price or a current value
  only when the original price is known. **0** counts as an amount.

On the item page, in lists, and in reports, an unknown price or date shows as
**—** and a zero shows as a zero, for example **$0.00**. A list sorted by
purchase date or by a price puts the items without one last, whichever way
you sort.

Totals add up the prices that are known and say how many items they leave out.
An item's value is its current value, or its purchase price in the group
currency when the current value is unknown. The **Estimated total value** card
in **Reports & Analytics** and the **Est. value** of an area read, for example,
"Excludes 2 items without a value". When none of the items has a known value,
the total shows **—** rather than a zero. Items marked as draft and items that
are no longer in use never count towards the estimated total value; Reports &
Analytics, your profile and an area's page say how many there are. The insurance report does the same for its
totals; see [Reports](../reports/).

## Save as draft

### Drafts of a new item

When you add an item, turn on **Save as draft** to keep what you have so far
and finish it later, on this or any other device. A **Save draft** button then
appears on every step. It saves the form as it is: nothing is required, not
even a name, and the files on the **Files** step are uploaded with the draft.
A draft is saved for the whole group, so everyone in it can see it.

Your drafts are listed in the [Inbox](../inbox/), with the time each was
saved and how many files it has. While there are any, a line at the top of
the **All Items** page says how many and has an **Open inbox** button.

- **Continue** opens the draft in the **Add item** dialog with its values and
  files, on the first step that still needs input (see
  [Finish a draft](../inbox/#finish-a-draft)). Turn **Save as draft** on and click **Save draft** to save your
  changes, or finish the item and click **Add item** to create it. The draft's
  files move to the new item, and the draft is gone. Clicking **Add item**
  again after a lost connection does not create a second item.
- **Discard** deletes the draft. Its files that nothing else uses go to the
  [Trash](../trash/), where you can restore them as standalone files. Files
  that are also attached to something else stay where they are.

Members with the **Viewer** role see the drafts but cannot continue or discard
them.

A draft is not an item. It is not in item lists, counts, search results,
reports, saved views or reminders, and it never expires. The files saved with
a draft are ordinary files: you find them on the
[Files](../files-and-photos/) page, attached to **Draft:** and the draft's
name. A [backup](../backup-and-restore/) of the
whole group includes the drafts and their files, and restoring it brings them
back. [Deleting your account](../settings-and-account/) deletes the drafts
you started; their files are kept as standalone files.

If someone saves the same draft on another device after you opened it, saving
yours does not overwrite theirs. The dialog says that the draft changed and
offers **Load the newer version** or **Save as a new draft**. A new draft gets
the files saved with the old one too; the old draft keeps them as well.

If the draft was finished or discarded after you opened it, on another device
or in another tab, **Save draft** and **Add item** do not save to it, and the
dialog says so.
**Save as a new draft** keeps what you entered as a draft of its own. For a
draft that became an item, **Open item** goes to that item instead and drops
what you entered in the dialog. A finished draft does not come back in the
inbox.

A draft keeps the [seller](../sellers/) you picked. If someone deletes that
seller before you finish, the **Seller** field says so, and the item is not
added until you pick another seller or clear the field.

The same goes for the [item type](../item-types/). If someone deletes the type
the draft names, **Save draft** and **Add item** say so on the **Type** field,
and neither goes through until you pick another type.

### Drafts of an existing item

When you edit an item, the **Save as draft** switch marks the item itself as
unfinished. Such an item shows a **Draft** badge in lists. It also skips the
check that a price in another currency has an amount in the group currency.
An unknown purchase date or price doesn't make an item a draft: you can leave
those fields blank on a finished item too.

If you left **Save as draft** on while adding your first item on the public
landing page, the item that opens after sign-in is already in your group.
Check the details and choose **Mark as reviewed** at the top of the item.
The item stays open, keeps its photos and loses the **Draft** badge.
You can undo the review from the confirmation message.

To find the item later, choose **Show hidden items** in **All Items** or
open **Items to review** in the [Inbox](../inbox/#review-an-item). An item
marked as draft is hidden from the default list. If it's the only hidden
match, the list names it. **Show hidden items** keeps your search and filters
and includes items no longer in use too. To resume an unfinished **Add item**
form instead, use **Drafts** in the Inbox.

### Saved on this device

While the **Add item** dialog is open, what you type and the files you add are
also kept in this browser, so a reload or a closed tab does not lose them. That
copy stays on this device only; to continue on another device, save a draft.
It is kept for you and for the group you opened the dialog in: someone else who
signs in on this browser starts with an empty form, and signing out removes it.

- If a draft cannot be saved, for example while you are offline, the dialog
  says so and keeps your input on this device. Click **Try again** when you
  are back online. A file that was already uploaded is not uploaded again.
- **Add item** uploads the files to a draft the same way before it creates
  the item, and keeps what you entered on this device until the item exists,
  so a failed upload loses nothing.
- When the dialog opens with input kept on this device that is not saved as a
  draft yet, a **Restored from this device** note says so.
- The dialog keeps its draft in the group you opened it in. The draft, its
  saved files and what the dialog is still sending when you leave it, for
  example with the browser's **Back** button, stay in that group, also when
  you switch to another group meanwhile.

:::tip[You won't lose work by accident]
If you try to close the dialog with unsaved changes, Inventario asks whether to
**Save as draft**, **Discard**, or **Keep editing**. **Save as draft** saves a
draft as described above. When you continue a draft, **Discard changes**
drops only what you changed since it was last saved; files that **Add item**
already uploaded to the draft stay with it. **Discard** also moves the files
the dialog uploaded for an item it did not create to the [Trash](../trash/).
:::

## The item detail page

In **Quick view**, the name and status stay at the top as you scroll. The
item's photos come first below them: the [cover photo](#the-cover-photo)
across the panel, uncropped, with small thumbnails of the other photos along
its bottom edge. **View full details** and **Edit** follow the photo, and stay
at the top under the name once the photo scrolls away. An item without a
photo shows its type icon beside the name instead, with **View full details**
and **Edit** under it. If the item has no area, choose **Place in location**
to assign one. The × inside the suggestion hides it for this visit. The × at
the top closes Quick view and returns to the list.

![Quick view with the cover photo, four more photos as thumbnails along its bottom edge, View full details and Edit under it, and the item properties](../../assets/screenshots/item-quick-view.png)

Choose **View full details** for the full page and all its tabs. Browser
**Back** then returns to the collection in one step. **Forward** opens the
full page again. A link opened in a new tab goes straight to the full page.

On a narrow screen the row of tabs scrolls sideways on its own while the rest
of the page stays in place. An arrow at either end of the row shows that more
tabs are there; swipe the row or tap the arrow to reach them. With a keyboard,
the left and right arrow keys, **Home**, and **End** move between the tabs.

When the item has a photo, its [cover photo](#the-cover-photo) sits beside the
name and key facts (above them on a phone). When the item has more than one
photo, a badge on the cover says how many. Click the cover, or press Enter on
it, to open it full screen; use the arrows or the left and right arrow keys to
go through the item's photos, and Esc to close. An item without a photo shows
its type icon instead.

![An item detail page showing the cover photo, key facts, the row of tabs, and the Reminders card below the details](../../assets/screenshots/item-detail.png)

- **Details** — name, status, type, location/area, prices, seller, serial
  numbers, part numbers, links, tags, notes, and dates, followed by the item's
  **Reminders** (see [Item reminders](../warranties-loans-maintenance/#item-reminders))
  and its history. An item made from a
  [document another system sent](../documents-from-other-systems/) also has a
  **Source** row that names the system and links to the document there. Click a tag, the seller, the area, or the type (under the
  name) to open **All Items** filtered by it alone, including hidden items.
- **Warranty** — expiry, notes, and a reminder of how long is left. See
  [Warranties, loans & maintenance](../warranties-loans-maintenance/).
- **Files** — every file attached to this item, filterable by **All**,
  **Images**, **Documents**, **Invoices**, or **Other**, with a grid/list
  toggle.
- **Lend** — lend the item out and track its return.
- **Service** — send the item for repair and track its return.
- **Supplies** — consumables associated with the item.
- **Maintenance** — maintenance schedule and history.

The **Warranty**, **Lend**, **Service** and **Maintenance** tabs are left out
when your group hides that section, unless the item has a warranty, a loan, a
service or a maintenance schedule.

![The Files tab of an item with a linked photo, upload and attach actions, and a grid or list toggle](../../assets/screenshots/item-files.png)

Use [Linked documents](../files-and-photos/#link-an-external-document) on the
**Files** tab to link to a document in Paperless-ngx or another system.

The header also has:

- **Edit** opens the full-page editor (see
  [Edit an item](#edit-an-item)).
- **Change status** lists the status changes the item allows (see
  [Status lifecycle](#status-lifecycle)). Quick view has it too.
- **Insurance Report** and **Print** — printable views (see [Reports](../reports/)
  and [Print an item](#print-an-item)).
- **Print label** (the QR code button) — a label for this item (see
  [Asset IDs and QR labels](#asset-ids-and-qr-labels)).
- **Move to another group** (the two-arrows button) — see
  [Move an item to another group](#move-an-item-to-another-group).
- **Delete** — moves the item, with the files attached only to it, to the
  [Trash](../trash/), where you can restore it for 30 days. A file that is also
  attached to another item, location, or area stays there.

A **History** section lists every change — who, when, and what — including
status changes, price changes, moves, cover-photo changes, and a change of
[seller](../sellers/). A save that changes several things shows one row for
each status, price, area, or cover change, and one more row for the other
fields it changed, such as the name or the type.

**Date Added** is the day the item was added and **Last Edited** the day it
last changed, both in UTC, the time zone of the History times. Every edit
counts as a change, and so do a
[bulk change](#select-and-change-items-in-bulk) and
[**Mark as reviewed**](../inbox/#review-an-item); renaming or deleting a tag
the item carries does not.
An item without a Date Added gets one from the **Added this item** row of its
History when the server starts. An item without that row keeps an empty Date
Added. An empty Last Edited stays empty until the item next changes.
A [restored](../backup-and-restore/) item keeps the dates its backup carries,
and a date the backup lacks becomes the day of the restore. The exception is a
restore that merges into an item you already have: when the backup has no Date
Added, the item keeps its own, or stays without one if it had none.

:::note
Lending, service, and supplies tracking are only available on single-unit
items, not bundles.
:::

### Print an item

**Print** opens the item on one printable page: its name with the brand and
model, the basics (area, quantity, status, serial number, and every custom field
the item has a value for), the purchase details with the seller, and its tags,
other serial and part numbers, and notes. A brand, model, seller or custom field
the item doesn't have is left out. Click **Print** at the top to print the page
or save it as a PDF; the buttons don't appear on paper.

![The print view of an item with its brand and model, basics with custom fields, purchase details with the seller, and extras](../../assets/screenshots/item-print.png)

## Edit an item

Choose **Edit** in Quick view or on the item page. Both open the same
full-page form. You can also bookmark the item address followed by `/edit`.

The form groups related fields together.

- **Identity** — name, brand, model, short name, quantity, type, and serial
  number. The brand suggests the brands already used in your group, as in the
  step-by-step form.
- **Location** — location and area. **Clear location** leaves the item
  unassigned. If the place is not there yet, owners and administrators choose
  **New location** or **New area** at the end of the list (see
  [Create a place from an item](../locations-and-areas/#create-a-place-from-an-item)).
- **Purchase** — purchase date, seller, original price and its currency, and
  current value. For a price in another currency, the converted price in the
  group currency is asked for too.
- **Warranty** — expiry date and notes. A bundle has no warranty, so these stay
  empty for it.
- **Notes & Tags** — notes, and every tag in your group as a row of buttons.
  Click a tag to add it, click it again to remove it. To add a tag the group
  doesn't have yet, type it in the box under the tags and press Enter or
  **Add**.
- **Custom fields** — when the group has [custom fields](../custom-fields/),
  the ones the item has a value for, and **Add field** for the others.

![Purchase fields in light and dark themes with an original USD price and the current value in Czech korunas](../../assets/screenshots/item-edit-fields.png)

**Save changes** and **Cancel** stay at the bottom as you scroll. From Quick
view they return to the collection. From the full item page they return to
the tab you were on. If you opened the editor directly, they show that
item's full page.

When you leave with unsaved edits, choose **Save**, **Discard**, or
**Keep editing**. This also applies when you switch groups, follow a search
result, or use the back arrow or your browser's **Back** button within
Inventario. Reloading or closing the tab asks your browser to confirm.

Links, extra serial numbers, part numbers, status, and the draft switch are not
on this form. **All fields** opens the step-by-step dialog with everything you
have typed so far. The dialog shows the status but does not change it.
If you close the dialog after making changes, **Discard** keeps the edits
you made on the main form before opening **All fields**. Saving in the
dialog saves both sets of edits and closes the editor.

If the item changes after you open the edit form, for example because a bulk
action added a tag to it or someone saved it on another device, **Save
changes** does not save. Saving would put back what the form shows and undo
that change. The form says that the item changed since you opened it and
offers **Reload**, which shows the item as it is now; make your changes again
and save. The **All fields** dialog does the same and asks you to close it and
reload the item. A quick edit or a status change on a page that shows an older
version of the item is not saved either: a message says so, the page shows
the item as it is now, and you can try again.

### Quick edits

To change only the location, the tags, or the notes, you don't need the edit
form. On the **Details** tab, click the pencil next to **Location** (**Area** on
the full page), **Tags**, or **Notes**. The field becomes editable right there;
click **Save** to keep the change or **Cancel** to drop it. The rest of the item
stays as it is.

**Place in location** on the placement banner opens the same location quick
edit.

### Return to your collection

**Back to items** takes you to the collection you opened the item from,
including its area or saved view, search, filters, sort order, layout and
page. If the item still matches, you can continue from its card or row.

To work through draft items without picking each one from the list, use
[Review one by one in the Inbox](../inbox/#review-the-items-one-by-one).

## Move an item to another group

You can move an item to another group you belong to, for example when it goes
from your home to your cottage. On the item's page, click the **Move to another
group** button (two arrows) next to **Delete**. Pick the **group**, then an
**area** in that group, or **No area** to place it later, and click **Move**.
The item opens in its new group.

Everything that belongs to the item goes with it: its photos and files, its
history, loans, services, maintenance, reminders and warranty reminders. In
the new group:

- **Tags, seller, type and custom fields** are matched by name. When the
  group has none of that name, it gets one, copied from the old group.
- **Asset ID** stays the same when that number is free in the new group.
  Otherwise the item gets the next free number, so print a new label.
- **A file the item shares** with other things in the old group, such as one
  invoice for several items, stays in the old group, and the item gets its own
  copy.
- **External document references** follow the item. When the destination
  already uses the same URL, the item shares its reference. Other items in
  the old group keep their links.
- **Some custom field values are dropped:**
  - a field that links to another item of the old group, and the links from
    other items of the old group to this one;
  - a field whose name the new group already uses for a field of another
    type, such as a date field where the new group has a text field;
  - a field the new group has no room for, when it already has the most
    custom fields a group can keep.

  The move says how many values it dropped, so check the item's fields after
  a move between groups that use custom fields differently.

The history shows the move as **Moved to another group**, with both group
names.

If the two groups use different currencies, the dialog asks for the item's
**purchase price** and **current value** in the new group's currency. Leave a
field empty if you don't know the value. The original purchase price stays in
the currency you paid in.

You need to be allowed to edit items in both groups: a viewer of the new group
can't move items into it. An item that is lent out, or in the Trash, can't be
moved. Mark it returned, or restore it, first.

To move several items at once, see
[Select and change items in bulk](#select-and-change-items-in-bulk).

## Asset IDs and QR labels

Every item gets an **asset ID**, a short number such as `A-0042`. Numbers are
counted per group, start at `A-0001`, and are handed out in the order items are
added. The asset ID is shown at the top of the item page, next to the status.

- The number stays with the item when you edit or move it.
- Numbers are not reused, with one exception: if the item with the highest
  number is deleted, the next item you add gets that number.
- Items that existed before asset IDs were introduced get their numbers
  automatically shortly after the server is upgraded, in the order they were
  added.
- To find an item by its number, type it in the search box on **All Items** or
  on the search page. `A-0042`, `a-42`, `#42`, and `42` all find the same item.

### Print labels

A label carries a QR code, the asset ID, and the item name. Scanning the QR code
with a phone camera opens the item's page. If you're not signed in on that
phone, Inventario asks you to sign in first and then opens the item.

You can print labels from three places:

- **One item** — open the item and click **Print label** (the QR code button) in
  the header.
- **Several items** — select them on **All Items** and choose **Print labels**
  in the bulk-action bar.
- **A box and what's in it** — open the area and use **Print labels** there (see
  [Print area labels](../locations-and-areas/#print-area-labels)).

The label page shows a preview at real size. Pick a **layout**:

- **Single label, 63.5 × 38.1 mm** — one label per page, for a label printer or
  for cutting out by hand.
- **A4 sheet, 3 × 7 (Avery L7160)** — 21 labels per A4 sheet.
- **Letter sheet, 3 × 10 (Avery 5160)** — 30 labels per US Letter sheet.

On a sheet, **Skip positions** leaves the first positions empty, so you can put
a partly used sheet through the printer again. Then click **Print**.

:::caution[Print at actual size]
In the print dialog, set the scale to 100% (actual size) and the margins to
none. With any other scale, the labels won't line up with the sheet.
:::

:::note
Scanning labels from inside Inventario, for example to move items into an area,
isn't available yet. Use your phone's camera app to open a label.
:::

## The cover photo

The cover photo is the image shown on the item's card on **All Items**, beside
the details on the item page, and across the top of Quick view. If you haven't
picked one, Inventario uses the first photo you attached. To set or change it,
open the **Files** tab, find the image you want, and choose to set it as the
cover. You can also clear the cover to fall back to the first photo.

In Quick view, thumbnails of the item's other photos run along the bottom edge
of the cover. Swipe the row or use the arrows over its ends when it holds more
than fit. Click the cover or a thumbnail, or focus it and press Enter, to open
the [photo gallery](../files-and-photos/#images) at that photo. The cover comes
first in the gallery and the other photos follow in the same order as the
thumbnails. With more than 25 photos, the row shows 24 of them and a **+N**
tile that opens the gallery at the next one. Press Esc to return to Quick view
at the same place.

Only an image attached to the item as one of its photos can be the cover. An
image the item holds as a document, for example one first attached to another
item and then attached here as a document, has no cover button.

Inventario keeps smaller copies of each photo for cards and the item page, and
loads the one that fits your screen. A photo that has no copy at the size a
card needs yet shows a "generating" placeholder while Inventario makes the
copy. The photo replaces it when you come back to the list.

## Status lifecycle

Every item has a status. New items start as **In Use**. From there you can mark
an item as:

| Status | What it means |
| --- | --- |
| **In Use** | The item is in active use (the default). |
| **Sold** | You sold it. You're prompted to record the **sale price** and a note. |
| **Lost** | You can't find it — you can revert later. |
| **Disposed** | Permanently removed from your inventory. |
| **Written Off** | Written off, usually for insurance or accounting. |
| **Donated** | You gave it away. |
| **Stolen** | Someone took it; the note can hold a police report number. Use **Lost** for an item you can't find. |

To change status, open the item (on its page or in Quick view), choose
**Change status**, and pick the new status from the menu. The menu names the
current status at the top, and each status has its own icon. You can also
change several items at once from the bulk-action bar (see [Select and change
items in bulk](#select-and-change-items-in-bulk)). Marking
an item as anything other than In Use opens a short dialog where you record the
**date**, an optional **note**, and — for **Sold** — the **sale price**. The
edit form and the **All fields** dialog don't change the status, and saving
them keeps its date, note, and sale price.

Once an item is in one of these end states, the item page and Quick view show
that status with the captured date, note, and sale price. To put the item back
into active use, choose **Change status** and then **Revert to In Use**, and
confirm.

An item in an end state gets no reminder emails and is left out of the
Upcoming page and of the weekly digest's coming-up list. Reverting it to In
Use brings back the reminders that are still due. See [Reminder
emails](../warranties-loans-maintenance/#reminder-emails).

## The All Items page: search, filter, sort

The **All Items** page lists every item in your group. Across the top you have:

- **Search** — type in the search box to find items by name, short name, brand,
  model, serial number (including extra serial numbers), part number, tag,
  notes, warranty notes, status note, custom field text or options, or asset ID
  (`A-0042`). The question mark in the box shows which fields you can search.
  See [Searching for items](#searching-for-items).
- **Type** — filter by one or more of your group's [item types](../item-types/).
- **Status** — filter by **In Use**, **Sold**, **Lost**, **Disposed**,
  **Written Off**, **Donated**, or **Stolen**.
- **Location** — narrow to the items in the areas of one
  [location](../locations-and-areas/), or **All locations**. The **Area** menu
  then lists only that location's areas. Choosing a location turns off **No
  location**, since an item without an area is in no location.
- **Area** — narrow to a single area, or **All areas**.
- **Seller** — show items bought from one or more [sellers](../sellers/). The
  menu appears once your group has a seller.
- **Tags** — filter by tag. See [Filtering by tag](#filtering-by-tag).
- **Fields** — filter by the values of your group's
  [custom fields](../custom-fields/#find-items-by-their-custom-fields). The
  menu appears once your group has a custom field.
- **Warranty** — filter by the warranty end date: **More than 60 days left**,
  **Expiring soon** (within 60 days), **Expired**, or **No end date**. The ranges
  do not overlap. With inactive items hidden, the default, the first two list the
  same items as **Covered today**.
- **Lent out** — show only items currently lent out.
- **No location** — show only items not placed in any area. Turning it on
  clears the **Location** filter.
- **Missing** — show items without a photo, without a purchase price, or
  without a purchase date. Pick more than one to find items that lack all of
  them. An unknown price or date counts as missing even after the item was
  reviewed; a price of 0 is a price. The [inbox](../inbox/#missing-details)
  links these lists with their counts.
- **Sort by** — **Name**, **Date added**, **Purchase date**, **Current value**,
  **Original price**, **Quantity**, or one of your group's custom fields.
  Items with an unknown date, price or custom field value come last in either
  direction.
- **Clear filters** — remove every filter and the search, and hide inactive
  items again. The sort and the layout stay.
- **Hide inactive / Showing inactive** — switch between the default list
  and a list that also includes items marked as drafts and items in an end status.

Three buttons at the right of the toolbar switch the layout (on a phone,
the sort and layout menu does):

- **Photo cards** (the default) — a card per item with its cover photo on top,
  then the name, area, status, tags, purchase date, and value. The grid fits
  up to six cards per row on a wide screen.
- **Compact cards** — a thumbnail beside the name, area, and value. A search
  match can take the place of the area line. Use the down arrow below
  **Details** to read the full text, check status labels, or see tags and
  the purchase date.
- **List** — one row per item. **Columns** adds up to four of your group's
  custom fields. On narrow screens the area, value, and status move under
  the item name. Custom fields that need more room appear with their labels
  below the row.

In any layout, select a card or row for **Quick view**, or choose **Details**
to go straight to the item page. Both links can also open in a new tab.
Use the checkbox to select items for bulk actions. Browser Back returns
you to the same search and page. These controls also work inside an
[area](../locations-and-areas/), without **Location**, **Area**, **No location**
and **Views**.

When there are more than 24 items, **Items per page** under the list shows
**24**, **48**, or **96** items per page. Inventario remembers the layout and
the page size on this device. The Default view in [Preferences](../settings-and-account/)
picks the layout until you choose one here, and changing it in Preferences drops
that choice on the device you change it on. A page size other than 24 is part of
the page URL, so a bookmarked or shared page shows the same items on any device.

**Views**, next to the layout buttons, keeps the current filters under a name;
see [Saved views](#saved-views).

### On a phone

On a narrow screen the toolbar keeps the search box and one row of buttons:

- **Filters** opens a panel from the bottom of the screen with the filters
  listed above and **Hide inactive**. Each filter applies as soon as you pick
  it, and the panel's bottom button shows how many items match. Close the panel with that button,
  the close button, or Escape. The back gesture and the browser's **Back**
  button close it too and keep you on the list with the filters you picked.
  While filters apply, the **Filters** button shows how many.
- The applied filters appear as chips under that row, for example
  **In Use** or **Lent out**. Tap a chip to remove that filter, or **Clear
  filters** to remove them all, together with the search.
- **Views**, on All Items, shows its bookmark icon until a saved view is
  open, then the view's name.
- The arrows button opens the sort and layout menu: **Sort by**, **Order**
  (**Ascending** or **Descending**), the three layouts, and in the List layout
  the **Custom field columns** to show when your group has custom fields.

:::tip[Bookmark a filtered view]
Your filters and sort are kept in the page URL, so you can bookmark or share a
filtered view. If a link asks for a filter the list can't apply (for example a
status that doesn't exist), the page says which part of the link it can't use
and offers **Clear filters** instead of showing a list that ignores it.
:::

### Searching for items

The search box on **All Items**, the one on an area's page, the search page, and
the search window at the top of every page (see
[Find anything](../getting-started/#find-anything)) all search items the same
way:

- **Every word must match**, each in the name, short name, brand, model,
  serial numbers, part numbers, tags, notes, warranty notes, status note or a
  custom field. `drill garage` finds an item
  named "Drill" that has the tag "Garage", but not an item that only has one of
  the two words.
- Put a phrase in **double quotes** to match it as a whole: `"power drill"`.
- Upper and lower case don't matter, and a word matches anywhere inside a field:
  `1234` finds the serial number `SN-1234`.
- A word matches a **tag** by its name, so a search for `fragile` finds items
  tagged "Fragile". Only item tags count; file tags don't.
- A word that is an asset ID (`A-0042`, `#42`, `42`) also finds that item.
- A word matches the text of a [custom field](../custom-fields/) and the option
  of a select field.

When an item matched on something other than its name, a line under the name
says where, for example **Serial number: SN-1234**, **Model: SMV6ZCX42E**,
**Tag: Garage**, or a short piece of the notes.

**All Items** hides items marked as drafts and items no longer in use by
default. If all matches are hidden, **Show hidden items** reveals them
without clearing your search. The [search page](../getting-started/#find-anything)
includes them from the start, and its link to all matching items does too.

You cannot search a specific field, such as `serial:ABC123`, or the text
inside attached PDFs.

### Filtering by tag

Click **Tags** in the toolbar to open the tag list. Each tag shows its color
and how many items it would list together with your other filters and search.
Type in the box at the top to find a tag by name.

- Click a tag once to show only items that **have** it, and a second time to
  show only items that **don't have** it (the tag is crossed out). A third
  click removes it from the filter.
- Choose **All tags** to show items that have every selected tag, or **Any
  tag** to show items that have at least one of them. You can choose before
  selecting any tag; the choice is kept.
- **No tags** shows the items that have no tags at all.

The **Tags** button shows how many tag conditions are set, and **Clear** at the
bottom of the list removes them. The tag filter is part of the page URL, like
the other filters.

Tags are links. A tag on an item card adds that tag to the filters the list
already has: the search and the other filters stay, and the list goes back to
the first page. A tag on the item page, or a tag's name on the [Tags](../tags/)
page, opens **All Items** filtered by that tag alone, including hidden items.

### Saved views

A saved view keeps a set of filters, the search, the sort and the layout under
a name, so a list you open often is one click away.

1. Set up the list the way you want it.
2. Click **Views** in the toolbar and choose **Save view…**.
3. Give the view a name (up to 60 characters) and pick an icon.
4. Choose where it shows: **Sidebar**, **Reports & Analytics**, or both.
5. Click **Save view**.

A view in the sidebar appears under **Saved views** with the number of items it
lists. A view in **Reports & Analytics** gets a card with that number and its first five
items. The number is counted the same way as the list, so the sidebar, the
overview and the opened view agree.

Where a view shows is your own choice. Putting a view in your sidebar or in
**Reports & Analytics**, or taking it off, changes only what you see: every member
places the views they can see for themselves.

Dates in a view stay relative: a view with the warranty filter **Expiring
soon** shows the warranties that end within 60 days of the day you open it,
not of the day you saved it.

While a view is open, the **Views** button shows its name. If you change a
filter, the sort or the layout, a dot on the button says the list no longer
matches the view, and the **Views** menu offers **Save changes** (to update the
view) and **Revert to saved** (to go back to it). **Close view** keeps the
current filters and leaves the view.

If a view refers to a location, an area, a tag, a seller, an
[item type](../item-types/) or a [custom field](../custom-fields/) that was
deleted, it still opens and still applies that condition, so it shows what
still matches (often nothing, for a deleted location, area, seller, type or
field). The **Views** button shows a warning, and the menu says what no longer
exists; on the **Saved views** page the condition reads **Deleted location**,
**Deleted area**, **Deleted seller** or **Deleted field**, or a tag or an item
type is marked **(deleted)**. Renaming a tag's slug on the [Tags](../tags/) page updates the
views that use it.

**Manage views** in the **Views** menu, or the gear next to **Saved views** in
the sidebar, opens the **Saved views** page with every view you can see: your
own and the shared ones. Each row shows the view's filters, and the item count
of a view in your sidebar or in **Reports & Analytics**. You can put any of them in
your sidebar or in **Reports & Analytics**. A view you can change also lets you rename
it or change its icon (**Edit**), move it up or down, and delete it. To change
a view's filters, open it, adjust the list, and choose **Save changes**.

Until you keep views of your own, **Reports & Analytics** offers a few to start with:
**Expiring warranties**, **Lent out**, **Without a location** and
**Untagged**. **Add** saves one to the sidebar and **Reports & Analytics**. The **×**
hides the suggestions.

#### Personal and shared views

A view is **personal**: only you see it. Tick **Share with the group** when you
save or edit it to show it to everyone in the group. Other members find a
shared view in the **Views** menu and on the **Saved views** page; it shows in
their sidebar or in **Reports & Analytics** only after they put it there. Sharing a
view shares the filter, not access: each member sees the items they can see.
Viewers can keep personal views; sharing needs the **User** role or higher.

You can change and delete your personal views. You can change a shared view
you created while you have the **User** role or higher; with the **Viewer**
role you can still delete it. Administrators and owners can change or delete
any shared view. When a view stops being shared, it leaves other members’ sidebars and
overviews.

You can keep up to 50 views of your own in a group, and a group can have up to
50 shared views.

A view uses the filters of the All Items page. A link that filters by a
warranty end date can't be saved as a view, because that date would never
change. If a future update stops supporting a filter a view uses, the view shows a
warning (**Needs an update**) in the **Views** menu and the sidebar, the
**Saved views** page names the filter, and the view no longer opens: the list
would leave that filter out and show more than the view. A link or bookmark to such a view shows **This view
cannot be opened** instead of the list; **Close view** shows the list with the
filters the link still has. Delete the view and save the filter again. The same
happens to a view with a filter the page you have open does not know yet
(reload the page to get the current version), and to a view that required a
deleted tag when the tag it excludes is renamed to the deleted tag's slug.

If the saved views cannot be loaded, a link or bookmark to a view shows **This
view could not be loaded** instead of the list, so the list never shows items
the view leaves out. **Try again** loads the views again; **Close view** shows
the list with the filters the link has.

## Select and change items in bulk

On the **All Items** page you can act on several items at once:

1. Tick the checkbox on each item you want. To select everything on the page,
   use **Select all visible**: the checkbox in the bar once an item is
   selected, or in the header of the **List** layout.
2. A bulk-action bar appears showing how many items are selected.
3. Choose an action:
   - **Move…** — pick a **destination area** and confirm with **Move items**.
   - **Edit** — opens a menu:
     - **Tags…** — pick tags under **Add tags** and under **Remove tags**,
       then click **Apply**. You can also type a new tag to add. Tags you do
       not pick stay on each item as they are, so this never replaces an
       item's tags.
     - **Move to another group…** — pick a group and an area there, as for
       [one item](#move-an-item-to-another-group). When the groups use
       different currencies, each item's values in the old currency are
       cleared, and an item whose only price is in the old currency fails:
       move it on its own to enter its values.
     - **Type…** — pick one of your group's [item types](../item-types/), or add
       one with **New type**, and click **Set type**.
     - Under **Set status**, a status. **Lost**, **Disposed**,
       **Written Off**, **Donated**, and **Stolen** open the same dialog as a
       single change, for the **date** and an optional **note**. An item that
       already has that status keeps its own date and note. **In Use** asks
       for confirmation and clears the status date, note, and sale price.
       **Sold** is not offered, because each item needs its own sale price:
       mark items sold one at a time.
   - **Print labels** — opens the label page with a label for each selected
     item (see [Print labels](#print-labels)).
   - **Delete** — moves the selected items to the [Trash](../trash/) after a
     confirmation. The message that follows has an **Undo** button. If an
     item went to the Trash but some of its files could not follow it, a
     second message says so; those files stay on the Files page.

The selection stays while you look at an item: open its full page, come back
with **Back** or **Back to items**, and the same items are still selected,
except one that was deleted or no longer matches the filters. A selection of
[every matching item](#select-every-item-that-matches) comes back only while
the same items match. A new search, filter or sort starts a new selection, and
so does opening **All Items** again from the sidebar.

Each item is changed the way a single change would change it: the same checks
apply, and the change shows in the item's history. The action writes only
what it sets, so a change someone saves to one of the items while it runs,
such as a new name or another tag, is kept. The other way round, an edit form
opened on one of the items before the action does not undo it: its save is
refused and the form offers to reload the item (see
[Edit an item](#edit-an-item)). An item that already has
what you set, such as a tag it already carries, is left as it is, and so is
an item that does not have a tag you remove. When no item changed, a message
says which of the two it was.

### Select every item that matches

When the list has more than one page, select the whole page with **Select all
visible**. The bar then offers **Select all N matching items**, which selects
every item the current search and filters match, on every page. **Clear
selection** goes back to no selection. **Print labels** is not offered for
this selection.

The link is offered when up to 500 items match. One action takes up to 500
items, so when more match, the bar says so instead: narrow the filters first.
The link is also missing when Inventario could not tell which items match
right then. In both cases you can still select items one by one or a page at
a time, on each page, and act on those.

Inventario checks the selection again when you confirm an action. If the
matching items changed in the meantime, for example because someone added an
item or edited one so that it no longer matches, nothing is changed: the
selection is cleared and a message asks you to check the list and select the
items again. This holds even when as many items match as before, if they are
not the same ones.

### When some items fail

If some items could not be changed, a dialog lists each of them with the
reason. The items that failed stay selected. A move to an area someone
deleted in the meantime changes no item and shows an error instead. Click an item's name to open it
and fix it, or click **Retry failed items** to run the same action on those
items again.

Picked items are sent in batches of 100. If a batch gets no answer, or fails
on the server, its items are listed as **May have changed**: Inventario cannot
tell whether the action reached them, so check them in the list before you
retry. This holds for the first batch too, and for a selection of 100 items
or fewer, which goes in one batch. After a delete, **Undo** tries to restore
those items too. The items of later batches are listed as not changed, since
the action stopped before it reached them.

An action on all matching items goes in one request. If that request gets no
answer, an error is shown and Inventario cannot list what changed: check the
list, and the trash after a delete, before you try again.

To clear your selection, untick the items or reload the page. Changing the
search or a filter also clears it.
