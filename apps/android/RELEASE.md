# Inventario for Android

The app is rebuilt around the phone. It covers what the web app does for your inventories and your account.

- **Items** gives the screen to your things. The search bar stays at the top, and rows and photo tiles are denser. Items you no longer have are in the **Archive**.
- **Scan item** opens the camera. Point it at an item, its label, or a receipt, and Inventario fills in the form if recognition is set up on your server.
- Photos open on the whole screen. Swipe to the next one, zoom, and swipe down to close. PDF and text files open in the app too.
- Every location and area has a page of its own with its items and files.
- **Files** finds a file by its title or by the item or place it belongs to.
- Photos and files that you add without a connection wait on the phone and upload later.
- Loans, repairs, maintenance, reminders, supplies, share links, labels, history, and actions on several items are now in the app.
- **Settings** has members and invitations, notifications, tags, item types, sellers, custom fields, reports, backups, and your account.
- Tap your picture on any tab to switch to another inventory.
- **App lock** asks for a PIN, fingerprint, or face, so that somebody holding your unlocked phone cannot open your inventory.
- Sign in with your provider, such as Google or your own, if your server supports it for Android.
- Choose a light or dark theme and the language of the app.
- Tablets and phones on their side use the full width.
- Connecting to a server takes one button.

**Inventario Admin** is a separate app for the people who run a server. It has the tenants, users, and failed tasks of the back office. To use an inventory you do not need it. Its files start with `inventario-admin`, and it installs next to the inventory app.

## Server version

The app works with Inventario v0.8.0 and later. Some things need a newer server:

- signing in with a provider: v0.9.0;
- connecting a provider to your account in the app: v0.10.0;
- finding a file by its item or place, and changing the category of a file: v0.11.0.

## Install

Use a testing APK to try this version: `inventario-v0.2.0-testing.apk` for your inventory, `inventario-admin-v0.2.0-testing.apk` for the back office. The package ID has changed, so Android installs the app next to the APK published with `android/v0.1.0`. Open the new installation, connect to your server, and sign in to see your inventory. After that you can remove the old app.

The testing APKs of each release are signed with a temporary key. Android does not install one over another, so remove the app before you install a later testing APK. Your inventory is on the server and stays there. Files that wait for their upload are only on the phone, so let them finish first.

The unsigned Android App Bundles are provided for maintainers to sign with an upload key before submitting to Google Play. Their package IDs are `uk.vojt.denis.inventario` and `uk.vojt.denis.inventario.admin`; those of the testing APKs end in `.debug`.

Inventario for Android is distributed under the PolyForm Strict License 1.0.0. Open **About and licenses** on the connection screen or in **Settings** to read the bundled terms and third-party notices.

[Android guide](https://denisvmedia.github.io/inventario/edge/android/), [Inventario Admin guide](https://denisvmedia.github.io/inventario/edge/android-admin/)
