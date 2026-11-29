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

### Operators

- `inventario db migrate down` is removed. It never ran a down migration; it
  returned an error that said the integration was not implemented. A
  subcommand that `inventario db migrate` does not have, `down` included, now
  fails instead of printing the help and exiting with status 0. To roll a
  release back, follow Appendix D of `PRODUCTION.md`: in production, fix
  forward or restore the backup taken before the upgrade; on a development
  database, run the down migrations with the Ptah CLI
  ([#3113](https://github.com/denisvmedia/inventario/issues/3113)).
