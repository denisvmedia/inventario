### Fixed

- `inventario init-config` writes its keys with underscores (`db_dsn`,
  `upload_location`, `max_concurrent_exports`), the spelling the config reader
  accepts, and the `config.yaml` example in `DEPLOYMENT.md` uses the same
  spelling. The startup warnings about generated secrets and the help of
  `inventario users`, `tenants` and `db migrate` now name config keys and
  environment variables that work: `jwt_secret`, `file_signing_key`,
  `backup_signing_key`, `oauth_state_key`, `db_dsn` and `INVENTARIO_DB_DSN`
  ([#3328](https://github.com/denisvmedia/inventario/issues/3328)).

### Operators

- A `config.yaml` written by `inventario init-config` or copied from the
  `DEPLOYMENT.md` example spelled its keys with dashes, and Inventario ignored
  every such key without a warning; only `addr` applied. The ignored keys were
  `db-dsn` (the server ran on the in-memory database), and under `run`:
  `upload-location`, `public-url`, `jwt-secret`, `file-signing-key`,
  `file-url-expiration`, `allowed-origins`, `token-blacklist-redis-url`,
  `csrf-redis-url`, `email-provider`, `email-from`, `smtp-host`, `smtp-port`,
  `smtp-username`, `smtp-use-tls`, `max-concurrent-exports`,
  `max-concurrent-imports`, `max-concurrent-restores`, the
  `*-poll-interval` keys, `refresh-token-cleanup-interval`, the `thumbnail-*`
  keys and `detached-thumbnail-job-timeout`. Settings passed as environment
  variables or flags were not affected. To make such a key work, write it with
  underscores (`db_dsn`, `upload_location`); a key with dashes is still
  ignored. Because none of these values ever took effect, check each one
  before you rename it, and delete the keys you do not mean to set. The
  `upload_location` that `init-config` wrote points to an `uploads` directory
  under the directory it ran in, which need not be where your server keeps its
  files ([#3328](https://github.com/denisvmedia/inventario/issues/3328)).
- The back-office bootstrap setting in `config.yaml` (under the top-level
  `backoffice.bootstrap:` key) is now `mfa_enforced`, like every other key. A
  file that still says `mfa-enforced: false` creates an operator who has to
  enroll MFA. The `--mfa-enforced` flag and the Helm chart are unchanged
  ([#3328](https://github.com/denisvmedia/inventario/issues/3328)).
