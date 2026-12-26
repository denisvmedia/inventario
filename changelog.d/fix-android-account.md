### Added

- The Android app deletes an account that has no password, because it signs in
  through another service, without asking for one. Such an account can also set
  its first password with **Change password**
  ([#3510](https://github.com/denisvmedia/inventario/issues/3510)).
- In the Android app, turning two-step sign-in off and creating an access token
  also accept a backup code
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).

### Fixed

- The Android app says that deleting an account happens at once, together with
  every inventory in which you are the only member, and that it cannot be
  undone. The page leads to **Copy of my data**, which the server deletes with
  the account, so it has to be saved first. A refusal names its reason: a wrong
  password, a shared inventory without another owner, or content that you still
  own in one
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- The Android app says before it turns two-step sign-in off that every device is
  signed out and that access tokens stop working. The phone then signs in again
  by itself. With two-step sign-in on, **Change password** says that you sign in
  again with a code
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- The Android app keeps the backup codes of two-step sign-in on the screen until
  you say that you saved them. Going back, another tab on a tablet, and a new
  text size or language no longer take them away
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- In the Android app, an account that has no password yet sees that it needs one
  before it can turn two-step sign-in off, with a button that sets it
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- The Android app no longer closes when the text size or the language changes
  while **Edit profile** is open
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- A form in the Android app does not write a password or a code to the storage
  of the phone when the system ends the app in the background
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- **Edit profile** in the Android app no longer offers to open the inventory
  that was opened last. The server refused to save that choice
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- The sign-in history in the Android app names each event, such as a requested
  code, a connected account, or two-step sign-in turned off by an administrator.
  They all read "Failed sign-in" before
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- A refused access token or two-step code in the Android app says what is wrong
  under its field, and too many tokens have a text of their own
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- The item list in the Android app keeps the marks "Lent out" and "In service"
  of a page that loads during a refresh
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- **Link a document** in the Android app says when an address is not complete,
  such as `https:/shop.example`
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
