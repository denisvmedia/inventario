### Fixed

- Signing out another device no longer ends every session of the account when
  that device comes back. The device gets a 401 and has to sign in again, and
  nothing else happens. The same holds after **Sign out everywhere else**, a new
  password and sessions ended by an administrator, and for operators in the
  back office. A refresh token that was exchanged for a newer one still ends
  every session when it is used again, unless all sessions of the account were
  ended in between
  ([#3534](https://github.com/denisvmedia/inventario/issues/3534)).

### Operators

- A migration adds `session_ended` (BOOLEAN, default `false`) to
  `refresh_tokens` and `backoffice_refresh_tokens`. The previous release keeps
  working against the new schema. A session that the previous release ended
  does not have the mark: its device can still end every session of the account
  when it comes back, until its refresh token expires after at most 30 days.
  The same can happen while old and new pods run side by side
  ([#3534](https://github.com/denisvmedia/inventario/issues/3534)).
- The audit log has more rows about sessions. A refresh with the token of an
  ended session writes a failed `refresh` row with the message `session ended`.
  A user who ends sessions on the **Active sessions** page writes
  `session_revoke` or `session_revoke_others`. A sign-out with a refresh token
  that was exchanged before writes a failed `logout_exchanged_token` row. The
  rows of the back office are `backoffice.refresh` and
  `backoffice.logout_exchanged_token`
  ([#3534](https://github.com/denisvmedia/inventario/issues/3534)).
