### Added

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
