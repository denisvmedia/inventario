### Fixed

- Tenants and accounts created on PostgreSQL now record when they were
  created, and a change to one records when it was last changed. Both
  timestamps were stored as year 1, so `inventario tenants get`, `list` and
  `delete` and `inventario users get`, `list` and `delete` printed
  `0001-01-01 00:00:00`, and the back office, Settings and the profile page
  showed no creation date. Nothing backfills the rows created before this
  release: they keep `created_at` `0001-01-01 00:00:00`, and the same
  `updated_at` until the row next changes. For such a row the commands print
  `<unknown>` as the creation time, and `delete` leaves the line out
  ([#3102](https://github.com/denisvmedia/inventario/issues/3102)).

### Operators

- `inventario db migrate down` is removed. It never ran a down migration; it
  returned an error that said the integration was not implemented. A
  subcommand that `inventario db migrate` does not have, `down` included, now
  fails instead of printing the help and exiting with status 0. To roll a
  release back in production, fix forward or go back to the previous
  release; Appendix D of `PRODUCTION.md` names the cases that need the
  restore. On a development database, run the down migrations with the Ptah
  CLI, as Appendix D shows
  ([#3113](https://github.com/denisvmedia/inventario/issues/3113)).
- The rollback guidance in `QUICKSTART.md`, Appendix D of `PRODUCTION.md`
  and the Helm chart README said rolling the image back is safe or usually
  enough. Going back to v0.3.0 or earlier is not, once a migration of the bad
  release has run, fully or in part: those releases refuse a database that
  records a migration they have no file for, so the compose
  `inventario-migrate` service, the Helm setup Job of a re-pinned upgrade and
  the migrating init container all fail. The guides now show how to tell
  from `schema_migrations` whether a migration ran, and say to restore the
  backup taken before the upgrade only then. An upgrade refused before any
  migration ran needs no restore.
