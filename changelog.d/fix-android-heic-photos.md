### Fixed

- Photos in the HEIC format, in which many phones store them, now arrive from
  the Android app. The server does not take that format, so such a photo stayed
  in the list of files that are not uploaded, and trying again did not help. The
  app now turns it into a JPEG when you add it, as well as photos in AVIF and
  other formats that the device can open. The size stays the same, unless the
  memory of the device is too small for a very large photo. Photos that wait
  for their upload since an earlier version are converted, too
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- When a device cannot open a photo, for example a HEIC one on Android 8, the
  Android app says so as soon as you add it. The item form and the camera screen
  keep the other photos of the same choice, which they dropped before
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
- When the server does not take a file because of its type, the Android app says
  that instead of asking you to check the values
  ([#3451](https://github.com/denisvmedia/inventario/issues/3451)).
