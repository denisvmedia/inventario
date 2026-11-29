### Operators

- `inventario db migrate up` exits with status 4 when the database's
  migration history does not match the release's migrations: the database
  records newer migrations but lacks one of the release's, an applied
  migration's file changed, an applied migration older than the release's
  newest has no file in it, or a pending migration is older than the newest
  applied one. These exited with status 1 before, so the compose
  `inventario-migrate` service, the Helm setup Job and the `migrate` init
  container retried them for about five minutes, although a retry gets the
  same answer. They now stop at once, as they do on status 3 for a migration
  left dirty. The `k8s/` manifests and the example compose stack, which
  retried every failure 15 times, now stop on status 3 and 4 too. Status 1
  still means a failure a retry can clear, such as an unreachable database
  ([#3127](https://github.com/denisvmedia/inventario/issues/3127)).
