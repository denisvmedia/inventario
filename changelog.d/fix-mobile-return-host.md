### Changed

- The Android app finishes a sign-in with a provider, such as Google or your
  own, only at the server it was started on. The same goes for connecting a
  provider under **Connected accounts**. This needs a server and an app with
  this change. An older app or an older server keeps working with a newer one.
  ([#3533](https://github.com/denisvmedia/inventario/pull/3533))

### Operators

- During a rolling upgrade, an older pod cannot finish a sign-in with a provider
  that the Android app has started at a new one. The app says that the attempt
  has expired, and the person starts again.
  ([#3533](https://github.com/denisvmedia/inventario/pull/3533))
