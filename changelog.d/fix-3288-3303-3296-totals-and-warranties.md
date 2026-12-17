### Added

- `GET /g/{slug}/commodities/values` also returns `draft_count` and
  `inactive_count`, the items no total includes. With `valued_count` and
  `unvalued_count` they add up to every item of the group. Each entry of
  `location_totals` and `area_totals` carries the same four counts, and a
  location or area is listed as soon as it holds any item
  ([#3303](https://github.com/denisvmedia/inventario/issues/3303)).

### Fixed

- A warranty that ends within 60 days now counts as covered. Reports, the
  Warranties page, your profile and area stats show **Covered today** with how
  many of those warranties end soon, and the Reports card opens a **Covered**
  tab listing the same items. **Warranty health** and the warranty filter
  name their date ranges so none of them overlap. Every warranty figure,
  the sidebar count included, counts only the items All Items lists by
  default, so a sold item or one waiting for review no longer counts as
  covered
  ([#3288](https://github.com/denisvmedia/inventario/issues/3288)).
- The estimated total value no longer shows $0 for a group or an area whose
  items all wait for review or are no longer in use. Reports, your profile
  and an area show **—** until an item has a known value, say how many items
  the total adds up, and name the items to review and the items not in use it
  leaves out, with links to review or open them
  ([#3303](https://github.com/denisvmedia/inventario/issues/3303)).
- The welcome page for a signed-in user without a group no longer shows
  example figures that read as the user's own, or the claim that most users
  start with 5 to 20 items. It says how to join a group with an invitation
  link instead
  ([#3296](https://github.com/denisvmedia/inventario/issues/3296)).
