### Changed

- **Add item** is on every step of the **Add item** dialog, so a simple item
  can be saved from **Basics** in one action. **Continue** still leads through
  Purchase, Warranty, Extras and Files. Saving checks every step and opens the
  first one with a missing or invalid value, or Purchase when a scan read a
  seller your group does not have yet. When AI scanning is unavailable,
  a short note below the **Basics** fields says so in place of the notice
  above the name
  ([#3297](https://github.com/denisvmedia/inventario/issues/3297)).

### Fixed

- Closing the **Add item** dialog returns the keyboard focus to the
  **Add item** button that opened it, in the sidebar or on the page, instead of
  the start of the page. A new item opens with the focus on its name
  ([#3302](https://github.com/denisvmedia/inventario/issues/3302)).
