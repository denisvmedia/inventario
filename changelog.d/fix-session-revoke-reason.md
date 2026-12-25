### Fixed

- Signing out another device no longer ends every session of the account when
  that device comes back. The device gets a 401 and has to sign in again, and
  nothing else happens. The same holds after **Sign out everywhere else**, a new
  password and sessions ended by an administrator, and for operators in the
  back office. A refresh token that was exchanged for a newer one still ends
  every session when it is used again
  ([#3534](https://github.com/denisvmedia/inventario/issues/3534)).

### Operators

- A migration adds `session_ended` (BOOLEAN, default `false`) to
  `refresh_tokens` and `backoffice_refresh_tokens`. The previous release keeps
  working against the new schema. A session that the previous release ended
  does not have the mark: its device can still end every session of the account
  when it comes back, until its refresh token expires after at most 30 days.
  The same can happen while old and new pods run side by side
  ([#3534](https://github.com/denisvmedia/inventario/issues/3534)).
