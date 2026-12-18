### Fixed

- Deactivating a back-office operator, setting a new password for one, or
  ending their sessions now also ends a back-office sign-in or session renewal
  that was under way at that moment, and a back-office sign-in that waits for
  its two-factor code no longer completes once the password has changed.
- An access token issued in the same second in which all of a user's or an
  operator's sessions were ended, by a password change, a block or a similar
  change, is now refused like an older one. A sign-in completed in that same
  second has to be repeated.
- A two-factor challenge, on the sign-in page or the back-office sign-in, now
  completes one sign-in. Entering another valid code with the same challenge
  afterwards is refused; signing in again starts with the password.
- On a PostgreSQL server or database whose default transaction isolation is
  not `READ COMMITTED`, ending a user's sessions now also ends a session
  renewal that was under way at that moment.
- A request for a new verification link now gets its answer after the same
  work for every address. The link is stored and sent after the answer.
