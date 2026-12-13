### Security

- The `--help` of a command no longer prints secrets. A flag's default is the
  value read from the environment or the config file, so `--help` inside the
  server's container printed the database DSN with its password, and for
  `inventario run` also the JWT secret, API keys, the SMTP password and Redis
  URLs with their passwords. URLs now show `xxxxx` for the password, and the
  other secrets show `(hidden)`. Rotate a password that `--help` printed into
  a log or a shared terminal.

### Fixed

- `inventario backoffice mfa setup` and `regenerate-backup-codes` read the JWT
  secret from `INVENTARIO_BACKOFFICE_MFA_JWT_SECRET`, as their error message
  and help say; before, only `--jwt-secret` worked. Without either, they use
  the server's own `INVENTARIO_RUN_JWT_SECRET`, so inside the server's
  container they need no secret on the command line.
