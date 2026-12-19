---
title: Warranties, loans & maintenance
description: Track warranty expiry, lend items out, schedule recurring maintenance, and set your own reminders on items — with email reminders before each date arrives.
---

Beyond *what* you own and *where* it lives, Inventario helps you stay on top of the things that have a clock attached: warranties that lapse, items you've lent to someone, recurring care like filter or oil changes, and any other date you want to remember about an item. Each of these has its own page in the **Follow-up** section of the sidebar so you can see everything at a glance, and Inventario can email you reminders before a date sneaks up on you.

![The Warranties overview page, with summary cards for covered, recently expired and undated warranties and tabs for Covered, Expiring soon, Expired and No end date](../../assets/screenshots/warranties.png)

This guide covers all of them. They share a pattern: a group-wide overview page in the sidebar for *seeing* what's coming up, and a place on each item for *editing* the details. The [Upcoming](#the-upcoming-page) page puts every dated entry from all of them in one list.

The item tabs named below (**Warranty**, **Lend**, **Service**, **Maintenance**) and the **Reminders** card are on the item's full page. Quick view has no tabs: choose **View full details** there.

:::note[A section is missing?]
A group administrator can hide **Warranties**, **Maintenance and repairs**, **Loans**, and **Upcoming** for the whole group. A hidden section leaves the sidebar, **Reports & Analytics**, and the item pages, and its reminder emails stop; items keep the data they already hold. See [Hide sections the group doesn't use](../groups-and-sharing/#hide-sections-the-group-doesnt-use).
:::

## Photo cards, compact cards or a list {#layouts}

Every page in the **Follow-up** section of the sidebar (the [Inbox](../inbox/), **Upcoming**, **Warranties**, **Maintenance**, **Lent out** and **In service**) shows its records in the same three layouts as **All Items**. Switch with the three buttons at the top right of the page:

- **Photo cards**, the default: one card per record with the item's cover photo, or its item type's icon when it has no photo, then the item name, the page's dates and details, and the record's status.
- **Compact cards**: the same facts beside a small photo, so more records fit on the screen.
- **List**: a table with a small photo before the item name and one column per detail.

Each page remembers the layout you pick on this device, apart from **All Items** and from the other pages. A card opens its item when you click anywhere on it; in the list, click the item name. In the Inbox, a draft and a batch of files are not links. A member who can edit opens a draft with **Continue**; a viewer sees the draft without it. A batch opens with **Review** when it waits for your decision and you can edit, and with **Open** otherwise, for example while its files are scanned. The buttons appear once the page has something to show: they are hidden on a page with no records yet, on an empty Inbox, and on Upcoming while nothing is due in the chosen period.

## Warranties

A warranty is tracked as a single expiry date on an item, plus optional notes. Inventario uses that date to sort your items into status buckets and to send reminders before cover runs out.

### Add or change a warranty date

Warranty details live on the item itself — the **Warranty** tab on an item is a read-only summary, so you set the date by editing the item.

1. Open the item and choose **Edit**.
2. Go to the **Warranty** section of the form.
3. Fill in **Expiry date** — the date the manufacturer or seller cover ends. Leave it empty if there's no warranty to track.
4. Optionally add **Warranty notes** — a registration number, an extended-plan reference, a contact, and so on.
5. Click **Save changes**. The item's **Warranty** tab now shows the status, the expiry date, and how many days are left (or how long ago it expired).

The step-by-step dialog that **All fields** opens has the same two fields on its **Warranty** step, where the date is called **Warranty expires on**.

:::tip
To keep the receipt or warranty certificate handy, use the **Upload Receipt** button on the item's Warranty tab — it opens the same upload dialog as the **Files** tab. See [Files & photos](../files-and-photos/).
:::

:::note
Items with a quantity greater than 1 are treated as a bundle and don't support per-unit warranty tracking. If you need a warranty on one unit, split it into a separate item.
:::

### The Warranties page

The warning beside **Warranties** in the sidebar counts the **Expiring soon**
tab. It disappears when that tab is empty.

A warranty covers its item through the end date, including that day. Days
are counted in UTC: on the end date the warranty counts as covered until
midnight UTC, whatever your time zone. A warranty that ends within 60 days
still covers the item, so it counts as covered and as expiring soon.

Warranty figures count only the items **All Items** lists by default: items
in use that are not waiting for review. A sold, lost or stolen item, or an
item marked as draft, keeps its warranty date but is on none of the tabs
and in none of the counts. **Reports & Analytics**, this page, the sidebar,
your profile and an area's **Covered today** all count the same way.

Open **Warranties** in the sidebar for a group-wide view. At the top, three
summary cards count those items: **Covered today**, with how many of those
warranties end within 60 days, **Expired in the last 90 days**, and
**No end date**. A warranty that expired more than 90 days ago is in none of
them. Below them, tabs let you focus on one list at a time:

| Tab | What's in it |
| --- | --- |
| **Covered** | Every warranty that covers its item today, the next to end on top. |
| **Expiring soon** | The covered warranties that end within the next 60 days. This tab opens first. |
| **Expired** | Warranties that expired in the last 90 days, most-recently-expired on top. Its counter counts the same warranties. |
| **No end date** | Items that don't have a warranty end date set. |

The **Warranty** filter on **All Items** offers the same date ranges without
overlap: **More than 60 days left**, **Expiring soon**, **Expired** and
**No end date**. With the list's default of hiding inactive items, select
the first two to list the same items as **Covered today**.

A warranty that expired more than 90 days ago no longer needs attention, so
the **Expired** tab leaves it out. When there are such warranties, a line at
the end of the tab says how many, for example "2 more warranties expired more
than 90 days ago". Its link, **See all expired warranties in All Items**,
opens **All Items** with the **Expired** warranty filter, which lists every
expired warranty, the recent ones included. The line also shows when no
warranty expired in the last 90 days.

Each item shows its photo, its name, its short name if it has one, its area, the warranty status icon, the end date, and a colored "**N days left**" or "**N days ago**" so you can see urgency at a glance. Click an item to jump straight to its **Warranty** tab. The page can show [photo cards, compact cards or a list](#layouts).

## Lent out (loans)

When you lend something to a friend, family member, or colleague, you can record who has it and when it's due back. Inventario keeps the item in your inventory but marks it as **Lent out**, and can remind you when a return is due or overdue.

![The Lent out page showing photo cards of lent items, each with the borrower, the lent and due dates, and a status badge](../../assets/screenshots/lent-out.png)

:::note
Like warranties and maintenance, lending can't be tracked on a bundle (an item with a quantity greater than 1). If the **Lend out…** button is missing, split the item into separate units to lend one out.
:::

### Lend an item out

1. Open the item and go to its **Lend** tab.
2. Click **Lend out…**.
3. In the **Lend out** dialog, fill in:
   - **Borrower** — who has the item (required), for example "Anna from accounting".
   - **Contact** — optional, free-form (phone, email, @handle) for your own reference.
   - **Lent on** — defaults to today; change it if you lent it earlier.
   - **Due back** — optional. Leave it empty for an open-ended loan.
   - **Note** — optional, anything worth remembering.
4. Click **Lend out**. The item now shows a current-loan card on the Lend tab.

:::note
An item can only be in one place at a time: if it's currently out for repair (see [In service](#in-service-repairs)), you'll need to mark it received back before you can lend it.
:::

### Mark a return, edit, or remove a loan

On the item's **Lend** tab, the open loan appears as a card:

- **Mark returned** — closes the loan and records today as the returned date.
- **Edit** — change the borrower name, contact, note, or due date on an open loan. (The lent-on date is fixed for the audit trail; on a loan you've already returned, the dates are locked too — delete and recreate it if you need to fix a date.)
- **Remove** — deletes the loan record. This is meant for fixing a typo; the past-loan history is normally kept.

Returned loans drop into a **Past loans** list below the card so you keep a history of who borrowed what.

### The Lent out page

The two numbers beside **Lent out** and **In service** in the sidebar
count open and overdue records in that order. For example, **(7) (2)**
means two of the seven open records are overdue. The overdue count turns
red and the entry turns bold. Records due today or without a due date
are still on time. Dates change at midnight UTC.

Each tab counts the entire group. If a tab is empty, choose **Show all**
to return to the history. Before the first loan or repair, **Open items**
takes you to the current group to choose an item.

Open **Lent out** in the sidebar for a group-wide list of every loan. Filter with the tabs along the top:

- **All** — every loan (the default).
- **Open** — every loan not yet returned, overdue ones included.
- **Overdue** — open loans past the due-back date.
- **Returned** — closed loans.

Each loan shows the item's photo and name, the borrower (with contact if you added one), the lent date, the due date, and a status badge: **Open**, **Overdue by N days**, or **Returned** on a given date. Click a loan to open its item and manage the loan from the **Lend** tab. The page can show [photo cards, compact cards or a list](#layouts).

## In service (repairs)

When you hand an item to a workshop or service center, record it on the item. The item stays in your inventory, marked **In service**, until you mark it received back. As with loans, a bundle (an item with a quantity greater than 1) can't be sent for service.

### Send an item for service

1. Open the item and go to its **Service** tab.
2. Click **Send for service…**.
3. In the **Send for service** dialog, fill in:
   - **Service provider** — the workshop or service center (required).
   - **Provider contact** — optional, free-form (phone, email, address).
   - **Reason** — optional, what's being fixed.
   - **Sent on** — defaults to today.
   - **Expected back** — optional.
   - **Cost (optional)** — the amount, with its currency in the picker next to it. The picker starts on the group currency; pick another one when the bill is in a different currency. The cost is saved only when you enter an amount. Enter `0` for a repair that cost nothing, one under warranty for example: the card then shows a cost of 0.
4. Click **Send for service**. The Service tab now shows a card with the provider, the dates, and the cost.

An item that is lent out can't be sent for service: mark the loan returned first.

### Mark it received back

On the item's **Service** tab, the open service appears as a card:

- **Mark as received back** — closes the service and records today as the return date.
- **Remove** — deletes the service record. This is meant for fixing a typo; the history is normally kept.

Finished services move to a **Past services** list below the card.

### The In service page

The sidebar counts and tabs work [the same way as for loans](#the-lent-out-page).
Use the page controls below the list for more than 50 records.

Open **In service** in the sidebar for a group-wide list of every service record, with the item's photo and name, the provider, reason, dates, cost, and a status: **At provider**, **Overdue by N days** once the expected-back date has passed, or **Back** on the return date. The tabs along the top show **All**, **Open**, **Overdue**, or **Completed** records. Click a record to open its item. The page can show [photo cards, compact cards or a list](#layouts).

## Maintenance schedules

A maintenance schedule is recurring care attached to an item — replacing a water filter, an oil change, descaling a machine. You set how often it's due, and Inventario tracks the next due date and reminds you before it arrives.

If your group has no schedules, choose **Open items** on the **Maintenance** page. Members who can edit items can add schedules.

![The Maintenance page before the first schedule, with an Open items button](../../assets/screenshots/maintenance.png)

### Add a schedule

1. Open the item and go to its **Maintenance** tab.
2. Click **Add schedule**.
3. Fill in the **Add maintenance schedule** dialog:
   - **Title** — what the task is, for example "Replace water filter".
   - **Every (days)** — how often the task recurs.
   - **Next due (optional)** — a starting due date. Leave it blank to set the first due date one interval from today.
   - **Notes** — optional details, like "Use NSF-53 filter, comes in 2-packs".
4. Click **Create**. The schedule appears on the item and on the group’s **Maintenance** page.

:::note
Like warranties and loans, maintenance can't be set on a bundle (quantity greater than 1). Split it into separate items first.
:::

### Keep a schedule up to date

Each schedule card on the **Maintenance** tab gives you:

- **I did this** — records today as the last-done date and advances the next-due date by the interval. Use it every time you complete the task.
- **Edit** — change the title, cadence, due date, or notes.
- **Delete** — remove the schedule.
- A **switch** to pause a schedule. A paused schedule stops sending reminders and shows a **Paused** badge; flip it back on when you want reminders again.

Cards are tinted and badged by urgency: **Overdue** (with how many days) or **Due soon** when the next date is within two weeks.

### The Maintenance page

Open **Maintenance** in the sidebar for a group-wide list of every schedule, sorted by next-due date. Each schedule shows the item's photo and name, the schedule title and its interval, the next-due date, when it was last done, and an **Overdue**, **Due soon** or **Paused** badge. Click a schedule to open its item's **Maintenance** tab. In the list layout, rows that are overdue or due soon are highlighted. Paused schedules stay in the list. When there are more than 100 schedules, use the page numbers below the list. The page can show [photo cards, compact cards or a list](#layouts).

## Item reminders

An item reminder is a date you want to remember about one item that none of the sections above covers: the end of a return window, an insurance renewal, a vehicle inspection, a subscription that renews. You give it a title and a date, choose how many days before the date you want an email, and optionally make it repeat.

### Add a reminder

1. Open the item. The **Reminders** card is on the **Details** tab, below the item's details.
2. Click **Add reminder**.
3. Fill in the **Add reminder** dialog:
   - **Title** — what the date is about, for example "Return window ends".
   - **Date** — the date itself, between the years 1900 and 2200. For a repeating reminder this is the first occurrence.
   - **Remind me (days before)** — one or more numbers of days, separated by commas, for example `30, 7, 1`. Use `0` for an email on the day itself. You can enter up to five values, each from 0 to 365. On a repeating reminder each value must be shorter than the repeat interval, counting a month as 28 days and a year as 365: a weekly reminder takes values up to 6, a monthly one up to 27.
   - **Repeat** — **Does not repeat**, **Daily**, **Weekly**, **Monthly**, or **Yearly**. When the reminder repeats, an **Every** field sets the interval, so **Monthly** with **Every (months)** set to 3 means once a quarter.
4. Click **Create**.

Each reminder on the card shows its title, its repeat rule, its lead times, and the next date with how many days are left. Use the pencil and bin buttons on a row to edit or delete it.

A repeating reminder moves to its next date by itself once a date passes. A monthly reminder set on the 31st falls on the last day of shorter months (30 April, 28 or 29 February) and returns to the 31st when the month has one; a yearly reminder set on 29 February falls on 28 February in other years. A one-off reminder whose date has passed stays on the card with a **Passed** badge until you delete it.

Deleting an item moves it to the [Trash](../trash/) with its reminders: they send nothing while it is there and come back when you restore it. Deleting the item for good deletes them. Deleting your account deletes the reminders you created, including those on items in a group you share. The loans, service records and maintenance schedules you recorded on an item in a shared group stay on the item and pass to the group's owner.

## The Upcoming page

Open **Upcoming** in the sidebar for one list of everything with a date coming up in the group, oldest first:

- item reminders, on their next date;
- warranty expiries;
- loans due back, including overdue ones;
- maintenance due, including overdue schedules.

The list shows only items that are **In Use**. An item marked with an end status such as **Sold** or **Stolen** (see [Status lifecycle](../items/#status-lifecycle)) leaves it, and comes back when you revert it to **In Use**.

![The Upcoming page listing item reminders, warranty expiries, loans and maintenance by date, with tabs for each kind and a period selector](../../assets/screenshots/upcoming.png)

Use the tabs (**All**, **Reminders**, **Warranties**, **Loans**, **Maintenance**) to narrow the list, and the period selector to look **Next 30 days** (the default), **Next 90 days**, or **Next 12 months** ahead. Overdue loans and maintenance always show, whatever the period. Each entry shows the item's photo and name, what the date is, the date, and how many days are left or how long it is overdue; click it to open the item on the matching tab. The page can show [photo cards, compact cards or a list](#layouts).

## Reminder emails

Inventario sends reminder emails so you don't have to keep checking these pages:

- **Warranties** — 60, 30, and 7 days before the expiry date, unless you choose other days.
- **Loans** — a number of days before an item you've lent out is due back (7 unless you or your administrator chose another number), and once more when it is overdue.
- **Maintenance** — 14, 7, and 1 day before each due date, unless you choose other days, and once more when a task is overdue.
- **Item reminders** — on the days before the date that you chose for that reminder. They go to the person who created the reminder, as long as they are still a member of the group.

Warranty and maintenance reminders go to the group's owners and administrators, each on the days they chose. When the group has neither, they go to the person who added the item.

No reminder emails go out for a section the group [hides](../groups-and-sharing/#hide-sections-the-group-doesnt-use). Item reminders keep coming whatever the group hides.

Reminder emails go out only for items that are **In Use**. An item marked **Sold**, **Lost**, **Disposed**, **Written Off**, **Donated**, or **Stolen** gets no warranty, loan, maintenance, or item reminders. When you revert it to **In Use**, the reminders that are still due are sent, the same as for an item restored from the [Trash](../trash/).

Each email for a date is sent once. If Inventario was not running when a lead time came up, it sends a single email for the closest lead time that has been reached rather than one for each missed day. A longer lead time is not sent after a shorter one, so if you add 90 to your warranty lead times, an item that expires next week, or one that already had its 60-day email, gets no new email; an item 75 days away gets its 90-day email straight away.

### Choose your lead times

Under **Preferences → Notifications**, the **Warranty expiry**, **Maintenance reminders**, and **Loan reminders** rows each have a **Days before** field. These choices are yours alone: other members of the group keep their own.

- For warranties and maintenance, enter up to five whole numbers from 1 to 365, separated by commas, for example `90, 30, 7`.
- For loans, enter one whole number from 1 to 60. It applies to the items you lend out.

The field saves when you leave it or press Enter. Leave it empty, or select **Use default**, to go back to the default days. The field is unavailable while that reminder is turned off.

You control which of these you receive under **Preferences → Notifications**, where **Warranty expiry**, **Maintenance reminders**, **Loan reminders**, and **Item reminders** each have their own toggle, alongside the email and push channel settings. See [Settings & account](../settings-and-account/) for the full list.

:::caution
Reminders are sent to the email address on your account, so make sure it's current. Paused maintenance schedules and returned loans don't generate reminders.
:::

:::note
Reminders on custom date fields are not available yet. Use an item reminder for any other date you want to track.
:::

## Backups

A [backup](../backup-and-restore/) of the group carries each item's loans,
service records, maintenance schedules, supply links and reminders, and a
restore brings them back with the item. See
[Loans, maintenance and reminders](../backup-and-restore/#loans-maintenance-and-reminders)
for who becomes their author and which reminder emails a restore can send
again.

## Related guides

- [Items](../items/) — adding items and editing their details, including the Warranty step.
- [Files & photos](../files-and-photos/) — attaching receipts, certificates, and manuals.
- [Reports & Analytics](../reports/) — printable views of your inventory.
- [Settings & account](../settings-and-account/) — notification preferences.
