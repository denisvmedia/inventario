# Inventario for Android

Inventario for Android runs on phones and tablets with Android 8 or later. It
connects to an existing Inventario account on a hosted or self-hosted server.
The app and server have independent releases.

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

The app covers what the web app does for an inventory and an account. Running
the server (`/admin` and `/backoffice`) stays on the web.

- **Items**: search, filters, saved views, a list or photo tiles, and actions on
  several items at once. **Scan item** takes photos of an item or a receipt and
  fills in the form when the server has recognition set up. The QR button opens
  Inventario labels.
- **Item page**: photos and documents open on the whole screen inside the app,
  with zoom and swiping between files. Loans, repairs, maintenance, reminders,
  supplies, share links, labels, and history are on the same page.
- **Places**, **Activity**, **Files**, and **Inbox**: locations and areas,
  dates and overdue records, all attachments, drafts and items to review.
- **Settings**: members and invitations, notifications, tags, item types,
  sellers, custom fields, reports, area labels, backups, Trash, inventory
  settings, and the account with two-step sign-in and devices.
- **App lock**: an optional PIN of the app itself, with a fingerprint or face on
  Android 9 and later.

The controls follow the member's role. See the [user guide](https://denisvmedia.github.io/inventario/edge/android/)
for the steps and the [screenshot gallery](screenshots/README.md) for the
phone and tablet layouts in both themes.

To switch servers, use **Change server** on the sign-in screen or under
**Settings**. Once confirmed, the change ends the previous local session and
cancels its requests. Sign in again on the selected server.

## Server compatibility and troubleshooting

The Android smoke test runs against Inventario v0.8.0. When a shared API path
changes, CI checks the affected API definitions and runs the same smoke test
against a build from that change.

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
./gradlew testDebugUnitTest lintDebug assembleDebug
./gradlew assembleDebugAndroidTest
```

The first command produces `app/build/outputs/apk/debug/app-debug.apk`. The
testing APK uses the separate `.debug` application ID and permits local
cleartext connections to the emulator's host. Use a fresh install if a testing
APK was signed with a different development key.

For the emulator smoke test, outside the emulator run the fixture launcher
`tools/start-smoke-server.sh /path/to/inventario`. It binds an isolated memory
database to loopback port 33450 and seeds only that database. On an Android 16
emulator, install the two APKs, then run:

```bash
adb shell am instrument -w -e server http://10.0.2.2:33450 \
  uk.vojt.denis.inventario.debug.test/androidx.test.runner.AndroidJUnitRunner
```

The smoke test adds an item, attaches a photo from the system picker, and checks
both through the server. It pulls to refresh a changed area, opens the photo
viewer, and opens the item as a viewer in the tablet layout. It also checks that
the tile layout survives activity recreation and that the activity, places, and
settings pages open.

## Release Android

The application ID is `uk.vojt.denis.inventario`. The app installs separately
from the APK published with `android/v0.1.0`. Connect to the same server and
sign in again in the new installation.

Update `versionName` and increment the Android `versionCode` in
[`version.properties`](version.properties). Merge with Android checks
passing, then tag the verified commit with `android/v<versionName>`. The
first release uses `android/v0.1.0`. Backend tags such as `v0.8.0` and Apple
tags such as `apple/v1.0.0` have their own version sequences.

The Android workflow builds a testing APK and an unsigned Android App Bundle,
attaches both files to the Android GitHub Release, and leaves the
repository's latest backend release in place. Build the bundle locally with
`./gradlew bundleRelease`. For Google Play, sign the bundle with the app's
upload key, use Play App Signing, and complete the store listing, Data safety,
and other app content declarations in Play Console. The Android workflow
publishes GitHub assets.

- [Google Play target API level requirements](https://support.google.com/googleplay/android-developer/answer/11926878)
- [Android App Bundles and Play App Signing](https://developer.android.com/studio/publish/app-signing)
- [Android large screen quality guidelines](https://developer.android.com/docs/quality-guidelines/large-screen-app-quality)
- [Android photo picker](https://developer.android.com/training/data-storage/shared/photo-picker)

[Android user guide and privacy policy](https://denisvmedia.github.io/inventario/edge/android/#privacy)
