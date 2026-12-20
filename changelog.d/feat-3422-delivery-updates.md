### Changed

- Sending a document with corrected fields updates an untouched draft.
  Inventario keeps edits members already made and reports ignored deliveries
  with HTTP 200 instead of 409. An unrelated record conflict still returns
  409 ([#3422](https://github.com/denisvmedia/inventario/issues/3422)).
