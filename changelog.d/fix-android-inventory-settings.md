### Fixed

- **Remove unused types** on the collection set page of the Android app works.
  The app names the item types and custom fields that nothing uses, asks, and
  deletes only these. A type or field that somebody has begun to use in the
  meantime stays, and the app says so
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- In the Android app, an empty **Days before** goes back to what the server
  uses, for the reminders of warranties, maintenance and loans. Before, the
  server refused it. The field says which numbers the server takes, for a loan
  at most 60 days
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- The collection set page of the Android app also lists the custom fields. A type
  or field that was not added, because another one of the set has its name, says
  so instead of showing the mark of an added one
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- Two sections of an inventory that are hidden shortly after each other in the
  Android app both stay hidden
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- Deleting an inventory in the Android app says which name to type and whether
  the name or the password is wrong. An account that has no password yet gets a
  button that sets one, and files that are not on the server yet are mentioned
  before they are deleted with the inventory
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- The Android app says that an invitation is for one person and shows the time
  until which it works, and that the choices under **Notifications** apply to all
  inventories
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- The Android app names more reasons for a refusal: an inventory that is being
  deleted, an invitation for another email address, an account whose inventories
  change while it is being deleted, a currency that cannot be changed now, and an
  item that cannot be saved while the currency is being changed
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- **Failed background tasks** in the Android app lists all of them. Before, it
  ended after 50
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
