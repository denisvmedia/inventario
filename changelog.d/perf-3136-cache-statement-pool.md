### Operators

- The server keeps each database statement prepared on its connection again,
  so a statement it has run before takes one round trip to PostgreSQL instead
  of two, and PostgreSQL does not parse it again. This takes back the round
  trip per statement that v0.4.0 added: `inventario_db_query_duration_seconds`
  falls by about one round trip per statement once the new pods serve traffic.
  PostgreSQL may also switch a prepared statement to a generic plan after five
  runs. If a query gets slower after the upgrade,
  `ALTER ROLE <user of INVENTARIO_DB_DSN> SET plan_cache_mode = force_custom_plan`
  makes new connections plan each run again. Every query names the columns it
  reads, so a migration that adds a column, or drops one the previous release
  neither maps nor names, leaves the previous release's pods working during a
  rolling upgrade. A migration that changes a column's type, length, precision
  or collation still fails each of their prepared statements that reads the
  column, once per connection
  ([#3136](https://github.com/denisvmedia/inventario/issues/3136)).
- `INVENTARIO_DB_DSN` must still reach PostgreSQL itself or a pooler in
  session mode, now because a prepared statement exists only on the backend
  that prepared it. Behind PgBouncer in transaction mode, a query fails with
  `prepared statement "stmtcache_…" does not exist` when its transaction runs
  on a backend that did not prepare it, unless PgBouncer 1.21 or later tracks
  prepared statements (`max_prepared_statements` above 0, the default from
  1.24 on). Inventario is not tested behind such a pooler
  ([#3136](https://github.com/denisvmedia/inventario/issues/3136)).
