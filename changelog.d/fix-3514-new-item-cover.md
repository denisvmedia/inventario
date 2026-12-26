### Changed

- `POST /g/{groupSlug}/commodities` refuses a `cover_file_id`, because a new
  item has no photos yet. Attach the photo first, then set it with
  `PATCH /g/{groupSlug}/commodities/{commodityID}/cover`
  ([#3514](https://github.com/denisvmedia/inventario/issues/3514)).

### Fixed

- An empty `cover_file_id` in an item sent to the API means "no cover". Before,
  adding an item, finishing a draft and saving an item answered 500
  ([#3514](https://github.com/denisvmedia/inventario/issues/3514)).
- Finishing a draft or saving an item with a `cover_file_id` that is no photo of
  the draft or the item is refused with 422 and names the field. Before, an
  unknown file answered 500, and a file of another item or another inventory was
  stored as the cover. An item can still be saved while its cover is in Trash
  ([#3514](https://github.com/denisvmedia/inventario/issues/3514)).
