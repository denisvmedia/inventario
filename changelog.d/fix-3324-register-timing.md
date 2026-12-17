### Security

- Registering an email that already has an account no longer answers about
  80 ms sooner than registering a new one. The server skipped the password
  hash for a known email, so the response time told anyone sending the
  request that the email has an account; it now hashes the password either
  way. A password longer than 72 bytes also got a different status for a
  known email than for a new one; both now get the same answer
  ([#3324](https://github.com/denisvmedia/inventario/issues/3324)).
- Signing in with a password to an account that has none, such as one
  created through Google or GitHub, now pays the same password check as a
  wrong password or an unknown email. It was answered at once, which marked
  the email as such an account
  ([#3324](https://github.com/denisvmedia/inventario/issues/3324)).
