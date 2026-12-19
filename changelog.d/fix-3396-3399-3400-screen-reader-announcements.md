### Fixed

- Screen readers no longer lose a toast that shows while the focus moves, such
  as "Location created." when the **Add location** dialog closes or
  "2 items updated." after the bulk **Tags** dialog. Every toast is now said
  once, a moment after the focus has settled, so it follows the name of the
  control or heading the focus moved to; if the focus keeps moving, the toast
  is said three seconds after it shows
  ([#3396](https://github.com/denisvmedia/inventario/issues/3396)).
- The password field of the sign-in page and of the back-office sign-in no
  longer has a placeholder of dots, which VoiceOver read as "8 characters" in
  an empty field
  ([#3399](https://github.com/denisvmedia/inventario/issues/3399)).
- The command palette tells screen readers how many results a search found,
  or that it found none, once the typing settles. A result whose short name is
  the same as its name no longer reads the name twice, in the palette and on
  the search page. The search field on **All Items** no longer reads the whole
  list of searchable fields each time it gets the focus; the question mark
  button next to it still shows them
  ([#3400](https://github.com/denisvmedia/inventario/issues/3400)).
