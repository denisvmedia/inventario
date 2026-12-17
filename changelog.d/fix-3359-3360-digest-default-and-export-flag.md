### Changed

- `POST /api/v1/g/{groupSlug}/exports` ignores `include_file_data`. Every
  backup holds the contents of the files in its scope, so the server stores and
  returns `true` whatever the request sends; before, it stored and returned
  `false` although the backup held the files anyway. Clients that still send
  the attribute keep working. An export created before keeps the value it was
  stored with; its `binary_data_size` says whether the backup holds file
  contents
  ([#3360](https://github.com/denisvmedia/inventario/issues/3360)).

### Fixed

- **Weekly digest** in Preferences showed as on for a user who had never set
  it, while the server treats it as off and sends no digest. The settings API
  now returns the value the server applies for every notification switch, so
  Preferences shows the weekly digest off until you switch it on
  ([#3359](https://github.com/denisvmedia/inventario/issues/3359)).
