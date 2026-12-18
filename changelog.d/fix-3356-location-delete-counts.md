### Fixed

- Deleting a location whose areas hold no items asks for a plain confirmation
  that names the areas it removes, instead of offering a choice for "0 items".
  When a location or area holds items, the delete dialog says how many of them
  are inactive, which the item counts on the location pages leave out
  ([#3356](https://github.com/denisvmedia/inventario/issues/3356)).
