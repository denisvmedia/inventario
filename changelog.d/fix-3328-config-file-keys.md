### Fixed

- `inventario init-config` writes its keys with underscores (`db_dsn`,
  `upload_location`, `max_concurrent_exports`), the spelling the config reader
  accepts, and the `config.yaml` example in `DEPLOYMENT.md` uses the same
  spelling ([#3328](https://github.com/denisvmedia/inventario/issues/3328)).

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
  keys and `detached-thumbnail-job-timeout`. Write these keys with underscores
  (`db_dsn`, `upload_location`); a key with dashes is still ignored. Settings
  passed as environment variables or flags were not affected. In the
  `backoffice.bootstrap` section, `mfa-enforced` is now `mfa_enforced`, like
  every other key; a file that still says `mfa-enforced: false` creates an
  operator who has to enroll MFA. The `--mfa-enforced` flag and the Helm chart
  are unchanged
  ([#3328](https://github.com/denisvmedia/inventario/issues/3328)).
