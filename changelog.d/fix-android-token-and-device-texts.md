### Changed

- The Android app says "device" instead of "phone" where a text is about the
  device that it runs on, because it also runs on tablets
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).

### Fixed

- The Android app keeps a new access token on the screen when the text size, the
  language, or the size of the screen changes, also while the server still
  creates it. It asks before you leave the page without copying the token,
  because the server shows it only once
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- After **Change password** in the Android app, an account with two-step sign-in
  only has to enter a code. Before, the app asked for the address and the new
  password again
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
