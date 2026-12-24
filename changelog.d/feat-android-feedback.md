### Added

- In the Android app, locations and areas have a page of their own with their
  items, areas and files, and you can attach photos and documents to them
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- In the Android app, items that are sold, lost, given away or otherwise no
  longer in use are in an archive, at the end of the item list and in its menu
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- In the Android app, **Photograph a document** files the photo of a receipt or
  a manual under the documents of an item or a place
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- In the Android app, Files shows tiles or a list, filters by tag, and names the
  item or place of each file, with a tap to open it
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).

### Changed

- The search in Files also finds a file by the name of the item, area or location
  it is attached to
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- In the Android app, the chosen filters stay in sight while the list scrolls,
  and a second tap on **Items** returns to the full list
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- In the Android app, Places has larger icons, and shows only the areas when
  there is one location
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).

### Fixed

- **Move to…** in Files changes the category of the selected files. The server
  refused the change for every file
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- `PUT /files/{id}` keeps the title, description and tags that the request does
  not name
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- In the Android app, going back from the items of a location or an area returns
  to Places
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- The Android app no longer waits up to 45 seconds on a connection that has died.
  It asks again on a new one after 10 seconds
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
- In the Android app, choosing a tag and **No tags** in the filters no longer ends
  in an error. Each of them takes the other one away
  ([#3475](https://github.com/denisvmedia/inventario/pull/3475)).
