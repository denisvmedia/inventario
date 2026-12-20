---
title: Backup and restore
description: Export your inventory as a signed .inb backup, then import and restore it safely into your own group.
---

Inventario can package up your inventory into a downloadable backup so you always have your own copy — and bring that copy back later, whether to recover from a mistake or to move your data to another Inventario instance. Everything lives under **Backup** in the sidebar, on a page titled **Backup & Restore**.

This page covers creating an export, downloading it, importing a backup file, and restoring its contents into your group.

![The Backup & Restore page listing exports with status badges, plus New export and Import backup buttons](../../assets/screenshots/backup.png)

## Where to find it

Open **Backup** in the **Group** section of the sidebar (click **Group** to unfold it when it is folded). Owners and administrators can create, import, restore and delete backups. If your list is empty and you need a backup, ask an owner or administrator to create one.

The page lists every export that belongs to your current group, newest first, with a status badge on each one. While an export is still being built you'll see a small **Live** indicator next to the page title — the list refreshes itself, so you don't need to reload.

The text under the title names the group the backups belong to. Two buttons sit at the top right:

- **New export** — build a fresh backup of your data.
- **Import backup** — upload an `.inb` file you saved earlier.

:::note
Exports belong to a [group](../groups-and-sharing/). What you back up and restore is always the inventory of the group you're currently in.
:::

## The .inb backup format

Backups download as `.inb` files — Inventario's own signed backup format. The file bundles your inventory data and the contents of its files into a single archive that the server signs when it's created.

Because the file is signed, Inventario can verify it hasn't been tampered with or corrupted before it restores anything. You don't need to do anything special to benefit from this — it happens automatically when you import and restore.

A backup keeps an unknown price or purchase date unknown and a zero price zero, and a restore brings them back the same way (see [Unknown is not zero](../items/#unknown-is-not-zero)). A backup made by Inventario 0.2 or earlier has no unknown prices: there, a missing original price restores as **0**, and a missing current value or converted price restores as unknown. The other way round does not work: a backup made by Inventario 0.3 or later restores only into 0.3 or later, and Inventario 0.2 refuses it.

:::caution
`.inb` is the format Inventario reads back, so keep the file as-is. It isn't a spreadsheet or a zip you're meant to open and edit by hand.
:::

## Create an export

A backup holds one group: the group you're in when you create it. Your other groups are not in it, so back up each group from its own **Backup** page. The wizard names the group on each step.

1. Go to **Backup** and click **New export**.
2. On the **What to export** step, choose a scope:
   - **Full group backup** — everything in the group outside the [Trash](../trash/), with all its files and the [drafts of new items](../items/#drafts-of-a-new-item).
   - **Selected items** — pick the locations to back up; use the search box to find them. Each location you pick comes with all its areas and items. You have to pick at least one location. Standalone files and drafts are not included, since there's no parent to bring them along.

   Below the choice, the wizard says what a backup of that scope includes and what no backup includes, with a link to [What a backup includes](#what-a-backup-includes).
3. Click **Next** to reach the **Confirm** step. It lists the group, the scope, which files the backup holds, whether drafts are in it, and what a backup never includes. Optionally add a **Description** to help you recognize the export later. If you leave it blank, Inventario names it after the group, the scope and the time in UTC, for example "Backup · Family · Full group backup · 2026-12-17 10:42 UTC". A description you type is kept as you typed it. **Next** puts the focus on the step list at the top, which a screen reader reads as "Step 2 of 2 — Confirm"; **Back** does the same for the first step.
4. Click **Create export**.

The export job runs in the background. Inventario takes you to the export's detail page, where the status badge updates on its own — **Pending**, then **In progress**, then **Completed**. The detail page shows the group, the scope, whether the backup holds file contents, the file size, the attachments size, and counts of locations, areas, items, and files included. Below them a line says whether standalone files and drafts are in the backup.

A backup always holds the contents of the files in its scope: the photos, invoices and manuals attached to an item, the files attached to a location or an area, and for a full group backup the standalone files too. A file attached to several items is stored in the archive once and comes back attached to each of them that the backup includes.

If the server stops while an export is in progress, for example because it is restarted for an update, the export is started again about ten minutes later. An export that the server stopped during its third try is marked **Failed** with "the worker stopped before the export finished"; the group's owners and administrators can retry it from the [failed background jobs](../groups-and-sharing/#failed-background-jobs). An uploaded backup that was being read when the server stopped is read again the same way.

## What a backup includes

| | Full group backup | Selected items |
| --- | --- | --- |
| Locations, areas and items | All of them outside the Trash | The locations you pick, with all their areas and items outside the Trash |
| Loans, service records, maintenance schedules, supply links and reminders | Of every item | Of the items in the backup |
| Sellers, item types and custom fields | All of them | The ones the items in the backup use |
| Files attached to an item | All, with their contents | Of the items in the backup, with their contents |
| Files attached to a location or an area | All, with their contents | Of the picked locations and their areas, with their contents |
| Standalone files, attached to nothing | All, with their contents | Not included |
| [Drafts of new items](../items/#drafts-of-a-new-item) and the files saved with them | Included | Not included |
| Linked documents | Titles and addresses for all items and drafts | Titles and addresses for items in the backup |
| The record of [documents other systems sent](../documents-from-other-systems/) | Included | Not included |

No backup includes:

- anything in the [Trash](../trash/);
- an item's history;
- the group's [saved views](../items/#saved-views);
- the batches of [files added for the AI scan](../items/#add-items-from-files), which are a work queue: the drafts made from them are in a full group backup, and a dropped file that nothing else uses is exported as a standalone file;
- your other groups.

## Download a backup

1. Open the export from the list (or stay on its detail page after creating it).
2. Once its status is **Completed**, click **Download**.

The browser saves a `.inb` file named after the group, the scope and the time the export was created in UTC, for example `inventario-family-full-group-backup-2026-12-17-1042.inb`, so the backups of several groups can share a folder. Keep it somewhere safe — that file is your backup. **Download** stays disabled until the export has finished, and a backup can't be downloaded once it's been deleted.

:::tip
Storing your `.inb` files somewhere outside Inventario (a synced folder, an external drive) means you keep a copy even if you lose access to the app.
:::

## Import a backup file

If you have an `.inb` file from before, such as a download you saved, you can bring it back in.

The server accepts only a backup that its own backup signing key verifies, so a backup from another Inventario server imports only when both servers use the same key. A server without a fixed key makes a new one each time it starts and then refuses the backups it made before. The server's operator sets the key; see [The backup signing key](../self-hosting/#the-backup-signing-key).

1. Go to **Backup** and click **Import backup**.
2. Click the dropzone to choose a backup file. Only `.inb` files are accepted; anything else is rejected with "Choose a backup (.inb) file." A [personal data export](#a-backup-is-not-a-personal-data-export) is refused with its own message, even when renamed to `.inb`.
3. Optionally add a **Description** so you can find the import in the list later.
4. Click **Upload and continue**.

After a successful upload, Inventario sends you straight to the restore form, and the server checks the file in the background: it verifies the signature and reads the file's summary. While the check runs, the form shows **Checking the backup file** and keeps **Preview restore** (or **Restore now**) disabled. You can already pick a strategy and type the description, which the form requires; the button becomes available by itself once the check passes and the description is not blank.

A file that fails the check is marked **Failed**, and nothing can be restored from it. The restore form then shows **The file did not pass the check** with the reason in place of the options, and offers **Import backup** to upload another file and a link back to **Backup & Restore**. The export's detail page shows the same reason. A restore checks the signature again before it changes anything.

The imported export shows an **Imported** badge in the list and a note on its detail page. **Download** on it saves the backup under the name of the file you uploaded.

:::caution[Who can restore a backup]
A restore writes only into your current group. An export and an uploaded backup belong to the group they were made or uploaded in: other groups don't see them and can't restore from them. The `.inb` file itself is not tied to a group or an account. Anyone who has the file can upload it into a group of their own on a server with the same backup signing key and restore it there, so keep the file as private as the inventory in it.
:::

### A backup is not a personal data export

**Download my data** in [Settings & account](../settings-and-account/#download-my-data) gives each person a copy of their own data: their profile, and in every group they belong to, the items, files and records they created. A group backup is the other way round: it holds the whole group, whoever created each part of it, and only for that one group.

| | Group backup | Personal data export |
| --- | --- | --- |
| Holds | Everything in one group | One person's data across all their groups |
| Made from | **Backup** in the group | **Preferences → Account**, by each person for themselves |
| File | Signed `.inb` | `.tar.gz` of JSON files |
| Kept | Until you delete it | 7 days |
| Restores | Into the group | Never |

Use a backup to keep or move a group. Use the personal data export to see or take away what you put into Inventario.

## Restore a backup

Restoring brings the contents of an export into your **current group**. Open an export and click **Restore** (the import flow drops you here automatically), then choose your options.

A restore always brings back the files the backup holds along with the records: an item's photos, invoices and manuals, the files attached to a location or area, and standalone files. There is no option to leave them out.

### Pick a strategy

| Strategy | Risk | What it does |
| --- | --- | --- |
| **Merge add** | Safe | Inserts new rows; existing rows are kept untouched. |
| **Merge update** | Moderate risk | Inserts new rows and updates existing ones in place. |
| **Full replace** | Destructive | Wipes existing data in the destination scope before importing. |

Restored items keep their [asset IDs](../items/#asset-ids-and-qr-labels), so
labels printed before the backup still match. If an item's number is already
taken in your group, for example by a different item during a merge, the restored
item gets a new number after the highest one in the group.

The two merge strategies skip an item or file from the backup that is in your
[Trash](../trash/): it stays in the trash, and you restore it from the Trash page.
A file from the backup that your group no longer has and that is attached only to
items in your trash goes to the trash with them, so restoring the item brings it
back.

**Full replace** removes your current data before importing, including everything in the [Trash](../trash/), so Inventario shows a clear warning before you run it. Use it only when you really want the backup to become the source of truth. It really does mean *everything*: items with no area assigned, files attached to a location or area, and standalone files are all wiped and then restored from the backup. The same goes for [drafts of new items](../items/#drafts-of-a-new-item): the group's drafts are replaced with the ones in the backup. Batches of files [added from files](../items/#add-items-from-files) are removed and not restored, since backups do not carry them. The record of the documents other systems sent is replaced with the one in the backup, see [Documents from other systems](#documents-from-other-systems). Removing an item removes its loans, service records, maintenance schedules, supply links and reminders, and the backup brings back its own, see [Loans, maintenance and reminders](#loans-maintenance-and-reminders).

### Drafts

A restore brings back the [drafts of new items](../items/#drafts-of-a-new-item)
in the backup with the files saved with them, linked to the restored area and
seller. A draft's item type is matched to your group's types
[the same way an item's is](#item-types). The two merge strategies keep a draft your group already has (the same
draft, saved again since the backup, for example) and say so in the restore
log; a file that only such a draft used comes back as a standalone file. So do
the files of a draft that cannot be restored, which the restore log counts as
an error. A backup made before drafts were included has none, so a merge
leaves your drafts as they are.

### Documents from other systems

Inventario backs up the titles and addresses shown under **Linked documents**.
The files at those addresses stay in their original system. A merge keeps the
title your group already uses for an address and adds missing links to the
items and drafts it can match or restore.

Inventario remembers each document [another system sent](../documents-from-other-systems/),
so that sending it again makes no second draft. A restore brings that record
back, linked to the restored draft or item. Sending the same delivery again
leaves it as it is. A changed delivery can update an open, untouched draft if
the backup recorded its delivery baseline. Inventario ignores changes to older
records without that baseline and keeps remembering documents whose draft or
item the backup could not restore.

The two merge strategies keep the record your group already has for a
document and say so in the restore log. **Full replace** replaces the group's
record with the backup's, so after restoring a backup that has none, for
example one made before Inventario kept it, a document sent again makes a new
draft. A dry run writes no record.

### Loans, maintenance and reminders

A restore brings back each item's loans, service records, maintenance
schedules, supply links and reminders together with the item, and only with an
item it creates. The two merge strategies keep an item your group already has
with the records it has now, **Merge update** included, and the restore log
counts the backup's records of that item as kept as they were.

Each record keeps the member who recorded it when that person is a member of
your group. Otherwise the member who runs the restore becomes its author. This
decides who gets the emails: a loan's reminders go to the member who recorded
the loan, and an [item reminder](../warranties-loans-maintenance/#item-reminders)
goes only to the member who created it.

A backup remembers which reminder emails of a loan or a service record were
sent, so a restore does not send them again. It does not remember that for
maintenance schedules and item reminders: when one of their dates is close, the
restored schedule or reminder can send its closest reminder email once more.

A record the restore cannot add is counted as an error in the restore log, and
its item and the item's other records still come back. A dry run adds no
records. A backup made by Inventario 0.2 or earlier has no loans, service
records, maintenance schedules, supply links or reminders: a merge leaves yours
as they are, and **Full replace** removes them with the items and brings none
back.

### Sellers

A restore links each item to the group's [seller](../sellers/) with the same
name, ignoring case and extra spaces, and creates the sellers the group does
not have. A seller that already exists keeps its website, contact, and note,
whichever strategy you pick, and **Full replace** does not remove sellers. A
dry run creates no sellers.

### Item types

A restore gives each item the group's [item type](../item-types/) with the same
internal key, so built-in types and types restored before match at once. A type
the group does not have under that key is matched by name, ignoring case and
extra spaces, and created when no type has that name either. A type that
already exists keeps its name and icon, whichever strategy you pick, and
**Full replace** does not remove item types. A dry run creates no item types.

A backup made by this version remembers which types and fields the
[Collection set](../groups-and-sharing/#add-the-collection-set) created. A
restore applies that only to the types and fields it creates, so removing the
set afterwards deletes those as if the set had just added them. A type or field
the restore matches to one the group already has stays as it was: if it is the
group's own, removing the set keeps it. A backup made before the Collection set
existed restores all of them as the group's own.

As without a restore, removing the set deletes only what the confirmation
lists and no item or [draft](../items/#save-as-draft) uses, counting items in
the [Trash](../trash/), and it keeps the group's last item type even when
nothing uses it.

### Custom fields

A restore matches each custom field to the group's field it was backed up
from, even when that field was renamed since, and otherwise to the group's
field with the same name, ignoring case and extra spaces. It creates the fields
the group does not have, with their options and the item types whose form
shows them. A field that already exists keeps its name and its item types. A
select field keeps its options and gets the backup's options it lacks. An
option is matched the same way as a field, first to the option it was backed
up from and then by label, so an option renamed since the backup still holds
its values. When the group has a field of that name with a different
type, the backup's values of that field are left out and the restore reports
an error for it. The same happens when the field of that name is another field
of the backup, renamed since: for example, after you delete "Model code" and
rename "Serial" to "Model code", the backup's "Serial" values go to the renamed
field and its "Model code" values are left out.

A link to another item is restored when the linked item is in the backup or in
the group, outside the Trash. A backup keeps a link to an item in the Trash,
and a restore that cannot set a link reports an error for it. An item that
already holds the link keeps it, without an error, while the linked item is
still in the group's Trash. **Full replace**
does not remove custom fields. A dry run creates no custom fields, but reports
an error for each field the restore would refuse.

### Other options

- **Dry run** — on by default. A dry run previews exactly what *would* change without modifying any data. Always worth running first.
- **Description** — required. It's useful when you're comparing several dry-run reports.

### Run it

1. Choose your **Strategy** and leave **Dry run** on for your first pass.
2. Type a **Description**.
3. Click **Preview restore** (when Dry run is on) or **Restore now** (when it's off).

:::tip
A dry run never touches your live data, so make a habit of previewing first, reading the report, and only then turning **Dry run** off to run the real restore.
:::

## Read the restore report

Every restore — dry run or real — produces a step-by-step log. It opens automatically when the run finishes, and you can reopen it later from the **Restore history** on the export's detail page (**View log**).

The log walks through each step with a result marker so you can see what was created, updated, or skipped, and it flags anything that errored. For a dry run the header reminds you that **No changes were made**; for a real restore it confirms the operation finished.

If the server stops while a restore runs, the restore is marked **Failed** about ten minutes later with "the worker stopped before the restore finished". It is not run again on its own, because it may have changed part of your data already: look at what it restored, then start a new restore.

An item the restore cannot bring back, for example one edited by hand in the
backup file, counts as an error, and the rest of the restore goes on. A file
that item shared with other items still comes back with them. A file that only
such items used is left out and counts as an error too.

## Manage and delete exports

- Every export you create or import appears in the **Backup** list with its description, status, scope, and size. The list shows the current group's backups only.
- To remove one, open it and use the delete (trash) action, then confirm. The export is removed and its stored file is deleted — this can't be undone, and you can't delete an export while it still has a restore running.
- Deleted exports are hidden by default. Tick **Show deleted** on the list to see them.

:::note
Inventario doesn't yet clean up old exports for you — the page notes that automatic retention isn't available, so trim old backups yourself when you no longer need them.
:::

## Related

- [Items](../items/) — what gets backed up and restored.
- [Files & photos](../files-and-photos/) — the attachments an export can include.
- [Locations & areas](../locations-and-areas/) — the structure your inventory lives in.
- [Groups & sharing](../groups-and-sharing/) — backups are scoped to a group.
- [Settings & account](../settings-and-account/) — your account and preferences.
