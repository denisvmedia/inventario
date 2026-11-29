### Fixed

- Going back to the previous release after an upgrade that changed the
  database left Inventario down: the migration step of the previous release
  refused the newer database, so its stack or its pods never started. Going
  back to this release from the next one works
  ([#3121](https://github.com/denisvmedia/inventario/issues/3121)).
- `inventario db migrate up --dry-run` passed a database the real run
  refuses: a migration left dirty, a gap in the applied migrations, an
  applied migration whose file changed, and one the binary has no file for
  that is older than its newest migration. The dry run now makes the same
  checks and logs the statements it would run
  ([#3121](https://github.com/denisvmedia/inventario/issues/3121)).

### Operators

- `inventario db migrate up` accepts a database a newer release migrated.
  When every migration of its own is applied, and every migration the
  database records that it does not have is newer than all of its own, it
  logs a warning (`schema_migrations records migrations newer than the
  binary's embedded migrations`), applies nothing and exits 0. Going back to
  this release from the next one therefore works without a restore, even
  after that release's migrations ran, in the compose `inventario-migrate`
  service, the Helm setup Job and the `migrate` init container alike. That
  relies on the expand-contract rule: each release's migrations must keep
  working with the previous release's code (Appendix C of `PRODUCTION.md`).
  The rule covers the previous release only. `migrate up` accepts a database
  two or more releases ahead just the same, since it cannot tell them apart,
  and going back that far needs the backup taken before the first upgrade
  you are reversing restored. So does going back from a release whose migrations the previous
  release cannot run against, or that writes values the previous release
  does not know; such a release says so in its `### Operators` notes, so read
  them before going back without a restore. `migrate up` still refuses a
  database that records newer migrations but lacks one of its own, a
  migration left dirty (a newer release's migration that stopped partway
  included, with exit status 3), an applied migration whose file changed,
  and one it has no file for that is older than its newest migration. Going
  back to v0.3.0 or earlier still needs the backup taken before the first
  upgrade you are reversing restored once a migration added since that
  release ran, fully or in part, in the bad release or in any release
  between, because those releases refuse the newer database.
  `QUICKSTART.md`, Appendix D of `PRODUCTION.md`, the Helm chart README and
  the `inventario db migrate` help describe these cases
  ([#3121](https://github.com/denisvmedia/inventario/issues/3121)).
