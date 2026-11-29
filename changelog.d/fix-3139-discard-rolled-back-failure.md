### Operators

- A migration whose transaction fails on a conflict with another session (a
  deadlock, a serialization failure, or a lock held past the migration's
  `lock_timeout`) no longer leaves the database recorded as dirty. Its
  transaction rolls back, and `inventario db migrate up` removes the
  migration's row from `schema_migrations`, logs a warning that says so, and
  exits with status 1, so the retry of the compose `inventario-migrate`
  service, the Helm setup Job and the `migrate` init container runs the
  migration again. Before, the row stayed in state `failed`, the retry
  stopped with status 3, and an operator had to clear the row by hand. Every
  other failure still stops for an operator as before: an error in the data
  or the SQL, or a statement that reaches the migration's `statement_timeout`,
  keeps its row, and the retry exits with status 3. So does any failure of a
  migration that runs without a transaction. The chart README, "When a
  migration fails", says how to clear the row of a migration whose
  transaction rolled back once its cause is fixed
  ([#3139](https://github.com/denisvmedia/inventario/issues/3139)).
