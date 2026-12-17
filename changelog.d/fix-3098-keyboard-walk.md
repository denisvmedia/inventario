### Fixed

- A toast no longer traps the keyboard. After a save, Tab from the last
  control reached the toast and then went back to that control instead of
  leaving the page; it now goes on, and Shift+Tab still goes back
  ([#3098](https://github.com/denisvmedia/inventario/issues/3098)).
- The keyboard focus no longer drops to the start of the page after an
  action. Closing a dialog, side panel or drawer returns it to the button or
  menu that opened it, or to the control that had it before. When that button
  is gone, or an action removes the focused control, as a link to another
  page, a page chosen from the menu on a phone, a step of the backup wizard, a
  new group or a command palette result does, the page's heading takes the
  focus. A form that locks itself while it saves gives the focus back to the
  field or button that had it, so a refused sign-in leaves you in the password
  field. With the keyboard, **Edit** on an item's page puts the focus in the
  name field, **Fill manually** in the **Add item** dialog puts it on the name,
  and the last step of the dialog puts it on **Add item**
  ([#3098](https://github.com/denisvmedia/inventario/issues/3098)).
- The drop zone on the **Files** step of the **Add item** dialog shows when it
  has the keyboard focus. Screen readers now hear how many items a search or a
  filter of the item list found, how many items are selected, and how far an
  upload has come
  ([#3098](https://github.com/denisvmedia/inventario/issues/3098)).
