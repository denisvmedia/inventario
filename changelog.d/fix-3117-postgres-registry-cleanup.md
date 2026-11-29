### Operators

- When `inventario` exits normally, the server after a shutdown signal or any
  CLI command after its work, it now closes its PostgreSQL connections instead
  of leaving them to the operating system, and waits up to 5 seconds for the
  statements still running. When a connection is still busy after that, for
  example because a tenant deletion started from the back office is running,
  the process exits anyway and logs this warning:
  `Database connections still in use at exit; exiting without waiting for them`
  ([#3117](https://github.com/denisvmedia/inventario/issues/3117)).
