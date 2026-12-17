### Changed

- The backup wizard names the group it backs up and calls the whole-group
  scope **Full group backup** instead of "Full database". It says what each
  scope holds: a full group backup has every file, standalone files included,
  and the drafts of new items; a selection has the locations you pick with
  their areas, items and files, and no standalone files or drafts. No backup holds the Trash, item history,
  saved views or your other groups. The confirmation, the export's page and the
  Backup list name the group too
  ([#3300](https://github.com/denisvmedia/inventario/issues/3300)).
- A backup created without a description is named after its group, for example
  "Backup · Family · Full group backup · 2026-12-17 10:42 UTC", and its file
  downloads as `inventario-family-full-group-backup-2026-12-17-1042.inb`.
  Backups made before keep their names
  ([#3300](https://github.com/denisvmedia/inventario/issues/3300)).

### Fixed

- A **Selected items** backup holds the areas and items of the locations you
  pick, with their files. It held only the locations themselves and their own
  files, without any area or item
  ([#3300](https://github.com/denisvmedia/inventario/issues/3300)).
- A file whose name has letters outside ASCII, such as a Czech or Russian
  group's backup, downloads under a readable ASCII name in clients that do not
  read the encoded name, such as `curl -OJ`. Browsers keep the full name
  ([#3300](https://github.com/denisvmedia/inventario/issues/3300)).

### Removed

- The wizard's **Include attached files** checkbox. Turning it off never made
  a smaller backup: every backup holds the contents of the files in its scope.
  The export's page now says whether its backup holds file contents from what
  the archive took in
  ([#3300](https://github.com/denisvmedia/inventario/issues/3300)).
