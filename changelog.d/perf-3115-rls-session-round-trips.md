### Operators

- A database transaction of a signed-in user or a group now sends the three
  `SET` statements that set its row-level security context (the role, and
  the tenant and user or group it serves) in one round trip instead of
  three. Each such transaction makes two fewer round trips to PostgreSQL,
  which offsets part of the extra round trip per statement since v0.4.0.
  `inventario_db_queries_total` and `inventario_db_query_duration_seconds`
  count two fewer queries with `operation="other"` per transaction
  ([#3115](https://github.com/denisvmedia/inventario/issues/3115)).
