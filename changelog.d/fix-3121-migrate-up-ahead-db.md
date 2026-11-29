### Fixed

- Going back to the previous release after an upgrade that changed the
  database left Inventario down: the migration step of the previous release
  refused the newer database, so its stack or its pods never started. Going
  back to this release from a later one works
  ([#3121](https://github.com/denisvmedia/inventario/issues/3121)).

### Operators

- `inventario db migrate up` accepts a database a newer release migrated.
  When every migration of its own is applied, and every migration the
  database records that it does not have is newer than all of its own, it
  logs a warning (`schema_migrations records migrations newer than the
  binary's embedded migrations`), applies nothing and exits 0. Going back to
  this release from a later one therefore works without a restore, even after
  the later release's migrations ran, in the compose `inventario-migrate`
  service, the Helm setup Job and the `migrate` init container alike. That
  relies on the expand-contract rule: each release's migrations must keep
  working with the previous release's code (Appendix C of `PRODUCTION.md`).
  `migrate up` still refuses a database that records newer migrations but
  lacks one of its own, a migration left dirty, and an applied migration
  whose file changed. Going back to v0.3.0 or earlier still needs the backup
  taken before the upgrade restored once a migration of the newer release
  ran, fully or in part, because those releases refuse the newer database.
  `QUICKSTART.md`, Appendix D of `PRODUCTION.md`, the Helm chart README and
  the `inventario db migrate` help describe both cases
  ([#3121](https://github.com/denisvmedia/inventario/issues/3121)).
