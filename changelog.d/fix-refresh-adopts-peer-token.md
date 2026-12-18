### Fixed

- When the session is renewed while you work in several tabs, a request that
  waited for the renewal goes to the group it was made in even if you have
  switched groups since, and is not sent as another user who signed in
  meanwhile. Saving no longer fails in a tab that had been idle for over an
  hour while another tab renewed the session
  ([#3376](https://github.com/denisvmedia/inventario/pull/3376)).
