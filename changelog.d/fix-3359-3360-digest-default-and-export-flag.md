### Fixed

- **Weekly digest** in Preferences showed as on for a user who had never set
  it, while the server treats it as off and sends no digest. The settings API
  now returns the value the server applies for every notification switch, so
  Preferences shows the weekly digest off until you switch it on
  ([#3359](https://github.com/denisvmedia/inventario/issues/3359)).
