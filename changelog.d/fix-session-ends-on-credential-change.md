### Fixed

- Changing or resetting a password, or suspending a tenant, now also ends a
  sign-in that was under way at that moment, and a sign-in that waits for its
  two-factor code no longer completes once the password has changed. A
  session renewal that runs while the account's sessions are being ended now
  ends with them
  ([#3375](https://github.com/denisvmedia/inventario/pull/3375)).
- Deactivating a user or setting their password with `inventario users
  update` now ends the user's sessions and API tokens, as blocking the user in
  the back office does. After a new password, an access token the user already
  holds keeps working until it expires, at most 15 minutes, or 30 for an
  administrator's impersonation session of the user
  ([#3375](https://github.com/denisvmedia/inventario/pull/3375)).
