---
title: Android
description: Use your whole inventory from an Android phone or tablet.
---

Use your inventory on a phone or tablet with Android 8 or later. Open the newest
[Android release](https://github.com/denisvmedia/inventario/releases?q=android)
and download the file whose name starts with `inventario-v` and ends with
`-testing.apk`.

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
the license and third-party notices offline. The first release,
[Android v0.1.0](https://github.com/denisvmedia/inventario/releases/tag/android/v0.1.0),
was published under MIT.

## Sign in with a provider

If your server supports Android single sign-on, the sign-in screen shows
**Continue with** followed by the provider's name, such as **Continue with
Authelia**. Tap it to sign in through your browser. Then tap **Open Inventario**
to return to the app. If your Inventario account uses two-factor authentication,
enter its verification or backup code in the app before choosing an inventory.

If you see only the email and password fields on a server that offers web
single sign-on, ask your server operator whether it supports Android single
sign-on. The server and app both need to support the feature.

To use a provider with the account you already have, open **Settings**, tap your
name, and choose **Connected accounts**. Tap **Connect** next to the provider,
sign in through your browser, and tap **Open Inventario**. The provider can know
you under another email address. **Disconnect** is on the same page. Connecting
from the app needs a server newer than Inventario v0.9.0. On an older one, use
[the web page](../settings-and-account/#connected-accounts).

## Use your inventory

The app does what the web app does for your inventories and your account.
What you can change depends on
[your role](../groups-and-sharing/#members-and-roles), as on the web.

![Three phone screens: the item list with photos, an item page that starts with its photo, and a new item filled in from a photo](../../assets/screenshots/android-phone.png)

### Find an item

**Items** opens with your list. Type in the search bar to look for a name or an
asset ID. Under it are **Filters**, your saved **Views**, and quick filters
such as **Lent out**. The search bar stays at the top while you scroll, and so
do the filters you choose, with **Reset** beside them. Tapping **Items** again also takes you back to the
full list. The menu with three dots switches between a list and photo tiles, and
the app remembers your choice.

The list has the items you use now. Items that are sold, lost, given away, or no
longer in use for another reason are in the **Archive**. Open it from the row at
the end of the list or from the menu with three dots. To see them and your
drafts in the same list, open **Filters** and turn on **Archive and drafts**.

To open an item or area by its Inventario label, tap **Scan item**, point the
camera at the label, and tap **Open the labeled item**. If you switch to
**QR label** under the shutter, the label opens by itself. If you can only view
the inventory, tap the QR code in the search bar.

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
A zoomed photo moves in every direction under your finger. PDF and text files
open in the app too. From there you can share a file, save it
to the device, or open it in another app.

To photograph a receipt, a warranty card, or a manual, tap **Add** on the item
and choose **Photograph a document**. The picture goes to the documents instead
of the photos of the item.

**Files** has every photo and document of the inventory. Search by the title, or
by the name of the item or place a file belongs to. Below the search bar, choose
photos or documents, or filter by **Tags**. The name of the item or place is
under each file: tap it to open that item or place. The search by item and place
needs a server newer than Inventario v0.10.0.

Tap **Upload file** to add a file. In a file's menu, choose
**Scan for items** to have its contents recognized. The results appear in
**Inbox**.

Many phones store photos as HEIC, which the server does not take. The app turns
such a photo into a JPEG of the same size when you add it, as it does with AVIF
and other formats that the device can open. The date stays in the photo. The place
where it was taken stays too, as in any photo, unless the app that you choose it
from removes it. Android's photo picker does. If the device cannot open a photo,
the app says so at once. Save the photo as JPEG then, and add it again. Reading
HEIC needs Android 9 or later. A very large photo can become smaller when the
device has too little memory for it.

You can add photos and files without a connection. They wait on the device, even
after you close the app, and upload when the server can be reached again. Until
then, the item and **Files** show how many are waiting, with **Try again** and
**Delete**. When the server answers with an error, the open app tries a photo or
file again by itself three times over about 10 minutes. After that, the file waits
until you tap **Try again**, start the app again, or sign in again. If the server
does not take files of that type, the app says **The server does not accept this
file**. The page about files lists [what you can
upload](../files-and-photos/#file-types-you-can-upload).

When your session ends, the sign-in page says so and shows how many files wait on
the device. They upload after you sign in to the same account.

If another account signs in on the device before these files are uploaded, the
app asks whether to delete them and says how many there are. Tap **Cancel** to keep
them, and sign in with the account they belong to. **Delete and sign in** goes
on without them.

### Lend, repair, and maintain

The buttons under an item's name record a loan, a repair, maintenance, a
reminder, or supplies. **Activity** shows them for the whole inventory:
**Upcoming**, **Lent out**, **In service**, **Maintenance**, and
**Warranties**. Overdue dates are red.

The menu of an item has the rest: change its status, print its label or a
report, share a link, move it to another inventory, or move it to Trash.

### Places, inbox, and settings

**Places** lists your locations and areas with their pictures and the number and
value of the items in each. Tap one to open its page with its **Items** and
**Files**, and with the **Areas** of a location. On **Files**, tap **Add files**
to keep a photo, a plan, or a contract with the place. **Add** creates an area
or a location.

If you have only one location, **Places** shows its areas as large tiles. Tap the
name of the location at the top to open its page.

**Inbox** has drafts, items to review, and items found in files.

To switch to another inventory, tap your picture at the top of the screen and
choose one. The picture is on every tab, and the other inventory opens on the
same tab. The menu also adds a new inventory and joins one with an invitation.

**Settings** is in the same menu. If you have only one inventory, your picture
opens **Settings** at once. On a tablet, both are in the navigation on the left.
In **Settings** you can invite members, choose notifications, edit tags, item
types, sellers and custom fields, view reports, print area labels, back up and
restore, open Trash, and manage your account.

Under **Custom fields**, edit a saved choice in its row. Use the arrows
to move it up or down. Its items and defaults follow it even if you also
rename it. Enter new names under **Add choices**, one per line. Each name
must be unique. Deleting a choice and adding its name again creates a new
choice. If items still use the old one, review the count before confirming
that those items will lose the value.

An invitation lets one person join and works for 24 hours. **Members** shows
until when. The emails that you choose under **Notifications** are the same for
all your inventories. For warranties, maintenance, and loans you can say how many
days before the date the server writes, for a loan at most 60. Leave the field
blank to let the server decide.

**Inventory settings** has the name of the inventory, its currency, and the
sections it shows. **Remove unused types** on the page of the collection set
names the item types and custom fields that nothing uses before it deletes them.
To delete an inventory, type its name and your password. An account that signs in
through another service has to set a password first.

When you change your password there, every device is signed out and your access
tokens stop working. The device in your hands signs in again by itself. With
two-step sign-in, it asks for a code. Turning two-step sign-in off does the same
to your devices and tokens, and the device signs in again by itself.
The server asks for your password first, so an account that signs in through
another service has to set one with **Change password** before that.
The app shows the backup codes of two-step sign-in once, so it asks whether you
saved them before you leave the page. A new access token is shown once too, and
the app asks before you leave without copying it.

When you set up two-step sign-in, TalkBack identifies the authenticator
QR code by name. Its description does not include the setup link or key.

### Theme and language

**Settings → Theme** makes the app light, dark, or the same as the device. On
Android 12 and later, **Wallpaper colors** takes the colors from your
wallpaper. On Android 13 and later, **Language** sets the language of this app:
English, Czech, or Russian. On older versions the app uses the language of the
device.

## Lock the app {#app-lock}

The app lock keeps your inventory closed when somebody else, such as a child,
has your unlocked device in their hands.

1. Open **Settings → App lock** and tap **Set a PIN**.
2. Enter 4 to 8 digits and repeat them. Easy ones such as `1234` are refused.
3. On Android 9 and later, you can turn on **Unlock with fingerprint or face**.

The app asks for the PIN when it starts and when you come back to it after the
time in **Lock after leaving the app**: right away, 1, 5, or 15 minutes. While
the lock is on, the list of recent apps does not show your inventory. After five
wrong PINs you have to wait before the next try, and each further mistake makes
the wait longer.

If you turn on the fingerprint and somebody then adds a new fingerprint to the
device, the app asks for the PIN until you turn the fingerprint on again.

If you forget the PIN, tap **Forgot PIN?** and sign out. This removes the PIN,
unsaved edits, and downloaded files from the device. Your inventory on the
server does not change. Sign in again with your password.

## Change servers or fix a connection

The Android package ID is `uk.vojt.denis.inventario`. Android installs this
version next to the APK from `android/v0.1.0`. In the new installation, connect
to your server and sign in again.

The testing APKs of each release are signed with a temporary key, so Android does
not install one over another. Remove the app before you install a later one, and
sign in again. Your inventory stays on the server. Photos and files that wait for
their upload are only on the device, so let them finish first.

Tap **Settings → Server**, or **Change server** on the sign-in screen. The app
keeps the previous connection until you confirm the new one. The change ends the
session on the previous server too, if it can be reached, and you sign in again.

- **Enter an HTTPS server address** — check the host, port, and `https://` prefix.
- **Could not reach the server** — check Wi-Fi or VPN access and try opening your
  Inventario site in the browser of the device.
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
device and is stored so that it cannot be read back. The app does not see your
fingerprint or face: Android only tells it whether they matched. Selected photos
and files are staged in app-private storage while you work with them and until the server
has them. Signing out
or switching servers removes the local session and clears files still staged for
it. When you open a downloaded file, Android grants the viewing app access
to that file. You can clear the app's local data in Android Settings.

The server operator controls server-side storage and retention. Use
**Settings → Delete account** to delete your account on the selected server, or
follow [the web account instructions](../settings-and-account/#your-profile).
The server deletes it at once, together with every inventory in which you are
the only member, and this cannot be undone. To keep a copy, open **Copy of my
data** there and save the copy first, because the server deletes it with the
account. The app asks for your password only if your account has one. If you are
the only owner of an inventory with other members, make somebody else an owner
first. For questions about the Android client, see the
[Inventario project](https://github.com/denisvmedia/inventario).
