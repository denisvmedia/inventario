# Inventario for Android

Inventario for Android runs on phones and tablets with Android 8 or later. It
connects to an existing Inventario account on a hosted or self-hosted server.
The app and server have independent releases.

This project builds two apps from the same code:

- **Inventario** (`inventory`) is for the inventories of an account. It has
  nothing about running a server.
- **Inventario Admin** (`admin`) is the back office for the people who run a
  server. See [Inventario Admin](#inventario-admin).

## License

Inventario for Android is distributed under the
[PolyForm Strict License 1.0.0](LICENSE) (`PolyForm-Strict-1.0.0`). To read the
license and [third-party notices](THIRD_PARTY_NOTICES) offline, open **About and
licenses** on the connection screen or in **Settings**.

The [Android v0.1.0 release](https://github.com/denisvmedia/inventario/releases/tag/android/v0.1.0)
was published under MIT. The server and web app use the repository's [MIT
License](../../LICENSE). The Gradle wrapper is distributed under Apache 2.0.

## Connect a device

1. Open the app and enter the address you use in your browser, such as
   `inventory.example.org`. You can also paste an API address such as
   `https://inventory.example.org:8443/api/v1/`.
2. Tap **Connect**. The app checks that Inventario answers there by reading the
   server's public feature flags.
3. Sign in with your server credentials, enter a two-factor code if required,
   and select an inventory.

If the server supports Android single sign-on, choose **Continue with** your
provider. Complete sign-in in the browser and tap **Open Inventario**. Enter
your Inventario two-factor code in the app if prompted.

## What the app covers

The app covers what the web app does for an inventory and an account.

- **Items**: search, filters, saved views, a list or photo tiles, and actions on
  several items at once. **Scan item** takes photos of an item or a receipt and
  fills in the form when the server has recognition set up. The same camera
  opens Inventario labels.
- **Item page**: photos and documents open on the whole screen inside the app,
  with zoom and swiping between files. Loans, repairs, maintenance, reminders,
  supplies, share links, labels, and history are on the same page.
- **Places**, **Activity**, **Files**, and **Inbox**: locations and areas,
  dates and overdue records, all attachments, drafts and items to review.
- **Account picture** on every tab: other inventories, a new one, an invitation,
  and the settings.
- **Settings**: members and invitations, notifications, tags, item types,
  sellers, custom fields, reports, area labels, backups, Trash, inventory
  settings, and the account with two-step sign-in and devices.
- **App lock**: an optional PIN of the app itself, with a fingerprint or face on
  Android 9 and later.

The controls follow the member's role. See the [user guide](https://denisvmedia.github.io/inventario/edge/android/)
for the steps and the [screenshot gallery](screenshots/README.md) for the
phone and tablet layouts in both themes.

To switch servers, use **Change server** on the sign-in screen or **Server**
under **Settings**. Once confirmed, the change cancels the requests to the previous
server and ends the session there too, if it can be reached. Sign in again on the
selected server.

## Inventario Admin

Inventario Admin covers the web's back office: tenants, their users and
inventories, recognition settings, and failed background tasks. It signs in with
an operator account and has a package ID and an icon of its own, so it installs
next to the inventory app. A platform administrator can choose **Sign in as the
user** to see the inventory app as that user does. That session is only in
memory and ends when the server says so.

The operator's session is stored only while the app lock is on. Without a PIN,
the operator signs in again after the app closes. The
[operator guide](https://denisvmedia.github.io/inventario/edge/android-admin/)
has the steps.

## Server compatibility and troubleshooting

The Android smoke test runs against Inventario v0.8.0. When a shared API path
changes, CI checks the affected API definitions and runs the same smoke test
against a build from that change. `apps/parity/tools/route_ci.py` decides which
changes these are.

- If the app cannot connect, open the same address in the phone's browser.
  Confirm the port, Wi-Fi or VPN access, and reverse proxy routing to Inventario.
- If the certificate cannot be verified, use a certificate trusted by Android
  that matches the server hostname.
- If the response is unexpected, make sure the address points to Inventario
  rather than a sign-in gateway or a different service.
- If edit controls are absent, check your role in the current inventory.
  Viewers can browse items and open their attachments.

## Build and test

Use JDK 17, the Android SDK for API 36, and Android Build Tools 36.0.0. From
`apps/android` run:

```bash
./gradlew testInventoryDebugUnitTest testAdminDebugUnitTest \
  lintInventoryDebug lintAdminDebug assembleDebug
./gradlew assembleInventoryDebugAndroidTest assembleAdminDebugAndroidTest
```

The first command produces `app/build/outputs/apk/inventory/debug/app-inventory-debug.apk`
and `app/build/outputs/apk/admin/debug/app-admin-debug.apk`. The testing APKs use
separate application IDs that end in `.debug` and permit local
cleartext connections to the emulator's host. Use a fresh install if a testing
APK was signed with a different development key.

For the emulator smoke test, outside the emulator run the fixture launcher
`tools/start-smoke-server.sh /path/to/inventario`. It binds an isolated memory
database to loopback port 33450 and seeds only that database. On an Android 16
emulator, install the APK of an app and the APK with its tests, then run the
tests of the inventory app or of the admin app:

```bash
adb shell am instrument -w -e server http://10.0.2.2:33450 \
  uk.vojt.denis.inventario.debug.test/androidx.test.runner.AndroidJUnitRunner
adb shell am instrument -w -e server http://10.0.2.2:33450 \
  uk.vojt.denis.inventario.admin.debug.test/androidx.test.runner.AndroidJUnitRunner
```

The smoke test of the inventory app adds an item, attaches a photo from the system picker, and checks
both through the server. It pulls to refresh a changed area, opens the photo
viewer, switches to another inventory and back, and opens the item as a viewer in
the tablet layout. It also checks that the tile layout survives activity
recreation and that the activity, places, and settings pages open. Another test
zooms photos and a PDF page with two fingers, and a third one sends the server
what the settings of an inventory send. The smoke test of the admin app signs in
as a seeded operator, finds a user of a tenant, opens the inventory app as that
user, and comes back to the same page.

`AccountPagesTest` and `InventoryPagesTest` bring their own mock server, so they
need no `-e server`. They check what the pages send, what they say when the server
refuses something, and that the backup codes stay on the screen until they are
saved. `HeicTest` needs no server either. It adds photos in formats that the server
refuses.

Every feature of the apps is listed in [`apps/parity`](../parity/README.md),
which also says what the Apple apps have. After adding or removing a feature, a
screen, or a server call, run `python3 apps/parity/tools/parity.py check` from
the root of the repository. It prints the entry to add.

A rule that both apps follow, such as the parameters of a list or the check of a
form field, is tested with the cases in
[`apps/parity/vectors`](../parity/README.md#shared-vectors), which
`ParityVectorsTest` runs.

`app/src/main` has the code of both apps, including the whole inventory UI,
because the admin app opens it as a user. `app/src/inventory` and
`app/src/admin` have what belongs to one app. Keep the administration and links
to it out of `app/src/main`, so that the inventory app does not show them.

## Release Android

The application IDs are `uk.vojt.denis.inventario` and
`uk.vojt.denis.inventario.admin`. The inventory app installs separately
from the APK published with `android/v0.1.0`. Connect to the same server and
sign in again in the new installation. Both apps have the same version and are
released together.

Update `versionName` and increment the Android `versionCode` in
[`version.properties`](version.properties). Merge with Android checks
passing, then tag the verified commit with `android/v<versionName>`. The
first release uses `android/v0.1.0`. Backend tags such as `v0.8.0` and Apple
tags such as `apple/v1.0.0` have their own version sequences.

The Android workflow builds a testing APK and an unsigned Android App Bundle of
each app, attaches the files to the Android GitHub Release, and leaves the
repository's latest backend release in place. Build the bundles locally with
`./gradlew bundleRelease`. For Google Play, each app is a listing of its own:
sign its bundle with the upload key, use Play App Signing, and complete the
store listing, Data safety, and other app content declarations in Play Console. The Android workflow
publishes GitHub assets.

- [Google Play target API level requirements](https://support.google.com/googleplay/android-developer/answer/11926878)
- [Android App Bundles and Play App Signing](https://developer.android.com/studio/publish/app-signing)
- [Android large screen quality guidelines](https://developer.android.com/docs/quality-guidelines/large-screen-app-quality)
- [Android photo picker](https://developer.android.com/training/data-storage/shared/photo-picker)

[Android user guide and privacy policy](https://denisvmedia.github.io/inventario/edge/android/#privacy)
