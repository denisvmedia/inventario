### Fixed

- In the Android app, backups and the copy of your data download from a server
  whose address has a path, such as `https://home.example/inventory`
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- In the Android app, a download whose link the server no longer accepts gets a
  new link instead of failing
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- The Android app repeats a request, and goes on with an upload, only for the
  account that started it
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- After you change your password in the Android app, you stay signed in on the
  phone even if the app was renewing the session at that moment
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- The Android app no longer signs you out when the server asks it to slow down
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- When you sign in to the Android app with another account while files of the
  account before are not on the server yet, the app says how many it would
  delete, and you can cancel
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- Files that wait in the Android app upload by themselves after you sign in
  again, also when the session ended because the server was restarting
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- The Android app says how many files are not on the server yet before you
  delete your account, or sign out where you choose an inventory
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
