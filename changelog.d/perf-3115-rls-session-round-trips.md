### Operators

- A database transaction of a signed-in user or a group now sets its
  row-level security context, the role and the tenant and user or group it
  serves, in one statement instead of three. Each such transaction makes two
  fewer round trips to PostgreSQL, which wins back part of the latency the
  describe step of v0.4.0 added. `inventario_db_queries_total` and
  `inventario_db_query_duration_seconds` count two fewer statements with
  `operation="other"` per transaction
  ([#3115](https://github.com/denisvmedia/inventario/issues/3115)).
