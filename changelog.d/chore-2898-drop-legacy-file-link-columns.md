### Operators

- Upgrade to this release only from v0.3.0, after it has moved every file
  attachment. This release drops the `linked_entity_type`,
  `linked_entity_id` and `linked_entity_meta` columns of `files`, with their
  indexes; v0.3.0 moves the attachments v0.2.x kept there to `file_links`
  when it starts. The move has finished when
  `SELECT count(*) FROM files WHERE COALESCE(linked_entity_type, '') <> ''`
  returns 0. Until it does, `inventario db migrate up`, the dry run
  included, stops before it applies anything and says how many files still
  have a value there, so a database that skipped v0.3.0 keeps its
  attachments: upgrade it to v0.3.0 first. The pods of this release no longer
  run the move or log `legacy file links moved`. The upgrade from v0.3.0 needs
  no scale to zero, because v0.3.0 pods do not name the dropped columns in
  their writes. Right after the migration, each v0.3.0 pod can still fail a
  few file requests, once per database connection, because PostgreSQL
  refuses the `files` queries it had prepared before the columns changed;
  it then recovers, and no stored data is lost. `PRODUCTION.md` (Appendix C,
  "Upgrading from v0.3.0") has the steps
  ([#2898](https://github.com/denisvmedia/inventario/issues/2898)).
