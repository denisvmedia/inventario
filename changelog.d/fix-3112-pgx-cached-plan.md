### Fixed

- During a rolling upgrade, a pod of this release no longer fails requests
  when a later release's migration adds a column, or drops one the pod does not
  use. Pods kept each query prepared on each database connection, and
  PostgreSQL refuses a prepared `SELECT *` once after its table's columns
  change (`cached plan must not change result type`), so an old pod failed a
  request per query and connection until each was prepared again. The server
  now keeps no statement prepared, and PostgreSQL describes each one when it
  runs. v0.3.0 pods still fail this way during the upgrade to this release, as
  `PRODUCTION.md` (Appendix C, "Upgrading from v0.3.0") says
  ([#3112](https://github.com/denisvmedia/inventario/issues/3112)).

### Operators

- Most database statements now take one more round trip to PostgreSQL, and
  PostgreSQL plans each one when it runs instead of reusing a prepared plan.
  BEGIN, SET and COMMIT do not change. Against a local test database this
  added about 0.12 ms to reading one file and 0.2 ms to listing a page of 50
  files; across a network, add the round-trip time once more per statement. A
  DSN that sets pgx's `default_query_exec_mode` keeps its choice;
  `cache_statement`, the former default, brings back the failures after a
  column change
  ([#3112](https://github.com/denisvmedia/inventario/issues/3112)).
