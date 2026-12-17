### Fixed

- The **Warranties** page counted and listed only the first 10,000 items of a
  group by name, so in a larger group its tabs and summary cards left items
  out. Each tab now reads its count and its items from the server with the
  tab's filter, so the counts take in every item. A tab that holds more than
  10,000 items lists the first 10,000 in the tab's order, while its count
  still says how many it holds
  ([#3371](https://github.com/denisvmedia/inventario/issues/3371)).
