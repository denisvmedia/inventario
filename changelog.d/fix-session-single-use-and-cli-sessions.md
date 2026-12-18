### Fixed

- A two-factor code step of a sign-in completes once. When two requests with
  codes for the same sign-in arrive at the same moment, in the app or in the
  back office, one signs in and the other is refused, as a code step that was
  already used is
  ([#3386](https://github.com/denisvmedia/inventario/pull/3386)).
- A session renewal uses its refresh token once. When two renewals with the
  same refresh token run at the same moment, in the app or in the back
  office, one gets the new session and the other is refused, without ending
  the session. If storing the renewal fails, the old refresh token stays
  valid
  ([#3386](https://github.com/denisvmedia/inventario/pull/3386)).
- When a refresh token that was already replaced is used again, the sessions
  of the account end as before, and the access tokens issued to it are now
  refused at once too, in the app and in the back office
  ([#3386](https://github.com/denisvmedia/inventario/pull/3386)).
- Requests for a password reset link and for a sign-in link now answer after
  the same work for every address, as a request for a new verification link
  does, and store and send the link afterwards. When requests for one
  account overlap, only the newest link stays valid
  ([#3386](https://github.com/denisvmedia/inventario/pull/3386)).

### Operators

- `inventario backoffice mfa disable` and `inventario backoffice mfa setup
  --force` now end the operator's back-office sessions: their refresh tokens
  are revoked, and when the server keeps its token blacklist in Redis (the
  server's `run.token_blacklist_redis_url` setting, or the command's
  `--token-blacklist-redis-url` flag), the back-office access tokens they
  hold are refused at once. Without a Redis blacklist, such a token keeps
  working until it expires, at most 15 minutes. When ending the sessions
  fails, the command reports it after the change was made
  ([#3386](https://github.com/denisvmedia/inventario/pull/3386)).
- `inventario users update --tenant` now stamps the moved user in the
  server's token blacklist as `--password` does, so the access tokens they
  hold are refused at once when the server keeps the blacklist in Redis
  ([#3386](https://github.com/denisvmedia/inventario/pull/3386)).
- A command that stamps the server's token blacklist prints a warning when
  the clock of its host differs from the clock of the blacklist's Redis by
  more than a second: a stamp carries the time of the host the command runs
  on, and the server compares it with the issue time of the access tokens
  ([#3386](https://github.com/denisvmedia/inventario/pull/3386)).
- `inventario tenants update --settings` now writes only the keys its JSON
  names, and `null` removes a key; a key the JSON does not name keeps its
  value, where before the whole settings object was replaced. JSON that names
  `ai_vision` is refused: the AI scan settings are edited in the back office
  ([#3386](https://github.com/denisvmedia/inventario/pull/3386)).
