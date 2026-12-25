# Changelog

All notable changes to Inventario are recorded here, newest first. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions
follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

This file is the source of truth for release notes: the release workflow reads
the section matching the tag and publishes it as the GitHub Release body.
Changes for the people who run the server are under **Operators**, the last
heading of each release. See [CONTRIBUTING.md](CONTRIBUTING.md#changelog) for
when to add an entry and where it goes. Entries for the next release wait in
[`changelog.d/`](changelog.d/README.md) until it is cut, so `[Unreleased]`
stays empty.

## [Unreleased]

## [0.12.0] - 2026-12-25

### Changed

- In the Android app, the search bar of Items and Files stays at the top while the
  list scrolls under it
  ([#3511](https://github.com/denisvmedia/inventario/pull/3511)).

### Fixed

- Changing the role of a person who is no longer in the group, or removing them,
  says so and shows the current members. The API answers with 404 and the code
  `group.member_not_found`. Before, it was an internal server error
  ([#3520](https://github.com/denisvmedia/inventario/pull/3520)).
- A group with several members keeps an owner when one owner leaves while the
  account of the other one is being deleted. The deletion stops and asks to make
  someone else an owner first
  ([#3520](https://github.com/denisvmedia/inventario/pull/3520)).
- The lists of sessions and sign-ins, on the web and in the Android app, name
  Chrome, Firefox and Edge on an iPhone or iPad, and Edge on Android. Before,
  they called them Safari, or Chrome for Edge on Android
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- In the Android app, the **Members** screen says why a change of a role failed
  ([#3520](https://github.com/denisvmedia/inventario/pull/3520)).
- In the Android app, a search in Files that starts in the middle of the list shows
  its results from the top
  ([#3511](https://github.com/denisvmedia/inventario/pull/3511)).
- In the Android app, backups and the copy of your data download from a server
  whose address has a path, such as `https://home.example/inventory`
  ([#3519](https://github.com/denisvmedia/inventario/pull/3519)).
- In the Android app, a download whose link the server no longer accepts gets a
  new link instead of failing
  ([#3519](https://github.com/denisvmedia/inventario/pull/3519)).
- The Android app repeats a request, and goes on with an upload, only for the
  account that started it
  ([#3519](https://github.com/denisvmedia/inventario/pull/3519)).
- After you change your password in the Android app, you stay signed in on the
  phone even if the app was renewing the session at that moment
  ([#3519](https://github.com/denisvmedia/inventario/pull/3519)).
- The Android app no longer signs you out when the server asks it to slow down
  ([#3519](https://github.com/denisvmedia/inventario/pull/3519)).
- When you sign in to the Android app with another account while files of the
  account before are not on the server yet, the app says how many it would
  delete, and you can cancel
  ([#3519](https://github.com/denisvmedia/inventario/pull/3519)).
- Files that wait in the Android app upload by themselves after you sign in
  again, also when the session ended because the server was restarting
  ([#3519](https://github.com/denisvmedia/inventario/pull/3519)).
- When the server answers an upload with an error, for example during a restart,
  the Android app tries the photo or file again by itself a few times, and it
  does not send a file twice
  ([#3519](https://github.com/denisvmedia/inventario/pull/3519)).
- When the session has ended, the sign-in page of the Android app says so and
  shows how many files wait on the phone. They upload right after you sign in to
  the same account
  ([#3519](https://github.com/denisvmedia/inventario/pull/3519)).
- After you add photos or documents at the bottom of an item's page in the
  Android app, a line there shows that they are uploading or not uploaded yet.
  Tap it to see the details
  ([#3519](https://github.com/denisvmedia/inventario/pull/3519)).
- When you add files from the middle of the list of files in the Android app, on
  the page of a place or in **Files**, the list goes to the top, where the app
  shows the upload
  ([#3519](https://github.com/denisvmedia/inventario/pull/3519)).
- When the server asks the Android app to slow down, waiting files stay on the
  phone and upload by themselves a little later
  ([#3519](https://github.com/denisvmedia/inventario/pull/3519)).
- The Android app says how many files are not on the server yet before you
  delete your account, or sign out where you choose an inventory
  ([#3519](https://github.com/denisvmedia/inventario/pull/3519)).
- In the Android app, a number in a custom field can be typed or pasted
  with spaces between the thousands (`1 200`). Before, the form accepted it and
  the server refused the item. Prices and other amounts also take the narrow
  spaces that some keyboards and web pages use
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- The Android app refuses an invitation link with another port than the address
  of its server, because it belongs to another server on that host. The form for
  a new account also says when a link is no invitation from the server. Before,
  it created the account without the invitation
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- A file with a very long name keeps its extension when the Android app uploads
  it ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- An empty custom money field in a draft from the web no longer stops the Android
  app from saving the item
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- The Android app reads the custom fields of a draft that was saved on the web.
  Before, it showed their stored form instead of the values, and the draft could
  not be turned into an item
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- When an item is marked as sold in the Android app, a sale price that is not a
  number has a message under it
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- The Android app drops a space from a price or another number only when it
  separates thousands. Before, it saved a price of `10 20` as 1020
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- The Android app shows an error under a custom number or amount with more digits
  than the server stores, and under a currency that does not have three letters.
  Before, the server refused such a number, and **Save** did nothing without a
  currency
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- An item with a custom amount below zero can be saved in the Android app
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- The form of the Android app shows a custom amount of ten million or more with
  all its digits. Before, it showed `1.23456785E7`
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- The Android app no longer reads `1,234` as 1.234 in the price of a draft from
  the web, where it can also mean 1234. The text stays, with an error under it,
  until somebody corrects it
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- In the Android app, the default value of a custom number or amount can be below
  zero. Before, the form refused it
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- The Android app shows an error under a custom text or web address that is
  longer than the server allows. Before, the server refused the item
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- While you type in a form of the Android app, a text that can still become valid
  is not marked as wrong. The error shows when you leave the field or tap
  **Save**. Before, a web address or a currency had an error from its first
  letter
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- The Android app shows an error under a web address that the server refuses,
  such as `https:/shop.example` with one slash. Before, the form accepted it and
  the server refused the item
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- When an invitation link changes while the Android app still checks the one
  before it, the app checks the new link, too. Before, **Join** could stay
  disabled ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- A form at the bottom of the screen stays open in the Android apps while it
  saves. Before, a swipe, a tap beside it or **Back** hid it, the page took no
  taps until the server answered, and nobody saw the error when saving failed
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- The Android app says so when it cannot move the items of a deleted type to
  another type
  ([#3518](https://github.com/denisvmedia/inventario/pull/3518)).
- The Android apps say "The server has a problem. Try again later." when the
  server answers with an error of its own, such as 500 or 503. Before, they
  asked to check whether the address belongs to an Inventario server
  ([#3522](https://github.com/denisvmedia/inventario/pull/3522)).
- In the Android app, opening a file larger than 300 MB no longer makes the app
  delete all pictures that it keeps on the phone the next time an inventory opens
  ([#3525](https://github.com/denisvmedia/inventario/pull/3525)).
- When the Android app needs room for new pictures, it keeps the ones you see every
  day and deletes those you have not opened for the longest time
  ([#3525](https://github.com/denisvmedia/inventario/pull/3525)).

### Security

- Only an owner of a group can make someone an owner, change an owner's role, or
  remove an owner, as the guide says. Before, the server did not check this: an
  administrator of the group could take it over with a request to the API and
  then delete it. All releases before this one are affected. Administrators
  manage everyone else, as before. The API answers such a request with 403 and
  the code `group.owner_required`, and an invitation never gives the owner role
  ([#3520](https://github.com/denisvmedia/inventario/pull/3520)).

## [0.11.0] - 2026-12-24

### Added

- In the Android app, locations and areas have a page of their own with their
  items, areas and files, and you can attach photos and documents to them
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- In the Android app, items that are sold, lost, given away or otherwise no
  longer in use are in an archive, at the end of the item list and in its menu
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- In the Android app, **Photograph a document** files the photo of a receipt or
  a manual under the documents of an item or a place
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- In the Android app, Files shows tiles or a list, filters by tag, and names the
  item or place of each file, with a tap to open it
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).

### Changed

- The search in Files also finds a file by the name of the item, area or location
  it is attached to
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- In the Android app, the chosen filters stay in sight while the list scrolls,
  and a second tap on **Items** returns to the full list
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- In the Android app, Places has larger icons, and shows only the areas when
  there is one location
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).

### Fixed

- **Move to…** in Files changes the category of the selected files. The server
  refused the change for every file
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- `PUT /files/{id}` keeps the title, description and tags that the request does
  not name
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- In the Android app, going back from the items of a location or an area returns
  to Places
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- The Android app no longer waits up to 45 seconds on a connection that has died.
  It asks again on a new one after 10 seconds
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- In the Android app, choosing a tag and **No tags** in the filters no longer ends
  in an error. Each of them takes the other one away
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).

## [0.10.0] - 2026-12-23

### Added

- The Android app covers what the web app does for an inventory and an account:
  loans, repairs, maintenance, reminders, supplies, share links, labels,
  history, saved views, actions on several items, members and invitations,
  notifications, tags, item types, sellers, custom fields, reports, backups,
  inventory settings, and the profile with two-step sign-in and devices
  ([#3450](https://github.com/denisvmedia/inventario/issues/3450)).
- **Scan item** in the Android app takes photos of an item or a receipt and
  fills in the form when the server has recognition set up. A receipt with
  several products offers each of them. The camera also recognizes a QR label
  while you take photos
  ([#3450](https://github.com/denisvmedia/inventario/issues/3450),
  [#3473](https://github.com/denisvmedia/inventario/pull/3473)).
- The Android app can lock itself with a PIN of its own, a fingerprint, or a
  face, so that somebody who holds the unlocked phone cannot open the
  inventory
  ([#3450](https://github.com/denisvmedia/inventario/issues/3450)).
- Photos, PDF, and text files open inside the Android app on the whole screen,
  with swiping to the next file. A photo or a PDF page zooms around the point
  between your fingers and moves in every direction
  ([#3450](https://github.com/denisvmedia/inventario/issues/3450),
  [#3473](https://github.com/denisvmedia/inventario/pull/3473)).
- Photos and files added in the Android app without a connection wait on the
  phone and upload when the server can be reached again
  ([#3450](https://github.com/denisvmedia/inventario/issues/3450)).
- **Connected accounts** in the Android app can connect Google, GitHub, or your
  single sign-on provider to the account that is signed in. The email address
  at the provider can be a different one. This needs a server of this release or
  newer. On an older one, connect the provider on the web page
  ([#3450](https://github.com/denisvmedia/inventario/issues/3450)).

### Changed

- The item list of the Android app uses the whole screen: the search bar and
  the filters scroll away, and rows and photo tiles are denser. On a tablet or
  a phone held sideways, the items are cards across the whole width, and the
  list makes room when one is opened
  ([#3450](https://github.com/denisvmedia/inventario/issues/3450)).
- The picture of your account is on every tab of the Android app. It opens a
  menu with your inventories, so you can switch without going to **Settings**,
  and you stay on the same tab. With one inventory, it opens **Settings** at
  once, and a wide screen shows only the **Settings** button at the side
  ([#3473](https://github.com/denisvmedia/inventario/pull/3473)).
- The QR code in the search bar of the Android app is only there for people who
  cannot add items. For everybody else, **Scan item** reads labels too
  ([#3473](https://github.com/denisvmedia/inventario/pull/3473)).
- The Android app has its own choice of theme and language, and connects to a
  server with one button
  ([#3450](https://github.com/denisvmedia/inventario/issues/3450)).

### Fixed

- Changing the server in the Android app also ends the session on the previous
  server, if it can be reached, and not only on the phone
  ([#3450](https://github.com/denisvmedia/inventario/issues/3450)).
- Linking a second account of the same provider on the web says that the first
  one has to be unlinked, instead of only that the link failed
  ([#3450](https://github.com/denisvmedia/inventario/issues/3450)).
- The Android app no longer shows an error above the items when the inventory
  has no loans or repairs
  ([#3450](https://github.com/denisvmedia/inventario/issues/3450)).

### Operators

- **Inventario Admin** is a separate Android app for the people who run a
  server: tenants, their users and inventories, recognition settings, failed
  background tasks, and signing in as a user for support. It stays signed in
  while its app lock is on
  ([#3450](https://github.com/denisvmedia/inventario/issues/3450)).

## [0.9.0] - 2026-12-21

### Added

- Android can sign in through a server's configured OAuth providers, including
  Authelia. The sign-in opens in the browser and returns to the app to finish
  login, including any Inventario two-factor challenge.

### Changed

- Inventario for Android is distributed under the PolyForm Strict License 1.0.0.
  **About and licenses** opens the bundled license and third-party notices
  before sign-in or from **Settings**.
  ([#3463](https://github.com/denisvmedia/inventario/pull/3463))

### Fixed

- Android can keep using or retry signing out of a session after a local
  credential storage failure ([#3460](https://github.com/denisvmedia/inventario/pull/3460)).
- Android flags changes in the shared scan review and asks for a fresh export
  if inventory pages disagree during insurance CSV preparation
  ([#3460](https://github.com/denisvmedia/inventario/pull/3460)).
- Viewers can open and download photos and documents in their own group,
  including Android item attachments. [#3453](https://github.com/denisvmedia/inventario/issues/3453)

## [0.8.0] - 2026-12-21

### Added

- Set up Paperless-ngx delivery from group settings with a delivery-only API
  token and a ready-to-copy webhook recipe. Send a link, a copy of the file,
  or both. [Setup guide](https://denisvmedia.github.io/inventario/v0.8.0/documents-from-other-systems/#set-it-up) (#3426)
- Document deliveries can fill in the warranty end date, serial number and
  notes. The sender can also set the kind tag on an attached file
  ([#3421](https://github.com/denisvmedia/inventario/issues/3421)).
- **Deliver documents only** limits a personal API token to the document
  intake endpoint of one chosen group. It suits Paperless-ngx and other
  document senders ([#3424](https://github.com/denisvmedia/inventario/issues/3424)).
- Group admins can opt into AI scanning for attachments delivered by other
  systems. Members review the resulting products in the inbox and create a
  draft for each one they keep. (#3425)
- The API can link items to a shared external document without copying the file.
  Signed group backups carry those references and restore the links to the
  included items. (#3427)
- Link a shared Paperless-ngx document or another external address from an item's Files tab, and see the other items that use it. (#3428)
- Show documents delivered by Paperless-ngx and other systems under Linked documents after their drafts become items. Existing deliveries with a source address gain the same link. (#3429)
- Attach documents sent from Paperless-ngx or another system to an existing item by asset ID. The delivery can contain a file, an external link, or both. (#3430)
- The items list, the item search and the tag counts of the API take
  `warranty_expires_from=YYYY-MM-DD`, which keeps the items whose warranty ends
  on that day or later. Together with `warranty_expires_before` it must be the
  earlier day. A saved view cannot keep it, as it cannot keep
  `warranty_expires_before`
  ([#3437](https://github.com/denisvmedia/inventario/pull/3437)).

### Changed

- Sending a document with corrected fields updates an untouched draft.
  Inventario keeps edits members already made and reports ignored deliveries
  with HTTP 200 instead of 409. An unrelated record conflict still returns
  409 ([#3422](https://github.com/denisvmedia/inventario/issues/3422)).
- The preview in the Attach existing file dialog has an **Attach** button at
  the bottom, also in fullscreen, so a file can be attached while it is open.
  The preview stays open and shows **Attached** afterward, as it does for a
  file that is already attached there
  ([#3434](https://github.com/denisvmedia/inventario/pull/3434)).
- Quick view opens with the item's cover across the panel, uncropped, with small
  thumbnails of the other photos along its bottom edge. Select the cover or a
  thumbnail to open the gallery at that photo; Esc returns to the same place in
  Quick view. View full details and Edit follow the photo and stay at the top
  under the name as you scroll. An item without a photo keeps its type icon and
  both buttons in the header
  ([#3431](https://github.com/denisvmedia/inventario/pull/3431)).
- Reports & Analytics opens on two tiles, Analytics and Insurance Report, and
  each opens its own page. The group totals, items by type, warranty cards,
  recently added items and saved views moved to the new Analytics page, which
  has a link back to the tiles. The sidebar keeps Reports & Analytics marked on
  all three pages
  ([#3435](https://github.com/denisvmedia/inventario/pull/3435)).
- The Warranties page lists and counts only the warranties that expired in the
  last 90 days: the Expired tab, its counter and the Expired summary card, which
  now reads "Expired in the last 90 days". When a warranty expired earlier, a
  line at the end of the Expired tab says how many did and links to All Items
  with the Expired warranty filter, which lists every expired warranty. The
  summary cards then no longer add up to every item. The expired warranties
  card on Reports & Analytics still counts every expired warranty and now opens
  All Items with the Expired warranty filter. The sidebar count and the
  warranty badge of an item are unchanged
  ([#3437](https://github.com/denisvmedia/inventario/pull/3437)).
- The sidebar sections sit closer together. The space above a section name and
  the name itself are smaller, so the folded Catalog and Group sections stack
  one row apart and more pages fit before the list scrolls
  ([#3433](https://github.com/denisvmedia/inventario/pull/3433)).

### Fixed

- Document deliveries can finish creating the Inbox draft after the sender
  stops waiting, once Inventario has received the whole request and stored
  any attached file ([#3423](https://github.com/denisvmedia/inventario/issues/3423)).
- Keep ordinary document deliveries in the draft workflow and out of the Added from files card. (#3448)
- The mouse cursor follows what a control does: a control that opens another
  page shows the hand, and a button that acts in place shows the arrow. Menu
  entries that open a page, such as Profile and Preferences, now show the hand.
  Page numbers on All Items, the inbox, Files and the back office tables, file
  cards on Files, Open and Review of a batch of files, and saved views in the
  views menu are now links, which also open in a new tab with a middle-click.
  Section toggles in the sidebar, the Files category tabs and a few other
  buttons no longer show the hand
  ([#3432](https://github.com/denisvmedia/inventario/pull/3432)).
- Quick view slides out when you close it with Close, Esc or a click outside,
  as it slides in, and shows the item until it is gone. Before, it vanished at
  once. The file panel keeps showing the file while it slides out, instead of
  going blank ([#3436](https://github.com/denisvmedia/inventario/pull/3436)).
- The Catalog and Group sections of the sidebar open and close with a short
  motion when you select their names. With reduced motion turned on in the
  system, they change at once
  ([#3436](https://github.com/denisvmedia/inventario/pull/3436)).

### Operators

- When rolling back to a release before the `intake` API token scope,
  requests authenticated with one of those tokens are denied until the server
  supports the scope again.
- Earlier Inventario versions do not recognize queued external deliveries.
  Complete the rollout before enabling the group setting. After enabling it,
  keep the new version running to finish the scanned batches. (#3425)
- The document reference migration breaks full compatibility with v0.7.0.
  Once a new pod creates references, old pods can leave links behind when
  moving or purging items, and the database can refuse deletion of a linked
  account, group, or tenant. Finish the rollout before using these operations
  on linked data. Going back to v0.7.0 with these operations fully supported
  requires restoring the pre-upgrade backup. Restoring it discards database
  changes made after the backup, including new document links. (#3427)

## [0.7.0] - 2026-12-19

A summary of this release is in
[the v0.7.0 release notes](.github/release-notes/v0.7.0.md).

### Added

- The sign-in, sign-up and password reset screens can link to a status page for
  the server, so a user who cannot sign in can check whether the server is down.
  The operator sets its address with `--status-page-url`
  (`INVENTARIO_RUN_STATUS_PAGE_URL`, `STATUS_PAGE_URL` in the Docker Compose
  `.env`, or the Helm value `app.statusPageUrl`), and the screens then show a
  **Service status** link that opens it in a new tab, also while the database
  is down. The address must be an absolute `http` or `https` URL without a user
  name or password, or the server refuses to start; empty shows no link. The self-hosting guide has a new
  section, "Monitoring your instance", on what `/healthz` and `/readyz` report,
  watching them with an external monitor and getting the alert
  ([#2150](https://github.com/denisvmedia/inventario/issues/2150)).
- Choose **Original file metadata** in a file preview to read photo dimensions,
  camera details and capture time, or a PDF's page count, title, author and
  dates. GPS coordinates stay hidden until you choose to show them
  ([#3275](https://github.com/denisvmedia/inventario/issues/3275)).
- The Compose files pass `BACKUP_SIGNING_KEY` from `.env` to the app as
  `INVENTARIO_RUN_BACKUP_SIGNING_KEY`, and both `.env.example` files list it
  with the command that makes one. `example/setup.sh` generates it with the
  other secrets and never replaces the key the app uses, `--force` and
  `--ephemeral-secrets` included
  ([#3395](https://github.com/denisvmedia/inventario/issues/3395)).
- The Helm chart takes the backup signing key as `secrets.backupSigningKey`,
  or as `INVENTARIO_RUN_BACKUP_SIGNING_KEY` in `secrets.existingSecret`. The
  chart writes the key to its Secret only when the value is set, and refuses
  a value that is not 64 hex characters or 32 bytes, and any value together
  with `secrets.existingSecret`
  ([#3395](https://github.com/denisvmedia/inventario/issues/3395)).
- The Inbox, Upcoming, Warranties, Maintenance, Lent out and In service pages
  show their records like **All Items**: as photo cards with each item's cover
  photo, as compact cards, or as a list with a small photo before the item
  name. The three buttons at the top right switch the layout, and each page
  remembers its own choice on the device. Photo cards are the default. Each
  card keeps the page's details, such as the borrower and due date of a loan,
  the end date and days left of a warranty, or the reason an inbox record
  waits, and the Inbox keeps its buttons on every card. In the API, the group
  lists behind these pages (`/loans`, `/services`, `/maintenance`, `/upcoming`
  and `/inbox`) send each item's type, and its cover photo when the request
  asks for `include=covers`
  ([#3414](https://github.com/denisvmedia/inventario/pull/3414)).
- `--password-blocklist-file`, the `INVENTARIO_PASSWORD_BLOCKLIST_FILE`
  variable or the top-level `password_blocklist_file` config key names a file
  of more passwords to refuse: UTF-8, one per line, read as gzip when the
  name ends in `.gz`. `inventario run` and the commands that set passwords
  read it at start and log how many passwords it holds; a file that cannot be
  read stops the command
  ([#3412](https://github.com/denisvmedia/inventario/pull/3412)).
- `GET /g/{slug}/commodities/values` also returns `draft_count` and
  `inactive_count`, the items no total includes. With `valued_count` and
  `unvalued_count` they add up to every item of the group. Each entry of
  `location_totals` and `area_totals` carries the same four counts, and a
  location or area is listed as soon as it holds any item
  ([#3303](https://github.com/denisvmedia/inventario/issues/3303)).
- `POST /api/v1/register` and `GET /api/v1/verify-email` answer with a
  `status` next to the English `message`: `verification_required`,
  `approval_required` or `active` for a registration, and `verified` or
  `already_verified` for a verification
  ([#3291](https://github.com/denisvmedia/inventario/issues/3291)).
- A **Skip to main content** link is the first stop of Tab on every page of
  the app and of the back office. It shows in the top left corner while it has
  the focus, and Enter moves the focus past the sidebar and the top bar to the
  start of the page
  ([#3320](https://github.com/denisvmedia/inventario/issues/3320)).
- A verification link that expired or was replaced by a newer one is no
  longer a dead end: the page it opens offers **Request new link**, which asks
  for the address and sends a new link. When sign-in refuses an account that
  is not active, the sign-in page says so in your language instead of the
  server's English text and offers **Send a new verification link**. The page
  answers every address the same way
  ([#3343](https://github.com/denisvmedia/inventario/issues/3343)).
- The item list API sorts by warranty end date with
  `sort=warranty_expires_at` (items without one last)
  ([#3362](https://github.com/denisvmedia/inventario/issues/3362)).
- `GET /g/{slug}/commodities/counts` returns the group's item counts per type
  (every item outside Trash, drafts and inactive items included) and per
  warranty status (the items the list shows with `include_inactive=false`,
  bucketed like its `warranty_status` filter)
  ([#3367](https://github.com/denisvmedia/inventario/issues/3367)).

### Changed

- Groups open on **All Items** with search, add actions and links to matching
  items. **Reports & Analytics** brings together the insurance report, saved
  views, value, item types and warranties
  ([#3248](https://github.com/denisvmedia/inventario/issues/3248),
  [#3249](https://github.com/denisvmedia/inventario/issues/3249)).
- The sidebar shows what needs attention in the Inbox, warranties, loans and
  repairs. Each tracking tab counts the whole group. Empty histories link to
  items and the Inbox hides checks with no matches
  ([#3276](https://github.com/denisvmedia/inventario/issues/3276),
  [#3277](https://github.com/denisvmedia/inventario/issues/3277),
  [#3278](https://github.com/denisvmedia/inventario/issues/3278),
  [#3281](https://github.com/denisvmedia/inventario/issues/3281)).

- Empty lists explain how to add the first record or where to look next.
  Trash distinguishes deleted items from deleted files, and Backup offers
  write actions in the list only to owners and administrators
  ([#3280](https://github.com/denisvmedia/inventario/issues/3280)).
- Compact cards fit more items on screen. Select the status icons to see
  the full name, area, value, and status
  ([#3252](https://github.com/denisvmedia/inventario/issues/3252)).
- Areas and All Items now share photo cards, compact cards, list rows, search
  help, and bulk actions. Choose **Details** to open the full item page or
  tap the card for Quick view. Adding an item inside an area files it there
  ([#3253](https://github.com/denisvmedia/inventario/issues/3253),
  [#3255](https://github.com/denisvmedia/inventario/issues/3255)).
- Quick view keeps the item name and actions visible as you scroll. Edit opens
  one full-page form. Save finishes that item, and the Inbox still lets you
  review drafts one by one
  ([#3257](https://github.com/denisvmedia/inventario/issues/3257),
  [#3259](https://github.com/denisvmedia/inventario/issues/3259),
  [#3260](https://github.com/denisvmedia/inventario/issues/3260)).
- Open the photo gallery from an item's Quick view or full details. Every photo
  starts in Fit, and a scrollable strip reaches photos beyond the first 48.
  Zoom from 10% to 300% and drag to inspect the corners
  ([#3263](https://github.com/denisvmedia/inventario/issues/3263),
  [#3264](https://github.com/denisvmedia/inventario/issues/3264),
  [#3265](https://github.com/denisvmedia/inventario/issues/3265)).
- File Quick view fits the whole image or PDF page, keeps your page when you
  expand the reader and shows a smaller expand icon over photos
  ([#3267](https://github.com/denisvmedia/inventario/issues/3267),
  [#3268](https://github.com/denisvmedia/inventario/issues/3268)).
- Compare files in a grid or list and preview photos and PDFs before attaching
  them. The preview remembers the file, search and scroll position
  ([#3271](https://github.com/denisvmedia/inventario/issues/3271)).
- Use **Add files** on a location or area to upload a new file or link an
  existing one. Empty file lists now suggest examples and offer a next step,
  including clearing a search or starting the first upload
  ([#3274](https://github.com/denisvmedia/inventario/issues/3274),
  [#3284](https://github.com/denisvmedia/inventario/issues/3284)).
- Select a tag or its count to see all matching items or files. Edit and
  delete actions stay visible for members who can use them
  ([#3279](https://github.com/denisvmedia/inventario/issues/3279)).
- The first maintenance schedule starts with **Open items** in Maintenance
  and **Add schedule** on the item. The overview keeps paused schedules
  and lets you page through long lists
  ([#3282](https://github.com/denisvmedia/inventario/issues/3282)).
- The Custom fields page explains how a group field works, where to enter its value
  on an item and how to clear a search with no matches
  ([#3283](https://github.com/denisvmedia/inventario/issues/3283)).
- Quick view and the item page group the status changes under one
  **Change status** menu, so the location, warranty and identification come
  first. The menu names the current status and gives each status its own
  icon. **Revert to In Use** has moved into the same menu
  ([#3299](https://github.com/denisvmedia/inventario/issues/3299)).
- The sidebar groups its pages into **Inventory** (All Items, Locations,
  Files, Reports & Analytics), **Follow-up** (Inbox, Upcoming, Warranties,
  Maintenance, Lent out, In service, then saved views), **Catalog**, **Group**
  and **Personal**. **Catalog** and **Group** fold away, remember whether you
  opened them and open for a page that belongs to them. A faded edge and a
  **More** button show when the list scrolls, and the current page stays in
  sight. The group's settings link reads **Group settings**, and the user menu
  offers **Preferences** next to **Profile**
  ([#3301](https://github.com/denisvmedia/inventario/issues/3301)).
- **Add item** is on every step of the **Add item** dialog, so a simple item
  can be saved from **Basics** in one action. **Continue** still leads through
  Purchase, Warranty, Extras and Files. Saving checks every step and opens the
  first one with a missing or invalid value, or Purchase when a scan read a
  seller your group does not have yet. When AI scanning is unavailable,
  a short note below the **Basics** fields says so in place of the notice
  above the name
  ([#3297](https://github.com/denisvmedia/inventario/issues/3297)).
- On a phone, All Items and an area's item list keep the search box and one
  row of buttons above the items, so the first item shows without scrolling.
  **Filters** opens a panel with every filter and shows how many apply, chips
  under the search box name the applied filters and remove them one at a
  time, and one menu holds the sort, its order, the layout and the columns
  ([#3298](https://github.com/denisvmedia/inventario/issues/3298)).
- The backup wizard names the group it backs up and calls the whole-group
  scope **Full group backup** instead of "Full database". It says what each
  scope holds: a full group backup has every file, standalone files included,
  and the drafts of new items; a selection has the locations you pick with
  their areas, items and files, and no standalone files or drafts. No backup holds the Trash, item history,
  saved views or your other groups. The confirmation, the export's page and the
  Backup list name the group too
  ([#3300](https://github.com/denisvmedia/inventario/issues/3300)).
- A backup created without a description is named after its group, for example
  "Backup · Family · Full group backup · 2026-12-17 10:42 UTC", and its file
  downloads as `inventario-family-full-group-backup-2026-12-17-1042.inb`.
  Backups made before keep their names
  ([#3300](https://github.com/denisvmedia/inventario/issues/3300)).
- An empty `INVENTARIO_RUN_BACKUP_SIGNING_KEY` counts as unset, as an empty
  number or duration variable does, so `backup_signing_key` from the config
  file applies. The Compose files pass the variable empty when `.env` has no
  key, and a key kept in the config file still applies
  ([#3395](https://github.com/denisvmedia/inventario/issues/3395)).
- A password needs 8 to 256 characters and nothing else: no upper-case
  letter, lower-case letter or digit is required, and the limit counts
  characters, not bytes, so a Czech or Russian password is as long as an
  English one may be. A longer password is refused with 400; one over 72
  bytes failed with 500 before. The hint under the field and the forms'
  check before sending follow the same rule. This holds at sign-up, password
  reset, password change, in the `inventario users` and `backoffice
  bootstrap` commands, in `example/setup.sh` and for the initial admin
  password. Existing passwords keep working
  ([#3333](https://github.com/denisvmedia/inventario/issues/3333),
  [#3355](https://github.com/denisvmedia/inventario/issues/3355),
  [#3405](https://github.com/denisvmedia/inventario/pull/3405)).
- A new password is refused when it is easy to guess: one of about 144,000
  common passwords, also typed with the keyboard set to another layout (US,
  Russian or Czech, including the Czech number row without Shift, so
  `heslo+ěš` counts as `heslo123`) or written without accents; the word
  "inventario", the account's email or name, or a part of them; or one
  character or group of characters repeated, a sequence such as `abcdefgh`,
  or a row of keys such as `qwertyui`. Digits or symbols added at the start
  or the end do not help when at least four characters remain: `Password123`
  is refused, `cat2024!!` is not. Full-width letters and invisible characters
  such as a zero-width space do not hide a refused password either. This
  holds at sign-up, password reset, password change and set password, in the
  `inventario users create`, `users update`, `backoffice bootstrap` and
  `db migrate data` commands, and for the initial admin password. Existing
  passwords keep working. The list joins the 100,000 most frequent passwords
  of Mark Burnett's 10 million (SecLists) and the 100,000 the UK NCSC
  published from Have I Been Pwned
  ([#3412](https://github.com/denisvmedia/inventario/pull/3412)).
- The API refuses such a password with 400 and a JSON:API error whose code
  names the rule: `validation_password_common`,
  `validation_password_personal` or `validation_password_pattern`, and
  `validation_password_too_short` or `validation_password_too_long` for the
  length rule, which was a plain-text 400. The sign-up, password reset,
  change password and set password forms show the reason under the password
  field
  ([#3412](https://github.com/denisvmedia/inventario/pull/3412)).
- The documented default admin password is `Change-Me-Admin-1` instead of
  `Admin123`, which the new rule refuses: in `docker-compose.yaml`,
  `.env.example`, the `inventario db migrate data` default, the kind dev
  stack, QUICKSTART and the README. A new install signs in with it; an
  install that already has an admin keeps that admin's password
  ([#3412](https://github.com/denisvmedia/inventario/pull/3412)).
- `POST /api/v1/g/{groupSlug}/exports` ignores `include_file_data`. Every
  backup holds the contents of the files in its scope, so the server stores and
  returns `true` whatever the request sends; before, it stored and returned
  `false` although the backup held the files anyway. Clients that still send
  the attribute keep working. An export created before keeps the value it was
  stored with; its `binary_data_size` says whether the backup holds file
  contents
  ([#3360](https://github.com/denisvmedia/inventario/issues/3360)).
### Removed

- The wizard's **Include attached files** checkbox. Turning it off never made
  a smaller backup: every backup holds the contents of the files in its scope.
  The export's page now says whether its backup holds file contents from what
  the archive took in
  ([#3300](https://github.com/denisvmedia/inventario/issues/3300)).
- The restore form's **Restore attached files** switch. Turning it off never
  left the files out: a restore always brings back the files the backup holds
  with the records. The restore API drops the `include_file_data` option from
  its responses and ignores it in a request, so older clients that send it
  keep working
  ([#3325](https://github.com/denisvmedia/inventario/issues/3325)).

### Fixed

- With VoiceOver in Safari, a save started with VO+Space no longer leaves the
  focus nowhere. The focus goes back to the button when the save ends, as it
  does for Enter, or, when the button goes away, the heading of the page
  takes it: on
  the **Edit profile** page, in the **Add location** and bulk **Tags**
  dialogs, and after creating a group or an export
  ([#3323](https://github.com/denisvmedia/inventario/issues/3323)).
- VoiceOver names the file picker on the **Files** step of the **Add item**
  dialog, no longer meets the profile photo's **Upload photo** button twice in
  a row on the **Edit profile** page, and no longer calls the empty
  description of a restore invalid before anything is typed in it
  ([#3323](https://github.com/denisvmedia/inventario/issues/3323)).
- Locations stays highlighted inside an area. On small screens the group
  selector stays clear of the list during scrolling
  ([#3254](https://github.com/denisvmedia/inventario/issues/3254)).
- The service list reaches records after the first 50. Loans and repairs
  become overdue at midnight UTC after the due date
  ([#3278](https://github.com/denisvmedia/inventario/issues/3278)).
- Item rows wrap long values and show extra fields below the row when space
  is tight. The search hint fits beside the filters in all three languages
  ([#3250](https://github.com/denisvmedia/inventario/issues/3250),
  [#3251](https://github.com/denisvmedia/inventario/issues/3251)).
- Back from full details returns directly to your place in the item list.
  Dismissing a location suggestion leaves Quick view open
  ([#3256](https://github.com/denisvmedia/inventario/issues/3256),
  [#3258](https://github.com/denisvmedia/inventario/issues/3258)).
- Editable fields stand out in both themes. Currency symbols stay centered
  beside their amounts even when help text wraps
  ([#3261](https://github.com/denisvmedia/inventario/issues/3261),
  [#3262](https://github.com/denisvmedia/inventario/issues/3262)).
- Opening a supported photo in a new tab displays it in the browser. Download
  still saves the original
  ([#3266](https://github.com/denisvmedia/inventario/issues/3266)).
- Insurance reports show larger, uncropped thumbnails and use sharper copies
  on high-density screens and in print
  ([#3269](https://github.com/denisvmedia/inventario/issues/3269)).
- On a phone, reaching the last tab of an item or the last Upcoming filter no
  longer scrolls the whole page sideways. The row of tabs scrolls on its own,
  keeps the selected tab in view, and shows an arrow where more tabs are. The
  arrow keys, Home and End move between the tabs
  ([#3289](https://github.com/denisvmedia/inventario/issues/3289)).
- The search window offers every page of the sidebar under **Pages**,
  including Inbox, Upcoming, Maintenance, Lent out, In service and Reports &
  Analytics, and follows the group's hidden sections. Typing a page's name
  puts it first, so `Enter` opens it instead of searching
  ([#3294](https://github.com/denisvmedia/inventario/issues/3294)).
- Closing the **Add item** dialog returns the keyboard focus to the
  **Add item** button that opened it, in the sidebar or on the page, instead of
  the start of the page. A new item opens with the focus on its name
  ([#3302](https://github.com/denisvmedia/inventario/issues/3302)).
- A **Selected items** backup holds the areas and items of the locations you
  pick, with their files. It held only the locations themselves and their own
  files, without any area or item
  ([#3300](https://github.com/denisvmedia/inventario/issues/3300)).
- A file whose name has letters outside ASCII, such as a Czech or Russian
  group's backup, downloads under a readable ASCII name in clients that do not
  read the encoded name, such as `curl -OJ`. Browsers keep the full name
  ([#3300](https://github.com/denisvmedia/inventario/issues/3300)).
- The Density setting, in Preferences and in the top bar, now changes the
  interface. Cozy and Compact make text, buttons and spacing smaller, so more
  fits on the screen: text that is 16 px in Comfortable, the default, is
  15 px in Cozy and 14 px in Compact at the browser's default text size.
  Printed reports keep the default size
  ([#3379](https://github.com/denisvmedia/inventario/issues/3379)).
- A toast no longer traps the keyboard. After a save, Tab from the last
  control reached the toast and then went back to that control instead of
  leaving the page; it now goes on, and Shift+Tab still goes back
  ([#3098](https://github.com/denisvmedia/inventario/issues/3098)).
- The keyboard focus no longer drops to the start of the page after an
  action. Closing a dialog, side panel or drawer returns it to the button or
  menu that opened it, or to the control that had it before. When that button
  is gone, or an action removes the focused control, as a link to another
  page, a page chosen from the menu on a phone, a step of the backup wizard, a
  new group or a command palette result does, the page's heading takes the
  focus. A form that locks itself while it saves gives the focus back to the
  field or button that had it, so a refused sign-in leaves you in the password
  field. With the keyboard, **Edit** on an item's page puts the focus in the
  name field, **Fill manually** in the **Add item** dialog puts it on the name,
  and the last step of the dialog puts it on **Add item**
  ([#3098](https://github.com/denisvmedia/inventario/issues/3098)).
- The drop zone on the **Files** step of the **Add item** dialog shows when it
  has the keyboard focus. Screen readers now hear how many items a search or a
  filter of the item list found, how many items are selected, and how far an
  upload has come
  ([#3098](https://github.com/denisvmedia/inventario/issues/3098)).
- On PostgreSQL, thumbnails are made for several users at once, and for as
  many files of one user at once as the per-user cap allows (5 by default).
  Every concurrency slot got the same empty id, so the whole installation
  could hold one slot: thumbnails were made one at a time across all users
  and tenants, and a slot left behind held up the thumbnails of every user,
  not only its owner's
  ([#3143](https://github.com/denisvmedia/inventario/issues/3143)).
- In dark mode, the check mark of the selected option stays visible when the
  option is highlighted: in the group switchers, the currency picker and every
  select it takes the option's text color instead of falling to 1.75:1 or
  1.28:1 on the amber highlight. Red delete buttons on rows (tags, sellers,
  item types, custom fields, supplies, reminders, maintenance schedules,
  exports, the inbox, intake and the file preview) hover on a red tint instead
  of the amber one, so the red icon keeps a 3:1 contrast in dark mode
  ([#3148](https://github.com/denisvmedia/inventario/issues/3148)).
- The password strength meter shows its hint, such as "Add more words that
  are less common.", in the app's language wherever you choose a password. In
  Czech and Russian the hint was in English
  ([#3327](https://github.com/denisvmedia/inventario/issues/3327)).
- Removing a file attachment asks for confirmation, warns when the photo
  is the cover and offers **Reattach** in the file panel
  ([#3270](https://github.com/denisvmedia/inventario/issues/3270)).
- **Attach existing** now lets you browse past the first 20 files and search
  by full filename even after editing the title. Exact matches come first,
  with unattached files first among equal matches
  ([#3272](https://github.com/denisvmedia/inventario/issues/3272),
  [#3273](https://github.com/denisvmedia/inventario/issues/3273)).
- The insurance report now keeps the selected item, its photos and the printed
  details together, including when you open a draft or an inactive item
  ([#3285](https://github.com/denisvmedia/inventario/issues/3285)).
- **All Items** now tells you when all matches are hidden, including a first
  item saved as a draft. Choose **Show hidden items** to find it and
  **Mark as reviewed** on the item to finish it
  ([#3286](https://github.com/denisvmedia/inventario/issues/3286)).
- On phones, a long group name no longer pushes the page title, theme
  button and Add item controls off screen. Open the group selector to
  read the full name
  ([#3287](https://github.com/denisvmedia/inventario/issues/3287)).
- A warranty that ends within 60 days now counts as covered. Reports, the
  Warranties page, your profile and area stats show **Covered today** with how
  many of those warranties end soon, and the Reports card opens a **Covered**
  tab listing the same items. **Warranty health** and the warranty filter
  name their date ranges so none of them overlap. Every warranty figure,
  the sidebar count included, counts only the items All Items lists by
  default, so a sold item or one waiting for review no longer counts as
  covered
  ([#3288](https://github.com/denisvmedia/inventario/issues/3288)).
- The estimated total value no longer shows $0 for a group or an area whose
  items all wait for review or are no longer in use. Reports, your profile
  and an area show **—** until an item has a known value, say how many items
  the total adds up, and name the items to review and the items not in use it
  leaves out, with links to review or open them
  ([#3303](https://github.com/denisvmedia/inventario/issues/3303)).
- The welcome page for a signed-in user without a group no longer shows
  example figures that read as the user's own, or the claim that most users
  start with 5 to 20 items. It says how to join a group with an invitation
  link instead
  ([#3296](https://github.com/denisvmedia/inventario/issues/3296)).
- On a 320 to 390 px phone, the sign-up form fits the screen in every
  language and at larger text sizes. The consent sentence and its links wrap
  ([#3290](https://github.com/denisvmedia/inventario/issues/3290)).
- The screens after sign-up and email verification show the next step in
  the language you use, and an account that waits for approval says so.
  The verified screen's button reads **Sign in**, which is where it leads
  ([#3291](https://github.com/denisvmedia/inventario/issues/3291)).
- The insurance report's Print / Save PDF button keeps its name for screen
  readers on phones, where it shows only the printer icon
  ([#3292](https://github.com/denisvmedia/inventario/issues/3292)).
- On a phone or a tablet, the insurance report shows the full generation
  date and long names instead of clipping them. Amounts stay on one line
  on screen and on paper, up to 9,999,999.99 with a currency code
  ([#3293](https://github.com/denisvmedia/inventario/issues/3293)).
- You can choose a currency and inventory type before creating your first
  group, including when you start an item before signing in. The item keeps
  its purchase currency and asks you to review values that need a different
  currency ([#3295](https://github.com/denisvmedia/inventario/issues/3295)).
- A page opened from the sidebar, from a section's own links, or from a menu
  of the sidebar such as the group switcher or the account menu now takes the
  focus to its heading, so a screen reader names the new page and the next Tab
  goes on in it. Before, the focus stayed on the link and a screen reader said
  nothing. Filters, sorting, pages of results and tabs still leave the focus
  where it is
  ([#3321](https://github.com/denisvmedia/inventario/issues/3321)).
- A toast no longer disappears while it or its action has the keyboard focus;
  its time runs on once the focus leaves it. Escape on a toast dismisses it
  ([#3322](https://github.com/denisvmedia/inventario/issues/3322)).
- On a phone, the back gesture and the browser's Back button close the item
  list's filter panel and keep the filters picked in it. Before, Back left the
  list ([#3326](https://github.com/denisvmedia/inventario/issues/3326)).
- Items selected on All Items or in an area stay selected after opening an
  item's full page and coming back with Back, except an item that was deleted
  or no longer matches. A new search, filter or sort, or opening the list
  again from the sidebar, still starts without a selection
  ([#3329](https://github.com/denisvmedia/inventario/issues/3329)).
- `inventario init-config` writes its keys with underscores (`db_dsn`,
  `upload_location`, `max_concurrent_exports`), the spelling the config reader
  accepts, and the `config.yaml` example in `DEPLOYMENT.md` uses the same
  spelling. The startup warnings about generated secrets and the help of
  `inventario users`, `tenants` and `db migrate` now name config keys and
  environment variables that work: `jwt_secret`, `file_signing_key`,
  `backup_signing_key`, `oauth_state_key`, `db_dsn` and `INVENTARIO_DB_DSN`
  ([#3328](https://github.com/denisvmedia/inventario/issues/3328)).
- A NUL character anywhere in an API request, such as in an item name, a tag,
  a note, a user name or an id in the address, is refused with 400 and the
  code `request.nul_character` before the request reaches the database. Most
  such requests failed with 500, because PostgreSQL cannot store NUL in text;
  a custom field name or option with a NUL got 422
  `custom_field_invalid_character` and now gets the same 400. A password
  with a NUL, which only a hand-made API request could set, no longer signs
  in; a password reset replaces it. Document deliveries from other systems
  keep their 422 that names the field. An address or a query that decodes to
  bytes that are not UTF-8, such as `/commodities/%FF`, is refused the same
  way with the code `request.invalid_utf8` instead of 500
  ([#3332](https://github.com/denisvmedia/inventario/issues/3332)).
- A user name with a control character, such as a tab or a line break, is
  refused with 400 at sign-up and on the profile, and a sign-up refuses it
  the same way whether the email has an account or not. A name from Google,
  GitHub or single sign-on has such characters replaced by spaces and is cut
  to 100 characters, instead of failing the sign-up
  ([#3332](https://github.com/denisvmedia/inventario/issues/3332)).
- Secondary text and icons stay readable on a highlighted row of a menu, a
  select or the command palette: the currency names and symbols of the
  currency picker, the subtitles and section names of the command palette,
  the role descriptions of the invite dialog, the tag counts of the tag
  filter, the menu icons and the group switcher's icon take the row's text
  color instead of falling to 1.28:1 in dark mode and 3.76:1 in light mode.
  The include and exclude marks of the tag filter show their check and ban
  icons in the mark's own color, and the header group switcher, the page
  numbers of the PDF viewer and the item type icon picker keep their text
  readable on the amber highlight
  ([#3335](https://github.com/denisvmedia/inventario/issues/3335)).
- A value in `config.yaml` now wins over the built-in default also when it is
  `false`, `0` or an empty string. Before, the default replaced it, so
  `smtp_use_tls: false`, `enable_api_docs: false`,
  `magic_link_login_enabled: false` and `feature_currency_migration: false`
  left those settings on, and `weekly_digest_send_hour_utc: 0` kept the
  default hour
  ([#3336](https://github.com/denisvmedia/inventario/issues/3336)).
- A value in `config.yaml` that cannot be parsed, such as `smtp_port: "abc"`,
  a key written twice, or a file that is not valid YAML now stops the command
  with an error that names the file and the key or line. Before, the bad key,
  or the whole file, was dropped without a word. The same goes for a section
  written as nested keys (`backoffice:` with `bootstrap:` under it), which was
  ignored: a command's section is one top-level key with dots in it,
  `backoffice.bootstrap:`
  ([#3336](https://github.com/denisvmedia/inventario/issues/3336)).
- The back office showed an account that signed up without approval and has
  not confirmed its email address as **Blocked** and offered only
  **Unblock user**. It now shows **Waiting for email confirmation** and offers
  **Activate without confirmation** and **Block user**. The admin API returns
  the state as `awaits_email_confirmation`, and `inventario users get` and
  `inventario users list` print it
  ([#3344](https://github.com/denisvmedia/inventario/issues/3344)).
- `inventario users list -o json` printed each user without the tenant the
  command adds to it; the tenant is now included
  ([#3344](https://github.com/denisvmedia/inventario/issues/3344)).
- A selected row of the file list keeps its title, attachment, date, size,
  tags and category readable on the amber highlight: all of them take the
  row's dark text, where the muted details were 1.28:1 in dark mode and
  3.76:1 in light mode. In dark mode a selected file in the Attach existing
  picker takes a lighter tint, so its details stay readable; the text and
  icons of a borderless (ghost) button turn light on hover instead of dark,
  6.42:1 instead of 2.82:1, and red delete buttons stay red; and the exclude
  mark of the tag filter takes a darker red, so its white icon reaches 5.99:1
  instead of 2.89:1
  ([#3347](https://github.com/denisvmedia/inventario/issues/3347)).
- In dark mode the label of an outline button stays readable on hover: it
  turns light, 14.04:1 on a card instead of 1.29:1, and red delete buttons
  stay red. On a selected row of the file list the keyboard focus ring and
  a checked checkbox take the row's dark text color, so they stand out on
  the amber highlight: the focus ring was 1.01:1 in dark mode and 2.04:1 in
  light mode, and the checkbox 1.75:1 in dark mode; both are now 8.02:1 or
  more ([#3352](https://github.com/denisvmedia/inventario/issues/3352)).
- The two-factor authentication copy no longer offers to regenerate backup
  codes, which no control does. It says how to get a new set: turn two-factor
  authentication off and set it up again. The **Two-factor authentication**
  row warns when three or fewer of the ten backup codes are left, not after
  the first one is used
  ([#3358](https://github.com/denisvmedia/inventario/issues/3358)).
- Deleting a location whose areas hold no items asks for a plain confirmation
  that names the areas it removes, instead of offering a choice for "0 items".
  When a location or area holds items, the delete dialog says how many of them
  are inactive, which the item counts on the location pages leave out
  ([#3356](https://github.com/denisvmedia/inventario/issues/3356)).
- Group settings offer **Delete group** only to an owner, the only role the
  server lets delete a group. An admin no longer gets a button that fails
  after the confirmation: the **Management** section tells admins and other
  members that only an owner can delete the group
  ([#3357](https://github.com/denisvmedia/inventario/issues/3357)).
- Help text about reminder emails for warranties and maintenance no longer
  names fixed days: it points to the days you set in **Preferences →
  Notifications**
  ([#3361](https://github.com/denisvmedia/inventario/issues/3361)).
- A warranty that ends within 60 days is called **Expiring soon**, as on its
  badge, on the Warranties tab, in the warranty filter, saved view chips,
  **Warranty health** and your profile. Your profile shows the estimated
  value without cents, as Reports does
  ([#3361](https://github.com/denisvmedia/inventario/issues/3361)).
- Labels and help text name the controls they mean: **Try again** after a
  failed save, **Images** for the file category, **Attach an existing file**
  and **Choose from Files** when you detach a file, **Converted original
  price** in the item form and **Display name** on **Edit profile**. The
  Settings page no longer shows development notes, and the language setting
  says that it applies on every device and to your emails
  ([#3361](https://github.com/denisvmedia/inventario/issues/3361)).
- **Weekly digest** in Preferences showed as on for a user who had never set
  it, while the server treats it as off and sends no digest. The settings API
  now returns the value the server applies for every notification switch, so
  Preferences shows the weekly digest off until you switch it on
  ([#3359](https://github.com/denisvmedia/inventario/issues/3359)).
- **Upcoming** no longer misses an overdue loan or a warranty that ends first
  in a group with many of them. It read the 500 newest open loans, and the
  first 500 warranties by item name, before it looked at their dates, so an
  older loan that was overdue, or a warranty ending soon on an item whose name
  sorted late, could be left out. It now reads them earliest date first, so
  overdue entries always show and the limit drops only the latest dates
  ([#3362](https://github.com/denisvmedia/inventario/issues/3362)).
- The **Expiring warranties** and **Recently added** lists on **Reports &
  Analytics** ask the server for the five warranties that end next and the
  five items added last, so they are complete in a group of any size. They
  used to pick them from the first 10,000 items
  ([#3362](https://github.com/denisvmedia/inventario/issues/3362)).
- **Items by type**, **Covered today**, **Expired warranties** and
  **Warranty health** on **Reports & Analytics**, and the warranty figures on
  your profile, are complete in a group of any size. They used to count only
  the first 10,000 items. The server now counts them, so opening the overview
  or your profile no longer loads every item of the group
  ([#3367](https://github.com/denisvmedia/inventario/issues/3367)).
- The **Warranties** page counted and listed only the first 10,000 items of a
  group by name, so in a larger group its tabs and summary cards left items
  out. Each tab now reads its count and its items from the server with the
  tab's filter, so the counts take in every item. A tab that holds more than
  10,000 items lists the first 10,000 in the tab's order, while its count
  still says how many it holds
  ([#3371](https://github.com/denisvmedia/inventario/issues/3371)).
- The keyboard focus ring is easy to see on every control. It was a
  half-transparent amber, 1.60:1 to 1.71:1 against the page or a card in
  light mode and about 2.7:1 in dark mode; it is now solid and reaches
  3.40:1 or more in light mode and 6.29:1 or more in dark mode, on cards,
  menus, tab bars and the sidebar alike. An invalid field shows a solid red
  ring when it has the focus. The outline of an unchecked checkbox, a radio
  button and a switch that is off is darker too, like the border of a text
  field: 3.23:1 or more instead of 1.25:1 to 1.61:1
  ([#3383](https://github.com/denisvmedia/inventario/issues/3383)).
- After **Import backup**, the restore form waits while the server checks the
  uploaded file. It says **Checking the backup file** and keeps **Preview
  restore** and **Restore now** disabled until the check passes, instead of
  letting a restore start early and fail. A file that fails the check shows the
  reason on the form, with **Import backup** to try another file
  ([#3394](https://github.com/denisvmedia/inventario/issues/3394)).
- Screen readers no longer lose a toast that shows while the focus moves, such
  as "Location created." when the **Add location** dialog closes or
  "2 items updated." after the bulk **Tags** dialog. Every toast is now said
  once, a moment after the focus has settled, so it follows the name of the
  control or heading the focus moved to; if the focus keeps moving, the toast
  is said three seconds after it shows
  ([#3396](https://github.com/denisvmedia/inventario/issues/3396)).
- The password field of the sign-in page and of the back-office sign-in no
  longer has a placeholder of dots, which VoiceOver read as "8 characters" in
  an empty field
  ([#3399](https://github.com/denisvmedia/inventario/issues/3399)).
- The command palette tells screen readers how many results a search found,
  or that it found none, once the typing settles. A result whose short name is
  the same as its name no longer reads the name twice, in the palette and on
  the search page. The search field on **All Items** no longer reads the whole
  list of searchable fields each time it gets the focus; the question mark
  button next to it still shows them
  ([#3400](https://github.com/denisvmedia/inventario/issues/3400)).
- Screen readers read an error of the **Add item** dialog with its field
  instead of announcing it as an alert. Leaving an empty field no longer
  interrupts the next one, and when **Continue**, **Add item** or
  **Save changes** finds a field to fix, the focus goes to the first such
  field and its error is read with it
  ([#3397](https://github.com/denisvmedia/inventario/issues/3397)).
- A step change in the **Add item** dialog and the **New export** wizard is
  announced. **Continue**, **Next**, **Back** and the step bar put the focus
  on the line that names the new step, such as "Step 2 of 5 — Purchase", and
  Tab goes on into the step. The **New export** step list is named in the
  interface language and marks the current step
  ([#3398](https://github.com/denisvmedia/inventario/issues/3398)).
- A back-office sign-in, its two-factor step and a back-office session renewal
  now check the operator account again once the session is stored. The session
  is refused when the account was deactivated or its password changed
  meanwhile, and a renewal also when the operator's sessions were ended
  meanwhile
  ([#3385](https://github.com/denisvmedia/inventario/pull/3385)).
- An access token issued in the same second in which all of a user's
  sessions were ended, by a password change, a block or a similar change, is
  now refused like an older one. A sign-in in that second, or an
  administrator's impersonation of the user started in it, waits for the next
  one, at most a second, so the new session is not refused
  ([#3385](https://github.com/denisvmedia/inventario/pull/3385)).
- A two-factor challenge, on the sign-in page or the back-office sign-in, now
  completes one sign-in. Entering another valid code with the same challenge
  afterwards is refused; signing in again starts with the password
  ([#3385](https://github.com/denisvmedia/inventario/pull/3385)).
- On a PostgreSQL server or database whose default transaction isolation is
  not `READ COMMITTED`, ending a user's sessions now also ends a session
  renewal that was under way at that moment
  ([#3385](https://github.com/denisvmedia/inventario/pull/3385)).
- A request for a new verification link now gets its answer after the same
  work for every address. The link is stored and sent after the answer, and
  when two requests overlap, one link stays valid
  ([#3385](https://github.com/denisvmedia/inventario/pull/3385)).
- The Groups tab of your profile names roles as the Members page does:
  **User** and **Administrator** instead of Member and Admin
  ([#3377](https://github.com/denisvmedia/inventario/issues/3377)).
- The dialog that disables two-factor authentication says that it also signs
  you out on every device and revokes your API tokens
  ([#3378](https://github.com/denisvmedia/inventario/issues/3378)).
- When the session is renewed while you work in several tabs, a request that
  waited for the renewal goes to the group it was made in even if you have
  switched groups since, and is not sent as another user who signed in
  meanwhile. Saving no longer fails in a tab that had been idle for over an
  hour while another tab renewed the session
  ([#3376](https://github.com/denisvmedia/inventario/pull/3376)).
- Warranty and maintenance reminder emails reach the group's owners as well as
  its admins. A group with an owner and an admin sent them only to the admin,
  and a group whose only owner or admin was the owner sent them to whoever
  added the item
  ([#3369](https://github.com/denisvmedia/inventario/issues/3369)).
- Changing or resetting a password, or suspending a tenant, now also ends a
  sign-in that was under way at that moment, and a sign-in that waits for its
  two-factor code no longer completes once the password has changed. A
  session renewal that runs while the account's sessions are being ended now
  ends with them
  ([#3375](https://github.com/denisvmedia/inventario/pull/3375)).
- Deactivating a user or setting their password with `inventario users
  update` now ends the user's sessions and API tokens, as blocking the user in
  the back office does. After a new password, an access token the user already
  holds keeps working until it expires, at most 15 minutes, or 30 for an
  administrator's impersonation session of the user
  ([#3375](https://github.com/denisvmedia/inventario/pull/3375)).
- A two-factor code step of a sign-in completes once. When two requests with
  codes for the same sign-in arrive at the same moment, in the app or in the
  back office, one signs in and the other is refused, as a code step that was
  already used is
  ([#3386](https://github.com/denisvmedia/inventario/pull/3386)).
- A session renewal uses its refresh token once. When two renewals with the
  same refresh token run at the same moment, in the app or in the back
  office, one gets the new session and the other is refused, without ending
  the session. If storing the renewal fails, the old refresh token stays
  valid
  ([#3386](https://github.com/denisvmedia/inventario/pull/3386)).
- When a refresh token that was already replaced is used again, the sessions
  of the account end as before, and the access tokens issued to it are now
  refused at once too, in the app and in the back office
  ([#3386](https://github.com/denisvmedia/inventario/pull/3386)).
- Requests for a password reset link and for a sign-in link now answer after
  the same work for every address, as a request for a new verification link
  does, and store and send the link afterwards. When requests for one
  account overlap, only the newest link stays valid
  ([#3386](https://github.com/denisvmedia/inventario/pull/3386)).
- Editing a tenant and changing its status at the same moment no longer undo
  each other. An edit made in the back office or with `inventario tenants
  update` writes only the fields it changes, so a suspension made meanwhile
  stays, and suspending or reactivating a tenant no longer reverts an edit
  made meanwhile
  ([#3384](https://github.com/denisvmedia/inventario/pull/3384)).
- In the dark theme, a photo whose thumbnail is still being made shows a gray
  spinner on the dark tile instead of a bright light-gray square
  ([#3413](https://github.com/denisvmedia/inventario/pull/3413)).
- Signing in, saving your profile, changing your password or profile photo,
  and joining or leaving a group no longer overwrite account changes an
  administrator made at the same moment. Blocking, unblocking or editing a
  user no longer undoes a password or profile change the user made at the
  same moment
  ([#3373](https://github.com/denisvmedia/inventario/pull/3373)).
- A sign-in or session renewal that runs while an administrator blocks the
  account now ends with the block
  ([#3373](https://github.com/denisvmedia/inventario/pull/3373)).

### Security

- Registering an email that already has an account no longer answers about
  80 ms sooner than registering a new one. The server skipped the password
  hash for a known email, so the response time told anyone sending the
  request that the email has an account; it now hashes the password either
  way
  ([#3324](https://github.com/denisvmedia/inventario/issues/3324)).
- Signing in with a password to an account that has none, such as one
  created through Google or GitHub, now pays the same password check as a
  wrong password or an unknown email. It was answered at once, which marked
  the email as such an account
  ([#3324](https://github.com/denisvmedia/inventario/issues/3324)).
- Confirming an email address no longer changes whether a deactivated or
  approval-pending account can sign in. Such an account stays inactive until
  an administrator activates it, and a request for a new verification link
  sends it nothing
  ([#3342](https://github.com/denisvmedia/inventario/pull/3342)).

### Operators

- `/healthz` and `/readyz` answer `HEAD` requests. Before, a `HEAD` request
  reached the app's start page and got `200` even when the server was not
  ready, so an uptime monitor that checks with `HEAD`, as UptimeRobot does by
  default, never saw an outage
  ([#2150](https://github.com/denisvmedia/inventario/issues/2150)).
- A server without a backup signing key makes a new one at every start, and
  a backup made before the restart no longer imports. To keep the backups
  made since the last start, pin the key the server printed then, before the
  next restart. Take the line `INVENTARIO_RUN_BACKUP_SIGNING_KEY=<key>` from
  the app's log (`docker compose logs inventario`, or `kubectl logs` of the
  combined Deployment or of the `archive` worker in split mode). With
  Compose, put `BACKUP_SIGNING_KEY=<key>` in `.env` and run
  `docker compose up -d`. `example/setup.sh` adds the line by itself when it
  reuses a `.env` from which Compose gives the app no key: with a key set in
  its `docker-compose.override.yaml`, else with the key the app printed at
  its last start, else with a new one. It warns when the log holds keys from
  earlier starts, which signed the backups made before, and when it cannot
  read the log; it stops when Compose cannot resolve the configuration or
  when the override and `.env` set different keys. With Helm, set
  `secrets.backupSigningKey`, or the key in `secrets.existingSecret`, and
  restart the app's Deployments: a changed Secret does not restart them. A key set in your own override of the root
  `docker-compose.yaml` or through the chart's `extraEnvFrom` keeps working
  and wins over the new settings. A backup signed with another key imports
  after `inventario backup resign <file>` signs it again under the current
  key ([#3395](https://github.com/denisvmedia/inventario/issues/3395)).
- An admin that already exists keeps its password: `db migrate data` applies
  the whole password rule only when it creates the admin, so a deploy that
  runs it again with a refused admin password still succeeds. On a new
  install, an `ADMIN_PASSWORD`, `INVENTARIO_MIGRATE_DATA_ADMIN_PASSWORD` or
  `setupJob.initData.adminPassword` that the rule refuses stops the setup step
  with the reason in its log, and so does `backoffice bootstrap --password`
  for a new operator
  ([#3412](https://github.com/denisvmedia/inventario/pull/3412)).
- On PostgreSQL, thumbnail generation now runs as many jobs at once as the
  per-user cap allows, `INVENTARIO_RUN_THUMBNAIL_MAX_CONCURRENT_PER_USER`
  (Helm `app.thumbnailMaxConcurrentPerUser`, 5 by default), for each user.
  Before, the whole installation ran one at a time. Each job decodes and
  resizes one image, so on worker pods with a tight CPU limit you may want to
  lower the cap; across all users, a worker takes up to
  `--thumbnail-batch-size` jobs (10 by default) per batch
  ([#3143](https://github.com/denisvmedia/inventario/issues/3143)).
- `INVENTARIO_RUN_THUMBNAIL_SLOT_DURATION` (Helm `app.thumbnailSlotDuration`)
  is removed. PostgreSQL never read it, the server now ignores it, and the
  chart, the compose files and the example setup no longer set it. A job holds
  its concurrency slot until its run ends; the thumbnail cleanup removes the
  slot of a run that died once the slot is twice
  `--detached-thumbnail-job-timeout` old, and at least 70 seconds older than
  that timeout (4 minutes by default)
  ([#3143](https://github.com/denisvmedia/inventario/issues/3143)).
- A `config.yaml` written by `inventario init-config` or copied from the
  `DEPLOYMENT.md` example spelled its keys with dashes, and Inventario ignored
  every such key without a warning; only `addr` applied. The ignored keys were
  `db-dsn` (the server ran on the in-memory database), and under `run`:
  `upload-location`, `public-url`, `jwt-secret`, `file-signing-key`,
  `file-url-expiration`, `allowed-origins`, `token-blacklist-redis-url`,
  `csrf-redis-url`, `email-provider`, `email-from`, `smtp-host`, `smtp-port`,
  `smtp-username`, `smtp-use-tls`, `max-concurrent-exports`,
  `max-concurrent-imports`, `max-concurrent-restores`, the
  `*-poll-interval` keys, `refresh-token-cleanup-interval`, the `thumbnail-*`
  keys and `detached-thumbnail-job-timeout`. Settings passed as environment
  variables or flags were not affected. To make such a key work, write it with
  underscores (`db_dsn`, `upload_location`); a key with dashes is still
  ignored. Because none of these values ever took effect, check each one
  before you rename it, and delete the keys you do not mean to set. The
  `upload_location` that `init-config` wrote points to an `uploads` directory
  under the directory it ran in, which need not be where your server keeps its
  files ([#3328](https://github.com/denisvmedia/inventario/issues/3328)).
- The back-office bootstrap setting in `config.yaml` (under the top-level
  `backoffice.bootstrap:` key) is now `mfa_enforced`, like every other key. A
  file that still says `mfa-enforced: false` creates an operator who has to
  enroll MFA. The `--mfa-enforced` flag and the Helm chart are unchanged
  ([#3328](https://github.com/denisvmedia/inventario/issues/3328)).
- `inventario users update` refuses to change a user whose stored name has a
  tab, a line break or another control character, which sign-up, the profile
  and single sign-on could save before this release, until the same call
  sets a new name with `--name`. The error names the field. Blocking such a
  user in the back office is not affected
  ([#3332](https://github.com/denisvmedia/inventario/issues/3332)).
- Check `config.yaml` for `false`, `0` and `""` values before you upgrade:
  each one now takes effect and means what the same value in the environment
  variable means. `smtp_use_tls: false` turns TLS off,
  `enable_api_docs: false` stops serving `/swagger`,
  `magic_link_login_enabled: false` turns magic-link sign-in off,
  `feature_currency_migration: false` turns currency migration off,
  `weekly_digest_send_hour_utc: 0` sends the digest at midnight UTC,
  `email_queue_max_retries: 0` stops retrying failed emails,
  `ai_vision_rate_limit_per_hour: 0` removes the hourly scan limit, and
  `db_dsn: ""` no longer means `memory://`, so `inventario run` stops with
  "unknown registry". Settings in environment variables and flags are not
  affected
  ([#3336](https://github.com/denisvmedia/inventario/issues/3336)).
- Every `inventario` and `inventool` command, help and shell completion
  aside, now refuses to start when `config.yaml` has a value that cannot be
  parsed, a key written twice, a command section written as nested keys or
  invalid YAML, or when an environment variable read by any command cannot be
  parsed, for example `INVENTARIO_RUN_SMTP_PORT=abc`. Before, such a file
  value was ignored, and such a variable was logged while the settings read
  after it in the same section lost their environment variables and defaults.
  The error names the key or the variable to fix. A variable set to an empty
  string is not such a value: for a number, true/false or duration setting
  it now counts as unset, so the file value or the default applies, where
  before it had the same effect as `abc`. A duration setting held as text,
  such as `INVENTARIO_RUN_EXPORT_POLL_INTERVAL`, also counts as unset when
  empty, where before it meant the built-in default even over a value in the
  file. The Helm chart now renders its integer settings as plain integers, so
  a large value such as `app.globalRateLimit: 1000000` reaches the server as
  `1000000` rather than `1e+06`, and a null one as empty, so the built-in
  default applies; a number with a fraction, such as `email.smtp.port: 587.5`,
  or a true/false value fails the render instead of becoming another number
  ([#3336](https://github.com/denisvmedia/inventario/issues/3336)).
- `--max-upload-bytes=0` now means the default limit of 1 GiB, as a 0 in
  `max_upload_bytes` or `INVENTARIO_RUN_MAX_UPLOAD_BYTES` already did. Before,
  the flag at 0 turned the limit off; pass a negative value for that
  ([#3336](https://github.com/denisvmedia/inventario/issues/3336)).
- `docker-compose.yaml` now passes `INVENTARIO_UPLOAD_LOCATION` from `.env`
  to the server as `INVENTARIO_RUN_UPLOAD_LOCATION`. Before, it was passed
  under a name the server does not read, so uploads stayed in `/app/uploads`
  whatever `.env` said. If your `.env` sets `INVENTARIO_UPLOAD_LOCATION` to
  anything else, copy the files from `.docker/inventario/uploads` there
  before you upgrade, or remove the line from `.env`
  ([#3336](https://github.com/denisvmedia/inventario/issues/3336)).
- An account that registered in `open` mode before the upgrade finished and
  has not confirmed its email address yet is not activated by its
  confirmation link and gets no new link. An administrator activates it:
  **Unblock user** in the back office, or
  `inventario users update <email> --active=true`
  ([#3342](https://github.com/denisvmedia/inventario/pull/3342)).
- A password set or changed on this release is stored in a new form (bcrypt
  of an HMAC-SHA-256 of the password, marked `hmac-sha256:`), and an earlier
  release cannot check it. Going back to an earlier release locks out every
  user who signed up, reset or changed a password after the upgrade, until
  they reset it again; during a rolling upgrade, a sign-in that reaches a pod
  of the earlier release fails for them the same way. Passwords stored before
  the upgrade keep working on both releases
  ([#3405](https://github.com/denisvmedia/inventario/pull/3405)).
- `inventario backoffice mfa disable` and `inventario backoffice mfa setup
  --force` now end the operator's back-office sessions: their refresh tokens
  are revoked, and when the server keeps its token blacklist in Redis (the
  server's `run.token_blacklist_redis_url` setting, or the command's
  `--token-blacklist-redis-url` flag), the back-office access tokens they
  hold are refused at once. Without a Redis blacklist, such a token keeps
  working until it expires, at most 15 minutes. When ending the sessions
  fails, the command reports it after the change was made
  ([#3386](https://github.com/denisvmedia/inventario/pull/3386)).
- `inventario users update --tenant` now stamps the moved user in the
  server's token blacklist as `--password` does, so the access tokens they
  hold are refused at once when the server keeps the blacklist in Redis
  ([#3386](https://github.com/denisvmedia/inventario/pull/3386)).
- A command that stamps the server's token blacklist prints a warning when
  the clock of its host differs from the clock of the blacklist's Redis by
  more than a second: a stamp carries the time of the host the command runs
  on, and the server compares it with the issue time of the access tokens
  ([#3386](https://github.com/denisvmedia/inventario/pull/3386)).
- `inventario tenants update --settings` now writes only the keys its JSON
  names, and `null` removes a key; a key the JSON does not name keeps its
  value, where before the whole settings object was replaced. JSON that names
  `ai_vision` is refused: the AI scan settings are edited in the back office
  ([#3386](https://github.com/denisvmedia/inventario/pull/3386)).
- `inventario users mfa-reset` now signs the user out everywhere, as turning
  two-factor authentication off in the app does: their refresh tokens and
  personal API tokens are revoked
  ([#3384](https://github.com/denisvmedia/inventario/pull/3384)).
- `inventario users update --active=false` and `--password`, `inventario users
  mfa-reset`, and a status change away from active made with `inventario
  tenants update` now stamp the users in the server's token blacklist when the
  server keeps it in Redis, so the access tokens those users hold are refused
  at once. The commands read the server's own setting
  (`INVENTARIO_RUN_TOKEN_BLACKLIST_REDIS_URL` or
  `run.token_blacklist_redis_url`) or take `--token-blacklist-redis-url`.
  When the blacklist does not answer, the command still makes the change and
  ends the sessions, then exits with an error saying the access tokens were
  not stamped. Without a Redis blacklist, an access token a user already holds
  keeps working until it expires, at most 15 minutes (30 for an impersonation
  session)
  ([#3384](https://github.com/denisvmedia/inventario/pull/3384)).
- `inventario tenants update --status=suspended` on a tenant that is already
  suspended ends its users' sessions again, as Suspend in the back office
  does
  ([#3384](https://github.com/denisvmedia/inventario/pull/3384)).

## [0.6.0] - 2026-12-13

A summary of this release is in
[the v0.6.0 release notes](.github/release-notes/v0.6.0.md).

### Added

- An item can move to another group of yours, from the item's page or for
  several items from the Items list (**Edit → Move to another group…**). Its
  photos, files, history, loans, services, maintenance and reminders go with
  it. Its tags, seller, type and custom fields are matched by name in the new
  group, or created there; when the new group already has the most item types
  it can keep, an unmatched type becomes `other`. A custom field value is
  dropped when it links to another item, when the new group uses its field's
  name for another type, or when the new group has no room for another field;
  links from other items to the moved one are dropped too. The asset ID stays
  when it is free there. When the groups use different currencies, moving one
  item asks for its values in the new currency; moving several clears their
  values in the old currency, and an item whose only price is in the old
  currency fails. A lent-out item, or one in the Trash, can't move until it
  is returned or restored
  ([#3243](https://github.com/denisvmedia/inventario/pull/3243)).

## [0.5.1] - 2026-12-13

A summary of this release is in
[the v0.5.1 release notes](.github/release-notes/v0.5.1.md).

### Fixed

- The **Model** field of the AI provider form shows the models that **Load
  models** found, as a list under the field. Before, browsers with a password
  manager took the form for a login and showed saved logins there instead. The
  API key field no longer counts as a password field, so password managers
  leave the form alone
  ([#3241](https://github.com/denisvmedia/inventario/pull/3241)).

## [0.5.0] - 2026-12-13

A summary of this release is in
[the v0.5.0 release notes](.github/release-notes/v0.5.0.md).

### Added

- A group can have its own AI photo scan setting, which replaces the
  organization's for scans in the group. In **Group settings → AI** an
  administrator or owner chooses the organization's setting, the group's own
  providers (Anthropic or OpenAI, with fallback in the listed order, **Test**
  and **Load models**), or no AI scanning. A platform admin allows this per
  organization with **Let groups set their own AI providers** on the
  tenant's **AI** tab in the back office; it is off until then
  ([#3169](https://github.com/denisvmedia/inventario/issues/3169)).
- A platform admin decides on the tenant's new **AI** tab in the back
  office whether a tenant uses the server's AI provider, its own providers,
  or no AI scanning at all. A tenant can have its own AI photo scan
  providers: Anthropic or OpenAI, each
  with its API key, model and optional endpoint, in the order a scan tries
  them. When a provider cannot be reached, times out, refuses the key, the
  model or the request, or answers with something unreadable, the scan moves
  on to the next one, and the audit row names the provider that answered. A
  **Test** button sends a small image through a provider, and **Load
  models** lists the models the provider's key may use. The keys are stored
  encrypted and never shown again
  ([#3169](https://github.com/denisvmedia/inventario/issues/3169)).
- An AI photo scan provider can set an effort: how hard the model works on
  a scan. A tenant's provider takes it on the back office's **AI** tab, the
  server's provider from `INVENTARIO_RUN_AI_VISION_EFFORT` (Helm
  `aivision.effort`). Anthropic takes `low`, `medium`, `high`, `xhigh` and
  `max` (`output_config.effort`); OpenAI takes `minimal`, `low`, `medium`
  and `high` (`reasoning_effort`, reasoning models only). Empty, the
  default, leaves the model's own default. Higher levels think longer and
  spend more output tokens
  ([#3169](https://github.com/denisvmedia/inventario/issues/3169)).

### Changed

- The add item dialog knows before anything is uploaded whether AI scanning
  is available. When the organization has no AI provider, neither its own nor
  the server's, the dialog opens on the form and says that AI scanning is not
  available, instead of failing the first scan
  ([#3169](https://github.com/denisvmedia/inventario/issues/3169)).

### Fixed

- `inventario backoffice mfa setup` and `regenerate-backup-codes` read the JWT
  secret from `INVENTARIO_BACKOFFICE_MFA_JWT_SECRET`, as their error message
  and help say; before, only `--jwt-secret` worked. Without either, they use
  the server's own `INVENTARIO_RUN_JWT_SECRET`, so inside the server's
  container they need no secret on the command line.

### Security

- The `--help` of a command no longer prints secrets. A flag's default is the
  value read from the environment or the config file, so `--help` inside the
  server's container printed the database DSN with its password, and for
  `inventario run` also the JWT secret, API keys, the SMTP password and Redis
  URLs with their passwords. URLs now show `xxxxx` for the password, and the
  other secrets show `(hidden)`. Rotate a password that `--help` printed into
  a log or a shared terminal.

### Operators

- A migration adds `location_groups.settings` (JSONB, default `{}`), where a
  group's AI providers are stored with their API keys encrypted under the
  JWT secret, as a tenant's are. The previous release keeps working against
  the new schema. `INVENTARIO_RUN_AI_VISION_DISABLE_TENANT_PROVIDERS=true`
  turns group providers off as well
  ([#3169](https://github.com/denisvmedia/inventario/issues/3169)).
- A tenant's own AI providers replace the server's provider
  (`INVENTARIO_RUN_AI_VISION_PROVIDER`) for that tenant; a tenant without them
  uses the server's; with neither, AI scanning is off for the tenant. They are
  stored in `tenants.settings` under `ai_vision`, with each API key encrypted
  (AES-256-GCM) with a key derived from the JWT secret. Set
  `INVENTARIO_RUN_JWT_SECRET`: a generated secret changes on every start and
  leaves the stored keys unreadable, and the scan then skips those providers.
  A stored key is reused only for the same kind of provider at the same
  endpoint; a new endpoint needs the key again.
  `INVENTARIO_RUN_AI_VISION_DISABLE_TENANT_PROVIDERS=true` (Helm
  `aivision.tenantProviders: false`) turns tenant providers off. A tenant endpoint
  must be a public https URL; the server refuses private, loopback,
  link-local and 100.64.0.0/10 addresses when the entry is saved and again
  when it connects, and does not follow redirects, unless `INVENTARIO_RUN_AI_VISION_ALLOW_PRIVATE_ENDPOINTS`
  (Helm `aivision.allowPrivateEndpoints`) is true. The intake worker now
  starts whenever tenants may have providers, even with no server provider.
  A batch source whose tenant has no provider waits (`ai_off`) without using
  an attempt, instead of failing
  ([#3169](https://github.com/denisvmedia/inventario/issues/3169)).

## [0.4.2] - 2026-12-12

A summary of this release is in
[the v0.4.2 release notes](.github/release-notes/v0.4.2.md).

### Fixed

- The AI photo scan works with the newest Claude models, such as
  `claude-sonnet-5-5` and `claude-opus-5-5`, set in
  `INVENTARIO_RUN_AI_VISION_ANTHROPIC_MODEL`. Inventario forced the model to
  answer through its extraction tool, and these models refuse a forced tool,
  so every scan failed as unavailable. The request now lets the model choose
  the tool and asks it to use it; an answer without the tool call still fails
  the scan. The default model stays `claude-sonnet-4-6`
  ([#3170](https://github.com/denisvmedia/inventario/issues/3170)).

### Security

- The image is built with Go 1.27.5, and `golang.org/x/net` (0.64.0) and
  `golang.org/x/crypto` (0.60.0) are updated. The Go 1.27.4 standard library
  and `golang.org/x/net` 0.63.0 had flaws in `net/http` and its HTTP/2 code,
  `mime/multipart` and `encoding/json` (GO-2026-7037, GO-2026-7038,
  GO-2026-7039, GO-2026-7049, GO-2026-7051, GO-2026-7052).

## [0.4.1] - 2026-11-29

A summary of this release, with what to check before upgrading from v0.4.0,
is in [the v0.4.1 release notes](.github/release-notes/v0.4.1.md).

### Changed

- **Download my data** leaves out a group that was deleted, also while the
  server is still removing its contents: the copy no longer holds the group,
  your notification choices in it or what you created there. The rest of the
  app already treats such a group as gone
  ([#3149](https://github.com/denisvmedia/inventario/issues/3149)).

### Fixed

- With `--tenant-base-domain` set, the links in the mail sent for a tenant
  without its own domain point at the tenant's subdomain,
  `<slug>.<base domain>`, with the scheme and the port of `--public-url`.
  Before, they pointed at `--public-url`, which serves the default tenant
  there, so a sign-in link or an invite was refused, and after a verification
  or a password reset the sign-in page belonged to the wrong tenant. The
  subdomain follows the rule the server resolves a request host with, and it
  comes from the tenant's slug, never from the request. The default tenant
  keeps a `--public-url` that names the base domain or `www`, and a slug that
  makes no host serving the tenant, such as `www` on another tenant, keeps
  `--public-url` and logs a warning
  ([#3124](https://github.com/denisvmedia/inventario/issues/3124)).
- In dark mode, a highlighted destructive menu item, such as Delete in a saved
  view's menu, reaches the 4.5:1 text contrast of WCAG AA. Its red tint is now
  10%, as in light mode; on the 20% tint it had in dark mode, the red label
  reached 4.3:1
  ([#3132](https://github.com/denisvmedia/inventario/issues/3132)).
- A thumbnail job whose run takes longer than
  `--detached-thumbnail-job-timeout` (2 minutes by default) now records the
  failed attempt and frees its concurrency slot. Before, the job stayed in
  progress, and once the cleanup put it back in the queue, the slot its run
  never freed kept it from running again for up to an hour. On PostgreSQL that
  slot held up the thumbnails of every other file too. A file whose thumbnails
  always took too long was tried again about once an hour, forever, and never
  showed as failed; now its job fails after three attempts and is listed with
  the failed jobs. The cleanup that puts a job left in progress back in the
  queue also frees the job's slot and counts the interrupted run as a failed
  attempt, so a job that keeps stopping its process fails after three attempts
  as well. A slot left behind by a run that ended any other way is removed once
  it is twice `--detached-thumbnail-job-timeout` old (4 minutes by default)
  instead of after an hour
  ([#3134](https://github.com/denisvmedia/inventario/issues/3134)).
- The red Sign out, Remove, Revoke and Delete menu items reach the 4.5:1 text
  contrast of WCAG AA when highlighted. They drew their red label on the amber
  highlight of the other menu items, at 3.65:1 in light mode and 1.14:1 in
  dark mode; they now take the red tint of the other destructive menu items,
  and their icons turn red too
  ([#3141](https://github.com/denisvmedia/inventario/issues/3141)).
- **Download my data** no longer fails when a group you belonged to is deleted
  while your copy is being prepared. A deleted group stays until the server's
  next cleanup, every 5 minutes by default; a copy prepared while that cleanup
  removed the group or its files could show as **Failed**, and the daily limit
  kept you from requesting another until the next day
  ([#3149](https://github.com/denisvmedia/inventario/issues/3149)).

### Operators

- `inventario db migrate up` exits with status 4 when the database's
  migration history does not match the release's migrations: the database
  records newer migrations but lacks one of the release's, an applied
  migration's file changed, an applied migration older than the release's
  newest has no file in it, or a pending migration is older than the newest
  applied one. These exited with status 1 before, so the compose
  `inventario-migrate` service, the Helm setup Job and the `migrate` init
  container retried them for about five minutes, although a retry gets the
  same answer. They now stop at once, as they do on status 3 for a migration
  left dirty. The `k8s/` manifests and the example compose stack, which
  retried every failure 15 times, now stop on status 3 and 4 too. Status 1
  still means a failure a retry can clear, such as an unreachable database
  ([#3127](https://github.com/denisvmedia/inventario/issues/3127)).
- A migration whose transaction fails on a conflict with another session (a
  deadlock, a serialization failure, or a lock held past the migration's
  `lock_timeout`) no longer leaves the database recorded as dirty. Its
  transaction rolls back, and `inventario db migrate up` removes the
  migration's row from `schema_migrations`, logs a warning that says so, and
  exits with status 1, so the retry of the compose `inventario-migrate`
  service, the Helm setup Job and the `migrate` init container runs the
  migration again. Before, the row stayed in state `failed`, the retry
  stopped with status 3, and an operator had to clear the row by hand. Every
  other failure still stops for an operator as before: an error in the data
  or the SQL, or a statement that reaches the migration's `statement_timeout`,
  keeps its row, and the retry exits with status 3. So does any failure of a
  migration that runs without a transaction. The chart README, "When a
  migration fails", says how to clear the row of a migration whose
  transaction rolled back once its cause is fixed
  ([#3139](https://github.com/denisvmedia/inventario/issues/3139)).
- A database transaction of a signed-in user or a group now sends the three
  `SET` statements that set its row-level security context (the role, and
  the tenant and user or group it serves) in one round trip instead of
  three. Each such transaction makes two fewer round trips to PostgreSQL.
  `inventario_db_queries_total` and `inventario_db_query_duration_seconds`
  count two fewer queries with `operation="other"` per transaction
  ([#3115](https://github.com/denisvmedia/inventario/issues/3115)).
- The server keeps each database statement prepared on its connection again,
  so a statement it has run before takes one round trip to PostgreSQL instead
  of two, and PostgreSQL does not parse it again. This takes back the round
  trip per statement that v0.4.0 added: `inventario_db_query_duration_seconds`
  falls by about one round trip per statement once the new pods serve traffic.
  PostgreSQL may also switch a prepared statement to a generic plan after five
  runs. If a query gets slower after the upgrade,
  `ALTER ROLE <user of INVENTARIO_DB_DSN> SET plan_cache_mode = force_custom_plan`
  makes new connections plan each run again. Every query names the columns it
  reads, so a migration that adds a column, or drops one the previous release
  neither maps nor names, leaves the previous release's pods working during a
  rolling upgrade. A migration that changes a column's type, length, precision
  or collation still fails each of their prepared statements that reads the
  column, once per connection
  ([#3136](https://github.com/denisvmedia/inventario/issues/3136)).
- `INVENTARIO_DB_DSN` must still reach PostgreSQL itself or a pooler in
  session mode, now because a prepared statement exists only on the backend
  that prepared it. Behind PgBouncer in transaction mode, a query fails with
  `prepared statement "stmtcache_…" does not exist` when its transaction runs
  on a backend that did not prepare it, unless PgBouncer 1.21 or later tracks
  prepared statements (`max_prepared_statements` above 0, the default from
  1.24 on). Inventario is not tested behind such a pooler
  ([#3136](https://github.com/denisvmedia/inventario/issues/3136)).

## [0.4.0] - 2026-11-29

A summary of this release, with what to do before upgrading from v0.3.x, is
in [the v0.4.0 release notes](.github/release-notes/v0.4.0.md).

### Fixed

- Behind an ingress or another reverse proxy, users no longer share one
  sign-in budget once the trusted proxy list covers the proxy. The per-address
  limits on sign-in (magic links and the back
  office included), token refresh, registration, resending the verification
  email and the public photo scan counted the proxy's address for every
  request, so the sixth sign-in within 15 minutes, by anyone, was refused with
  429. They now count the client address resolved through the trusted proxies,
  as the global limit does. With the list empty they still count the proxy's
  address; see Operators for the setting
  ([#3100](https://github.com/denisvmedia/inventario/issues/3100)).
- Links in the mail sent for a tenant with its own domain point at that domain
  instead of `--public-url`: email verification, password reset, sign-in
  links, group invites, reminders, the weekly digest and the personal data
  export email. The public URL serves another tenant or none, so a sign-in link
  or an invite was refused there, and after a verification or a password reset
  the sign-in page belonged to the wrong tenant. The link takes the scheme of
  `--public-url` and its host from the tenant's stored domain, never from the
  request. A tenant without a domain, and so every single-tenant installation,
  keeps its links on `--public-url`
  ([#3101](https://github.com/denisvmedia/inventario/issues/3101)).
- Going back to the previous release after an upgrade that changed the
  database left Inventario down: the migration step of the previous release
  refused the newer database, so its stack or its pods never started. Going
  back to this release from the next one works; going back to v0.3.0 still
  needs the restore, as Operators says
  ([#3121](https://github.com/denisvmedia/inventario/issues/3121)).
- During a rolling upgrade, a pod of this release no longer fails a request
  per query and database connection when a later release's migration adds a
  column, or drops one the pod does not use. Pods kept each query prepared on
  each connection, and PostgreSQL refuses a prepared `SELECT *` once after its
  table's columns change (`cached plan must not change result type`), so an
  old pod failed requests until each query was prepared again. The server now
  keeps no statement prepared, and PostgreSQL describes each one when it runs.
  A query outside a transaction can still fail in the rare case that the
  migration commits between the describe and the run. v0.3.0 pods still fail
  once per query and connection during the upgrade to this release, as
  `PRODUCTION.md` (Appendix C, "Upgrading from v0.3.x") says
  ([#3112](https://github.com/denisvmedia/inventario/issues/3112)).
- `inventario db migrate up --dry-run` passed a database the real run
  refuses: a migration left dirty, a gap in the applied migrations, an
  applied migration whose file changed, and one the binary has no file for
  that is older than its newest migration. The dry run now makes the same
  checks and logs the statements it would run
  ([#3121](https://github.com/denisvmedia/inventario/issues/3121)).
- Tenants, accounts, groups, invitations and tags created on PostgreSQL now
  record when they were created, and a change to one records when it was last
  changed. These timestamps were stored as year 1, so `inventario tenants
  get`, `list` and `delete` and `inventario users get`, `list` and `delete`
  printed `0001-01-01 00:00:00`, and the back office, Settings, the profile
  page and the members page showed no creation date. A file restored from a
  backup that has no creation time gets the time of the restore, and an
  invitation archived when its group is purged records when it was archived.
  Nothing backfills the rows created before this release: they keep
  `created_at` `0001-01-01 00:00:00`, and the same `updated_at` until the row
  next changes. For a tenant or user without a creation time the commands
  print `<unknown>`, and `delete` leaves the line out
  ([#3102](https://github.com/denisvmedia/inventario/issues/3102),
  [#3120](https://github.com/denisvmedia/inventario/issues/3120)).
- A thumbnail job that a stopped or crashed process left in progress no
  longer blocks the file's thumbnails for good. The thumbnail worker's cleanup
  (`--thumbnail-cleanup-interval`, 5 minutes by default) puts such a job back
  in the queue once it has been in progress for twice
  `--detached-thumbnail-job-timeout` (4 minutes by default)
  ([#3117](https://github.com/denisvmedia/inventario/issues/3117)).
- A server that runs as separate API and worker processes now also records
  the size of an export whose size could not be read after the archive was
  written, so the group's storage usage counts it. The `housekeeping` worker
  group of `inventario run workers` runs the file-size backfill that only
  `inventario run all` ran before. The backfill writes only the size, so an
  edit made to a file while it runs is kept
  ([#3117](https://github.com/denisvmedia/inventario/issues/3117)).
- Status, tag, file category and error colors reach the 4.5:1 text contrast
  of WCAG AA in light and dark mode. The warranty and export status badges,
  the dashboard's warranty figures, tag chips, the category chips and icons
  on the Files page, the User role badge, error text and the danger zone
  were too light to read on their tinted backgrounds in light mode, and some
  of them in dark mode too. In light mode these colors are now darker, and
  the warranty health bars and tag color dots with them
  ([#3106](https://github.com/denisvmedia/inventario/issues/3106),
  [#3107](https://github.com/denisvmedia/inventario/issues/3107),
  [#3108](https://github.com/denisvmedia/inventario/issues/3108),
  [#3109](https://github.com/denisvmedia/inventario/issues/3109)).
- The Generated and Total Items labels of the insurance report, the address
  on a location page and the note of a seller are no longer faded below a
  readable contrast
  ([#3110](https://github.com/denisvmedia/inventario/issues/3110)).
- Screen readers and voice control get the name you see on screen for the
  group switchers, the top bar's search field, file cards and file rows,
  search results, the group tiles on your profile, the group icon picker,
  **Attach existing** on a location or area, and the drop zones for a backup
  file and for item photos. These controls carried a different, hidden name,
  so saying the visible text did not reach them. The storage usage bar, the
  insurance report's item and location pickers and the back office's member
  role pickers have a name now, and the report's photo size buttons read as
  toggle buttons
  ([#3098](https://github.com/denisvmedia/inventario/issues/3098)).
- On the new item form, Enter on a staged photo's remove button removes the
  photo instead of opening the file picker, and the hidden file input is no
  longer a stop for the Tab key
  ([#3098](https://github.com/denisvmedia/inventario/issues/3098)).

### Security

- `X-Forwarded-Proto` and `X-Forwarded-Host` are read only from a trusted
  proxy, by the same rule as `X-Forwarded-For`. Any client could send them
  before: `X-Forwarded-Proto` decided the `Secure` flag of the auth cookies,
  the HSTS header and the scheme of the links the server builds, and
  `X-Forwarded-Host` the host of the invite link emailed when `--public-url`
  is not set. With the trusted proxy list empty, `X-Forwarded-Proto: https`
  from any peer still counts, so an installation behind a TLS-terminating
  proxy that has not set the list keeps its `Secure` cookies and HSTS. Such a
  claim can only add protections to the response to the request that carries
  it ([#3103](https://github.com/denisvmedia/inventario/issues/3103)).
- A password-reset token is redeemed only through the tenant it was issued in.
  Through another tenant's host it gets the answer an unknown token gets and
  stays unused. Before, a leaked reset link worked through any host the
  installation serves
  ([#3123](https://github.com/denisvmedia/inventario/issues/3123)).
- The per-address rate limits on sign-in, token refresh, registration,
  resending the verification email, the public photo scan, the global limit
  and API tokens count an IPv6 client by its /64 network instead of its full
  address. A client with native IPv6 usually holds a whole /64 and could take
  a fresh sign-in budget from every address in it. Devices that share a /64,
  usually one home or office, now share these limits, as devices behind one
  IPv4 address already do. IPv4 clients, IPv4-mapped IPv6 addresses included,
  are counted by address as before, and the address the audit log, the
  session list and the sign-in history record does not change
  ([#3104](https://github.com/denisvmedia/inventario/issues/3104)).
- The audit log, the session list and the sign-in history no longer record an
  address that a client writes into `X-Forwarded-For` or `X-Real-IP`. They
  record the client address the rate limits use: the TCP peer, or the client a
  trusted proxy names
  ([#3100](https://github.com/denisvmedia/inventario/issues/3100)).

### Operators

- Upgrade to this release only from v0.3.0, after it has moved every file
  attachment. This release drops the `linked_entity_type`,
  `linked_entity_id` and `linked_entity_meta` columns of `files`, with their
  indexes; v0.3.0 moves the attachments v0.2.x kept there to `file_links`
  when it starts. The move has finished when
  `SELECT count(*) FROM files WHERE COALESCE(linked_entity_type, '') <> ''`
  returns 0. Until it does, `inventario db migrate up`, the dry run
  included, stops before it applies anything and says how many files still
  have a value there, so a database that skipped v0.3.0 keeps its
  attachments: upgrade it to v0.3.0 first. The pods of this release no longer
  run the move or log `legacy file links moved`. The upgrade from v0.3.0 needs
  no scale to zero, because v0.3.0 pods do not name the dropped columns in
  their writes. Right after the migration, each v0.3.0 pod can still fail a
  few file requests, once per database connection, because PostgreSQL
  refuses the `files` queries it had prepared before the columns changed;
  it then recovers, and no stored data is lost. `PRODUCTION.md` (Appendix C,
  "Upgrading from v0.3.x") has the steps
  ([#2898](https://github.com/denisvmedia/inventario/issues/2898)).
- `--trusted-proxies` (`INVENTARIO_RUN_TRUSTED_PROXIES`, Helm
  `app.trustedProxies`) lists the reverse proxies whose `X-Forwarded-For`,
  `X-Real-IP`, `X-Forwarded-Proto` and `X-Forwarded-Host` the server reads.
  The client address it resolves keys every per-address rate limit and is the
  IP the audit log, sessions and sign-in history record. Behind an in-cluster
  ingress controller, set it to the pod CIDR: `10.42.0.0/16` on k3s, where the
  Traefik Service also needs `externalTrafficPolicy: Local`. GKE Ingress needs
  the Google Front End ranges and the Ingress's own address instead.
  [PRODUCTION.md §B8](PRODUCTION.md#b8-ingress--tls) has the steps and a
  check. Left empty, every user shares the controller's sign-in budget, the
  records show the controller's address, and of these headers only
  `X-Forwarded-Proto: https` is read, from any peer.
  `--global-rate-trusted-proxies`,
  `INVENTARIO_RUN_GLOBAL_RATE_TRUSTED_PROXIES` and
  `app.globalRateTrustedProxies` keep working as the older name of the same
  setting; when both names are set, their lists are merged
  ([#3100](https://github.com/denisvmedia/inventario/issues/3100),
  [#3103](https://github.com/denisvmedia/inventario/issues/3103)).
- When the trusted proxy list is set, make sure it covers the proxy or ingress
  controller that terminates TLS. The server now ignores `X-Forwarded-Proto`
  from a peer outside the list, so behind an unlisted proxy the auth cookies
  lose `Secure` and HSTS is not sent. The `Forwarding headers ignored` warning
  names such a peer in `ip` and the headers it ignored in `headers`.
  [PRODUCTION.md §B8](PRODUCTION.md#b8-ingress--tls) has the details
  ([#3103](https://github.com/denisvmedia/inventario/issues/3103)).
- If you set `--global-rate-trusted-proxies`,
  `INVENTARIO_RUN_GLOBAL_RATE_TRUSTED_PROXIES` or
  `app.globalRateTrustedProxies` for v0.3.0, re-check the list before
  upgrading. In v0.3.0 it affected only the global and API token limits; it now
  also decides the sign-in, refresh, registration and photo scan limits and the
  IP the audit log, sessions and sign-in history record. A wide list chosen for
  the global limit alone, such as `10.0.0.0/8` or `0.0.0.0/0`, lets any client
  inside it pick its sign-in rate-limit key and its recorded address. The
  server logs a warning at startup when the list contains `0.0.0.0/0` or
  `::/0` ([#3100](https://github.com/denisvmedia/inventario/issues/3100)).
- When the trusted proxy list covers the pod CIDR, keep the app Service
  `ClusterIP` (Helm `service.type`, the default) and let traffic in only
  through the ingress. A `NodePort` or `LoadBalancer` Service delivers Internet
  traffic from inside the pod CIDR after source NAT, so any client could pick
  its key and recorded address through `X-Forwarded-For`. The Helm install
  notes warn about this combination
  ([#3100](https://github.com/denisvmedia/inventario/issues/3100)).
- The server keeps no statement prepared, so PostgreSQL describes each
  statement and then runs it, and both round trips must reach the same
  backend. A pooler that may switch backends between them, such as PgBouncer in
  transaction mode, breaks the statements that run outside a transaction;
  point `INVENTARIO_DB_DSN` at PostgreSQL itself or at a pooler in session
  mode ([#3112](https://github.com/denisvmedia/inventario/issues/3112)).
- Most database statements now take one more round trip to PostgreSQL, and
  PostgreSQL plans each one when it runs instead of reusing a prepared plan.
  BEGIN, SET and COMMIT do not change. Against a local test database this
  added about 0.12 ms to reading one file and 0.2 ms to listing a page of 50
  files; across a network, add the round-trip time once more per statement.
  `inventario_db_query_duration_seconds` times both round trips, so it steps
  up by about one round trip per statement once the new pods serve traffic;
  expect that when you watch latency during the rollout
  ([#3112](https://github.com/denisvmedia/inventario/issues/3112)).
- `inventario db migrate up` accepts a database a newer release migrated. When
  every migration of its own is applied, and every migration the database
  records that it does not have is newer than all of its own, it logs a
  warning (`schema_migrations records migrations newer than the binary's
  embedded migrations`), applies nothing and exits 0. Going back to this
  release from the next one therefore works without a restore, even after that
  release's migrations ran, in the compose `inventario-migrate` service, the
  Helm setup Job and the `migrate` init container alike. That relies on the
  expand-contract rule: each release's migrations must keep working with the
  previous release's code (Appendix C of `PRODUCTION.md`). The rule covers the
  previous release only. `migrate up` accepts a database two or more releases
  ahead just the same, since it cannot tell them apart, and going back that
  far needs the backup taken before the first upgrade you are reversing
  restored. So does going back from a release whose migrations the previous
  release cannot run against, or that writes values the previous release does
  not know; such a release says so in its `### Operators` notes, so read them
  before going back without a restore. `migrate up` still refuses a database
  that records newer migrations but lacks one of its own, a migration left
  dirty (a newer release's migration that stopped partway included, with exit
  status 3), an applied migration whose file changed, and one it has no file
  for that is older than its newest migration
  ([#3121](https://github.com/denisvmedia/inventario/issues/3121)).
- Going back from this release to v0.3.0 needs the backup taken before the
  upgrade restored once this release's migration has run, fully or in part.
  v0.3.0 and earlier refuse a database that records a migration they have no
  file for, so the compose `inventario-migrate` service, the Helm setup Job
  of a re-pinned upgrade and the migrating init container all fail. The same
  holds for going back to v0.3.0 or earlier from a later release, with the
  backup taken before the first upgrade you are reversing. An upgrade refused
  before any migration ran, by the legacy file link check for example, needs
  no restore. The rollback guidance of v0.3.0 in `QUICKSTART.md`, Appendix D
  of `PRODUCTION.md` and the Helm chart README called rolling the image back
  safe or usually enough. These guides now show how to tell from
  `schema_migrations` whether a migration ran, and the `inventario db migrate`
  help describes these cases
  ([#3113](https://github.com/denisvmedia/inventario/issues/3113),
  [#3121](https://github.com/denisvmedia/inventario/issues/3121)).
- `inventario db migrate down` is removed. It never ran a down migration; it
  returned an error that said the integration was not implemented. A
  subcommand that `inventario db migrate` does not have, `down` included, now
  fails instead of printing the help and exiting with status 0. To roll a
  release back in production, fix forward or go back to the previous
  release; Appendix D of `PRODUCTION.md` names the cases that need the
  restore. On a development database, run the down migrations with the Ptah
  CLI, as Appendix D shows
  ([#3113](https://github.com/denisvmedia/inventario/issues/3113)).
- When `inventario` exits normally, the server after a shutdown signal or any
  CLI command after its work, it now closes its PostgreSQL connections instead
  of leaving them to the operating system. The close refuses new statements at
  once and waits up to 5 seconds for the statements already running and the
  transactions still open. Work still running at exit, such as the status
  write of an export, import or restore, a thumbnail job or a tenant deletion
  started from the back office, may log `sql: database is closed`; a tenant
  deletion must then be sent again, as before. When a transaction is still
  open after 5 seconds, the process exits anyway and logs this warning:
  `Database connections still in use at exit; exiting without waiting for them`
  ([#3117](https://github.com/denisvmedia/inventario/issues/3117)).
- `inventario run all` and `inventario run workers` no longer wait up to 30
  seconds for a batch of thumbnail jobs before they shut down. The jobs still
  running end with the process
  ([#3117](https://github.com/denisvmedia/inventario/issues/3117)).
- The six private-alpha exit probes have a runbook,
  [devdocs/alpha-exit-probes.md](https://github.com/denisvmedia/inventario/blob/master/devdocs/alpha-exit-probes.md),
  and scripts in `probes/` that run them against a live instance and end
  with a PASS or FAIL line carrying the measured numbers: the sign-in rate
  limit, a backup restored and diffed against the live database, a Playwright
  subset, the alert rules and their delivery, photo-scan latency, and a tenant
  onboarded from `inventario tenants create` to its deletion
  ([#2458](https://github.com/denisvmedia/inventario/issues/2458)).
- The restore drill in `devdocs/disaster-recovery.md` runs
  `inventario db bootstrap apply` before the restore, since a fresh server
  lacks the roles the row security policies name, and deploys the scratch
  copy with the API only, no ingress and stub email, so it sends no mail to
  real users and purges no files from the shared object store
  ([#2458](https://github.com/denisvmedia/inventario/issues/2458)).

## [0.3.0] - 2026-11-28

A summary of this release, with what to do before upgrading from v0.2.x, is
in [the v0.3.0 release notes](.github/release-notes/v0.3.0.md).

### Added

- The Collection set. A group admin or owner can add it from **Sections** in
  the group settings: it creates the item types Art, Books, Coins, Stamps,
  Records, Watches and Cards and the custom fields Condition (Mint, Very
  good, Good, Fair, Poor), Catalog reference, Edition or variant, Signed,
  Provenance, Certificate of authenticity, Appraised value and Appraisal
  date, each offered on every one of those types. The names are English. A
  type or field the group already has under one of these names, ignoring
  case, is used instead of a new one and never removed. Adding again creates
  only what is missing, including a field of the set that is not offered on
  all of its types yet, so the set shows as partly added until each field is
  on each type; a set entry whose name another set row was renamed to is
  shown as taken and not created again. Removing asks first, from a
  status checked again when the confirmation opens, listing what is deleted
  and what stays and why. It deletes only the types and fields the
  confirmation listed that the set created and no item or draft uses, Trash
  included, names any it kept because they changed in between, and keeps the group's
  last type only when the removal would leave it none. Links the set made to the group's own types and fields stay. The
  create group page asks what the group is for: **Household items**, or
  **Collection**, which creates the group with the set and with Warranties
  hidden. `GET`, `POST` and `DELETE /groups/{groupID}/collection-set` read,
  add and remove the set. `DELETE` takes the `item_type_ids` and
  `custom_field_ids` to delete and reports `kept_item_types` and
  `kept_custom_fields` in its meta, and `POST` answers 409 `item_set.changed`
  when rows change under it twice. Adding and removing are admin-only and
  recorded in the audit log with what they created or deleted; personal API
  tokens may read the set. `POST /groups` takes `collection_set` and reports
  the outcome in `meta.collection_set`; an update with `collection_set`, true
  or false, is refused. Each field of `GET /collection-set` reports
  `missing_templates`, the number of the set's types that do not offer it
  yet; it is a count and names none of them. Backups record which types and fields
  the set created, as INB format 3.8; older backups restore as before
  ([#1607](https://github.com/denisvmedia/inventario/issues/1607)).
- The **Add item** dialog uses what the AI scan suggests for each file:
  on the **Files** step a scanned file gets its **Invoice**, **Manual**,
  **Warranty** or **Photo** tag as a chip marked with a sparkle, and its
  suggested title replaces the file name. A title the user typed or a
  suggested title the user changed, one of those tags the user set, and
  every suggested tag the user removed stay as they are, also when the file
  is scanned again. A scan no longer
  overwrites what the form holds: the review shows the user's value next to
  the scan's and leaves that field unticked, and ticked scanned tags are
  added to the form's tags. The files saved with a draft show their title
  and tags on the **Files** step and can be changed there. In a batch of
  files, a file gets the tag and the title its scan suggests in the same
  step that marks it scanned, so the batch page, the batch list and the
  inbox show them as soon as the scan is done, without a reload
  ([#1626](https://github.com/denisvmedia/inventario/issues/1626),
  [#2940](https://github.com/denisvmedia/inventario/issues/2940)).
- Personal data export (GDPR Art. 20). `POST /users/me/data-exports` asks for
  a copy of the caller's own data: their profile, settings and group
  memberships, and in each group the items, files with their bytes, loans,
  maintenance schedules, service records, reminders, supply links, open
  drafts, saved views and history entries they created. Items and files in
  Trash are included, a file that went to Trash with its item too, and so
  are the loans, maintenance schedules and service records of an item in
  Trash ([#3035](https://github.com/denisvmedia/inventario/issues/3035)). A
  history entry holds only the fields it changed, with the values it set. An
  item's location, area, seller, type and tags are given by name; other members
  appear only as ids, never by name or email. A file whose bytes are no
  longer in storage is listed as missing. The archive is a plain `tar.gz` of
  JSON documents and files whose manifest has kind `personal_data_export`; it
  is not a group backup, and the restore upload refuses one with 422
  `restore.personal_data_export`. The export worker builds it in the
  background and emails the user when it is ready; a build cut short by a
  restart is queued again, three builds in all, and a build whose worker
  stops during the third fails the export with "the worker stopped before
  the personal data export finished"
  ([#2942](https://github.com/denisvmedia/inventario/issues/2942)). One
  request is allowed per day (429 `data_export.rate_limited` with `Retry-After` and `retry_at`), the
  archive is deleted after 7 days or with the account, only its owner can
  list and download it, an impersonation session can neither request nor
  download one, and each request and download is recorded in the audit log.
  `GET /users/me/data-exports` lists the exports and when the next request is
  allowed; `POST /users/me/data-exports/{id}/download-url` returns a signed
  download link that works only in the browser session that asked for it
  (403 `data_export.session_required` without the session cookie). In the
  app, **Download my data** in Preferences → Account requests a copy, lists
  the copies with their status, size and deletion date, and downloads a
  finished one; the button stays disabled until the next request is allowed.
  The delete-account dialog links to it, and the restore upload names a
  personal data export when one is chosen
  ([#2177](https://github.com/denisvmedia/inventario/issues/2177)).
- The AI scan suggests a type (invoice, receipt, manual, warranty, product
  photo or other) and a short readable title for each file it reads, in the
  language of the document. The scan response gains `files`, one entry per
  file with its `index`, `document_type` and `title`, each with a
  confidence; the scan-level `document_type` stays and is derived from the
  files when the model gives none. **Add items from files** sets the
  suggestions on the files once they are scanned: the **Invoice** tag for an
  invoice or a receipt, **Manual**, **Warranty** or **Photo** for the
  others, and the title. Only a file that still has the title and the tags
  of its upload changes, so a file you renamed or gave one of those tags
  keeps what you gave it and a rescan does not change it again
  ([#1626](https://github.com/denisvmedia/inventario/issues/1626)).
- Two item statuses for every group: **Donated** and **Stolen**, next to
  Sold, Lost, Disposed and Written Off. They are set like the other end
  statuses, from the item page or the bulk **Set status** menu, with a date
  and an optional note and no sale price. The status filter, saved views,
  search and the API's `status` parameter take `donated` and `stolen`. Like
  the other end statuses, such an item leaves the default items list, the
  inbox counts, the upcoming warranties, the location insurance report and
  every total; its single-item insurance report still opens from its page.
  Backups carry the new statuses, and older backups restore as before.
- Hidden sections. A group admin or owner can hide Warranties, Maintenance
  and repairs (with In service), Loans, and Upcoming for every member, from
  the new **Sections** part of the group settings. A hidden section leaves
  the sidebar, the command palette, the Dashboard, the item form and the
  item's actions and tabs; a link to its page shows a notice with a way to
  the settings. Items keep the data they hold and still show it, and no
  write is refused. While a section is hidden, its reminder emails stop and
  the weekly digest leaves its lines out; showing it again resumes them.
  Existing groups hide nothing. The group resource gains `hidden_sections`
  (`warranties`, `maintenance`, `loans`, `upcoming`), which every member
  reads; `PUT /groups/{groupID}/hidden-sections` replaces the list and is
  admin-only, and creating or updating a group takes `hidden_sections` too.
  An unknown section is refused with 422 and the validation code
  `validation_invalid_group_section` on `hidden_sections`; duplicates are
  dropped. Like the group name and icon, the setting is not part of a backup
  ([#1607](https://github.com/denisvmedia/inventario/issues/1607)).
- Custom fields. A group keeps up to 200 fields of its own, each with a name
  (unique in the group, ignoring case) and a type that never changes: text,
  long text, number, money, date, yes/no, select, URL or a link to another
  item of the group. The new **Custom fields** page in the sidebar adds,
  renames and deletes them; the item forms fill them in (an **Add field**
  menu offers the group's fields), the item page and the single-item
  insurance report list an item's values, and a link shows the linked item
  by name, marked when it is in the Trash. Items store a value per field;
  zero, `false` and empty text are values, distinct from no value. A number
  is returned as a decimal string, so no digit is lost; a write takes a
  string or a JSON number. Renaming a field or a select option keeps its
  values, and deleting a field that items or saved drafts have values for
  asks to confirm with the number of items and drafts that lose a value,
  and asks again when that number changed meanwhile (the API needs
  `delete_values=true`, 409 `custom_field.in_use` otherwise, with the item
  and draft counts, and refuses a delete whose `expected_values`, drafts
  included, is not the current count). A field can be
  offered on some item types, each with an optional default: picking the
  type in an item form shows the field and fills in the default where the
  item has no value. On **All Items**, the **Fields** menu filters by custom
  field values (typed comparisons, ranges with "at least" and "at most"),
  **Sort by** lists the custom fields, the list layout shows up to four of
  them as **Columns**, and search finds their text and names the field it
  matched. A saved view or link that names a deleted field marks it
  "Deleted field".
  The API gains `/g/{slug}/custom-fields`, whose list gives each field's
  `draft_count`; item writes take `custom_fields`
  and refuse a value its field cannot hold with 422
  `custom_field.invalid_value`, the reasons under
  `data.attributes.custom_fields.<field id>`; the items list filters
  with `cf=<field id>:<op>[:<value>]` and sorts with `sort=cf.<field id>`,
  names linked items in `meta.linked_items`, saved views keep both, and
  search reads text fields and option labels. AI
  scan fills the group's fields except money and links, after the member
  reviews them. A draft of a new item keeps the values typed in the Add item
  dialog, and promoting it checks and writes them with the new item. Backups
  carry the fields, templates and values, also those of drafts (format
  3.6), and a restore matches a field by the field it was backed up from,
  then by name and type, and an option by the option, then by label,
  creating the missing ones
  ([#2803](https://github.com/denisvmedia/inventario/issues/2803)).
- A **What's new** page at `/whats-new` lists the releases the running server
  contains, newest first, each with its changes as this file has them. The
  **What's new** row in **Settings → Help & support** opens it instead of the
  GitHub Releases page. A dot on that row, on the **Help & support** tab and
  on **Help** in the sidebar marks a release the user has not seen, and
  opening the page clears it. The newest release a user has seen is a setting
  on the server (`whats_new.last_seen_version`), so the dot follows the user
  across devices. System administrators also see the **Operators** section of
  each release; for other users, a release with nothing else brings no dot
  ([#1386](https://github.com/denisvmedia/inventario/issues/1386)).
- Documents from other systems: `POST /g/{groupSlug}/intake` turns a document
  that another system such as Paperless-ngx sends into a draft in the inbox,
  with the document attached when it is sent, its address among the draft's
  links, and the title, seller, purchase date and amount it names. A value it
  does not send stays unknown, and no AI scan runs. The endpoint takes a
  form, a multipart form with the document in `file`, or a flat JSON object,
  and accepts only an API token that may write, for a member who is not a
  viewer. The source system, its instance and the document id identify a
  document in the group: sending it again with the same values answers 200
  and makes nothing, and with other values answers 409
  `intake.document_changed` and changes nothing, also after the draft was
  discarded or became an item. The address is stored and shown, never
  fetched. A draft's inbox row says **From Paperless-ngx** and links to the
  document there, and the item made from it shows the same in a **Source**
  row; `GET /intake/documents` lists the delivered documents by draft or
  item. Full database backups carry the record (format 3.7; an older reader
  restores without it). The user guide has a Paperless-ngx recipe
  ([#2809](https://github.com/denisvmedia/inventario/issues/2809)).

- Add items from files: drop receipts, invoices and product photos on the
  Items page, or pick them with **Add from files**, and the AI scan reads them
  on the server in the background. Each file is a separate purchase unless
  **All files show one item** is on. The review page lists each purchase with
  the products found; the member keeps some of them, adjusts the quantity and
  the fields each draft takes, and gets exactly one draft per kept product. A
  draft takes the amount of its own receipt line, never the receipt total, and
  a value the scan did not read stays unknown. Every draft links the files of
  its purchase, so one receipt serves all its items. Choices and outcomes are
  stored on the server: the review shows the same state on any device, opening
  it never starts a scan, retrying only queues unfinished files, and repeating
  the request after a lost response makes no second draft. Scans count against
  the member's hourly scan limit and wait in the queue when it is reached.
  Batches are listed in an **Added from files** card on the Items page with a
  summary such as "2 drafts created, 1 file unreadable", and the Inbox lists
  every batch that is not finished, with its progress, until each file is
  scanned and each product has a draft or is left out; a file that could not
  be read keeps its batch there until it is retried or the batch is removed.
  The dialog refuses a HEIC photo up front and says to save it as JPEG.
  Batches are not in backups; a full replace removes them. The new API is
  `/intake` (limits, sessions with a client key, candidate review, drafts,
  cancel, resume, rescan, delete), `GET /inbox` lists the open batches
  (reason `intake`, kind `intake_session`, with their progress in `intake`),
  and the AI scan now reports the quantity of a product line
  ([#2810](https://github.com/denisvmedia/inventario/issues/2810)).

- An Inbox page lists what in the group is still unfinished: the drafts of
  new items and the items marked as draft. Each row says why it is there and
  offers the step that clears it: Continue opens a draft in the Add item
  dialog over the inbox, Discard deletes it, and Mark as reviewed turns an
  item's draft switch off, with Undo. Tabs filter by reason. The sidebar entry
  shows the number of records that need attention, counting each record once,
  and the dashboard shows a "Needs attention" card while there are any. A
  Missing details section links the No location and untagged item lists,
  which stay out of the inbox: a missing detail is not unfinished work. The
  Items page shows a line with an Open inbox button in place of the Drafts
  card. The new API is `GET /inbox` (paged, filtered by `reason`) and
  `GET /inbox/count`
  ([#2794](https://github.com/denisvmedia/inventario/issues/2794)).

- The Items page has a Missing filter for items without a photo, without a
  purchase price or without a purchase date. An unknown price or date counts
  as missing even after the item was reviewed with it; a price of 0 is a
  price. The inbox's Missing details section lists these three next to No
  location and No tags, each with the number of items its link shows, and
  none of them adds to the inbox count. Saved views keep the new filters. The
  item query API takes `no_photo`, `no_purchase_price` and
  `no_purchase_date`, and `GET /inbox/checks` returns the counts
  ([#2794](https://github.com/denisvmedia/inventario/issues/2794)).

- The items to review can be checked one after another. Review one by one
  on the inbox opens the first of them, and an item opened from the inbox
  shows a review bar: Mark as reviewed turns its draft switch off and opens
  the next item, or returns to the inbox after the last one; Skip opens the
  next item unchanged. Previous, Next and Save and next in the edit form walk
  the same list. Continue on a draft opens the Add item dialog on the first
  step that still needs input instead of Basics, with the field to correct
  marked. Mark as reviewed, on the inbox and in the review bar, changes the
  draft switch alone, so an edit of the item saved at the same moment is
  kept; the new API is `PATCH /commodities/{id}/draft`
  ([#2794](https://github.com/denisvmedia/inventario/issues/2794)).

- Save as draft in the Add item dialog saves the form and its files on the
  server as a draft of the group, so an item started on one device can be
  finished on another. Nothing is required to save a draft; a **Save draft**
  button is on every step while the switch is on. The Inbox lists the
  group's drafts with Continue and Discard. Finishing a
  draft creates exactly one item and moves the draft's files to it, and a save
  repeated after a lost response does not make a second draft. Discarding
  sends the files nothing else uses to the Trash. A save made on another
  device since the draft was opened is not overwritten: the dialog offers to
  load it or save as a new draft, which gets the old draft's files too. A
  draft finished or discarded on another device is not saved over: the dialog
  offers to open the item or save as a new draft. Drafts stay out of item
  lists, counts, search, reports, saved views and reminders. A draft's type
  must be one of the group's item types. A whole-group backup carries the open
  drafts with their files (format 3.5; a 3.4 reader restores it without them).
  A restore links a draft to the restored area, seller and files and maps its
  type as it maps an item's; a merge keeps a draft the group already has and
  reports it in the restore log, and a full replace replaces the group's
  drafts with the backup's. Deleting an account deletes the drafts its user started; files
  other members saved with them stay as standalone files. The short name of a
  new item follows the name until one is typed. The new API is `/drafts`
  (list, create with a client key, save with a revision, discard, promote with
  a promotion key that makes a retry return the same item). The dialog no
  longer creates items flagged as drafts; editing an item keeps that switch
  ([#2812](https://github.com/denisvmedia/inventario/issues/2812)).

- An item has a brand and a model, both optional text of up to 100
  characters. Cards, list rows and the item page show "Brand · Model" under
  the name, the insurance reports put the brand in the item's title and the
  model under it, and search finds items by either. The brand input suggests
  the brands the group already uses, most used first, from the new
  `GET /commodities/brands` endpoint. AI scan fills both, and backups carry
  them (format 3.2; a 3.1 archive restores with them empty)
  ([#2804](https://github.com/denisvmedia/inventario/issues/2804)).

- Sellers. A group keeps the shops and people it buys from, each with a name
  (unique in the group, ignoring case and extra spaces), a website, a contact
  and a note, on a new Sellers page that counts the items bought from each
  and links to them. An item names its seller in the Purchase step and the
  edit form, where "New seller" creates one without leaving the form. The
  items list filters by one or more sellers (`seller_id` on
  `GET /commodities`), the item page and the insurance reports show the
  seller, and deleting a seller keeps its items without a seller. The item
  History records a change of seller. AI scan fills the seller when the group
  has one with the name it read and otherwise offers to create it, instead of
  writing the name into the comments; a draft from the public landing page,
  which has no group yet, still gets the seller in its comments. Backups
  carry the sellers (format 3.3) and a restore links items to the group's
  sellers by name, creating the missing ones
  ([#2804](https://github.com/denisvmedia/inventario/issues/2804)).

- Bulk edits on the items list. The bulk-action bar has an Edit menu that adds
  and removes tags (an item keeps the tags the change does not name), sets the
  type, and changes the status with the same date and note dialog as a single
  change; sold is left out, since each item needs its own sale price. After the
  whole page is selected, "Select all N matching items" selects every item the
  search and filters match, on every page, for every bulk action but label
  printing. It is offered when 1 to 500 items match and the list could tell
  which items those are; otherwise a bulk action works on the items selected
  one by one or a page at a time. Each item goes through the checks of a
  single change and gets its own history event. When some items fail, a dialog
  lists them with the reason, keeps them selected and offers a retry of those
  items alone. The new
  `POST /commodities/bulk-update` takes ids or a query of the item query
  contract with the number and the digest of the items it was seen to match
  (`meta.selection_digest` of `GET /commodities`), and refuses with 409 when
  the query selects other items by then, even as many; `bulk-move` and
  `bulk-delete` take the same selection, and all three answer with the items
  that changed, were skipped as unchanged, or failed with a reason (a
  validation failure names the field and the rule, so the app can say it in
  the user's language). A query may select up to 500 items. `bulk-move` to an
  area that does not exist is refused with 422 before any item changes.
  `POST /trash/commodities/restore` gives each failure a code as well:
  `not_found` for an item that is not in the trash, `failed` otherwise. The
  Files page's bulk bar gains **Tags…**, which adds and removes tags on the
  selected files the same way, through the new `POST /files/bulk-update`
  ([#2798](https://github.com/denisvmedia/inventario/issues/2798)).

- Item types are a list each group keeps, instead of a fixed set of six. Every
  group starts with the six built-in types, seeded at startup for existing
  groups and on first use for new ones; members see their names in their own
  language until someone renames them. A new Item types page adds, renames and
  deletes types, each with a name (up to 50 characters, unique in the group)
  and one of 38 icons, and counts the items of each type, Trash included, and
  the drafts saved on the server. Deleting a type that items or drafts have
  moves them to a type the member picks, which is also how two types are
  merged; a group keeps at least one type and at
  most 100 (409 `item_type.limit`). A type stays with the group when the
  member who added it deletes their account. The item forms pick from the
  group's types and create one with "New type". Items keep their type:
  `commodities.type` stays the type's slug, so the `type` filter, saved views,
  the reports and the icons work as before. The API gains
  `/g/{slug}/item-types` (`DELETE` takes `reassign_to`; the list and its 409
  answers give a `draft_count`), and an item write
  with a type the group does not have fails with 422 `item_type.unknown`; a
  bulk type change picks from the group's types and refuses another with 422
  on `type` before any item changes. AI scan offers the group's types. Backups
  carry the types (format 3.4) and a restore matches them by slug, then by
  name, creating the missing ones
  ([#2802](https://github.com/denisvmedia/inventario/issues/2802)).

- Item photos large enough to recognize an item by. The items list opens on
  photo cards: the cover photo on top at 4:3, then the name and key facts,
  from two cards a row on a phone to six on a wide screen. The previous cards
  stay as **Compact cards** next to **List**, and Settings → Appearance →
  Default view offers all three. The list shows 24, 48 or 96 items per page,
  remembered on the device. On the item page the cover sits beside the details
  and opens the full-screen viewer, which goes through the item's photos.
  Thumbnails gain a `large` size (600 px) for these surfaces; a photo uploaded
  earlier gets it the first time a card shows it. Each card loads the
  thumbnail that fits its width at every screen size, and a photo in Trash is
  never an item's cover
  ([#2797](https://github.com/denisvmedia/inventario/issues/2797),
  [#2900](https://github.com/denisvmedia/inventario/issues/2900)).

- A search field in the top bar of every page, an icon button on phones,
  opens the search window that `Ctrl+K` / `⌘K` opened before. It lists the
  group's matching items, locations, areas, files and tags by kind. An area or
  a tag offers "Show items" (a file tag "Show files"), the items group links to
  the items list with the same search, and an empty search lists the results
  opened recently. The search page lists tags too, has the same "Show items"
  links, and fills its recent list. `GET /search` now accepts `type=locations`,
  `type=areas` and `type=tags`
  ([#2801](https://github.com/denisvmedia/inventario/issues/2801)).

- Item reminders and an Upcoming page. The Reminders card on an item's
  Details tab takes a title, a date, up to five "remind me N days before"
  values and an optional repeat (daily, weekly, monthly or yearly, every N
  units). A monthly reminder on the 31st falls on the last day of shorter
  months, and a yearly one on 29 February on 28 February in other years. On a
  repeating reminder each lead time must be shorter than the repeat interval,
  and the date's year must be between 1900 and 2200. The emails go to whoever
  created the reminder, at most once per date and lead time, and can be
  turned off with the new "Item reminders" toggle in Settings →
  Notifications. Deleting an account deletes the reminders its owner
  created. The Upcoming page in the sidebar lists item reminders, warranty
  expiries, loans due back and maintenance due across the group by date, for
  the next 30 days, 90 days or 12 months. The worker runs every
  hour (`--item-reminder-interval`) and can be paused as `item-reminder`.
  Reminders on custom date fields are not part of this
  ([#2805](https://github.com/denisvmedia/inventario/issues/2805)).
- Saved views. **Views** on the items list keeps the current filters, search,
  sort and layout under a name, in the sidebar with an item count, on the
  Dashboard as a card with the count and the first items, or both. An open
  view tells when the list no longer matches it and offers **Save changes**
  and **Revert to saved**; a view naming a deleted area or tag still opens and
  says what no longer exists. Views are personal unless shared with the group
  (User role or higher), and sharing a view grants no access to items. Each
  member chooses which views, their own or shared, show in their sidebar and on
  their Dashboard. Warranty filters stay relative to the day the view is
  opened. The Dashboard suggests a few views to start with, and **Saved views**
  (`/g/:slug/views`) lists, edits, reorders and deletes them. New endpoints: `/g/{slug}/saved-views` and
  `/g/{slug}/saved-views/counts`
  ([#2793](https://github.com/denisvmedia/inventario/issues/2793)).
- Your own lead times for warranty, maintenance and loan reminders. Under
  Settings → Notifications, the Warranty expiry and Maintenance reminders rows
  take up to five "days before" values from 1 to 365, and the Loan reminders
  row takes one value from 1 to 60 for the items you lend. Each member of a
  group keeps their own choice. Unset, the defaults stay as they were: 60, 30
  and 7 days for warranties, 14, 7 and 1 for maintenance, and
  `--loan-reminder-due-soon-days` for loans, which `/system` now reports as
  `loan_reminder_due_soon_days`
  ([#2805](https://github.com/denisvmedia/inventario/issues/2805)).
- Trash. Deleting an item, alone or in bulk, moves it to the group's Trash
  with the files attached only to it; deleting a file moves it there too, and
  so does "Delete everything" on a location or area for the items inside. The
  new Trash page in the sidebar restores entries under the same id and asset
  ID, deletes them for good, or empties the trash. Viewers see it, users
  restore, admins and owners delete. A file in Trash cannot be attached to an
  item, location or area, also when it moves there while the attach runs. A
  restored item gets back its history, loans, services, schedules and the
  files that went with it, but not a file
  deleted on its own earlier; an item whose area was deleted in the meantime
  comes back without a location. While in Trash an item is left out of lists,
  search, reports, totals and reminders. Trashed files still count toward
  storage, shown as a separate Trash share on the storage card. Entries are
  deleted for good after `--trash-retention` (default 30 days) by the new
  `trash-purge` worker; `--trash-purge-interval` sets its cadence. Item delete
  toasts have an Undo button. Backups leave Trash out, a full-replace restore
  empties it, and a merge restore skips what is in it and puts a backup file
  that only trashed items use in Trash with them. Every restore, delete for
  good and Empty trash writes an audit row, one per request also for a bulk
  action, with the member, the operator of an impersonation session, and the
  items and files restored or deleted; each `trash-purge` sweep writes one row
  per group it deleted something in
  ([#2799](https://github.com/denisvmedia/inventario/issues/2799),
  [#2893](https://github.com/denisvmedia/inventario/issues/2893)).
- "New location" and "New area" at the end of the Location and Area pickers
  on the item's edit form, its All fields dialog and the location quick edit.
  They open the Locations page's create dialog over the item and select what
  it created, so a place that does not exist yet no longer means leaving the
  item. Only owners and administrators see them, as only they can create
  locations and areas
  ([#2796](https://github.com/denisvmedia/inventario/issues/2796)).

- Item search covers serial numbers, extra serial numbers, part numbers, tags
  (by slug and by name), notes, warranty notes and the status note, besides the
  name, short name and asset ID. Every word of a search must match, in any
  field, and double quotes keep a phrase together. A result that matched on
  something other than its name says where ("Serial number: SN-1234"). The
  items list, the area page and the search page use the same search, done in
  SQL on an indexed column
  ([#2800](https://github.com/denisvmedia/inventario/issues/2800)).
- Filter items by tag. The **Tags** menu on the items list has a search box,
  each tag with its color and item count, **All tags** / **Any tag**, and
  **No tags**; clicking a selected tag again excludes it. Tags on item cards
  and on the item page are colored pills that open the list filtered by the
  tag, and so are tag names on the Tags page; the area and the type on the
  item page link the same way. The file browser gets a **More tags** picker
  for any file tag. The new `GET /commodities/tag-counts` endpoint returns the
  per-tag counts for a query
  ([#2792](https://github.com/denisvmedia/inventario/issues/2792)).

- A "Restart product tour" row in Preferences → Help & support, next to the
  entry in the user menu. It is greyed out, with the reason, while the tour
  cannot run: without a group, or in a window too narrow to show the sidebar
  ([#2816](https://github.com/denisvmedia/inventario/pull/2816)).
- Asset IDs and QR labels. Every item gets a running number per group, shown
  as `A-0042` on the item page and found by the items search and the search
  page. Existing items get their numbers when the server first starts after
  the upgrade, in the order they were added, and a restore keeps the numbers. A new label page
  prints the asset ID, the name and a QR code that opens the item, or the area
  with its contents, after sign-in. It prints one label, an A4 sheet (Avery
  L7160) or a Letter sheet (Avery 5160) at real size, and is reached from the
  item page, the items bulk bar and the area page
  ([#2807](https://github.com/denisvmedia/inventario/issues/2807)).
- Profile photos. Upload a still JPG, PNG or WebP picture of up to 2 MB from
  the Edit profile page, or from the camera on your Profile page. It is
  cropped to a square, scaled to at most 512 pixels, turned upright when a
  phone stored it sideways, and saved without its metadata, so a photo's GPS
  position is not kept. The photo replaces your initials in the sidebar, on
  the profile pages, in Preferences and in the members list of every group you
  are in. Only you and the members of your groups can load it, it does not
  count toward a group's storage, and deleting your account deletes it
  ([#1382](https://github.com/denisvmedia/inventario/issues/1382)).
- A **Location** filter on All Items, and **Show items** next to a location in
  the search window and on the search page. The filter lists the items in every
  area of the location, and the **Area** menu then offers only that location's
  areas. Saved views keep it. The API takes it as `location_id` on the item
  list, its tag counts and search; it cannot be combined with `unassigned=true`
  ([#2897](https://github.com/denisvmedia/inventario/issues/2897)).
- A file edit page with the preview beside the details form. Opened from the
  Files page, it keeps the list you came from: the header shows the file's
  place in it with previous and next arrows, "Save and next" saves and opens
  the next file, and Back returns to the same filtered page with the file's
  panel open. Unsaved changes ask to be saved or discarded before you leave
  ([#2814](https://github.com/denisvmedia/inventario/issues/2814)).
- Personal API tokens for scripts and other apps, under Preferences → Privacy
  & security → API tokens. A token has a name, read-only or read-write access,
  an optional expiry and optionally a single group, and is shown once. Scripts
  send it as `Authorization: Bearer inv_pat_…` with no CSRF token. A token
  carries the owner's current role in each group, works on group data and can
  read groups and their members, and is refused on account, security, session,
  token, invitation, group-management and admin endpoints. Changing or
  resetting the password, turning off two-factor authentication, and an
  administrator blocking or signing out the account revoke all of its tokens.
  Creation, revocation and use are written to the audit log. The new "API
  tokens for scripts" page of the user guide lists the endpoints worth
  scripting against
  ([#2808](https://github.com/denisvmedia/inventario/issues/2808)).
- Backups carry each item's loans, service records, maintenance schedules,
  supply links and reminders, as INB format 3.9, so a full replace no longer
  deletes them for good. A selection carries the records of the items it
  names. A restore brings them back with an item it creates and leaves the
  records of an item the group already has as they are. A record keeps the
  member who made it when that person is a member of the group, and is
  recorded as the member restoring otherwise, so loan and item reminder
  emails never go to someone outside the group. A loan's and a service
  record's sent reminders are kept; a maintenance schedule or an item
  reminder that is close to its date can send its closest email once more
  after a restore. Item history and saved views stay out of backups. Older
  backups restore as before, without these records
  ([#2884](https://github.com/denisvmedia/inventario/issues/2884)).
- One file can be attached to several items, locations and areas, so a receipt
  for three items is uploaded once. "Attach an existing file" on an item's
  Files tab (and "Attach existing" on a location or area) attaches a file the
  group already holds, and the file panel lists every place under "Linked to",
  each with its own Remove attachment. Removing the last attachment leaves a
  standalone file; deleting a file stays a separate action whose confirmation
  names every place it disappears from. Deleting an item keeps the files
  another item still uses. Each attached file counts toward storage once.
  Uploads compute a SHA-256, and when the group already holds the same content
  the upload dialog offers to attach the existing file instead. Existing
  attachments move to the new shape when the server first starts after the
  upgrade, and existing files get their checksum in the background. A backup
  stores a shared file once, and a restore brings it back with every item that
  uses it, also when one of those items cannot be restored; a file that only
  such items used is left out and counted as an error
  ([#2806](https://github.com/denisvmedia/inventario/issues/2806),
  [#2876](https://github.com/denisvmedia/inventario/issues/2876)).
- Editing an item in place. Edit on the item page and in its side panel opens
  a form with the item's main fields where the details were, with a tag
  palette that adds or removes a tag in one click; "All fields" opens the
  step-by-step dialog, which in edit mode lets every step be opened at once
  and saves from any of them. The Details tab edits the location, the tags
  or the notes on their own. Opened from the Items list, an item shows its
  place in that list with previous and next arrows, Back returns to the list
  as it was left, and "Save and next" on the edit form saves and opens the
  next item's form
  ([#2795](https://github.com/denisvmedia/inventario/issues/2795)).
- A finished item can keep its purchase date and prices unknown, for a gift
  or an inherited object. A blank price is unknown and `0` is a known zero;
  the original price, the converted price and the current value can each be
  unknown on their own. Unknown shows as "—", lists sorted by purchase date
  or price put such items last, and the dashboard, area and insurance report
  totals leave them out and say how many they exclude. The insurance report's
  estimated value now follows the dashboard: an item's current value, else
  its purchase price
  ([#2813](https://github.com/denisvmedia/inventario/issues/2813)).
- Failed background jobs. Group admins and owners see the jobs of their
  group that stopped after their last attempt (exports, imports, restores,
  thumbnails, document scans and currency migrations) in **Group settings →
  Data & storage**, with the error and a **Retry** button. A restore and a
  currency migration cannot be retried; the card says to start a new one
  instead. System admins get a **Failed jobs** page in the back office
  with every tenant's failed jobs, type and tenant filters, **Retry** and
  **Discard**; a support agent can retry, and only a platform admin can
  discard. Discarding takes a job off the list but keeps its record and
  error until the normal cleanup removes them. A file whose thumbnail failed
  for good is no longer tried again on every view: it stays one failed job
  until it is retried or discarded. Every retry and discard is written to
  the audit log. The API gains `GET /g/{groupSlug}/failed-jobs`
  and `POST /g/{groupSlug}/failed-jobs/{jobType}/{jobID}/retry` for group
  admins, and `GET /admin/failed-jobs` with `retry` and `discard` under
  `/admin/failed-jobs/{jobType}/{jobID}/` for the back office
  ([#1307](https://github.com/denisvmedia/inventario/issues/1307)).
- Failed jobs can be discarded in bulk: every job that failed before a date,
  of one type or of every type, in one tenant or in all of them. In the back
  office, **Discard older…** on the Failed jobs page takes the type and
  tenant the filters show and asks with the count first; on the command
  line, `inventario jobs failed discard --failed-before 2026-11-01` takes
  `--type`, `--tenant` and `--dry-run`, and says how many jobs it discarded.
  A date in the future is refused. Only a platform admin can discard in
  bulk, and each bulk discard writes one audit row with the filter and the
  counts. The API gains `POST /admin/failed-jobs/bulk-discard`, and
  `GET /admin/failed-jobs` and `inventario jobs failed list` take the same
  `failed_before` filter
  ([#2946](https://github.com/denisvmedia/inventario/issues/2946)).
- Custom field values from a batch scan. **Add from files** offers the
  group's custom fields to the AI scan, as **Fill with AI** does, and the
  review page lists the values it read for each product after the item
  fields, with their confidence. A value read with a confidence of 30% or
  more starts ticked, and each draft gets the ticked values. A value the
  field cannot hold is not listed, and neither is a value of a field
  deleted after the scan or of a choice removed since; no draft gets it.
  A NUL character in scanned text is dropped, since PostgreSQL cannot
  store it. In the API, an intake candidate carries `custom_fields` and
  `accepted_custom_fields`, and a candidate review takes
  `accepted_custom_fields`
  ([#2880](https://github.com/denisvmedia/inventario/issues/2880)).
- Failed personal data exports are failed jobs too. The back office
  **Failed jobs** page and `inventario jobs failed` list them as
  `personal-data-export`, with the user's email address as the title and no
  group, and retry and discard them like the other types; the group card
  does not show them, since the copy belongs to a user. A retry builds the
  copy again from the start, and the copy is kept 7 days from when that
  build finishes. A retry is not a new request, so the user's daily limit
  still counts from the request they made. Failed builds count in
  `inventario_jobs_dead_lettered_total` and
  `inventario_jobs_dead_letter_depth`
  ([#2942](https://github.com/denisvmedia/inventario/issues/2942)).

### Changed

- Subscription plans are hidden. The feature is on hold, so the profile and
  Preferences pages show no "Free plan" badge or Upgrade link, `/plans`
  redirects to the group home, the group settings card is titled **Usage**
  and shows the group's items, locations and file storage without limits,
  and the admin tenant page has no Plan tile. `GET /g/{slug}/plan` reports
  the unlimited plan whatever the tenant's `plan_id` is. No plan limit was
  enforced before and none is now; the group storage quota does not depend
  on plans. The server's operator can show plans again (see Operators)
  ([#1389](https://github.com/denisvmedia/inventario/issues/1389)).
- **Add item** uploads the item's files to its draft before it creates the item,
  and the dialog stays open while it runs; leaving the page during the uploads
  stops them after the file in progress, and no item is created. Each file shows
  whether it is uploading, uploaded or failed, and the button counts the
  uploads. A failed upload creates no item: the dialog names the file and keeps
  the form, and **Retry** uploads only the files still missing before it creates
  the item. On a saved draft, a failed **Add item** leaves the draft's values as
  they were saved. Each staged file has an editable title, the file name without
  its extension by default. **Discard** in the Add item dialog, and closing the
  batch intake dialog before its batch is queued, move the files they uploaded
  to the Trash instead of leaving them as standalone files; **Discard** keeps a
  draft the user saved since. A file that an item or a draft links by then,
  for example after a save retried in another tab, stays where it is: the
  server checks the links and moves the file in one step. The API takes it
  as `DELETE /files/{id}?unless_linked=true`, which answers 409 `file.linked`
  for a file it keeps
  ([#1626](https://github.com/denisvmedia/inventario/issues/1626),
  [#2930](https://github.com/denisvmedia/inventario/issues/2930)).

- On a phone (a screen narrower than 640px) the dialogs that hold a longer
  form fill the screen: adding and editing an item, locations, areas, custom
  fields, sellers, changing the group currency, adding items from files,
  uploading files, attaching an existing file, restoring a backup, lending
  and loans, sending for service, maintenance schedules, reminders, API
  tokens and feedback. The title and the close button stay at the top, the
  buttons stay at the bottom, and the form scrolls between them.
  Confirmations and short dialogs stay small cards, and wider screens keep the
  centered dialog. While you type, the buttons of a form that fills the
  screen stay above the on-screen keyboard, and a toast shown while it is
  open sits above them. The back gesture closes such a form as its close
  button does, so Add item still asks whether to save what was entered, and
  the page under it stays
  ([#1627](https://github.com/denisvmedia/inventario/issues/1627),
  [#2931](https://github.com/denisvmedia/inventario/issues/2931)).

- An item's cover photo is one of its photos: an image attached to the item
  in another section of its Files tab can no longer be set as the cover, and
  a cover set that way before shows the first photo instead. The No photo
  filter counts the same photos
  ([#2794](https://github.com/denisvmedia/inventario/issues/2794)).

- Item API: `original_price`, `converted_original_price` and `current_price`
  are `null` when unknown, and a request that omits one or sends `null`
  stores it as unknown rather than as zero. A `current_price` of `0` is a
  known zero and is the item's value in every total, ahead of the purchase
  price; send `null` or leave it out when the value is not known. A
  `converted_original_price` sent for an item bought in the group currency is
  stored as `null`. `GET /commodities/values` adds `valued_count` and
  `unvalued_count`, and each location and area total an `unvalued_count`.
  After the upgrade the server rewrites, in the background, the zero current
  and converted prices that older versions stored for "not entered" as
  unknown; a zero original price is kept, since it may be a free item.
  Backups are written in INB format 3.1, which keeps unknown and zero apart;
  older backups still restore, but a 3.1 backup restores only into this
  version or a later one. v0.2.x cannot read an unknown price: upgrade
  without old and new pods overlapping (see PRODUCTION.md, Appendix C), and
  do not roll back to v0.2.x once an item has an unknown price
  ([#2813](https://github.com/denisvmedia/inventario/issues/2813)).

- File API: a file carries a `links` list instead of `linked_entity_type`,
  `linked_entity_id` and `linked_entity_meta`, and `PUT /files/{id}` no
  longer accepts those fields. Attach and detach with
  `POST /files/{id}/links` and `DELETE /files/{id}/links/{linkID}`;
  `GET /files/{id}/duplicates` lists files with the same content. The
  `linked_entity_type` / `linked_entity_id` list filter is unchanged. Backups
  are written in INB format 3.0, which stores a shared file once; 2.x backups
  still restore
  ([#2806](https://github.com/denisvmedia/inventario/issues/2806)).
- Warranty and maintenance reminders send one email for the closest lead time
  reached, the way item reminders do. If the server was down, or a lead time
  was added after it had passed, the email for that closest lead time still
  goes out, late. Farther lead times that had already passed are not sent,
  and a longer lead time is not sent after a shorter one. Raising a lead time
  therefore does not email every item that is already closer than it. The
  `threshold` label of `inventario_warranty_reminders_sent_total` and
  `inventario_maintenance_reminders_sent_total` is `custom` for a lead time
  other than the defaults
  ([#2805](https://github.com/denisvmedia/inventario/issues/2805)).
- `DELETE /commodities/{id}`, `POST /commodities/bulk-delete`,
  `DELETE /files/{id}` and `POST /files/bulk-delete` move the entries to Trash
  instead of removing them. Lists, search and the other live reads leave
  trashed entries out; `GET /trash/commodities` and `GET /trash/files` list
  them, with restore and purge endpoints under `/trash`. `GET /commodities`,
  `GET /commodities/tag-counts` and `GET /search?type=commodities` take
  `trashed=true` to apply the same filters to the items in Trash. The
  maintenance schedules and reminders of an item in Trash answer 404 under
  `/maintenance/{id}` and `/reminders/{id}` until the item is restored. The
  storage usage breakdown gains a `trash` bucket
  ([#2799](https://github.com/denisvmedia/inventario/issues/2799)).

- `GET /commodities` and `GET /search?type=commodities` read one shared set of
  filter parameters, including the new `tags`, `tag_mode`, `tags_exclude` and
  `no_tags`. An unknown parameter, an unreadable value or a contradictory
  combination is answered with 400 and the code `query.invalid_parameter`
  instead of being ignored, and the `operator` parameter of `/search` is gone
  (`tag_mode` replaces it). The search page's link to all matching items now
  includes inactive items, as the search does
  ([#2800](https://github.com/denisvmedia/inventario/issues/2800)).

- A tag or seller you created in a group someone else owns no longer blocks
  deleting your account. It stays with the group, which other members may
  rely on, and passes to the group's owner (or an administrator, or the
  member who joined first). The server's audit log gets one
  `account_deletion_handover` row per group, naming the member who received
  the rows and counting them per table, with the operator when the deletion
  runs in an impersonation session
  ([#2883](https://github.com/denisvmedia/inventario/issues/2883)).

- Leaving a group, or being removed from it, deletes what was personal to the
  member there in the same transaction as the membership: their personal saved
  views and placements, notification settings, item reminders, drafts, Add
  items from files batches and the invites they sent that nobody accepted.
  Their API tokens limited to the group are revoked. Before, these rows stayed
  where nobody could see or remove them, and came back if the member was
  invited again. Shared views, the drafts of delivered documents and the
  group's data the member added stay
  ([#2892](https://github.com/denisvmedia/inventario/issues/2892)).

### Fixed

- The print view of an item shows its brand and model, its seller and the
  custom fields it has a value for, as the item page does. Values the item
  doesn't have are left out
  ([#3086](https://github.com/denisvmedia/inventario/pull/3086)).
- The **Active sessions**, **Login history** and **API tokens** pages keep the
  active group. The sidebar showed "Select a group" with empty sections there,
  and the rows under **Privacy & security** in Settings opened these pages
  without the group you were working in
  ([#2872](https://github.com/denisvmedia/inventario/issues/2872)).
- The top bar and the browser tab name every page. Sellers, Item types,
  Custom fields, Tags, Warranties, Lent out, In service, Maintenance,
  Upcoming and the Backup & Restore pages showed the previous page's title,
  or none after a reload
  ([#2872](https://github.com/denisvmedia/inventario/issues/2872)).
- Signing out no longer signs you back in. A request that was still running
  when you signed out was refused, the app renewed the session to retry it,
  and a moment later you were signed in again. Signing out in one tab while
  another tab renewed its session did the same. When the timing went the
  other way, the server took the renewal for a stolen session and signed you
  out on your other devices too. A sign-out now waits for a renewal another
  tab has started, and a tab that needs a renewal while the sign-out runs
  waits for it and then stops. The back office had the same problem
  ([#3026](https://github.com/denisvmedia/inventario/issues/3026),
  [#3034](https://github.com/denisvmedia/inventario/issues/3034)).
- Reminder emails go out only for items in use. An item marked Sold, Lost,
  Disposed, Written Off, Donated or Stolen still got warranty, maintenance,
  loan and item reminders, and its reminders, loans and maintenance stayed on
  the Upcoming page; the weekly digest listed its warranty and maintenance as
  coming up, and the maintenance of an item in Trash too. Reverting the item
  to In Use brings back the reminders that are still due
  ([#2908](https://github.com/denisvmedia/inventario/issues/2908)).
- A request that waits for a free database connection stops waiting when the
  client gives up or the request times out. Before, it stayed in the queue
  with no deadline, so under load the queue grew instead of shedding
  requests, and requests that each held one connection while waiting for a
  second could stop the server from answering until it was restarted. A save
  whose transaction did not commit is now reported as failed; before, a
  failed commit was reported as a success
  ([#2875](https://github.com/denisvmedia/inventario/issues/2875)).
- Saving an item from the **All fields** dialog keeps its status date, status
  note and sale price. The dialog sent the item without them, and the save
  cleared them. The dialog also offered a status change it could not finish:
  leaving In Use needs a date, which it did not ask for, so the save failed
  with the server's English text. It now shows the status without changing
  it; **Change Status** on the item page changes it
  ([#2915](https://github.com/denisvmedia/inventario/issues/2915)).

- The Add item form keeps unsaved input for one user. What it kept in the
  browser (the values, the files and the draft it saves to) is filed under the
  user and the group, so the next person to sign in on the same browser starts
  with an empty form, and signing out removes it. The form keeps its draft in
  the group it opened in: a save still running when the member leaves the
  form with browser Back and switches group goes on there, and a form still
  open when the page moves to another group keeps showing the draft and its
  files, and keeps its unsaved input with the group it opened in. Before,
  the remaining requests went to the other group's paths
  ([#2920](https://github.com/denisvmedia/inventario/issues/2920),
  [#3023](https://github.com/denisvmedia/inventario/issues/3023)).

- An item's history keeps every edit of a save. A save that changed the
  status, the area, a price or the cover recorded only that change, and the
  name, type, tags or any other field changed in the same save were missing
  from the history; a bulk edit that set the type and the status recorded
  only the status. Such a save now also records an "updated" entry with the
  other fields
  ([#2899](https://github.com/denisvmedia/inventario/issues/2899)).
- A bulk action on items or files no longer undoes a change someone saves to
  one of them while it runs. Changing the tags, type or status of selected
  items, moving them, or changing the tags of selected files read each one,
  changed it and wrote the whole record back, so a new name, a note or a tag
  saved in between was lost. Each record is now read and written under its
  row lock, and only the fields the action sets are written
  ([#2891](https://github.com/denisvmedia/inventario/issues/2891)).
- Renaming or deleting a tag while someone saves an item or file that
  carries it no longer fails one of the two with a server error. The save
  and the tag change could each wait for the other until the database gave
  up on one of them
  ([#2874](https://github.com/denisvmedia/inventario/issues/2874)).
- A refused action says why. When the server refuses to delete an item, a
  location or an area, to change an item's status, to remove a profile photo,
  to change tags on several files or items, to revoke a session or an API
  token, or to save a notification or group section setting, the error toast
  shows the server's reason instead of a fixed "Couldn't …" line. A server
  error shows one toast instead of two
  ([#2912](https://github.com/denisvmedia/inventario/issues/2912)).

- A field that fails validation in the Send for service, Lend, Edit loan,
  tag, status change and feedback dialogs gets a red border, as it does on
  the other forms, instead of only a red line under it. In those dialogs, in
  the maintenance schedule and API token dialogs, and on the sign-in,
  registration, password reset, back-office sign-in, account and group
  delete and tenant forms, a screen reader reads the error when the user
  returns to the field
  ([#2913](https://github.com/denisvmedia/inventario/issues/2913)).

- Text length limits count characters in every language. The server counted
  most of them in UTF-8 bytes, so a Czech or Russian group name, item note,
  borrower, supply link, maintenance title, file title, file description and
  other text
  was refused with 422 at about half the length the form allowed. Form fields
  now also count an emoji as one character, as the server does, where they
  stopped at half the limit. An account name has 100 characters at most, which
  the server always required; the sign-up and profile forms said 255. Two
  limits stay in bytes because they bound storage rather than text a person
  reads: the query of a saved view and the external system, instance and
  document identifiers of the intake API
  ([#1626](https://github.com/denisvmedia/inventario/issues/1626),
  [#2919](https://github.com/denisvmedia/inventario/issues/2919)).

- A file added with tags in the Add item dialog keeps its title. The dialog
  set the tags with `PUT /files/{id}`, which replaces the title as well, and
  sent no title, so the file had none
  ([#1626](https://github.com/denisvmedia/inventario/issues/1626)).

- The service cost currency in the Send for service dialog is the currency
  picker next to the amount, as on the item form, instead of a text field
  that refused a code typed in lower case. It starts on the group currency,
  and the cost is saved only when an amount is entered
  ([#2909](https://github.com/denisvmedia/inventario/issues/2909)).

- The tag sort, the bulk "move to" pickers on the items and files lists, the
  file category pickers on the upload dialog and the file edit page, and the
  category picker on a phone's Files page look like the other fields: a
  chevron, the same height and border, and the same focus ring
  ([#2911](https://github.com/denisvmedia/inventario/issues/2911)).

- Settings saved on the server show up in the app again. The settings
  endpoint sent its keys capitalized (`NotificationsWarrantyExpiry`) while the
  app reads camelCase (`notificationsWarrantyExpiry`), so after a reload the
  notification toggles showed their defaults, and the saved language and
  default items view were not applied
  ([#2805](https://github.com/denisvmedia/inventario/issues/2805)).

- Delete buttons look the same everywhere: red text with a red hover. The
  location and area pages showed only the icon in red, the file detail panel
  used a solid red button, and the maintenance, supplies and reminder rows
  had no red at all. The solid red button is the one that confirms the delete
  ([#2914](https://github.com/denisvmedia/inventario/issues/2914)).

- A warranty, maintenance or loan reminder is no longer dropped when a
  recipient's account cannot be read for a moment, for example during a
  database restart. The reminder is retried on the next sweep instead of
  going out without that recipient, or, for a loan, being marked as sent
  with no email
  ([#2805](https://github.com/denisvmedia/inventario/issues/2805)).
- Switching groups in the sidebar now saves the group as your default group,
  as the top bar switcher already did, so the next sign-in lands in the group
  you used last whichever control you used. A switch saves only the group: it
  no longer writes back a name you changed on another device since the page
  loaded. The role next to the top bar switcher is the Members page badge,
  with its icon, color and translated label, in place of the untranslated role
  key ([#2910](https://github.com/denisvmedia/inventario/issues/2910)).
- The users of a suspended or inactive tenant get no email from Inventario:
  no item, warranty, loan or maintenance reminders, no storage quota
  warnings, no weekly digest and no "your personal data export is ready"
  email. Every link in those emails answered `403 Tenant suspended`. A
  reminder still due when the tenant is reactivated goes out then, and an
  export requested before the suspension is still built
  ([#2949](https://github.com/denisvmedia/inventario/issues/2949)).
- The item delete dialog and the area delete dialog showed raw keys such as
  "delete.title" instead of their text
  ([#2799](https://github.com/denisvmedia/inventario/issues/2799)).
- The search page renders item results. It expected each result wrapped in
  JSON:API `attributes`, which the search endpoint does not send, and failed to
  render as soon as a search matched an item
  ([#2807](https://github.com/denisvmedia/inventario/issues/2807)).
- Opening or closing a file's panel on the Files page keeps the search, tag
  filter, page and layout of the list
  ([#2814](https://github.com/denisvmedia/inventario/issues/2814)).
- Files uploaded in the same instant keep one fixed order in the Files list,
  so paging through the list no longer shows a file twice or skips one
  ([#2814](https://github.com/denisvmedia/inventario/issues/2814)).
- The remove and add buttons of the tag chips in the item and file forms,
  and of the serial and part number chips in the item form, are named in the
  app's language. They had fixed English names
  ([#2941](https://github.com/denisvmedia/inventario/issues/2941)).
- In Safari, **Save** in the unsaved-changes prompt saves when the prompt
  opens again right after **Keep editing**. Before, the click closed the
  prompt instead ([#2830](https://github.com/denisvmedia/inventario/pull/2830)).
- An item opened from a searched Items list, or from an area's items, stays
  open. Before, an item clicked within a moment of the list loading closed
  again and the list came back
  ([#2825](https://github.com/denisvmedia/inventario/pull/2825)).
- The Files page, opened on a page past the last one (for example after a save
  took the last file off it), moves to the last page with files instead of an
  empty page without pagination
  ([#2825](https://github.com/denisvmedia/inventario/pull/2825)).
- Files added while editing an item are no longer lost or left without the
  item. **Save changes** in the **All fields** dialog uploads them first, one
  at a time, attaches each to the item, and saves the changes only once all
  of them are on it, with the dialog open and each file's state shown, as Add
  item does. A failed file keeps the dialog open and the changes unsaved, and
  **Retry** goes on with the files still missing; a file whose upload worked
  but whose attach failed is attached on Retry without sending it again, and
  goes to the Trash if the dialog is closed instead. A file still being sent
  when the user leaves the dialog is not attached and goes to the Trash once
  its upload ends. Before, the dialog closed
  at once, the files uploaded in the background, a failure only showed a
  toast, and a failed attach left the file in the group without an item
  ([#2916](https://github.com/denisvmedia/inventario/issues/2916)).
- Tags written in Cyrillic, Czech, Chinese or any other non-Latin script are
  kept on save. Before, their letters were stripped from the slug, so a tag
  like "кухня" disappeared and "USB кабель" and "USB хаб" became one tag.
  Slugs now keep letters and digits of every script, a tag created by typing
  it on an item or file keeps the typed text as its label, and item cards,
  item pages and file views show tag labels instead of slugs. Existing tags
  keep their slugs
  ([#2791](https://github.com/denisvmedia/inventario/issues/2791)).
- The sign-in page now shows a message for every refusal the Google and GitHub
  sign-in can end with: a disabled account, an email the provider has not
  verified, a profile Inventario cannot use, an account on another site, closed
  registration, and an account waiting for approval. Before, it showed nothing
  for them ([#2788](https://github.com/denisvmedia/inventario/pull/2788)).
- An export, import or restore whose worker stopped in the middle of the
  run, because the process crashed, was killed or was shut down, no longer
  stays in progress for good. A running job records a heartbeat every
  minute, and a job whose heartbeat is ten minutes old is taken for dead. An
  export or an import goes back to the queue and runs again, three runs at
  most: a worker that stops during the third fails it with "the worker
  stopped before the export finished" (or "the import"). A restore fails at
  once with "the worker stopped before the restore finished", since it may
  have written part of its backup. Each of these failures shows among the
  failed jobs and counts in `inventario_jobs_dead_lettered_total`
  ([#2945](https://github.com/denisvmedia/inventario/issues/2945)).
- A deactivated user whose account is linked to Google or GitHub now lands on
  the sign-in page with that message instead of a bare "User account is not
  available" page ([#2788](https://github.com/denisvmedia/inventario/pull/2788)).
- Saving the group settings no longer undoes a change someone else made to
  the group at the same moment. A rename that met a deletion brought the
  group back; it is now refused, and the group is deleted. A rename that met
  a currency migration as it finished put the group back on its old currency
  with its prices already converted. Each of these writes now changes only its own
  columns, and a write to a group whose deletion has started is refused. A
  migration that finished before its start request recorded it on the group
  no longer leaves the group shown as migrating
  ([#2918](https://github.com/denisvmedia/inventario/issues/2918)).
- Viewers saw Add item in the sidebar, on the Dashboard and on the Items
  list, the bulk move, edit, delete and status actions on items, the upload,
  edit, delete and remove-attachment actions on files, the attach buttons on
  location and area pages, and the create, rename and delete actions on the
  Tags, Sellers, Item types and Custom fields pages, and members with the user
  role saw add, edit and delete for locations and areas. The server refuses
  those writes, so the member filled in a form only to get an error. These
  actions are now offered only to a role the server accepts them from
  ([#2886](https://github.com/denisvmedia/inventario/issues/2886)).
- The version badge in Settings → Help and the version a feedback report
  carries now show the release you run. Before, every release showed 0.1.0.
  A build without a release number, such as the `edge` image, shows no badge
  ([#2790](https://github.com/denisvmedia/inventario/pull/2790)).
- Creating your first group through **Create new group** in the group switcher
  now opens the new group. Before, the page stayed on the filled-in form, so
  it looked as if nothing had happened and a second click created another
  group ([#2815](https://github.com/denisvmedia/inventario/issues/2815)).
- The storage card in **Group settings → Data & storage** says what its
  number counts: each file at the size it was uploaded. The thumbnails made
  for photos are stored apart and are not counted, there or in the storage
  quota reminders, so a group of many small photos uses more space than the
  card shows
  ([#2896](https://github.com/denisvmedia/inventario/issues/2896)).
- The onboarding tour opened by itself for a user without a group, such as the
  first administrator of a new install. None of the sidebar entries it points
  at exist then, so every step was an empty centered card, and finishing it
  hid the tour for good. The tour now starts the first time a group is active,
  and it skips a step whose element is not on the page
  ([#2816](https://github.com/denisvmedia/inventario/pull/2816)).
- The onboarding tour started over from its welcome card, or closed under
  browser automation, when the window was narrower than the mobile breakpoint
  for a moment only: while Chromium takes a full-page screenshot, or when a
  window is dragged across that width and back. The tour now hides while the
  window is narrow and comes back on the step it was on. It closes only when
  the window stays narrow for a second
  ([#2829](https://github.com/denisvmedia/inventario/pull/2829)).
- `inventario users delete` left the user's profile photo in storage, where
  nothing pointed at it any more. It now deletes the photo after the account,
  as deleting your own account does; pass `--upload-location` with the
  server's upload location. The admin user page and the admin membership
  editor show the users' photos instead of their initials
  ([#2894](https://github.com/denisvmedia/inventario/issues/2894)).
- A group with more than 50 locations or more than 50 areas showed only the
  first 50 in the location and area pickers of the item form, on the
  Locations page, in the backup item picker and wherever an item's location
  is named, so an item in a later area showed a blank location and could not
  be moved there from the form. Every location and area now appears
  ([#2885](https://github.com/denisvmedia/inventario/issues/2885)).
- Deleting your account finishes when you recorded something on another
  member's item in a shared group. Item history, loans, service records,
  supply links, maintenance schedules and the restores and currency changes
  you ran there stay with the group and pass to its owner, and the invites you
  created or accepted are deleted. Before, the deletion refused with "You
  still own content shared with other people" after it had already deleted
  your private groups, memberships and sessions. Every check that can refuse
  a deletion now runs before anything is deleted
  ([#2882](https://github.com/denisvmedia/inventario/issues/2882)).
- Picking **Čeština** or **Русский** as the language in Settings, or opening
  the app in a browser set to Czech or Russian, now shows the app in that
  language. It stayed in English, and the language selector switched back to
  English, although both translations ship with the app
  ([#3018](https://github.com/denisvmedia/inventario/issues/3018)).

- Changing the slug of an item tag or deleting one while a currency
  migration runs in the group is refused at once with "Locked while a
  currency migration is running.", as an item change is. Before, the change
  rewrote the group's items while the migration was converting them, and
  one of the two could fail with a server error. A new label or color still
  saves, and file tags are not affected
  ([#2982](https://github.com/denisvmedia/inventario/issues/2982),
  [#3011](https://github.com/denisvmedia/inventario/issues/3011)).
- Creating, saving or deleting a tag that failed with a server or network
  error showed two error toasts on the Tags page, one of them with the raw
  request address. It shows one, and a change the server refuses shows the
  server's reason
  ([#3011](https://github.com/denisvmedia/inventario/issues/3011)).
- A restore on PostgreSQL records its step-by-step log, and **View log** in
  the export's **Restore history** shows it. Before, every step failed to
  save because it had no tenant or group, so the log of every restore stayed
  empty, failed restores included
  ([#3022](https://github.com/denisvmedia/inventario/issues/3022)).
- A restore counts an item it refuses because another user created it as one
  error. Before, the restore summary counted each such item twice
  ([#3075](https://github.com/denisvmedia/inventario/issues/3075)).
- A service visit with a cost of 0, a repair done for free under warranty for
  example, saves with that cost, and the item's Service tab shows "Cost: 0
  EUR". Before, the server refused an amount of 0 with a currency as a
  currency without an amount. The currency marks a recorded cost: an amount
  of 0 without one still means no cost, and marking a service received back
  with a currency but no amount is refused
  ([#2997](https://github.com/denisvmedia/inventario/issues/2997)).
- `inventario users delete` refuses a user who still owns items, files,
  places, exports or a group they created, before it changes anything.
  Before, it removed the user from every group, deleted their invites and
  handed over their group rows, and only then failed, which left the user in
  no group with all of their content still in place
  ([#3010](https://github.com/denisvmedia/inventario/issues/3010)).
- A dialog taller than the window stays inside it and scrolls, so its buttons
  can be reached. With about 25 tags in a group the bulk tags dialog was
  taller than a 1280x720 window and its Apply button was off-screen
  ([#2988](https://github.com/denisvmedia/inventario/issues/2988)).
- You can delete your account after you hand a group you created to someone
  else, whether you stay in it or leave. The group passes to its owner, and
  the audit log records the hand-over. Before, the deletion was refused with
  "You still own content shared with other people" for as long as the group
  existed, and so it was for a co-owner who had created the group
  ([#3009](https://github.com/denisvmedia/inventario/issues/3009)).

- Item thumbnails of a photo taken in portrait on a phone are upright. A
  phone stores such a photo sideways with a tag that says how to turn it;
  browsers turn the full photo, but the thumbnails in the item list, on the
  item page and on the Files page were made from the stored pixels and lay
  on their side. Thumbnails are now turned first. When the server first starts
  after the upgrade it reads the start of every JPEG photo once, in the
  background, and makes the thumbnails of the turned ones again
  ([#2980](https://github.com/denisvmedia/inventario/issues/2980)).
- With "reduce motion" turned on in the operating system, dialogs, menus,
  popovers, tooltips and list rows fade in and out in place instead of
  zooming or sliding, and a side panel appears without sliding in. Before,
  these animations played the same with the setting on
  ([#2932](https://github.com/denisvmedia/inventario/issues/2932)).

- The supply link dialog shows its field errors in the language you chose
  and marks the field that failed, as the other forms do. A refused icon on
  the create group and group settings pages also marks the icon picker
  ([#2983](https://github.com/denisvmedia/inventario/issues/2983)).
- Item status labels are easier to read in light mode: on the status pills,
  the status card on an item page and the Change Status buttons. Their colors
  reached 1.9:1 to 3.2:1 against the pill, below the 4.5:1 that text needs,
  and Lost fell short in dark mode too. Each status now has a color of its
  own that reaches 4.5:1 in both modes, the same on the pill and the button:
  In Use green, Sold teal, Lost amber, Disposed gray, Written Off red,
  Donated blue, Stolen pink. Before, Disposed and Written Off looked the
  same, and the buttons colored Sold, Lost and Written Off differently from
  the pills ([#2926](https://github.com/denisvmedia/inventario/issues/2926)).
- The recent results on the search page are kept for each user, and signing
  out removes them. Before, they were kept for the group only, so the next
  person to sign in on the same browser saw what the last one opened there
  ([#3023](https://github.com/denisvmedia/inventario/issues/3023)).
- `inventario users delete` refuses a user who is the only owner of a group
  that has other members, before it changes anything, as deleting your own
  account does. The message names the group, so another member can be made
  an owner first. Before, the delete went through and left the group with
  its members and no owner, so nobody could manage or delete it
  ([#3051](https://github.com/denisvmedia/inventario/issues/3051)).

- Saving an item from an edit form opened before someone changed the item on
  another device, or before a tag on it was renamed, no longer puts back what
  the form showed and drops that change. Each item now has a revision that
  every change moves on, and a save from a form opened at an older revision
  is refused: the form says the item changed since you opened it and offers
  **Reload**. The same holds for a quick edit, and for a form opened before a
  bulk change of the items. Choosing a cover photo, removing the cover photo
  from an item and deleting an area that still holds items no longer undo a
  change saved on the item at the same time
  ([#2981](https://github.com/denisvmedia/inventario/issues/2981)).
- On an item page, viewers saw Lend, Send for service, Add link, Add schedule
  and Add reminder, the actions on the item's loans, services, supply links,
  maintenance schedules and reminders, Revert to In Use, and the prompt to
  place the item in a location. The server refuses those writes, so the form
  ended in an error. A viewer now sees these records without the actions
  ([#3038](https://github.com/denisvmedia/inventario/issues/3038)).

- The password-changed, password reset, sign-in link and welcome emails are
  sent in the language you chose in your settings. They always arrived in
  English. The log line of a failed send now carries the request ID
  ([#3063](https://github.com/denisvmedia/inventario/pull/3063)).
- Opening a sign-in link while the database cannot be reached answers with a
  server error, which can be retried, instead of "Invalid or expired sign-in
  link". The link stays usable
  ([#3063](https://github.com/denisvmedia/inventario/pull/3063)).
- A new account starts with the language the app showed when you signed up,
  so its verification and welcome emails are in that language. They were in
  English until you picked a language in your settings
  ([#3069](https://github.com/denisvmedia/inventario/issues/3069)).
- Opening an email verification link while the database cannot be reached
  answers with a server error, which can be retried, instead of "User not
  found". The link stays usable
  ([#3069](https://github.com/denisvmedia/inventario/issues/3069)).
- An uploaded file gets the title the upload dialog shows: its file name
  without the extension, as you named it. The server built the title and the
  filename from the name of the stored copy instead, in lowercase, with
  dashes for spaces and a number at the end ("invoice-121-1795863438"). That
  happened to every file whose title you left as it was, to files added with
  Add items from files, and to documents delivered by other systems. Files
  already uploaded keep their names, and a restore keeps the names its backup
  carries ([#3085](https://github.com/denisvmedia/inventario/pull/3085)).
- Downloading an imported backup saves it under the name of the file you
  uploaded. It was saved under the name of the stored copy, an ID followed by
  the name in lowercase and a number ("3f2a…-home-backup-1795863438.inb").
  Backups imported before keep that name
  ([#3087](https://github.com/denisvmedia/inventario/issues/3087)).
- An item shows the day it was added and the day it was last edited. Nothing
  set the two dates on an item added from the Add item form, the API, a
  draft, Add from files or a delivered document, so its page showed "Date
  Added —" and "Last Edited —", the dashboard's Recently added left it out,
  and sorting by Date added put it last. A new item gets today, in UTC, as
  both dates unless the request supplies them, and every edit sets Last
  Edited to today, a bulk change and Mark as reviewed included. A restore
  keeps the dates its backup carries, and gives a new item whose backup has
  none the day of the restore. When the server starts, an existing item
  without a Date Added gets the day its History shows as "Added this item".
  An item that an earlier release restored from a backup without dates has
  no such row and stays without one. Last Edited of an existing item stays
  empty until the item changes
  ([#3083](https://github.com/denisvmedia/inventario/pull/3083)).

### Security

- Signing in with Google or GitHub now follows the tenant's registration mode.
  Before, a provider account that matched no user created an active account
  even when the mode was `closed` or `approval`. Now `closed` refuses it,
  `approval` creates the account inactive until an administrator activates it,
  and `open` creates an active one as before
  ([#2788](https://github.com/denisvmedia/inventario/pull/2788)).
- Signing out now clears everything the app loaded for that account. Before,
  the next person to sign in on the same browser tab could see the previous
  account's groups, item lists and saved views until the app reloaded them,
  and a sign-out or a change of account in another tab left the previous
  account's data on screen in this one. The same now holds when a session
  ends because it could not be renewed, and a change the previous account
  saved that finishes after the switch no longer shows up for the next one
  ([#2878](https://github.com/denisvmedia/inventario/issues/2878)).
- A Redis URL that did not parse put its password, or part of it, into the
  log, in every release since v0.1.0. The URL parser quotes the whole URL in
  its error and the part it could not read in the reason, and go-redis quotes
  the path or an option value. With a `#`, `/` or `?` in the password, that
  part is a piece of the password. The token blacklist, the auth and global
  rate limiters, the CSRF store, the email queue and the readiness check
  logged that error when they fell back to memory or skipped the check. The
  error now names the kind of problem, such as an invalid port, quotes
  nothing from the URL, and says to percent-encode the characters a URL
  reserves in the user name and password. If `--token-blacklist-redis-url`,
  `--auth-rate-limit-redis-url`, `--global-rate-limit-redis-url`,
  `--csrf-redis-url` or `--email-queue-redis-url` (or the matching
  `INVENTARIO_RUN_*_REDIS_URL` variable) ever failed to parse, purge or
  restrict the logs from that time and rotate the Redis password that
  appears in them, even in part
  ([#521](https://github.com/denisvmedia/inventario/issues/521),
  [#3065](https://github.com/denisvmedia/inventario/pull/3065)).
- `inventario db migrate up` logged the database DSN it was given, password
  included, on every run, in every release since v0.1.0. With the Helm chart
  that is the `migrate` init container of the setup Job, or of every app pod
  when the migrations run in the pod; with Docker Compose it is the migrate
  service. A DSN that did not parse also put its password
  into the panic `inventario run` stopped with, into the errors of the
  migrator and of `db migrate data`, and into the error of the `tenants`,
  `users`, `admin`, `jobs` and `workers` commands. The migrate line now
  masks the password, a DSN that does not parse stops `inventario run` with
  an error instead of a panic, and these errors name the kind of problem and
  quote nothing from the DSN, not even the start of a password with a `#` in
  it that the URL parser reads as a port. The `Starting API server` and
  `Starting workers` lines and the `Database:` line the commands print
  masked only the password in the user part of the DSN. They now also mask a
  `password` or `sslpassword` query parameter and the `password=` keyword of
  a keyword DSN, and show `<redacted>` for a DSN they cannot mask with
  certainty, such as one whose password a `/`, `?` or `#` cut short. If your
  logs hold the output of `inventario db migrate up`, or of a command run
  with a `--db-dsn` (`INVENTARIO_DB_DSN`) that did not parse, that carried
  the password in a query parameter or keyword, or whose password contains
  an unescaped `/`, `?` or `#`, purge or restrict those logs and rotate the
  database password that appears in them, even in part
  ([#521](https://github.com/denisvmedia/inventario/issues/521)).
- The API no longer writes secrets from refused requests to its log. Every
  release since v0.1.0 logged the signature (`sig`) of a refused signed URL,
  in the query string on `Invalid signed URL access attempt` and in the
  `query_params` attribute that `logSecurityViolation` adds to its
  security violation lines. It also logged up to 200 bytes of a request
  body refused for a tenant field
  (`Security violation: user-provided tenant ID in request body`), and that
  body can hold a password. Lines written by earlier versions can contain
  either: purge those logs or restrict who can read them, and treat a
  password that appears in one as exposed
  ([#521](https://github.com/denisvmedia/inventario/issues/521)).

### Operators

- Two tenants can no longer share a custom domain: creating a tenant with
  another tenant's domain, or giving a tenant one, is refused with
  `409 tenant.domain_taken`, also when two such requests run at the same
  time. The tenant name limit of 100 counts characters instead of bytes. The
  upgrade runs a migration that replaces the index on `tenants.domain` with
  a unique one. Tenants written before domains were checked can share one,
  and the index cannot be built over them: `inventario db migrate up` then
  stops before it applies anything and names each shared domain with the
  slugs of its tenants. Leave each domain with one tenant, with
  `inventario tenants update <slug> --domain=<domain>` (`--domain=` removes
  it) or in the back office, and run the migrations again.
  `db migrate up --dry-run` runs the same check before the upgrade
  ([#1037](https://github.com/denisvmedia/inventario/issues/1037),
  [#2948](https://github.com/denisvmedia/inventario/issues/2948)).
- `inventario tenants update` accepts `--name`, `--slug`, `--domain`,
  `--status`, `--settings`, `--dry-run` and `--interactive`. Only
  `--registration-mode` was registered, so the commands README and the
  command's help showed, such as `--domain=inventory.acme.com`, failed with
  `unknown flag`
  ([#2948](https://github.com/denisvmedia/inventario/issues/2948)).
- The server ignores table columns it does not know. A rolling upgrade from
  this release to a later one whose migration adds a column no longer fails
  the pods that still run this release. The upgrade to this release does not
  have that protection: pods that still run v0.2.x fail every read of a table
  that the migrations below add a column to, which covers items, files,
  groups, the audit log, exports, restores and several background job
  tables, until they are replaced. Scale the chart's Deployments to zero
  before `helm upgrade`, as `PRODUCTION.md` (Appendix C, "Upgrading from
  v0.2.x") describes. `PRODUCTION.md` and the chart README list the schema
  changes a rolling upgrade survives
  ([#2873](https://github.com/denisvmedia/inventario/issues/2873)).
- Upgrade release by release. The file attachments of v0.2.x are stored in
  the `linked_entity_type`, `linked_entity_id` and `linked_entity_meta`
  columns of `files`; every `inventario run` process of this release moves
  them to the new `file_links` table when it starts, before it answers
  requests, and logs `legacy file links moved` with the number of files. A
  move that fails or takes longer than two minutes logs
  `legacy file link move failed at startup; retrying in the background` and
  goes on in the background. A later
  release drops those columns, so run this release until the move has
  finished before you upgrade to the next one: an attachment still in the
  old columns then would be lost. The move has finished when
  `SELECT count(*) FROM files WHERE COALESCE(linked_entity_type, '') <> ''`
  returns 0
  ([#2806](https://github.com/denisvmedia/inventario/issues/2806),
  [#2898](https://github.com/denisvmedia/inventario/issues/2898)).
- `inventario run apiserver` and `inventario run all` exit with status 1 and
  the bind error when the API address or the probe address is already taken.
  They logged the error and then panicked with `close of closed channel`,
  exiting with status 2, so the panic is what log alerting and the pod's last
  state showed
  ([#2890](https://github.com/denisvmedia/inventario/issues/2890)).
- The upgrade runs a database migration that adds `heartbeat_at` to
  `exports` and `restore_operations`. A run a previous version started
  has no heartbeat, and the upgrade stops the pod that worked on it. Such a
  run is taken for dead once its job is a day old, so the exports, imports
  and restores that were stuck in progress before the upgrade fail or run
  again then. See the admin runbook §10
  ([#2945](https://github.com/denisvmedia/inventario/issues/2945)).
- `inventario jobs failed list|retry|discard` lists, retries and discards
  the background jobs that failed for good, across every tenant, and writes
  each retry and discard to the audit log. Two metrics come with it:
  `inventario_jobs_dead_lettered_total{type}`, counted by every process that
  runs workers, and the `inventario_jobs_dead_letter_depth{type}` gauge of
  jobs nobody retried or discarded, collected by the housekeeping worker
  group (or `run all`) every `--business-metrics-interval`. The upgrade runs
  a database migration that adds `discarded_at` to `exports`,
  `restore_operations`, `thumbnail_generation_jobs`, `intake_sources` and
  `currency_migrations`, `attempt_count` to `exports`, and an index on the
  failed intake sources. During a rolling upgrade, pods that still run
  v0.2.x fail reads of exports, restores, thumbnail jobs and currency
  migrations until they are replaced, as described in the entry on unknown
  columns
  ([#2873](https://github.com/denisvmedia/inventario/issues/2873)). Jobs
  that failed before the upgrade count toward the depth gauge from the first
  collection, so an alert on a depth above zero fires on day one until they
  are retried or discarded. Discard them in one go with
  `inventario jobs failed discard --failed-before <the upgrade date>`,
  after a `--dry-run` to see the count
  ([#2946](https://github.com/denisvmedia/inventario/issues/2946)). See the
  admin runbook §10
  ([#1307](https://github.com/denisvmedia/inventario/issues/1307)).
- `--enable-plans` / `INVENTARIO_RUN_ENABLE_PLANS=true` (Helm value
  `features.plans`, Compose `ENABLE_PLANS` in `.env`) shows the subscription
  plan surfaces that are now hidden by default. It is off by default, and
  `GET /feature-flags` reports it as `plans`. With it on,
  `GET /g/{slug}/plan` reports the tenant's plan again
  ([#1389](https://github.com/denisvmedia/inventario/issues/1389)).
- The upgrade adds the `hidden_sections` column to `location_groups`. During a rolling upgrade,
  pods that still run v0.2.x fail every read of a group until
  they are replaced, because they read all columns of the table and do not
  know the new one. Expect group pages and group API calls served by those
  pods to fail with 500 until the rollout finishes, as described in the entry
  on unknown columns
  ([#1607](https://github.com/denisvmedia/inventario/issues/1607),
  [#2873](https://github.com/denisvmedia/inventario/issues/2873)).
  It also adds the `personal_data_exports` table for personal data exports.
  The archives are stored with the uploads under `t/<tenant>/personal-exports/`;
  the export worker deletes each one 7 days after it is finished
  ([#2177](https://github.com/denisvmedia/inventario/issues/2177)).
- Sign-in with an OpenID Connect provider you run yourself, such as Authelia,
  Keycloak or Authentik. Set `INVENTARIO_RUN_OAUTH_OIDC_ISSUER_URL`,
  `INVENTARIO_RUN_OAUTH_OIDC_CLIENT_ID`,
  `INVENTARIO_RUN_OAUTH_OIDC_CLIENT_SECRET` and, for the button,
  `INVENTARIO_RUN_OAUTH_OIDC_DISPLAY_NAME` (or the matching
  `--oauth-oidc-*` flags); the endpoints come from the issuer's discovery
  document. `INVENTARIO_RUN_OAUTH_OIDC_BACKCHANNEL_URL` covers a server that
  cannot reach the issuer's
  public address. The Helm chart gets `oauth.*` values and `secrets.oauth*`
  keys for all three providers. Setup is described on the new "Sign-in
  providers" page of the user guide
  ([#2789](https://github.com/denisvmedia/inventario/pull/2789)).
- The upgrade runs a database migration that writes the descriptions of
  the row-level security policies and of the RLS helper functions into the
  database as comments (`COMMENT ON POLICY`, `COMMENT ON FUNCTION`). The models
  always declared them, but earlier migrations never wrote them. It changes no
  table, index or data. It comes with the move to Ptah 0.36, which compares
  these comments too
  ([#2849](https://github.com/denisvmedia/inventario/pull/2849)).
- The Helm chart's Grafana dashboard shows its "Scrape target up" panel on
  Kubernetes. The panel asked for `up{job="inventario"}`, a job name only the
  compose stack uses. Under the Prometheus Operator the job is named after the
  Service (for example `inventario-inventario`), so the panel stayed empty. It
  now shows every job that reports Inventario's metrics
  ([#2851](https://github.com/denisvmedia/inventario/pull/2851)).
- The Helm chart's install notes point to the right place for the admin's
  email and password when `secrets.existingSecret` is set: the
  `SETUP_ADMIN_EMAIL` and `SETUP_ADMIN_PASSWORD` keys of that Secret. Before,
  they printed `setupJob.initData.adminEmail`, which that Secret's email
  overrides, and pointed to `setupJob.initData.adminPassword`, which an
  existing Secret does not use
  ([#2851](https://github.com/denisvmedia/inventario/pull/2851)).
- `inventario users update --tenant` moves a user only when they belong to no
  group and own or authored nothing in their tenant, typically an account
  created in the wrong tenant. Otherwise it refuses, lists what blocks the
  move (for example "member of 2 groups, 14 items, 3 files") and changes
  nothing; `--dry-run` runs the same check. A move signs the user out
  everywhere: their sessions and API tokens are deleted. Their password,
  second factor, linked sign-in accounts, language and other settings and
  their login history move with them, and their profile photo is copied into
  the new tenant's storage, which the new `--upload-location` flag names. A
  user record written from a copy read before a move is refused instead of
  putting the old tenant back; the back-office block and unblock endpoints
  answer it with 409 and the code `user.tenant_changed`
  ([#2179](https://github.com/denisvmedia/inventario/issues/2179)).
- `inventario db migrate data`, and with it the Helm chart's init-data job,
  never moves a user between tenants. When the admin email exists only in
  another tenant, the run warns, names that tenant and creates no admin. It
  fails instead when the default tenant did not exist before the run, as on
  a database restored under another tenant id
  ([#2179](https://github.com/denisvmedia/inventario/issues/2179)).
- New profile photos are stored under their tenant's prefix,
  `t/<tenant>/avatars/<user>/...`, instead of `avatars/<user>/...`. Photos
  stored under `avatars/` keep working. A bucket lifecycle rule that matches
  `avatars/` needs the new prefix too
  ([#2179](https://github.com/denisvmedia/inventario/issues/2179)).
- Every API response carries an `X-Request-ID` header, and the log lines the
  server writes while handling that request carry the same value in a
  `request_id` field (a top-level key with `INVENTARIO_LOG_FORMAT=json`), so
  the id of a failed request finds its lines. The access log prints the same
  id, and `audit_logs.request_id` stores it. An `X-Request-ID` sent by a proxy
  or a client is kept when it is at most 128 characters of letters, digits and
  `-_.:/+=`; any other value, and a missing header, gets a generated UUID.
  Before, the server returned no header, printed any client value in the
  access log as sent, and generated ids in chi's
  `<hostname>/<random>-000001` form, which named the pod. CORS exposes the
  header to the frontend. The conventions behind the field are in the new
  [logging guideline](https://github.com/denisvmedia/inventario/blob/master/devdocs/logging.md)
  ([#521](https://github.com/denisvmedia/inventario/issues/521)).
- An email worker that cannot read its queue, as during a Redis outage, waits
  before it tries again: 250 ms after the first failure, doubling up to 30 s,
  and 250 ms again once a read succeeds. It used to retry at once, which kept
  a CPU core busy per worker and wrote `Email worker dequeue failed` many
  thousands of times a second. The line now carries `attempt` and `retry_in`
  ([#3069](https://github.com/denisvmedia/inventario/issues/3069)).
- A `loan_reminder_sent` item event records whether the reminder email went
  out, in `emailed`, instead of the recipient's address in `recipient`. The
  recipient is the loan's creator, whom the event already names in
  `created_by_user_id`. Events written before keep their `recipient`
  ([#3069](https://github.com/denisvmedia/inventario/issues/3069)).
- Tenant management in the back office. A `platform_admin` creates a tenant
  (**New tenant** on the Tenants page), edits its name, slug and custom
  domain, suspends and reactivates it with a reason, and deletes it after
  typing its slug. A `support_agent` sees the tenant pages without these
  actions. The API gains `POST /api/v1/admin/tenants`,
  `PATCH /api/v1/admin/tenants/{id}`, `POST …/suspend`, `POST …/reactivate`
  and `DELETE /api/v1/admin/tenants/{id}?confirm_slug=…`; every write leaves
  an `admin.tenant_*` audit row. A delete suspends the tenant, answers `202`
  and deletes the tenant in the background with the rules of
  `inventario tenants delete`; a failed or interrupted deletion leaves the
  tenant suspended, and sending the delete again continues it. The audit
  rows of the back office and of impersonation sessions survive the
  deletion. A change that would take the tenant serving the back office off
  its host is refused over HTTP, so in single-tenant mode suspending or
  deleting the default tenant stays a CLI task. With a tenant base domain, a
  custom domain under it is refused. See §11 of `devdocs/admin-runbook.md`
  ([#1037](https://github.com/denisvmedia/inventario/issues/1037)).
- Suspending a tenant now ends its users' sessions: refresh tokens and
  personal API tokens are revoked and access tokens issued before the
  suspension are refused, as when a user is blocked. This also applies to a
  status change made with `inventario tenants update`, which revokes the
  refresh and API tokens; its access tokens are refused while the tenant is
  not active. A user of a suspended tenant was already refused on the
  tenant's own host; they are now refused on every other host as well,
  including the download of a personal data export, and cannot be
  impersonated. The sign-in page says the user's site is suspended, in the
  reader's language
  ([#1037](https://github.com/denisvmedia/inventario/issues/1037)).
- Building the frontend now reads `CHANGELOG.md` from the repository root, for
  the What's new page, and fails without it. The project's Dockerfile copies
  the file; a custom image build that copies only `frontend/` has to copy
  `CHANGELOG.md` next to it
  ([#1386](https://github.com/denisvmedia/inventario/issues/1386)).
- The currency migration worker deletes completed and failed currency
  migrations, discarded or not, 90 days after they ended, with their
  per-item audit rows. `--currency-migration-retention`
  (`INVENTARIO_RUN_CURRENCY_MIGRATION_RETENTION`, at least `24h`) sets the
  period. The worker checks once an hour, also while it is paused, and never
  deletes a pending or running migration or one a group still points to. A
  deleted migration leaves the group's migration history and the failed jobs
  list; the audit log keeps its start and its end. The first check after the
  upgrade deletes the older migrations kept so far, so set a longer period
  before the upgrade to keep them. See the admin runbook §10
  ([#2944](https://github.com/denisvmedia/inventario/issues/2944)).
- A stopped draft discard that fails again when the drafts list or the inbox
  tries to finish it is logged once, as `Failed to finish a stopped draft
  discard` with its `draft_id` and `group_id`. The first such draft of a
  pass was also logged a second time as `Failed to finish stopped draft
  discards`, which now means only that the pass itself could not run
  ([#2877](https://github.com/denisvmedia/inventario/issues/2877),
  [#3023](https://github.com/denisvmedia/inventario/issues/3023)).
- A failed cover lookup on the items list or an item page is logged as a
  warning, `cover lookup failed; the items are listed without these covers`,
  with `read` (`named covers` or `first photos`), `count`, `group_id` and
  `error`. The items still list. An item the failed read was for shows its
  type icon; an item with a cover chosen by hand does not show its first
  photo in its place
  ([#2900](https://github.com/denisvmedia/inventario/issues/2900),
  [#3049](https://github.com/denisvmedia/inventario/issues/3049)).
- Background worker log lines follow the
  [logging guideline](https://github.com/denisvmedia/inventario/blob/master/devdocs/logging.md).
  A thumbnail job that fails and will run again logs `Thumbnail generation
  job failed` as a warning; it stays an error on the last attempt. A failed
  thumbnail job is logged once: `Failed to process thumbnail generation job`
  is gone, and the lookups it covered log their own errors. `Requested
  thumbnail generation` and `Starting thumbnail generation` are debug lines.
  A restore that waits for another restore, and an export or import worker
  that stops while it waits for a slot, log at debug instead of warning and
  error. A recovered currency migration whose audit entry cannot be written
  logs an error instead of a warning. Renamed keys: `duration` (a string) on
  `Currency migration completed` is `duration_ms` (an integer), and `slug`
  on `group purged` is `group_slug`
  ([#521](https://github.com/denisvmedia/inventario/issues/521)).
- Sign-in, session and tenant log lines follow the
  [logging guideline](https://github.com/denisvmedia/inventario/blob/master/devdocs/logging.md).
  These refusals are logged as warnings, not errors: a user who reaches
  another tenant's host (`Security violation: user attempted to access
  different tenant`), an OAuth sign-in with a provider account linked in
  another tenant, an OAuth link started in another tenant, and a magic link
  whose token or user is not found. Back-office lines carry `admin_id`
  instead of `user_id`. `user_tenant`, `callback_tenant` and
  `requested_tenant` are now `user_tenant_id`, `callback_tenant_id` and
  `requested_tenant_id`; `row_id` is `token_id`; `id` on the email
  verification lines is `verification_id`; the catch-all tenant lines carry
  `tenant_slug` and `catch_all_tenant_slug`. A failed impersonation, API
  token or session revocation step is logged once, without a second
  `internal server error` line. A password that cannot be hashed at
  registration and a request that reaches a tenant-only route without a
  tenant are now logged
  ([#521](https://github.com/denisvmedia/inventario/issues/521)).
- The remaining log lines follow the
  [logging guideline](https://github.com/denisvmedia/inventario/blob/master/devdocs/logging.md).
  The server logs why it refuses to start, not only prints it on the command
  line, when the schema check cannot reach the database
  (`Refusing to start: could not check the database schema`), when the email
  provider and the public URL do not fit together (`Invalid email or public
  URL configuration`), and when the Sentry settings do not parse (`Invalid
  Sentry configuration`, `Failed to initialize Sentry`). A schema behind the
  binary is logged once, by `schema_migrations.version is behind the binary's
  embedded migrations`, without a second `refusing to start` line. A
  `SENTRY_DSN` that does not parse is no longer quoted in the error. The RLS
  refusal lines and `Signed URL access attempt by inactive user` carry
  `user_id` and no address. The stub email service logs the warranty
  reminder's link only with `--log-email-urls`. The blob backfill, bulk
  delete and item event lines carry `error` instead of `err`. A scan request
  without a tenant or user identity is logged once, without a second
  `internal server error` line, and a restore's unauthorized-attempt line no
  longer carries the always-empty `request_details`
  ([#521](https://github.com/denisvmedia/inventario/issues/521)).
- Email log lines carry an email address only for the sign-in, registration
  and recovery emails (verification, password reset, sign-in link, password
  changed, welcome), under `email` instead of `to`. The reminder, digest,
  invite, export and feedback lines drop the address, and a provider error on
  them that quotes it, such as an SMTP rejection, shows `<recipient>` in its
  place. The stub email service no longer logs names, item names, group names
  or maintenance titles, and the stub transport no longer logs the recipient
  or the subject. The reminder lines that dropped the address carry `user_id`
  and `group_id`. A failed audit event for a sent loan reminder is logged as
  an error, and a Redis email queue that cannot be created, so the server
  falls back to the in-memory queue, as a warning. The stub's weekly digest
  line is
  `STUB email: weekly digest`
  ([#521](https://github.com/denisvmedia/inventario/issues/521)).
- Request, file, upload and back-office log lines in the API follow the
  [logging guideline](https://github.com/denisvmedia/inventario/blob/master/devdocs/logging.md).
  The tenant field checks log their refusals as warnings, not errors
  (`Security violation: user-provided tenant ID in header`, `in query
  parameter` and `in request body`, `Security violation: forbidden tenant
  header detected`, the tenant-scan size cap and an unreadable body). So do
  a missing item (`CommodityCtx: Failed to get commodity`), a back-office
  block or unblock the user registry refuses, a seed request with a bad
  body, and an upload whose signed URLs or inline thumbnail could not be
  made; a database failure on those paths stays an error. These are errors
  now: `Signed URL cross-tenant access attempt`, a signed URL lookup that
  fails for a reason other than a missing row, and the two steps that end a
  user's sessions on a back-office block or session revoke, renamed
  `admin end sessions: failed to revoke refresh tokens` and
  `admin end sessions: failed to blacklist access tokens`. An invalid public
  URL is logged once, by the line for the link that could not be built, and
  no longer also as
  `Invalid public URL configuration`. The group invite line no longer
  carries the recipient's address. `user_email` is `email`, and the
  per-request debug lines `RLS Security: User context validated` and
  `Signed URL file access granted` carry no address. `file_path` and
  `filename` holding a storage key are `blob_key`, and `slug` on the group
  resolver line is `group_slug`. The seed endpoint logs `Seed endpoint
  called` and, at debug, `Parsed seed request`. A failed back-office user or
  worker step is logged once, without a second `internal server error` line
  ([#521](https://github.com/denisvmedia/inventario/issues/521)).
- Startup, backup, seed data and registry log lines follow the
  [logging guideline](https://github.com/denisvmedia/inventario/blob/master/devdocs/logging.md).
  A JWT secret, file signing key or OAuth state key set to a public
  placeholder is logged once, as `Failed to configure JWT secret`, `Failed
  to configure file signing key` or `Failed to wire OAuth providers`, without
  a second `refusing to start` line. A failed probe listener in `run
  workers` is logged once, and `init-config` reports a failure only through
  the error it prints. A Redis URL that does not parse no longer puts its
  password into the readiness warning. A refused upload's content type is a
  debug line through slog instead of an `Invalid MIME` line through the
  standard logger. A personal data export build that starts over is a
  warning, and a superseded file blob that a restore keeps because another
  file still uses it is a debug line. `Failed to read config` names its
  `section`. The seed data lines carry `tenant_slug` and `email`, and the
  memory registry's `Getting item` line carries `entity_id` and
  `entity_type`
  ([#521](https://github.com/denisvmedia/inventario/issues/521)).
- A `postgres://` or `postgresql://` DSN with an `@` after the host, in the
  path, the query or the fragment, is refused before anything connects or
  logs it: `inventario run` and every command that opens the database, the
  `db` commands and `db bootstrap apply` included, stop with `the database
  URL has an @ after the host; percent-encode / ? # in the password (%2F %3F
  %23), and an @ in the database name or a query value as %40`. Such a DSN
  usually comes from a `/`, `?` or `#` in the password: the host part ends
  there, the rest of the password becomes the database name or the query,
  and the driver's error quoted it when it could not connect. Before you
  upgrade, percent-encode `/`, `?` and `#` in the password of `--db-dsn`
  (`INVENTARIO_DB_DSN`, and `MIGRATOR_DB_DSN` with the Helm chart) as `%2F`,
  `%3F` and `%23`. Encoding only the `@` does not fix it: the host part
  still ends at the first of those characters. A DSN that works today is
  refused only when its database name or a query value holds a literal `@`;
  write it as `%40`
  ([#521](https://github.com/denisvmedia/inventario/issues/521)).
- The `k8s/prod` reference manifests pin `v0.3.0`. Each release now moves
  the pin, and a tag the pins do not name is refused, so the manifests
  always run the release they were written for
  ([#3097](https://github.com/denisvmedia/inventario/pull/3097)).

## [0.2.2] - 2026-11-23

### Operators

- `setupJob.bootstrap.superuserSecret` in the Helm chart: a Secret of your own
  with the superuser DSN for the database bootstrap, which only the setup Job
  reads ([#2783](https://github.com/denisvmedia/inventario/pull/2783)).
- A `SETUP_ADMIN_EMAIL` key in the chart's `secrets.existingSecret`, which wins
  over `setupJob.initData.adminEmail`, so the first admin's real address need
  not be in the values ([#2785](https://github.com/denisvmedia/inventario/pull/2785)).
- The chart's runtime Secret no longer carries `SETUP_SUPERUSER_DSN` when
  `setupJob.bootstrap.superuserDsn` is set. Every app pod loads that Secret, so
  the superuser DSN reached them all, although only the setup Job uses it. A
  `SETUP_SUPERUSER_DSN` key in `secrets.existingSecret` still reaches the app
  pods; move it to `superuserSecret`
  ([#2783](https://github.com/denisvmedia/inventario/pull/2783)).

## [0.2.1] - 2026-11-23

### Changed

- An item that leaves out `converted_original_price` is no longer rejected with
  "cannot be blank". The value counts as 0, and the price rule still decides
  which prices an item needs: 0 for an item bought in the group currency, and a
  converted or current price for one bought in another currency
  ([#2781](https://github.com/denisvmedia/inventario/pull/2781)).

### Security

- Prices are read with `shopspring/decimal` 1.6.0. A price with a huge exponent,
  like `1e1000000000`, is now rejected. Before, such a value in a request could
  hang the server or use gigabytes of memory
  ([#2781](https://github.com/denisvmedia/inventario/pull/2781)).

## [0.2.0] - 2026-11-23

### Added

- Privacy Policy and Terms of Service pages, linked from the registration
  consent checkbox ([#2148](https://github.com/denisvmedia/inventario/issues/2148)).
- End-to-end coverage of the onboarding loop through the browser: register,
  verify by email, sign in, reset the password, sign in again
  ([#2114](https://github.com/denisvmedia/inventario/issues/2114)).

### Fixed

- Every response now carries a Content-Security-Policy
  ([#2524](https://github.com/denisvmedia/inventario/issues/2524)).
- Every response now carries `X-Content-Type-Options`, `X-Frame-Options` and
  `Referrer-Policy`, and `Strict-Transport-Security` over TLS. A stock install
  serves the SPA from the binary itself, with no proxy to add them
  ([#2523](https://github.com/denisvmedia/inventario/issues/2523)).
- The concurrent-upload cap is enforced again when two requests race: the
  middleware compared error messages instead of unwrapping the sentinel, so the
  losing request went through above the cap
  ([#2531](https://github.com/denisvmedia/inventario/issues/2531)).
- Client-facing error bodies no longer carry stack traces
  ([#2178](https://github.com/denisvmedia/inventario/issues/2178)).
- The email-verification page no longer reports a fresh token as expired
  ([#2096](https://github.com/denisvmedia/inventario/issues/2096)).
- List pages show a failure as a failure instead of an empty state
  ([#2098](https://github.com/denisvmedia/inventario/issues/2098),
  [#2127](https://github.com/denisvmedia/inventario/issues/2127)).
- Filtered lists and dashboard counts no longer present one capped page as the
  whole set ([#2128](https://github.com/denisvmedia/inventario/issues/2128)).
- Search reported the page size as the total, hiding every result past the
  first page ([#2129](https://github.com/denisvmedia/inventario/issues/2129)).
- A magic link is no longer consumed by a request that is then refused, and a
  remount no longer spends the token twice
  ([#2131](https://github.com/denisvmedia/inventario/issues/2131),
  [#2132](https://github.com/denisvmedia/inventario/issues/2132)).

### Changed

- The admin, back-office and impersonation end-to-end suite runs again. It had
  been skipped entirely since the back-office auth plane landed
  ([#2100](https://github.com/denisvmedia/inventario/issues/2100)).

### Security

- The image is built with Go 1.27.4, and `golang.org/x/net`,
  `go-jose`, `klauspost/compress` and `andybalholm/brotli` are updated. The
  shipped binary had a man-in-the-middle flaw in `crypto/x509` and
  denial-of-service flaws in the HTML parser and in JOSE token parsing.

### Operators

- `extraVolumes` and `extraVolumeMounts` in the Helm chart, for example to
  mount the database server's CA for `sslmode=verify-full`. The volumes go into
  every pod of the chart except the demo ones, and the mounts into every
  container that runs Inventario or reaches the database, the `migrate` init
  container and the backup included
  ([#2774](https://github.com/denisvmedia/inventario/pull/2774)).
- `setupJob.migrateInInitContainer` makes the in-pod migration ordering
  available without ArgoCD, so a plain Helm or Helmfile install no longer has
  to migrate before the rollout starts
  ([#2086](https://github.com/denisvmedia/inventario/issues/2086)).
- k6 load profile (`load/k6/api-load.js`) and a weekly OWASP ZAP baseline scan
  of the public surface ([#848](https://github.com/denisvmedia/inventario/issues/848)).
- Opt-in nightly `pg_dump` CronJob in the Helm chart (`backup.enabled`), with
  retention, a read-back check on each dump, and alerts on backup age
  ([#845](https://github.com/denisvmedia/inventario/issues/845)).
- Each release publishes the Helm chart to
  `oci://ghcr.io/denisvmedia/charts/inventario` and attaches the package to
  the GitHub Release. The chart version is the release version without the
  "v": this release ships chart 0.2.0. Before, the chart had its own numbers,
  which reached 0.6.0 but were never published, so the number goes down once;
  `helm upgrade` from 0.6.0 to 0.2.0 works as usual
  ([#2775](https://github.com/denisvmedia/inventario/pull/2775),
  [#2777](https://github.com/denisvmedia/inventario/pull/2777)).
- A fresh `helm install` with an external database no longer hangs. The setup
  Job was a `pre-install` hook that needs the chart's ServiceAccount, ConfigMap
  and Secret, which Helm creates only after its hooks, so the install hung
  until it timed out. It is now an ordinary release object on install, and
  stays a `pre-upgrade` hook on upgrade
  ([#2773](https://github.com/denisvmedia/inventario/pull/2773)).
- The chart's own pods pass Pod Security `restricted`: `podSecurityContext`
  now sets the `RuntimeDefault` seccomp profile, without which a `restricted`
  namespace refused them. The demo Redis and the demo MinIO bucket Job run as
  root, so a release with `demo.redis.enabled` or `demo.minio.enabled` needs
  a namespace that enforces `baseline`
  ([#2774](https://github.com/denisvmedia/inventario/pull/2774)).
- `helm install --wait` no longer deadlocks with `demo.postgresql.enabled`: the
  setup Job is applied alongside the database rather than as a post-install
  hook that Helm cannot reach until the app pod is ready
  ([#2540](https://github.com/denisvmedia/inventario/issues/2540)).
- Bootstrap now grants the app, worker and admin roles access to tables created
  by a migration login named anything other than `inventario_migrator`. With a
  custom name, every migrated table came out unreadable to the application
  ([#2520](https://github.com/denisvmedia/inventario/issues/2520)).
- `/metrics` no longer listens on the public port, where the default ingress
  rule exposed installation-wide gauges to the Internet
  ([#2244](https://github.com/denisvmedia/inventario/issues/2244)).
- The chart no longer mounts a Kubernetes API token into application pods that
  never use one ([#2245](https://github.com/denisvmedia/inventario/issues/2245)).
- A default `helm install` resolves an image again: the chart's `appVersion`
  named a tag that was never published
  ([#2035](https://github.com/denisvmedia/inventario/issues/2035),
  [#2036](https://github.com/denisvmedia/inventario/issues/2036)).
- `inventario version` prints to stdout
  ([#2455](https://github.com/denisvmedia/inventario/pull/2455)).

## [0.1.0] - 2026-09-19

First tagged release: an alpha for a small private cohort, not a public
launch. The full announcement, including what the release does, what it needs,
and the known gaps it ships with, is in
[the v0.1.0 release notes](.github/release-notes/v0.1.0.md).

[Unreleased]: https://github.com/denisvmedia/inventario/compare/v0.12.0...HEAD
[0.12.0]: https://github.com/denisvmedia/inventario/compare/v0.11.0...v0.12.0
[0.11.0]: https://github.com/denisvmedia/inventario/compare/v0.10.0...v0.11.0
[0.10.0]: https://github.com/denisvmedia/inventario/compare/v0.9.0...v0.10.0
[0.9.0]: https://github.com/denisvmedia/inventario/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/denisvmedia/inventario/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/denisvmedia/inventario/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/denisvmedia/inventario/compare/v0.5.1...v0.6.0
[0.5.1]: https://github.com/denisvmedia/inventario/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/denisvmedia/inventario/compare/v0.4.2...v0.5.0
[0.4.2]: https://github.com/denisvmedia/inventario/compare/v0.4.1...v0.4.2
[0.4.1]: https://github.com/denisvmedia/inventario/compare/v0.4.0...v0.4.1
[0.4.0]: https://github.com/denisvmedia/inventario/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/denisvmedia/inventario/compare/v0.2.2...v0.3.0
[0.2.2]: https://github.com/denisvmedia/inventario/compare/v0.2.1...v0.2.2
[0.2.1]: https://github.com/denisvmedia/inventario/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/denisvmedia/inventario/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/denisvmedia/inventario/releases/tag/v0.1.0
