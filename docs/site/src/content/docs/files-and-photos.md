---
title: Files and photos
description: Attach receipts, manuals, and photos to your items, browse them in one place, set a cover photo, read PDFs, and scan items with AI.
---

Almost everything you own comes with paperwork: a receipt, a manual, a warranty
certificate — plus the photos you take of the thing itself. Inventario lets you
attach all of it to your [items](../items/), browse it in one place, set a cover
photo, read PDFs and zoom into images right in the app, and even let AI read a
photo or receipt to fill in a new item for you. This page walks through each of
those.

![The Files page showing attached files in a grid of thumbnails](../../assets/screenshots/files-list.png)

In **Files**, use **Upload your first file** to start a new library.
If a search or category returns no results, choose **Clear filters** to
see all your files. Viewers can browse, preview, and download files in their
group. A group member with permission to add files can upload or attach them.

## Attach files to an item

You can attach files — photos, receipts, manuals, warranty certificates,
anything — and there are a few places to do it.

**While adding an item**, use the **Files** step in the Add item dialog. Drop
files onto the dropzone or click it to browse. Each file gets a title, which
starts as the file name without its extension, and optional tags. **Add item**
uploads the files before it creates the item and shows how each upload goes;
if one fails, the item is not created until **Try again** uploads it. See
[Files](../items/#files) on the Items page.

![The Add item dialog with a Files step for attaching photos and documents](../../assets/screenshots/add-item-files-step.png)

**From an existing item**, open it and go to its **Files** tab. The tab has a
dashed upload zone — click it (or the **Browse** link inside it) to open the
upload dialog, or just drag files anywhere onto the item page to drop them in.

![An item's Files tab showing its attached files](../../assets/screenshots/item-files.png)

Before the first attachment, the tab gives examples of useful files. Category
filters appear once the item has files. If a category is empty, choose
**Show all files** to see the other attachments. **Invoices** shows files
with the invoice tag.

**From a location or area**, open its **Files** panel. Choose **Add files**
for the first attachment. Then choose **Upload from device** to upload a
new file or **Choose from Files** to link a file your group already has.
Once the panel has files, both choices appear directly in its header.

![The attach files panel for adding files to an item, location, or area](../../assets/screenshots/attach-files.png)

### Attach a file you already have

One file can be attached to several items, locations, and areas: a receipt for
three things bought together, a manual shared by every unit of the same model.
Upload it once, then attach it wherever it belongs:

- On an item's **Files** tab, click **Attach an existing file** next to the
  upload zone.
- On a location's or area's **Files** panel, click **Choose from Files**.
  Open **Add files** first if the panel is empty.

Check the destination at the top of the dialog. If your group has no files
yet, choose **Upload from device** here to upload directly to that destination.

Switch between **Grid view** for thumbnails and **List view** to compare
filenames, sizes and links. Click **Preview** on an image or PDF to inspect
it before you attach it. **Fullscreen** enlarges the preview. **Attach** at
the bottom of the preview, also in fullscreen, attaches the file and keeps
the preview open. It then shows **Attached**, as it does for a file that is
already attached there. Escape leaves fullscreen, then closes the preview and
returns focus to the same file. Other file types show their details without a
preview.

![Choosing a photo for the Living Room with separate Preview and Attach controls](../../assets/screenshots/area-picker.png)

The dialog lists your group's files in pages of 20. Files without links to
items, locations, or areas come first, newest first within each group. Use the
page numbers or the arrows to browse. The range above the list tells you how
far you've come and when you've reached the end. If a page fails to load,
click **Try again**.

Search by filename with or without the extension, even after changing the
title. For example, “Kitchen receipt 2026.pdf” still finds the file you titled
“Dishwasher”. The filename appears beneath the title. Search ignores case and
accents and recognizes equivalent extensions such as `.jpg` and `.jpeg`.
It uses the filename on record. If you also changed that name, or an older
upload lost its original name, Inventario can't recover it from storage.

Each search starts on the first page. Exact filename or title matches come
first, followed by names that start with your text, then names containing it.
Next come descriptions, tags, categories, file types, and the names of linked
items, locations, and areas. When you type at least five characters, a name
that differs from your text by one letter can still come up at the end. Among equally strong matches,
files without inventory links come first. If nothing matches, click **Clear
search** to see the full library again.

Click **Attach** next to the file you want. Files already attached here show
**Attached** instead. The dialog stays open so you can attach several files
in a row. Click **Done** when you are finished.

Attaching does not copy anything. It stays one file wherever it is attached:
edit its title or tags once and every place shows the change, and it counts
toward your group's storage once, at the size it was uploaded. The thumbnails
Inventario makes of a photo are not counted; the storage card in
**Group settings → Data & storage** says so under the usage.

The upload dialog itself runs in three quick steps:

1. **Select** — drop files on the dropzone or click **Choose files**. Add as
   many as you like; remove any you didn't mean to with the **×** next to it.
   Click **Next**.
2. **Adjust** — for each file you can edit the **Title**, pick a **Category**
   (**Images**, **Documents**, or **Other**), and add **Tags**. Inventario
   pre-fills the title from the filename and guesses the category from the file
   type, so you can usually skip straight ahead. Then click the upload button,
   which names the number of files, for example **Upload 3 files**.
3. **Progress** — a progress bar tracks each file. When everything finishes,
   click **Close**.

If your group already holds a file with exactly the same content, the progress
row says so and names it. Click **Attach the existing file instead** to attach
that file and drop the copy you just uploaded, or **Keep both** to keep the new
copy. When you upload from the Files page, where there is nothing to attach to,
the first button reads **Remove this copy**.

![The upload dialog with files queued and ready to upload](../../assets/screenshots/file-upload.png)

Files are always optional. If you skip them while creating an item, you can add
them at any time from the item's **Files** tab.

:::tip
Attach files from *inside* the item, location, or area so they're linked to it.
Files uploaded from the global Files page (below) aren't attached to anything in
particular until you attach them with **Attach an existing file**.
:::

### File types you can upload

- Photos and pictures: JPEG, PNG, GIF, and WebP
- Documents: PDF, Word, Excel, PowerPoint, plain text, CSV, and JSON
- Videos: MP4, AVI, and QuickTime
- Sound: MP3 and WAV
- ZIP archives

The server looks at the content of a file, not at its name, and refuses every other
type. That includes HEIC, the format in which many phones store photos. The
[Android app](../android/#view-photos-and-documents) turns such a photo into a JPEG
by itself if the device can open it. In all other cases, such as in the browser, save
the photo as JPEG first and upload that.

## Link an external document

1. Open an item's **Files** tab. Under **Linked documents**, click **Link a document**.
2. Paste the document's HTTP or HTTPS address. Enter a title if you want to name
   a new reference. If the group already uses that address, Inventario shows
   the existing title and the number of linked items.
3. Click **Link a document**. Click its title to open it in a new tab.
   **Also on** links to the other items that share it.

A [delivered document](../documents-from-other-systems/) with a source address
appears here automatically when its draft becomes an item. Use **Also on**
to find the other items linked to the same address.

![An item with a Paperless-ngx link shared by another item](../../assets/screenshots/item-linked-documents.png)

The original file stays in the other system. Anyone with a Paperless share
address can open the document. An ordinary Paperless address still requires
access to the document there.

**Rename** updates the title on all linked items in the group. **Remove link**
removes it from the current item. Removing the last link also removes the
group's reference and leaves the original document in the other system.
In Trash, open **Linked documents** on an item to view its links. Restore
the item before editing them.

## The Files page

**Files**, in the **Inventory** section of the sidebar, shows every file in
your group in one place. From here you can:

- **Switch between grid and list** with the view toggle. The grid shows
  thumbnails; the list shows a compact table with name, category, size, and
  upload date. Your choice is remembered.
- **Search** by title, description, or filename, or by the name of the item,
  area, or location a file is attached to.
- **Filter** by category and by tag (see the next section).
- **Upload** with the **Upload files** button — this opens the same upload
  dialog described above.

Selecting a file opens its **details** panel on the right. The list keeps its
search, filters, and page behind the panel, so closing the panel puts you back
where you were. Tick the checkboxes on the cards (or the list rows) to select
several at once — a bar appears letting you **Move to…** a different category,
change their **Tags…**, or **Delete selected**.

**Tags…** opens two tag lists: under **Add tags**, pick tags or type a new one
to put on every selected file; under **Remove tags**, pick tags to take off.
Tags you pick in neither list stay on each file as they are, and so does a
tag or title someone saves to one of the files while the change runs. The
other way round is not covered: a file's edit page opened before the change
saves the tags it shows (see [Edit a file's details](#edit-a-files-details)).
Files
whose tags could not be changed stay selected, so you can open **Tags…** again
to retry just those. When no file changed, a message says why: the files already had the
tags you added, or none of them had the tags you removed.

Files are sent in batches of 100. If a batch gets no answer, or fails on the
server, the message says how many files may have changed; they stay selected,
so check them before you send the change again. This holds for the first
batch too, and for 100 files or fewer, which go in one batch.

## Categories and filters

Every file lives in one of three categories, and Inventario sorts each file
into one automatically based on its type:

| Category | What goes here |
| --- | --- |
| **Images** | Item photos — shown on cards and in galleries. |
| **Documents** | Receipts, manuals, warranties, certificates. |
| **Other** | Backups and miscellaneous files. |

At the top of the Files page, category tiles (with **All** for everything) show
a live count for each category — click one to filter to it. Below the search box
is a row of tag pills (**Invoice**, **Warranty**, **Manual**, **Certificate**,
and so on); click any of them to narrow the list to files carrying that tag, and
**Clear all** to reset. **More tags** opens a searchable list of every file tag
in the group, for tags that have no pill of their own. You can change a file's category later — either from its
detail panel (via **Edit metadata**) or by selecting files and using
**Move to…**.

On an item's **Files** tab the filters look a little different: a row of chips
(**All**, **Images**, **Invoices**, **Documents**, **Other**) lets you jump
between just that item's attachments, with a count on each.

:::note
For more on labeling files so the tag pills above can find them, see
[Tags](../tags/).
:::

## Set a cover photo

The cover photo is the image that represents an item on cards and in lists. It
only applies to items, and only to image files.

- By default, the **first photo** you attach to an item becomes its cover
  automatically.
- To choose a different one, open the item's **Files** tab in **grid** view and
  hover a photo. A star button appears in the corner:
  - Click the outline star to **Set as cover** (or **Pin as cover** to lock in
    the current auto-pick).
  - The current cover shows a filled star — click it again to **Clear cover**
    and fall back to the automatic pick.
- You can also tick **Use as cover photo** on a photo in the upload dialog's
  **Adjust** step while attaching it to an item.
- A photo attached to several items can be the cover of each of them. Removing
  the photo's attachment to one item clears that item's cover choice only.

:::note
The star only shows in grid view, and only on photos.
:::

## View images and PDFs

Open a file from **Files** or an item's **Files** tab. The panel fits the
whole image or PDF page between the title and the actions. Scroll the details
below it to check a long filename, description or list of attachments.

### Images

Select the image to expand it. You can also open an item's gallery from its
cover on the item page, or in Quick view from the cover or any of the
thumbnails along its bottom edge. The gallery opens on the photo you selected,
including a cover you picked yourself. In a gallery opened from Quick view,
the cover comes first.

![An item gallery with the cover selected and three thumbnails along the bottom](../../assets/screenshots/item-gallery.png)

- Select a thumbnail or use the left and right arrow keys to change photos.
  Swipe the strip or use the arrows beside it to see more thumbnails. A
  single photo has no strip.
- **Fit** (`F`) shows the whole photo, even a very tall scan. Each new photo
  starts in Fit. **100%** (`0`) shows it at its original size.
- Zoom from 10% to 300% with **+** and **−**, the keyboard or the mouse
  wheel. Drag an enlarged photo to inspect the edges.
- **Open in new tab** shows the original in another tab. **Download** saves
  a copy. You can also use your browser's image menu on the preview.
- Close with **×** or `Esc`. If you opened the gallery from Quick view,
  you're back in the same panel, on the photo you opened it from. Press `Esc`
  again to return to the list.

### PDFs

Use the arrows above the page to turn pages. The preview adjusts to portrait
and landscape pages. Choose **Fullscreen** to read more closely. The reader
opens on your current page and the panel keeps your place when you return.

The full reader includes

- A **page thumbnail** rail you can toggle, plus previous/next page buttons and
  a page-number box to jump straight to a page.
- **Zoom** in and out, plus **Fit to width** / **Fit to page**.
- A switch between **continuous scroll** and **single page** views.
- **Click-and-drag panning** when the page is bigger than the window.
- **Download** and **Close** buttons in the toolbar.

If a file has no preview, choose **Download** to view it with an app on your
device. **Open in new tab** appears only when a browser view is available.

## File details: edit, download, delete

The file details panel shows the filename, category, type, when it was uploaded,
any tags, and what the file is linked to. Tag chips are clickable — they take you
to the Files page filtered to that tag.

**Linked to** lists every item, location, and area the file is attached to. Each
name opens that page. A file saved with a
[draft of a new item](../items/#drafts-of-a-new-item) lists the draft as
**Draft:** and its name (just **Draft** when it has none); that link opens the
draft in the **Add item** dialog. A file you dropped for
[Add items from files](../items/#add-items-from-files) shows **Added from
files** while its batch holds it. That entry has no **×**: the file is released
when the batch is removed.

To remove one attachment, click the **×** beside the name. Check the file and
the object in the confirmation, then click **Detach**. **Cancel** or Escape
leaves the attachment in place. The file stays in **Files** and on every other
object. When you remove the last link, the panel says **Not attached to anything**.

Click **Reattach** in the open panel to restore the link. After you close the
panel, use **Attach an existing file** on the original item or
**Choose from Files** on the original location or area. Detaching a cover photo clears that
choice. Reattaching leaves any newer choice in place. To use the photo again,
[select its star in grid view](#set-a-cover-photo).

The action row gives you:

- **Open in new tab** — available for JPEG, PNG, GIF, WebP, PDF and plain text
  when Inventario can provide a preview link.
- **Download** — saves a copy.
- **Edit metadata** — opens the file's edit page, described below.
- **Delete file** — moves the file to the [Trash](../trash/) after a
  confirmation. The confirmation names every place the file is attached to,
  because it disappears from all of them.

:::note
A deleted file waits in the [Trash](../trash/) for 30 days, and restoring it
brings back its attachments. To take a file off one item only, remove that
attachment instead of deleting the file.
:::

Deleting an item moves the files attached only to it to the trash with it, and
restoring the item brings them back. A file that is also attached somewhere else
stays there. Deleting a location or an area removes its attachments: a file
attached only there is deleted with it.

### Read the original file's metadata

Open a file in **Files**, or preview it from an item, location or area.
Choose **Original file metadata**. The browser reads the original on demand.
These properties are read-only and can differ from the title and upload date
in Inventario. Editing the file's details leaves the original unchanged.

- **JPEG and PNG** show the stored width and height in pixels. When available,
  you also see the EXIF orientation, capture time, camera make and model.
  The preview can appear rotated relative to the stored dimensions. Choose
  **Show coordinates** to reveal a recorded GPS position. Closing the dialog
  hides it again. Anyone who can download the original can read its metadata.
- **PDF** shows the page count, embedded title, author, creation date and
  modification date. A date like `D:20200203040506` means February 3, 2020
  at 04:05:06. Dates retain their recorded offset. **(time zone unknown)**
  after a date means the timestamp has no recorded offset.

**Not recorded** marks a missing field. Other formats, including GIF, WebP,
text files, spreadsheets and Office documents, have no metadata viewer.
You can inspect files up to 16 MiB. The browser stops waiting for metadata
after 15 seconds. If the file is damaged, locked or unavailable, try reopening
it or download the original to inspect it on your device. Inventario sends
no files to a third-party metadata service.

### Edit a file's details

**Edit metadata** opens an edit page with the file's preview on the left and
its details on the right: **Title**, **Filename**, **Category**, **Description**,
and **Tags**. Only the details change; the file itself stays as it is. On a
narrow screen the preview and the details are two tabs, **Preview** and
**Details**, and switching between them keeps what you have typed.

**Save changes** saves and takes you back to where you opened the file from.
**Cancel** goes back without saving.

**Save changes** writes every detail the page shows, as you left it. If the
file's tags or title changed after you opened the page, for example through
a bulk **Tags…** change on the Files page, saving puts back what the page
showed. Open the edit page again after such a change, so that it shows the
file as it is now.

When you open the edit page from the Files page, it keeps the list you came
from, with its search, category, tag filter, and page. This makes it quick to
go through a batch of uploads one after another:

- The header shows the file's place in that list (for example, "3 of 12") and
  arrows to the previous and next file.
- **Save and next** saves the file and opens the next one in the list. It moves
  on to the list's next page when needed.
- **Back to files**, **Save changes**, and **Cancel** take you back to that list,
  on the page you reached, with the file's details panel open.

**Save and next** opens the file that came after this one when you saved, even
if your edit takes this file out of the list, for example because you removed
the tag the list is filtered by. When the file on screen is not in the list's
current results, such as a file you go back to after removing that tag, the
page says "This file is not in the list's current results." under the header.

If you try to leave the page with unsaved changes, Inventario asks whether to
**Save** them, **Discard** them, or **Keep editing**. Reloading or closing the
tab asks your browser to confirm.

:::caution
The browser's own **Back** button does not ask first. Unsaved changes are lost
if you use it.
:::

## Scan an item from a photo or PDF with AI

If AI vision is enabled on your server, Inventario can read a photo or document
and pre-fill a new item for you. This is the **Fill with AI** option in the Add
item dialog.

1. Click **Add item**. The dialog opens on **Fill with AI**.
2. Drop in your files, or browse to pick them. Supported formats are **JPG,
   PNG, WEBP, HEIC/HEIF, or PDF** — up to **5 files** at a time. A clear photo
   of the item plus its label (the plate with model and serial numbers) works
   well, and so does a receipt or invoice PDF.
3. Click **Scan files**. AI reads them — you can **Cancel** while it works.
4. On **Review extracted details**, each field (name, brand, model, type,
   price, serial number, purchase date, seller, warranty expiry, tags, and more) shows
   what AI found, with a confidence label. Untick anything that looks wrong.
   A field you already filled in shows your value next to the scan's and
   starts unticked, so the scan replaces it only if you tick it.
5. Click **Use these values** to pre-fill the form, then finish and save the
   item as usual.

A few things to know:

- The files you scanned are **attached to the item automatically** — photos go
  to **Images**, PDFs to **Documents** — so you don't have to upload them again.
- If AI finds **more than one product** (for example, on a multi-item receipt),
  it asks you to **Choose which item to add** and pre-fills that one — you can
  add the others separately afterwards. To get a draft for every product on a
  receipt at once, use [Add items from files](../items/#add-items-from-files).
- Each scanned file also gets the tag of its kind (**Invoice**, **Manual**,
  **Warranty** or **Photo**) and a readable title from the scan, each when
  the scan is sure enough of it. A file you
  renamed keeps its title, and a file you gave one of those four tags gets no
  other; any other tag you set does not stop the suggestion. In the Add item
  dialog they show on the
  **Files** step with a sparkle, and you can remove or change them there (see
  [Fill with AI](../items/#fill-with-ai)). A file you add with
  **Add items from files** gets them once it is scanned, unless you renamed
  it or gave it one of those four tags before then: it then gets neither (see
  [Review a batch](../items/#review-a-batch)).
- When a receipt or invoice names the seller, the item names your group's
  seller with that name. If your group has no such seller, the **Purchase**
  step offers to create it; nothing is created until you agree (see
  [Sellers read by AI](../sellers/#sellers-read-by-ai)).
- If a price's currency isn't on the server's supported list, it won't be
  pre-filled, and the review step tells you so.
- Scanning is **rate-limited** to keep usage fair, so you may occasionally be
  asked to wait a moment before trying again.

:::note
If AI scanning isn't available, the **Add item** dialog opens on **Basics**
instead, with a note saying so. Whether it is available depends on your group,
your organization and the server; see
["Fill with AI" is not offered](../troubleshooting/#fill-with-ai-is-not-offered-or-says-ai-scanning-is-not-available).
:::

For more on creating items, see [Items](../items/); for organizing your files
with labels, see [Tags](../tags/). To keep your files safe, see
[Backup and restore](../backup-and-restore/).
