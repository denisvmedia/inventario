### Fixed

- A server that runs as separate API and worker processes now also records
  the size of an export whose size could not be read after the archive was
  written, so the group's storage usage counts it. The `housekeeping` worker
  group of `inventario run workers` runs the file-size backfill that only
  `inventario run all` ran before. The backfill writes only the size, so an
  edit made to a file while it runs is kept
  ([#3117](https://github.com/denisvmedia/inventario/issues/3117)).
- A thumbnail job that a stopped or crashed process left in progress no
  longer blocks the file's thumbnails for good. The thumbnail worker's cleanup
  (`--thumbnail-cleanup-interval`, 5 minutes by default) puts such a job back
  in the queue once it has been in progress for twice
  `--detached-thumbnail-job-timeout` (4 minutes by default)
  ([#3117](https://github.com/denisvmedia/inventario/issues/3117)).

### Operators

- When `inventario` exits normally, the server after a shutdown signal or any
  CLI command after its work, it now closes its PostgreSQL connections instead
  of leaving them to the operating system. The close refuses new statements at
  once and waits up to 5 seconds for the statements already running and the
  transactions still open. Work still running at exit, such as the status
  write of an export, import or restore, a thumbnail job or a tenant deletion
  started from the back office, may log `sql: database is closed`; a tenant
  deletion must then be sent again, as before. When a transaction is still
  open after 5 seconds, the process exits anyway and logs this warning:
  `Database connections still in use at exit; exiting without waiting for them`
  ([#3117](https://github.com/denisvmedia/inventario/issues/3117)).
- `inventario run all` and `inventario run workers` no longer wait up to 30
  seconds for a batch of thumbnail jobs before they shut down. The jobs still
  running end with the process
  ([#3117](https://github.com/denisvmedia/inventario/issues/3117)).
