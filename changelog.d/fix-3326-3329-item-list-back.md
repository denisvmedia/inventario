### Fixed

- On a phone, the back gesture and the browser's Back button close the item
  list's filter panel and keep the filters picked in it. Before, Back left the
  list ([#3326](https://github.com/denisvmedia/inventario/issues/3326)).
- Items selected on All Items or in an area stay selected after opening an
  item's full page and coming back with Back, except an item that was deleted
  or no longer matches. A new search, filter or sort, or opening the list
  again from the sidebar, still starts without a selection
  ([#3329](https://github.com/denisvmedia/inventario/issues/3329)).
