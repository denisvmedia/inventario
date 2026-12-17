### Fixed

- In dark mode, the check mark of the selected option stays visible when the
  option is highlighted: in the group switchers, the currency picker and every
  select it takes the option's text color instead of falling to 1.75:1 or
  1.28:1 on the amber highlight. Red delete buttons on rows (tags, sellers,
  item types, custom fields, supplies, reminders, maintenance schedules,
  exports, the inbox, intake and the file preview) hover on a red tint instead
  of the amber one, so the red icon keeps a 3:1 contrast in dark mode
  ([#3148](https://github.com/denisvmedia/inventario/issues/3148)).
- The password strength meter shows its hint, such as "Add more words that
  are less common.", in the app's language wherever you choose a password. In
  Czech and Russian the hint was in English
  ([#3327](https://github.com/denisvmedia/inventario/issues/3327)).
