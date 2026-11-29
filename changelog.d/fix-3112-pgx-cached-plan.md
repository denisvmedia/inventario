### Fixed

- During a rolling upgrade, a pod of this release no longer fails a request
  per query and database connection when a later release's migration adds a
  column, or drops one the pod does not use. Pods kept each query prepared on
  each connection, and PostgreSQL refuses a prepared `SELECT *` once after its
  table's columns change (`cached plan must not change result type`), so an
  old pod failed requests until each query was prepared again. The server now
  keeps no statement prepared, and PostgreSQL describes each one when it runs.
  A query outside a transaction can still fail in the rare case that the
  migration commits between the describe and the run. v0.3.0 pods still fail
  once per query and connection during the upgrade to this release, as
  `PRODUCTION.md` (Appendix C, "Upgrading from v0.3.0") says
  ([#3112](https://github.com/denisvmedia/inventario/issues/3112)).

### Operators

- Most database statements now take one more round trip to PostgreSQL, and
  PostgreSQL plans each one when it runs instead of reusing a prepared plan.
  BEGIN, SET and COMMIT do not change. Against a local test database this
  added about 0.12 ms to reading one file and 0.2 ms to listing a page of 50
  files; across a network, add the round-trip time once more per statement.
  `inventario_db_query_duration_seconds` times both round trips, so it steps
  up by about one round trip per statement once the new pods serve traffic;
  expect that when you watch latency during the rollout
  ([#3112](https://github.com/denisvmedia/inventario/issues/3112)).
- Both round trips of a statement must reach the same PostgreSQL backend. A
  pooler that may switch backends between them, such as PgBouncer in
  transaction mode, breaks the statements that run outside a transaction;
  point `INVENTARIO_DB_DSN` at PostgreSQL itself or at a pooler in session
  mode ([#3112](https://github.com/denisvmedia/inventario/issues/3112)).
