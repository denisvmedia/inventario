---
title: Inbox
description: Find the drafts, items and batches of files you left unfinished, and finish or clear each one.
---

Items often get added in a hurry: a draft saved on the phone, an item marked
as a draft to check later, a pile of receipts added from files. The **Inbox**
collects this unfinished work in one list. Each row says why it is there and
offers the step that clears it.

Open **Inbox** from the first row of the **Follow-up** section in the
sidebar. The number next to it is how many records in the group need
attention. A bold **Inbox** and its count appear when there is work to review.
You can also reach the inbox from two other pages.

- The **Analytics** page of Reports & Analytics shows a **Needs attention**
  card with the same number and what it is made of, for example "2 drafts to
  finish · 1 item to review · 1 batch of files to finish". Click it to open
  the inbox.
- The **All Items** page shows a line with the drafts and the items to review
  and an **Open inbox** button. It leaves out the batches of files, which the
  page lists in its own **Added from files** card.

The card, the line and the number are hidden while there is nothing for them
to show. If the number cannot be loaded, the overview card says so, with
**Try again** and **Open inbox**.

![The Inbox with three items to review and a separate check for items without tags](../../assets/screenshots/inbox.png)

## What is in the inbox

| Reason | What it is | What clears it |
| --- | --- | --- |
| **Draft** | A [draft of a new item](../items/#drafts-of-a-new-item), saved but not added as an item yet, or a draft made from a [document another system sent](../documents-from-other-systems/). | **Continue** and add the item, or **Discard**. |
| **Marked as draft** | An item whose **Save as draft** switch is on (see [Drafts of an existing item](../items/#drafts-of-an-existing-item)). | **Mark as reviewed**. |
| **Added from files** | A batch of files you [added from files](../items/#add-items-from-files) that is not finished: a file waits for its scan or could not be read, or a product waits for your decision or for its draft. | **Review** the batch and create the drafts, retry the files that failed, or remove the batch. |

The tabs above the list show all rows, only **Drafts**, only
**Items to review**, or only the batches **From files**, each with its count.
The number in the sidebar counts every record once, even one that is listed
for more than one reason.

The newest drafts come first, then the items, then the batches of files,
newest first. A long inbox is split into pages of 50 rows.

Like the other Follow-up pages, the inbox shows its rows as photo cards
(the default), compact cards or a list; switch with the three buttons at
the top right of the page, which remembers your choice on this device. An
item to review shows its cover photo, or its item type's icon when it has
none; a draft and a batch of files show the draft and file icons. Each row
keeps its buttons in every layout. See
[Photo cards, compact cards or a list](../warranties-loans-maintenance/#layouts).

## Finish a draft

- **Continue** opens the draft in the **Add item** dialog on top of the inbox,
  with its values and files. The dialog opens on the first step that still
  needs input: the step with a field to correct, with that field marked, or
  else the step after the last one the draft has values on. The steps before it are one click away on
  the step bar or with **Back**. Add the item to finish it; the draft leaves
  the inbox. Close the dialog to come back to the inbox with the draft
  unchanged. The draft's files are on the **Files** step, where you can
  change their titles and tags, such as the ones a scan gave them (see
  [Files](../items/#files)).
- **Discard** deletes the draft after you confirm. Its files that nothing else
  uses go to the [Trash](../trash/).

See [Save as draft](../items/#save-as-draft) for how drafts are saved and
shared between devices.

A draft that another system sent, for example Paperless-ngx, says so in its
row, such as **From Paperless-ngx**, and links to the document there when the
system sent its address. See
[Documents from other systems](../documents-from-other-systems/).

## Review an item

An item marked as draft is already saved. Click its name to check the details
in a side panel over the inbox. You can also find it in **All Items** with
**Show hidden items**. From there or from the page that opens after you save
your first item, **Mark as reviewed** at the top keeps that item open.

**Mark as reviewed** turns the item's **Save as draft** switch off, and the
item leaves the inbox. The message at the bottom of the screen has an **Undo**
button that marks it as draft again.

Marking an item as reviewed needs the item to be complete: if something is
missing, for example a price in another currency without an amount in the
group currency, the item stays in the inbox and the message says what to fix,
with an **Open item** button. An unknown purchase date or price is fine: a
reviewed item can keep them unknown, and it does not come back to the inbox
for them.

## Review the items one by one

**Review one by one**, at the top of the inbox, opens the first item to
review in a side panel over the inbox. An item opened from the inbox shows a
review bar with its place in the list, for example "Item 1 of 4 to review":

- **Mark as reviewed** marks the item as reviewed, as on the inbox row, and
  opens the next item still waiting for review. After the last one, you are
  back in the inbox.
- **Skip** opens the next item and leaves this one in the inbox.

![An item opened with Review one by one, with the review bar showing the position, Skip, and Mark as reviewed](../../assets/screenshots/inbox-review-bar.png)

Use the pencil beside a field to edit it in place. Save or cancel the change
before choosing **Mark as reviewed**. A review updates **Last Edited** and
clears the draft mark. If you open a field, dialog or confirmation before the
next item loads, you stay on the current item.

For a longer edit, choose **View full details**, then **Edit**. Saving
returns to that item's page so you can continue reviewing. Choosing **Edit**
directly in Quick view returns you to the inbox after saving. Close Quick
view or choose **Back to inbox** on the full page to leave the review.

## Finish a batch of files

A batch row shows how many files the batch has, its state (**Scanning**,
**To review** or **Done**), when it was added and how far it got, for example
"1 of 3 scanned" or "2 products to review". While its files are being scanned,
the row updates by itself.

- **Review** opens the batch's review page (see
  [Review a batch](../items/#review-a-batch)), where you keep the products you
  want and create their drafts. The button reads **Open** while files are still
  being scanned, for a batch whose only work left is a file that could not be
  read, and for members who can only view.
- The trash button removes the batch after you confirm. Drafts made from it
  stay; its files that nothing else uses go to the [Trash](../trash/). A batch
  cannot be removed while its files are being scanned.

The batch leaves the inbox once every file is scanned and every product has a
draft or is left out. A file that could not be read keeps the batch here until
you retry it with **Retry unfinished** on the review page or remove the batch,
so a failed scan is not forgotten.

## Missing details

An item that lacks a detail is not unfinished, so it is not in the inbox and
not in its count. The **Missing details** section under the list shows how
many items lack each detail and opens **All Items** with the matching filter.
A row disappears when its last match is fixed. The whole section disappears
when all these checks are clear. A failed check offers **Try again**.

- **Items without a location** turns on the **No location** filter.
- **Items without a photo**, **Items without a purchase price**, and **Items
  without a purchase date** turn on the matching choice of the **Missing**
  filter.
- **Items without tags** shows the untagged items.

The counts cover the items that **All Items** shows by default: items in use
that are not marked as draft. Items marked as draft are in the inbox list
instead. An unknown purchase price or date counts as missing even after you
reviewed the item with it unknown: reviewing says the item is done, and these
lists stay available for the details you may still want to fill in. A price of
0 is a price.

You can [save any of these lists as a view](../items/#saved-views) to keep it
one click away.

## Who can do what

Everyone in the group sees the same inbox. Members with the **Viewer** role
see the rows but cannot continue, discard, or review them, or remove a batch,
and do not get the review bar. They can open a batch to see it.
