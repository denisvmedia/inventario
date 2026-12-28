---
title: Inventario Admin for iPhone and iPad
description: Manage tenants, users, inventories and failed tasks on your Inventario server.
---

**Inventario Admin** is for server operators. For your own inventory, use
[Inventario](../ios/). Both apps can be on the same device. Open the Admin
invitation in TestFlight and tap **Install**. You need iOS or iPadOS 26 or
later and an Inventario server running v0.10.0 or later.

## Sign in

1. Enter the HTTPS address of the server and tap **Connect**. For a server on
   your own network, allow local network access for Inventario Admin. See
   [connection problems](../ios/#change-servers-or-fix-a-connection).
2. Enter your operator email and password and tap **Sign in**. An inventory
   account cannot open the administration. Enter your authenticator code if
   asked. If the server requires two-step verification and you have yet to
   set it up, run the command shown on the screen on the server.

Tap your initials to see your role, last sign-in and settings.

## What you can do

- In **Tenants**, search for a tenant and open **Users** to find someone by
  name or email. Check their last sign-in, session count and memberships.
  **Block** signs a user out everywhere and keeps their data. Enter the
  reason for the server log.
- In **Inventories**, open an inventory to see its tenant, currency and
  members. You can add a member, change a role or remove access.
- In **Failures**, filter by tenant or kind and open a task to read the
  error. Tap **Try again** if the task can run again.

![The tenant page in Inventario Admin on iPhone, with users, inventories and recognition settings](../../assets/screenshots/ios-admin-tenant.png)

A platform administrator can create or edit tenants, change recognition
providers and discard failures. **Discard older** shows how many failures
precede the chosen date in UTC. Discarding is permanent. **Suspend tenant**
signs everyone in that tenant out and keeps their data. **Reactivate tenant**
allows new sign-ins. Deleting a tenant removes its users, inventories and
files permanently and requires typing its slug. Support agents cannot make
these changes or sign in as users.

## See the app as a user does

On an active user's page, a platform administrator can tap **Sign in as the
user** and confirm. This is unavailable for system administrators. Changes
are real and the server logs your actions. The strip at the top shows the
user and time remaining. Tap **End** to return to the same user page. Wait
for uploads to finish first. Ending the session removes pending files. When
time runs out the session ends automatically.

During this session you cannot change servers, sign out as the user, delete
the account, manage access tokens or provider connections, or request a copy
of personal data.

## Stay signed in

Tap your initials and choose **App lock → Set a PIN**. The app stores your
current session so you can reopen it with the PIN. You can also enable Face ID
or Touch ID. Turning off the lock removes the saved session. You stay signed
in until the app closes. **Sign out** and changing servers remove the lock.

## Privacy

The app contains no analytics or advertising code. It sends your sign-in
details and actions to your server. It keeps the address in the device
Keychain and saves the operator session there only while the lock is on.
A user's temporary session stays in memory and is never renewed. Its local
files are kept separate and cleared when the session ends. If you use
recognition, the server sends photos to its configured provider. To delete
your own inventory account, use [Inventario](../ios/#privacy).
