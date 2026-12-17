---
title: Getting started
description: A quick tour of Inventario and how to add your first item, by hand or with AI.
---

Welcome! Inventario helps you keep track of everything you own — what it is, where it lives, what it cost, and which warranties are still active. This page gets you from an empty account to your first saved item, then points you at the deeper guides.

When you sign in or switch groups, **All Items** opens for the group you
chose. Search for a name or serial number, choose **Add item**, or use
**Add from files** if your group has access to file intake.

![All Items with search and add actions](../../assets/screenshots/items-list.png)

:::tip[Take the built-in tour]
The app includes a short product tour of the sidebar: **Add item**, Reports & Analytics, Locations, All Items, Warranties, and Files. It starts by itself the first time you open a group. If you have no group yet, the tour waits until you create or join one.

To see the tour again, open the user menu (click your name at the bottom of the sidebar) and choose **Restart product tour**, or open **Preferences → Help & support** and choose **Restart product tour**. The tour points at the sidebar, so it is not offered in a window too narrow to show the sidebar.
:::

## Create your account

On the sign-in page, choose **Create one**. Enter your name, email and a
password, accept the terms and click **Create account**. The next screen
says what your account is waiting for, in the language you signed up in:

- **Check your email**: open the link in the verification email. The
  page confirms your address, and **Sign in** opens the sign-in form.
- **Waiting for approval**: this server approves new accounts by hand.
  You can sign in once an administrator activates your account.

If you signed up from an invitation, there is no email step. Inventario
signs you in and adds you to the group.

## Set up your first group

If you signed up directly, click **Create group** on the welcome page.
Name the group and check **Group currency**. Choose the currency you want
for item values and totals. Changing it later requires a
[currency migration](../groups-and-sharing/#the-group-currency).
Keep **Household items** or choose **Collection**, then click **Create group**.

If you started with **Add your first item** before signing in, your first
group form opens with a suggested name and currency. Check both, choose
the type of inventory and click **Create group**. If prompted, enter your
item's values in the group currency and click **Save item**. The purchase
price stays in the currency you paid. Your item opens with its attached
files. For a draft, check the details and choose
[**Mark as reviewed**](../items/#drafts-of-an-existing-item).

## Add your first item

An **item** is anything you want to keep track of — an appliance, a laptop, a piece of furniture, a tool. You can fill in the details by hand, or let AI read a photo or receipt and pre-fill them for you.

1. Click **Add item**. The button is in the sidebar and on **All Items**.
2. The **Add item** dialog opens. You can start two ways:
   - **Fill with AI** — drop in a photo or a receipt/invoice PDF and let AI pre-fill the form for you (see [Fill with AI](#fill-with-ai) below).
   - **Fill manually** — type the details yourself.
3. Work through the steps — **Basics → Purchase → Warranty → Extras → Files**:
   - **Basics** — name, quantity, and core details.
   - **Purchase** — purchase date, price, and currency.
   - **Warranty** — warranty expiry date and notes.
   - **Extras** — optional fields, including tags.
   - **Files** — optionally attach photos, receipts, or manuals (you can also add these later).
4. Click the create button to save. Your new item opens so you can review it.

![The Add item dialog, showing the Fill with AI and Fill manually options](../../assets/screenshots/add-item-fill-with-ai.png)

:::note
Items don't have to be placed in a location to be saved. If you skip that, the item appears with a small banner offering to **Place in location** — you can do that whenever you like, or leave it unassigned.
:::

On a phone, the **Add item** dialog and the other long forms fill the screen, with
their buttons at the bottom. While you type, the buttons stay above the on-screen
keyboard. The back gesture closes the form as its close button does and keeps
you on the page, so **Add item** still asks whether to save what you entered.

Before signing in, you can start an item on the public landing page. If
you close the form, choose **Keep on this device** to continue to account
creation. Finish signing in with the same browser so Inventario can find
your draft and files. If you have no groups yet,
[set up your first group](#set-up-your-first-group). If you already belong
to several groups, choose where to save the item.

See [Items](../items/) for a full reference to every field.

### Fill with AI

If AI vision is enabled on your server, you can let it read a photo or document and pre-fill the item form for you.

1. In the **Add item** dialog, choose **Fill with AI**.
2. Drop in your files, or click to browse. Supported formats: **JPG, PNG, WEBP, HEIC/HEIF, or PDF** — up to **5 files** at a time. A clear photo of the item plus its label (or a receipt/invoice PDF) works best.
3. AI reads the files and shows you the details it extracted, with a confidence indicator for each.
4. On the **Review extracted details** step, untick anything that looks wrong, then choose **Use these values** to pre-fill the form.
5. Finish and save the item as usual. The files you scanned are attached to the item automatically.

:::caution
If AI vision isn't enabled on your server, you'll see a message saying so — just use **Fill manually** to continue. Scanning is also rate-limited to keep usage fair, so you may occasionally be asked to wait a moment before trying again.
:::

## Find anything

The **Search…** field at the top of every page searches the group you are in.
On a phone it is a magnifier button. You can also press `Ctrl+K` (`⌘K` on a
Mac) from anywhere. Both open the same search window; press `Esc` to close it.

Type at least two characters. The results are grouped by kind: **Items**,
**Locations**, **Areas**, **Files**, and **Tags**, a few of each. Click a
result, or move to it with the arrow keys and press `Enter`, to open it.

- A location, an area or a tag has a **Show items** button next to it that
  opens the list of items in that location or area, or with that tag. A file
  tag offers **Show files** instead. On a narrow screen the button shows only
  its icon.
- **All matching items** opens **All Items** with the same search, inactive
  items included.
- The first row, **Search "…" across items, locations, files…**, opens the
  search page, which lists more results of each kind, with the same **Show
  items** buttons.

With nothing typed, the window lists the results you opened recently, from
there or from the search page, followed by links to the main pages. The recent
list is kept in your browser, for you and separately for each group; someone
else who signs in on this browser does not see it, and signing out removes it.

Items are matched on more than their name: serial and part numbers, tags, and
notes count too. See [Searching for items](../items/#searching-for-items).

## Where to go next

Once your first item is in, here's how to make the most of Inventario:

- **[Locations & areas](../locations-and-areas/)** — set up the physical places (a house, a garage, a shelf) where your items live.
- **[Tags](../tags/)** — flexible labels like "fragile" or "to sell" that work across items, independent of where things are stored.
- **[Sellers](../sellers/)** — the shops and people you bought from, with everything bought from each.
- **[Item types](../item-types/)** — your group's own list of item types, with names and icons.
- **[Files & photos](../files-and-photos/)** — attach receipts, manuals, and photos, and browse every file in one place.
- **[Warranties, loans & maintenance](../warranties-loans-maintenance/)** — track what's under warranty, what you've lent out, and upcoming upkeep.
- **[Reports & Analytics](../reports/)** — generate insurance and inventory views you can print or share.
- **[Backup & restore](../backup-and-restore/)** — export your data to keep your own copy or move it to another instance.
- **[Groups & sharing](../groups-and-sharing/)** — invite other people into your group and give each of them a role.

:::tip[Something not working?]
[Troubleshooting](../troubleshooting/) covers the things that go wrong first — mail that never arrives, a file that will not upload, a restore that did more than you meant.

Press `?` anywhere in the app for keyboard shortcuts, or open **Settings → Help & support → Contact support / share feedback** to ask a question, report a bug, or suggest a feature. See [Settings & account](../settings-and-account/) for more.
:::
