### Fixed

- Tenants and accounts created on PostgreSQL now record when they were
  created, and a change to one records when it was last changed. Both
  timestamps were stored as year 1, so `inventario tenants get`, `list` and
  `delete` and `inventario users get`, `list` and `delete` printed
  `0001-01-01 00:00:00`, and the back office, Settings and the profile page
  showed no creation date. Tenants and accounts created before this release
  still have no creation time: the commands print `<unknown>` for it, and
  `delete` leaves the line out
  ([#3102](https://github.com/denisvmedia/inventario/issues/3102)).

