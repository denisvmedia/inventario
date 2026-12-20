### Added

- The items list, the item search and the tag counts of the API take
  `warranty_expires_from=YYYY-MM-DD`, which keeps the items whose warranty ends
  on that day or later. Together with `warranty_expires_before` it must be the
  earlier day. A saved view cannot keep it, as it cannot keep
  `warranty_expires_before`
  ([#3437](https://github.com/denisvmedia/inventario/pull/3437)).

### Changed

- The Warranties page lists and counts only the warranties that expired in the
  last 90 days: the Expired tab, its counter and the Expired summary card, which
  now reads "Expired in the last 90 days". When a warranty expired earlier, a
  line at the end of the Expired tab says how many did and links to All Items
  with the Expired warranty filter, which lists every expired warranty. The
  summary cards then no longer add up to every item. The expired warranties
  card on Reports & Analytics still counts every expired warranty and now opens
  All Items with the Expired warranty filter. The sidebar count and the
  warranty badge of an item are unchanged
  ([#3437](https://github.com/denisvmedia/inventario/pull/3437)).
