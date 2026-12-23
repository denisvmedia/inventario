---
title: Inventario Admin for Android
description: Run your Inventario server from an Android phone or tablet.
---

**Inventario Admin** is the back office of a server as an Android app. It is for
the people who run the server. To use an inventory, install
[the Inventario app](../android/) instead. Both can be on the same phone.

The app needs Android 8 or later. Download the file whose name starts with
`inventario-admin` and ends with `-testing.apk` from an
[Android release](https://github.com/denisvmedia/inventario/releases?q=android)
newer than `android/v0.1.0`.

## Sign in

1. Enter the address of your server and tap **Connect**.
2. Sign in with an operator account and, if you set it up, the code from your
   authenticator app. The accounts of the inventories do not work here.

`inventario backoffice bootstrap` creates an operator account on the server, as
[DEPLOYMENT.md](https://github.com/denisvmedia/inventario/blob/master/DEPLOYMENT.md) describes.
If the app says that two-step verification is not set up yet, run the command it
shows on the server.

## What you can do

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

A support agent sees the same pages but cannot change tenants, discard tasks, or
sign in as a user.

## See the app as a user does

On a user's page, a platform administrator can choose **Sign in as the user**.
The inventory app opens as that user sees it. A bar at the top shows who you are
signed in as and the time left. The user's API tokens and personal data export
stay closed to you.

Tap **End** to return to the user's page. If photos or files are still waiting
for the server, the app asks first, because they are deleted.

## Stay signed in {#stay-signed-in}

Without the app lock, the app keeps your session only while it is running, and
you sign in again after it closes.

Turn on **Settings → App lock** to stay signed in. The app then asks for its own
PIN, a fingerprint, or a face when it starts and when you come back to it. It
works as in [the Inventario app](../android/#app-lock). If you forget the PIN,
tap **Forgot PIN?** and sign out.

Turning the lock off removes the stored session. Signing out and changing the
server end the session on the server too, if it can be reached.

## Privacy {#privacy}

Inventario Admin sends your sign-in details and your changes to the server you
configure, and to nobody else. It includes no analytics or advertising SDK. A
stored session is protected by Android Keystore. The rest is as in
[the Inventario app](../android/#privacy).
