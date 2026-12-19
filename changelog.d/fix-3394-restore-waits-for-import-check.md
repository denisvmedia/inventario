### Fixed

- After **Import backup**, the restore form waits while the server checks the
  uploaded file. It says **Checking the backup file** and keeps **Preview
  restore** and **Restore now** disabled until the check passes, instead of
  letting a restore start early and fail. A file that fails the check shows the
  reason on the form, with **Import backup** to try another file
  ([#3394](https://github.com/denisvmedia/inventario/issues/3394)).
