### Fixed

- The Android app says why the server refuses a new password: it is too short,
  too long, too common, contains the name or email of the person, or is a simple
  pattern. The reason stands under the password field, for a new account and for
  **Change password**. The hint no longer asks for an uppercase letter and a
  digit, which the server does not require
  ([#3527](https://github.com/denisvmedia/inventario/pull/3527)).
- The Android app no longer cuts a password after 200 characters
  ([#3527](https://github.com/denisvmedia/inventario/pull/3527)).
- The Android app says when the current password is wrong, and when a server
  does not accept new accounts
  ([#3527](https://github.com/denisvmedia/inventario/pull/3527)).
