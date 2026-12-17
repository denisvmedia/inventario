### Added

- A **Skip to main content** link is the first stop of Tab on every page of
  the app and of the back office. It shows in the top left corner while it has
  the focus, and Enter moves the focus past the sidebar and the top bar to the
  start of the page
  ([#3320](https://github.com/denisvmedia/inventario/issues/3320)).

### Fixed

- A page opened from the sidebar, from a section's own links, or from a menu
  of the sidebar such as the group switcher or the account menu now takes the
  focus to its heading, so a screen reader names the new page and the next Tab
  goes on in it. Before, the focus stayed on the link and a screen reader said
  nothing. Filters, sorting, pages of results and tabs still leave the focus
  where it is
  ([#3321](https://github.com/denisvmedia/inventario/issues/3321)).
- A toast no longer disappears while it or its action has the keyboard focus;
  its time runs on once the focus leaves it. Escape on a toast dismisses it
  ([#3322](https://github.com/denisvmedia/inventario/issues/3322)).
