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
- When the server answers an upload with an error, for example during a restart,
  the Android app tries the photo or file again by itself a few times, and it
  does not send a file twice
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- When the session has ended, the sign-in page of the Android app says so and
  shows how many files wait on the phone. They upload right after you sign in to
  the same account
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- After you add photos or documents at the bottom of an item's page in the
  Android app, a line there shows that they are uploading or not uploaded yet.
  Tap it to see the details
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- When you add files from the middle of the list of files in the Android app, on
  the page of a place or in **Files**, the list goes to the top, where the app
  shows the upload
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- When the server asks the Android app to slow down, waiting files stay on the
  phone and upload by themselves a little later
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- The Android app says how many files are not on the server yet before you
  delete your account, or sign out where you choose an inventory
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
