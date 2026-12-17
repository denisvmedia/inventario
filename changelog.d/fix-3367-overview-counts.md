### Fixed

- **Items by type**, **Covered today**, **Expired warranties** and
  **Warranty health** on **Reports & Analytics**, and the warranty figures on
  your profile, are complete in a group of any size. They used to count only
  the first 10,000 items. The server now counts them, so opening the overview
  or your profile no longer loads every item of the group
  ([#3367](https://github.com/denisvmedia/inventario/issues/3367)).

### Added

- `GET /g/{slug}/commodities/counts` returns the group's item counts per type
  (every item outside Trash, drafts and inactive items included) and per
  warranty status (the items the list shows with `include_inactive=false`,
  bucketed like its `warranty_status` filter)
  ([#3367](https://github.com/denisvmedia/inventario/issues/3367)).
