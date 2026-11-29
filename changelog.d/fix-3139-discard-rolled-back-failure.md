### Operators

- A migration with a statement that fails inside its transaction, on a
  deadlock or a statement timeout for example, no longer leaves the database
  recorded as dirty. Its transaction rolls back, and
  `inventario db migrate up` removes the migration's row from
  `schema_migrations`, logs a warning that says so, and exits with status 1,
  so the retry of the compose `inventario-migrate` service, the Helm setup
  Job and the `migrate` init container runs the migration again. Before, the
  row stayed in state `failed`, the retry stopped with status 3, and an
  operator had to clear the row by hand. An error in the migration itself
  now fails every attempt until the retries run out, and a setup Job whose
  attempts take longer than about ten seconds each reaches
  `setupJob.activeDeadlineSeconds` first and leaves the row `pending`
  (`PRODUCTION.md`, Appendix C). A migration that runs without a transaction
  (`-- +ptah no_transaction` or `-- atlas:txmode none` at the top of its
  file) still stays dirty when it fails. The chart README, "When a migration
  fails", says how to clear the row that v0.4.0 and earlier leave
  ([#3139](https://github.com/denisvmedia/inventario/issues/3139)).
