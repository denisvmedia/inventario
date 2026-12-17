### Fixed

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

### Added

- The item list API sorts by warranty end date with
  `sort=warranty_expires_at` (items without one last)
  ([#3362](https://github.com/denisvmedia/inventario/issues/3362)).
