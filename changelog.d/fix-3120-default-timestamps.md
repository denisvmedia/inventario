### Fixed

- Groups, invitations and tags created on PostgreSQL now record when they
  were created. The creation time was stored as year 1, so the back office
  showed no creation date for a group and the members page showed "Invited"
  with no date. A file restored from a backup that has no creation time gets
  the time of the restore, and an invitation archived when its group is
  purged records when it was archived. Nothing backfills the rows created
  before this release: they keep `0001-01-01 00:00:00`
  ([#3120](https://github.com/denisvmedia/inventario/issues/3120)).
