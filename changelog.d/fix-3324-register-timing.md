### Security

- Registering an email that already has an account takes as long as
  registering a new one. The server answered a known email without hashing
  the password, about 80 ms sooner, which told anyone sending the request
  that the email has an account. A password longer than 72 bytes also got a
  different status for a known email than for a new one; both now get the
  same answer
  ([#3324](https://github.com/denisvmedia/inventario/issues/3324)).
- Signing in with a password to an account that has none, such as one
  created through Google or GitHub, takes as long as a wrong password or an
  unknown email. It was answered at once, which marked the email as such an
  account ([#3324](https://github.com/denisvmedia/inventario/issues/3324)).
