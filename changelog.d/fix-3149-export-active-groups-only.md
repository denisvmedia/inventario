### Changed

- **Download my data** leaves out a group that was deleted, also while the
  server is still removing its contents: the copy no longer lists the group,
  your notification choices in it or what you created there, matching the
  rest of the app, which already treats such a group as gone. A copy prepared
  while the server removed a deleted group's files could also fail, and the
  daily limit then kept you from requesting another until the next day
  ([#3149](https://github.com/denisvmedia/inventario/issues/3149)).
