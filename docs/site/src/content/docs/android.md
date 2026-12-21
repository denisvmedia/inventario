---
title: Android
description: Connect a phone or tablet to your Inventario server.
---

[Download Inventario for Android](https://github.com/denisvmedia/inventario/releases/tag/android/v0.1.0)
to use your inventory on a phone or tablet with Android 8 or later.

1. Enter your server's HTTPS address, such as `https://inventory.example.org:8443`.
   A full API address ending in `/api/v1/` works too.
2. Tap **Test connection**. Check the resolved address and tap **Use this server**.
3. Sign in to your existing account and choose an inventory. If your account
   uses two-factor authentication, enter your verification or backup code.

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

**Items** searches by name or asset ID. **Places** shows locations and areas.
Tap **Scan a QR label** to open an item or area label from the current
inventory. Scan with the camera or choose an existing picture of the label.
A wide screen shows the item list and the selected item side by side.

Tap the filter above the list to select an area, item type, or status, or to
change the sort order. Group owners and admins can add or edit locations
and areas in **Places**. Deleting a place leaves its items in the inventory
without an area.

Use **Show tiles** or **Show list** next to the inventory name to switch
layouts. The app remembers your choice. Both layouts show cover photos,
with an icon for items without a photo. Tap the cover in the item details
to see a larger photo.

![Inventario for Android on a tablet, with the searchable item list on the left and the selected item and its cover photo on the right](../../assets/screenshots/android-tablet-inventory.png)

Item details show where it is stored, along with photos, files, and linked
documents. Members with edit access can add or edit items, change the area,
and attach a photo or receipt using the system pickers or camera. If an
attachment fails after the item saves, use **Try again** in the same form.

Open the item's actions menu and choose **Change status** to record a sale,
loss, or another status change. Use **Link a document** to attach an external
address, such as a document from Paperless-ngx. In **Files**, you can search
and upload files for the inventory. Choose **Rename file** from a file's menu
to change its title. The item editor can also attach an existing file.
Choose **Scan for items** from a supported file's menu and review the
results in **Inbox** after the server finishes scanning. If the scan fails or
finds no items, return to **Files** and try another photo or document. Drafts
use the server’s shared selection. If the selection changes, review the
updated selection and any drafts already created in **Inbox**.

Choose **Save draft** in the new item form to come back to it later in
**Inbox**. The inbox also shows items for review and batches from files.
Open **View Trash** in **Settings** to restore items or files. **View reports**
shows inventory totals, warranty counts, and a CSV export for insurance.
If the app reports a change while preparing the export, run the export again.

On a tablet, open **Lent out**, **In service**, **Warranties**, or
**Upcoming** from the left navigation. On a phone, find them under **More**.
Use the filters to find overdue loans and repairs, expiring warranties, and
upcoming dates. Tap a row to open the item. Loan, repair, and warranty
badges also appear in **Items**, and item details show the dates.

Use **Open in browser** from these sections to manage the records on your
server. Your list refreshes when you return to the app. For maintenance,
sharing, and other web tools, open **More inventory
tools** in **Settings**. Choose **Open full item page on web** from the item
actions to edit additional fields.

If saving a new item is interrupted, tap **Try again** to confirm the save
before making more edits.

Viewers can browse items and open attachments.

## Change servers or fix a connection

The Android package ID is now `uk.vojt.denis.inventario`. If you installed the
APK from `android/v0.1.0`, Android installs this version separately. In the
new installation, connect to your existing server and sign in again.

Choose **Change server** in **Settings** or on the sign-in screen. The app
keeps the previous connection until you confirm the new one. Changing servers
ends the old local session and asks you to sign in again.

- **Invalid address** — check the host, port, and `https://` prefix.
- **Connection failed** — check Wi-Fi or VPN access and try opening your
  Inventario site in the phone's browser.
- **Certificate rejected** — check that your server uses a certificate trusted
  by Android and that it matches the hostname.
- **Unexpected response** — check that the address leads to Inventario's API.

## Privacy {#privacy}

The Android app sends sign-in details, inventory changes, and selected
attachments to the Inventario server you configure. The connection test reads
public feature flags. QR labels are read on your device. The client includes
no analytics or advertising SDK. Opening a linked document hands its address
to the browser you choose.

Session details are protected by Android Keystore. Selected photos and files
are staged in app-private storage while you work with them. Signing out or
switching servers removes the local session and clears files still staged
for it. When you open a downloaded file, Android grants the viewing app access
to that file. You can clear the app's local data in Android Settings.

The server operator controls server-side storage and retention. Use
**Settings → Delete account** to request deletion on the selected server, or
follow [the web account instructions](../settings-and-account/#your-profile).
Contact the server operator if an account owns inventory that has to be
transferred first. For questions about the Android client, see the
[Inventario project](https://github.com/denisvmedia/inventario).
