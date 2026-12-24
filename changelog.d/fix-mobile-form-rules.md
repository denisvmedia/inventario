### Fixed

- In the Android app, a number in a custom field can be typed or pasted
  with spaces between the thousands (`1 200`). Before, the form accepted it and
  the server refused the item. Prices and other amounts also take the narrow
  spaces that some keyboards and web pages use
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- The Android app refuses an invitation link with another port than the address
  of its server, because it belongs to another server on that host. The form for
  a new account also says when a link is no invitation from the server. Before,
  it created the account without the invitation
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- The lists of sessions and sign-ins, on the web and in the Android app, name
  Chrome, Firefox and Edge on an iPhone or iPad, and Edge on Android. Before,
  they called them Safari, or Chrome for Edge on Android
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- A file with a very long name keeps its extension when the Android app uploads
  it ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- In the Android app, a custom money field without an amount is marked in the form.
  Before, the server refused the item
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- The Android app reads the custom fields of a draft that was saved on the web.
  Before, it showed their stored form instead of the values, and the draft could
  not be turned into an item
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- When an item is marked as sold in the Android app, a sale price that is not a
  number has a message under it
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- The Android app drops a space from a price or another number only when it
  separates thousands. Before, it saved a price of `10 20` as 1020
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
