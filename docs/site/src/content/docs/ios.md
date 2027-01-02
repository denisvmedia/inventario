---
title: iPhone and iPad app
description: Connect to your Inventario server, add items with the camera, and work with files on iPhone and iPad.
---

**Inventario** needs iOS or iPadOS 26 or later and an Inventario server running
v0.10.0 or later. To install a test build, open your invitation in TestFlight
on the device and tap **Install**. The unsigned archives on GitHub cannot be
installed on a phone or tablet. If you run the server, there is also a separate
[Inventario Admin app](../ios-admin/).

## Connect and sign in

1. Enter the address you use to open Inventario, such as
   `inventory.example.org`, and tap **Connect**. The app uses HTTPS. A port,
   a path and an address ending in `/api/v1/` work too. For a server on your
   own network, allow local network access when the device asks.
2. Enter your email and password and tap **Sign in**. If asked, enter the
   current code from your authenticator app or tap **Use a backup code**.
   **Create account** and **Forgot password?** are on the sign-in screen.
3. Choose an inventory if asked. To switch later, tap your picture or initials.
   With one inventory this opens **Settings** directly. With several, choose
   **Settings** from the list. On iPad, the name of the open inventory is at the
   top left, and a tap on it shows the others.

When you set up two-step sign-in, VoiceOver identifies the authenticator
QR code by name. Its description does not include the setup link or key.

## Sign in with a provider

If your server offers it, tap **Continue with** followed by the provider's
name. In the new window, sign in. On servers through v0.12.0, tap
**Open Inventario** on the return page. A server that supports automatic
return closes the window for you. Complete any second step in the app.

To connect a provider to an existing account, sign in with your password
first. In **Settings**, tap your name, then **Connected accounts**. Tap
**Connect** next to the provider and follow the same steps. If the server
only offers linking on the web, use the
[account page](../settings-and-account/#connected-accounts). **Disconnect**
removes the link. Set a password or connect another provider first if this is
your only way to sign in.

## Use your inventory

In **Items**, type part of a name in the search field. The items are in groups
by location and area. Tap a heading to open the place. Use **Filters** to
narrow the list, to switch between a list and photo tiles, or to turn off
**Group by place** and see one list. While the items are in groups, the order
you choose applies within each area. A list with more than 1,980 items stays
in one piece. Open an item and tap a photo to see it full screen. Swipe between photos and pinch to zoom.
Tap a receipt or manual to open it. What you can change depends on
[your role](../groups-and-sharing/#members-and-roles).

1. To add an item, tap the camera button in **Items** and allow camera access.
   Take one or more photos. Tap the button with the photo count, for example
   **Use 2 photos**. To start without a photo, hold the camera button and
   choose **By hand**.
2. If the server offers recognition, check the suggested fields. Enter a
   name, choose where the item belongs and tap **Save**. **Save draft** lets
   you finish later in **Inbox**.
3. On the item page, use **Lend** to record who took it, **Service** for a
   repair or **Schedule maintenance** for recurring work. Check **Activity**
   for upcoming dates. In **Places**, open a location and an area to see
   what you keep there.

To remove a photo you just added, tap the × on its thumbnail. Photos
already saved in a draft have no × when you reopen it. In the camera,
VoiceOver identifies each remove button by photo number. In the item
form, the button includes the file’s position and name, so you can tell
two files named Photo.jpg apart.

**Files** brings photos and documents together. Long file names wrap on
tiles at every text size. On v0.10.0 you can search by file title. From
v0.11.0 you can also search by the name of the item or place and change a
file's kind. In **Inbox**, review items created from scans.

![The Files grid on iPhone shows the full name of a bicycle service manual across four lines](../../assets/screenshots/ios-files.png)

To edit a list of choices, open **Settings → Custom fields** and select
the field. Rename a choice in its own row. In the menu next to it, choose
**Move up** or **Move down**. Items keep their selections when you rename
or move a choice. Enter new choices under **Add choices**, one per line.
If you delete a choice and type its name again, it counts as a new choice.
The app asks for confirmation before clearing values on items.

In **Settings**, choose **Theme** for light, dark or the device appearance.
**Language** opens the device settings for this app. The app supports English,
Czech and Russian.

## Print labels and reports

Open an item, tap **…** and choose **Print label**. Swipe across the paper
options to choose one label per page, A4 (21 labels) or Letter (30 labels).
For a partly used sheet, tap **Skip labels** once for each used position.
Check the QR code in the preview, then tap **Print** or **Share**.

![An A4 label sheet with one QR code in the iPhone preview](../../assets/screenshots/ios-labels.png)

For one item, choose **Printable report** in the same menu. For the inventory,
open **Settings → Reports → Printable insurance report**. Turn on **Large
photos** for bigger pictures in the PDF. You can rotate the device without
losing the options you chose.

VoiceOver identifies the PDF preview by name. Use **Share** to open the
document in a PDF reader to explore its contents.

## App lock

Open **Settings → App lock → Set a PIN**. Enter four to eight digits, tap
**Continue** and repeat the PIN. Choose how soon to lock after leaving the
app. You can also enable Face ID or Touch ID. After a change to the enrolled
faces or fingerprints, enter the PIN and enable the shortcut again.

**Forgot PIN?** lets you sign out and remove the PIN. This also removes
unsaved edits, pending uploads and downloaded files from this device. The
inventory on the server stays.

## Uploads in the background

When you attach files, the app keeps a local copy while they wait. If the
system grants time in the background, you can lock the device or switch apps.
The system shows progress and lets you stop the batch. If you stop it or the
system ends the allotted time, use **Try again**. If the app closes, reopen it
and unlock it to resume the queue. Files waiting after a session expires need
the same account. Cancel a switch to another account to keep those files.

## Change servers or fix a connection

Wait for uploads to finish and save your edits. Tap **Server** in **Settings**
or **Change server** on the sign-in screen. Check the new address before you
confirm. Switching signs you out and clears the app lock, unsaved edits and
pending files on this device.

| Message | What to check |
| --- | --- |
| Enter an HTTPS server address or Inventario API address. | Use the HTTPS address of the server, without a share link or query string. |
| The app may not use the local network, and this server is on it. Allow local network access in Settings. | Tap **Open settings**, allow local network access for Inventario and return to the app. It checks again. |
| Could not reach the server. Check your connection and try again. | Check the host, port and network. If the server requires a VPN, connect to it. |
| The server certificate could not be verified. Check the address and certificate. | Check that the certificate covers the host name. For a private certificate authority, ask the operator how to verify and trust it on your device. |
| The server sent an unexpected response. Check whether this is an Inventario server. | Check the path. Ask the operator for the direct server address if a proxy redirects you to a sign-in page. |
| The server has a problem. Try again later. | Ask the operator to check the server if the problem persists. |
| Your session has ended. Sign in again. | Use the same account to resume waiting uploads. |

## On iPad

The name of the open inventory is at the top left on every page, and your
picture is at the top right. Items, places and files are large tiles: three in
a row when you hold the iPad upright, and four when you turn it. A narrow
window in Split View looks like the app on an iPhone.

An open item fills the window. Close it with the cross at the top right, or
press Escape on a keyboard. The buttons to edit it and to add photos are at
the top left.

To move or tag several items, hold one, choose **Select several**, then tap
the others.

![Two selected items and the toolbar for group actions on iPad](../../assets/screenshots/ios-ipad-items.png)

With a keyboard, use Command-F to search, Command-N to add an item, Command-R
to reload and Command-comma for **Settings**. Command-1 through Command-5 open
**Items**, **Places**, **Activity**, **Files** and **Inbox**, in that order.
Use the arrows to move, Return to open and Escape to close a sheet or leave
selection mode. Delete asks before moving selected items to Trash.

## Privacy

The app contains no analytics or advertising code. It sends your sign-in
details and inventory changes to the server you choose. When you use
recognition, photos go to that server, which passes them to its configured
provider. When you sign in with a provider, enter its credentials in the
provider's window.

The device Keychain holds the server address and session. The app keeps the
last inventory, open pages, local edits, cached files and waiting uploads
separate by account. These account folders are excluded from device backups.
Uploaded files leave the queue once attached. Cached copies may be evicted
sooner. Signing out, changing servers or switching accounts clears the
previous account's local files. Session expiry alone keeps them for your
next sign-in. Copies you save outside the app stay where you saved them.

To delete your account on the server, open **Settings → Delete account**.
Save a copy of your data first. Enter your password if asked and tap **Delete
my account**. This permanently deletes the account and every inventory where
you are the only member. In shared inventories you may need to transfer
ownership first.
