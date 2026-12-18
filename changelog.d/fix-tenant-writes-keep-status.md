### Fixed

- Editing a tenant and changing its status at the same moment no longer undo
  each other. An edit made in the back office or with `inventario tenants
  update` writes only the fields it changes, so a suspension made meanwhile
  stays, and suspending or reactivating a tenant no longer reverts an edit
  made meanwhile
  ([#3384](https://github.com/denisvmedia/inventario/pull/3384)).

### Operators

- `inventario users mfa-reset` now signs the user out everywhere, as turning
  two-factor authentication off in the app does: their refresh tokens and
  personal API tokens are revoked
  ([#3384](https://github.com/denisvmedia/inventario/pull/3384)).
- `inventario users update --active=false`, `--password` and `--tenant`,
  `inventario users mfa-reset`, and a status change away from active made
  with `inventario tenants update` now stamp the users in the server's token
  blacklist when the server keeps it in Redis, so the access tokens those
  users hold are refused at once. The commands read the server's own setting
  (`INVENTARIO_RUN_TOKEN_BLACKLIST_REDIS_URL` or
  `run.token_blacklist_redis_url`) or take `--token-blacklist-redis-url`.
  When the blacklist does not answer, the command still makes the change and
  ends the sessions, then exits with an error saying the access tokens were
  not stamped. Without a Redis blacklist, an access token a user already holds
  keeps working until it expires, at most 15 minutes (30 for an impersonation
  session). A stamp carries the time of the host the command runs on, and the
  commands print a warning when that clock differs from the clock of the
  blacklist's Redis by more than a second
  ([#3384](https://github.com/denisvmedia/inventario/pull/3384)).
- `inventario tenants update --status=suspended` on a tenant that is already
  suspended ends its users' sessions again, as Suspend in the back office
  does
  ([#3384](https://github.com/denisvmedia/inventario/pull/3384)).
