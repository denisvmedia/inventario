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
- An empty custom money field in a draft from the web no longer stops the Android
  app from saving the item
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
- The Android app shows an error under a custom number or amount with more digits
  than the server stores, and under a currency that does not have three letters.
  Before, the server refused such a number, and **Save** did nothing without a
  currency
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- An item with a custom amount below zero can be saved in the Android app
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- The form of the Android app shows a custom amount of ten million or more with
  all its digits. Before, it showed `1.23456785E7`
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- The Android app no longer reads `1,234` as 1.234 in the price of a draft from
  the web, where it can also mean 1234. The text stays, with an error under it,
  until somebody corrects it
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- In the Android app, the default value of a custom number or amount can be below
  zero. Before, the form refused it
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- The Android app shows an error under a custom text or web address that is
  longer than the server allows. Before, the server refused the item
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- While you type in a form of the Android app, a text that can still become valid
  is not marked as wrong. The error shows when you leave the field or tap
  **Save**. Before, a web address or a currency had an error from its first
  letter
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- The Android app shows an error under a web address that the server refuses,
  such as `https:/shop.example` with one slash. Before, the form accepted it and
  the server refused the item
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- When an invitation link changes while the Android app still checks the one
  before it, the app checks the new link, too. Before, **Join** could stay
  disabled ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- A form at the bottom of the screen stays open in the Android apps while it
  saves. Before, a swipe, a tap beside it or **Back** hid it, the page took no
  taps until the server answered, and nobody saw the error when saving failed
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- The Android app says so when it cannot change the role of a member or move the
  items of a deleted type to another type
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
