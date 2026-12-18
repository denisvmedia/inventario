### Fixed

- A back-office sign-in, its two-factor step and a back-office session renewal
  now check the operator account again once the session is stored. The session
  is refused when the account was deactivated or its password changed
  meanwhile, and a renewal also when the operator's sessions were ended
  meanwhile.
- An access token issued in the same second in which all of a user's
  sessions were ended, by a password change, a block or a similar change, is
  now refused like an older one. A sign-in in that second, or an
  administrator's impersonation of the user started in it, waits for the next
  one, at most a second, so the new session is not refused.
- A two-factor challenge, on the sign-in page or the back-office sign-in, now
  completes one sign-in. Entering another valid code with the same challenge
  afterwards is refused; signing in again starts with the password.
- On a PostgreSQL server or database whose default transaction isolation is
  not `READ COMMITTED`, ending a user's sessions now also ends a session
  renewal that was under way at that moment.
- A request for a new verification link now gets its answer after the same
  work for every address. The link is stored and sent after the answer, and
  when two requests overlap, one link stays valid.
