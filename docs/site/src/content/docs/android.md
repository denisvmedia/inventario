---
title: Android
description: Use your whole inventory from an Android phone or tablet.
---

[Download Inventario for Android](https://github.com/denisvmedia/inventario/releases/tag/android/v0.1.0)
to use your inventory on a phone or tablet with Android 8 or later.

1. Enter the address you use to open Inventario, such as
   `inventory.example.org`, and tap **Connect**. A port, a path, and a full API
   address ending in `/api/v1/` work too.
2. Sign in to your account and choose an inventory. If your account uses
   two-step sign-in, enter the code from your authenticator app or a backup
   code. **Create account** and **Forgot password?** are on the same screen.

The app works with hosted and self-hosted Inventario servers. The Android
compatibility tests run against Inventario v0.8.0.

## License

Inventario for Android uses the [PolyForm Strict License 1.0.0](https://polyformproject.org/licenses/strict/1.0.0).
Open **About and licenses** on the connection screen or in **Settings** to read
the license and third-party notices offline. The Android v0.1.0 release linked
above was published under MIT.

## Sign in with a provider

If your server supports Android single sign-on, the sign-in screen shows
**Continue with** followed by the provider's name, such as **Continue with
Authelia**. Tap it to sign in through your browser. Then tap **Open Inventario**
to return to the app. If your Inventario account uses two-factor authentication,
enter its verification or backup code in the app before choosing an inventory.

If you see only the email and password fields on a server that offers web
single sign-on, ask your server operator whether it supports Android single
sign-on. The server and app both need to support the feature.

## Use your inventory

The app does what the web app does for your inventories and your account.
What you can change depends on
[your role](../groups-and-sharing/#members-and-roles), as on the web. Operators
can also [run the server](#run-the-server) from it.

![Three phone screens: the item list with photos, an item page that starts with its photo, and a new item filled in from a photo](../../assets/screenshots/android-phone.png)

### Find an item

**Items** opens with your list. Type in the search bar to look for a name or an
asset ID. Under it are **Filters**, your saved **Views**, and quick filters
such as **Lent out**. The button at the end of that row switches between a list
and photo tiles, and the app remembers your choice.

Tap the QR code in the search bar and point the camera at an Inventario label
to open that item or area.

Press and hold an item to select it, then tap others. You can move them, change
their status or tags, print their labels, or move them to Trash together.

On a wide screen, the items are cards with a large photo, the place, and the value.
Tap one, and the list moves to the left to show the item beside it. Close the item
to get the wide list back.

![Inventario for Android on a tablet, with the narrowed item list on the left and the open item with its photo on the right](../../assets/screenshots/android-tablet-inventory.png)

### Add an item with the camera

Tap **Scan item** and point the camera at the item, its label, or a receipt.
Take one or more photos, or choose existing photos or a PDF. If your server has
[recognition](../items/#fill-with-ai) set up, Inventario fills
in the form and marks the fields it suggested. Check them, change what is wrong,
and tap **Save**. The photos stay with the item.

If a receipt lists several products, the app shows all of them and lets you
choose which ones to add.

Without recognition, or if you tap **By hand**, you get the same form empty.
If a required field is missing, **Save** takes you to it. **Save draft** keeps
an unfinished item in **Inbox**.

### View photos and documents

Tap the photo at the top of an item to see it on the whole screen. Swipe to the
next photo or document, pinch or double-tap to zoom, and swipe down to close.
PDF and text files open in the app too. From there you can share a file, save it
to the phone, or open it in another app.

**Files** has every photo and document of the inventory, with search and
filters. Tap **Upload file** to add one. In a file's menu, choose
**Scan for items** to have its contents recognized. The results appear in
**Inbox**.

You can add photos and files without a connection. They wait on the phone, even
after you close the app, and upload when the server can be reached again. Until
then, the item and **Files** show how many are waiting, with **Try again** and
**Delete**.

### Lend, repair, and maintain

The buttons under an item's name record a loan, a repair, maintenance, a
reminder, or supplies. **Activity** shows them for the whole inventory:
**Upcoming**, **Lent out**, **In service**, **Maintenance**, and
**Warranties**. Overdue dates are red.

The menu of an item has the rest: change its status, print its label or a
report, share a link, move it to another inventory, or move it to Trash.

### Places, inbox, and settings

**Places** lists your locations and areas with their pictures and the number and
value of the items in each. Tap an area to see its items. **Inbox** has drafts, items to
review, and items found in files.

To open **Settings**, tap your picture in **Items**. On a tablet, it is in the
navigation on the left. There you can switch inventories, invite members, choose
notifications, edit tags, item types, sellers and custom fields, view reports,
print area labels, back up and restore, open Trash, and manage your account.
When you change your password there, your other devices are signed out and the
phone signs in again by itself.

### Theme and language

**Settings → Theme** makes the app light, dark, or the same as the phone. On
Android 12 and later, **Wallpaper colors** takes the colors from your
wallpaper. On Android 13 and later, **Language** sets the language of this app:
English, Czech, or Russian. On older versions the app uses the language of the
phone.

## Lock the app {#app-lock}

The app lock keeps your inventory closed when somebody else, such as a child,
has your unlocked phone in their hands.

1. Open **Settings → App lock** and tap **Set a PIN**.
2. Enter 4 to 8 digits and repeat them. Easy ones such as `1234` are refused.
3. On Android 9 and later, you can turn on **Unlock with fingerprint or face**.

The app asks for the PIN when it starts and when you come back to it after the
time in **Lock after leaving the app**: right away, 1, 5, or 15 minutes. While
the lock is on, the list of recent apps does not show your inventory. After five
wrong PINs you have to wait before the next try, and each further mistake makes
the wait longer.

If you turn on the fingerprint and somebody then adds a new fingerprint to the
phone, the app asks for the PIN until you turn the fingerprint on again.

If you forget the PIN, tap **Forgot PIN?** and sign out. This removes the PIN,
unsaved edits, and downloaded files from the phone. Your inventory on the
server does not change. Sign in again with your password.

## Run the server {#run-the-server}

**Settings → Server administration** is the back office for the people who run
the server. The sign-in screen has the same button. Sign in with an operator
account, which is separate from the account of your inventories. If the app says
that two-step verification is not set up yet, run the command it shows on the
server.

- **Tenants** lists the tenants. A platform administrator can add, edit,
  suspend, reactivate, and delete them. A tenant's page shows its users, its
  inventories, and its recognition settings.
- A user's page shows the last sign-in, the open sessions, and the inventories.
  Block, unblock, or activate the account there. The server keeps the reason you
  enter in its audit log.
- **Inventories** lists the inventories of all tenants. Open one to add or
  remove members, change their roles, or delete it.
- **Failures** lists the background tasks that did not finish. Try a task again
  or discard it.

A platform administrator can also choose **Sign in as the user** to see the app
as that user sees it. A bar at the top shows who you are signed in as and the
time left. The user's API tokens and personal data export stay closed to you.
Tap **End** to return. If photos or files are still waiting for the server, the
app asks first, because they are deleted.

The app keeps the operator's session only while it is running. After a restart,
sign in again. Signing out of your own account or changing the server ends the
operator's session too.

## Change servers or fix a connection

The Android package ID is `uk.vojt.denis.inventario`. Android installs this
version next to the APK from `android/v0.1.0`. In the new installation, connect
to your server and sign in again.

Choose **Change server** in **Settings** or on the sign-in screen. The app
keeps the previous connection until you confirm the new one. Changing servers
ends the old local session and asks you to sign in again.

- **Enter an HTTPS server address** — check the host, port, and `https://` prefix.
- **Could not reach the server** — check Wi-Fi or VPN access and try opening your
  Inventario site in the phone's browser.
- **The server certificate could not be verified** — check that your server uses
  a certificate trusted by Android and that it matches the hostname.

## Privacy {#privacy}

The Android app sends sign-in details, inventory changes, and selected
attachments to the Inventario server you configure. When you connect, it first
reads the server's public feature flags. QR labels are read on your device.
Photos for recognition go to your Inventario server, which passes them to the
recognition provider set up there. The client includes no analytics or
advertising SDK. Opening a linked document hands its address to the browser you
choose.

Session details are protected by Android Keystore. The app lock PIN stays on the
phone and is stored so that it cannot be read back. The app does not see your
fingerprint or face: Android only tells it whether they matched. Selected photos
and files are staged in app-private storage while you work with them and until the server
has them. Signing out
or switching servers removes the local session and clears files still staged for
it. When you open a downloaded file, Android grants the viewing app access
to that file. You can clear the app's local data in Android Settings.

The server operator controls server-side storage and retention. Use
**Settings → Delete account** to request deletion on the selected server, or
follow [the web account instructions](../settings-and-account/#your-profile).
Contact the server operator if an account owns inventory that has to be
transferred first. For questions about the Android client, see the
[Inventario project](https://github.com/denisvmedia/inventario).
