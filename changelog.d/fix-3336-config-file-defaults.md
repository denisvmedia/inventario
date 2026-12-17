### Fixed

- A value in `config.yaml` now wins over the built-in default also when it is
  `false`, `0` or an empty string. Before, the default replaced it, so
  `smtp_use_tls: false`, `enable_api_docs: false`,
  `magic_link_login_enabled: false` and `feature_currency_migration: false`
  left those settings on, and `weekly_digest_send_hour_utc: 0` kept the
  default hour
  ([#3336](https://github.com/denisvmedia/inventario/issues/3336)).
- A value in `config.yaml` that cannot be parsed, such as `smtp_port: "abc"`,
  a key written twice, or a file that is not valid YAML now stops the command
  with an error that names the file and the key or line. Before, the bad key,
  or the whole file, was dropped without a word. The same goes for a section
  written as nested keys (`backoffice:` with `bootstrap:` under it), which was
  ignored: a command's section is one top-level key with dots in it,
  `backoffice.bootstrap:`
  ([#3336](https://github.com/denisvmedia/inventario/issues/3336)).

### Operators

- Check `config.yaml` for `false`, `0` and `""` values before you upgrade:
  each one now takes effect and means what the same value in the environment
  variable means. `smtp_use_tls: false` turns TLS off,
  `enable_api_docs: false` stops serving `/swagger`,
  `magic_link_login_enabled: false` turns magic-link sign-in off,
  `feature_currency_migration: false` turns currency migration off,
  `weekly_digest_send_hour_utc: 0` sends the digest at midnight UTC,
  `email_queue_max_retries: 0` stops retrying failed emails,
  `ai_vision_rate_limit_per_hour: 0` removes the hourly scan limit, and
  `db_dsn: ""` no longer means `memory://`, so `inventario run` stops with
  "unknown registry". Settings in environment variables and flags are not
  affected
  ([#3336](https://github.com/denisvmedia/inventario/issues/3336)).
- Every `inventario` and `inventool` command, help and shell completion
  aside, now refuses to start when `config.yaml` has a value that cannot be
  parsed, a key written twice, a command section written as nested keys or
  invalid YAML, or when an environment variable read by any command cannot be
  parsed, for example `INVENTARIO_RUN_SMTP_PORT=abc`. Before, such a file
  value was ignored, and such a variable was logged while the settings read
  after it in the same section lost their environment variables and defaults.
  The error names the key or the variable to fix. A variable set to an empty
  string is not such a value: for a number, true/false or duration setting
  it now counts as unset, so the file value or the default applies, where
  before it had the same effect as `abc`. A duration setting held as text,
  such as `INVENTARIO_RUN_EXPORT_POLL_INTERVAL`, also counts as unset when
  empty, where before it meant the built-in default even over a value in the
  file. The Helm chart now renders its integer settings as plain integers, so
  a large value such as `app.globalRateLimit: 1000000` reaches the server as
  `1000000` rather than `1e+06`, and a null one as empty, so the built-in
  default applies; a number with a fraction, such as `email.smtp.port: 587.5`,
  or a true/false value fails the render instead of becoming another number
  ([#3336](https://github.com/denisvmedia/inventario/issues/3336)).
- `--max-upload-bytes=0` now means the default limit of 1 GiB, as a 0 in
  `max_upload_bytes` or `INVENTARIO_RUN_MAX_UPLOAD_BYTES` already did. Before,
  the flag at 0 turned the limit off; pass a negative value for that
  ([#3336](https://github.com/denisvmedia/inventario/issues/3336)).
- `docker-compose.yaml` now passes `INVENTARIO_UPLOAD_LOCATION` from `.env`
  to the server as `INVENTARIO_RUN_UPLOAD_LOCATION`. Before, it was passed
  under a name the server does not read, so uploads stayed in `/app/uploads`
  whatever `.env` said. If your `.env` sets `INVENTARIO_UPLOAD_LOCATION` to
  anything else, copy the files from `.docker/inventario/uploads` there
  before you upgrade, or remove the line from `.env`
  ([#3336](https://github.com/denisvmedia/inventario/issues/3336)).
