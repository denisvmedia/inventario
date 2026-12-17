### Fixed

- On PostgreSQL, thumbnails are made for several users at once, and for as
  many files of one user at once as the per-user cap allows (5 by default).
  Every concurrency slot got the same empty id, so the whole installation
  could hold one slot: thumbnails were made one at a time across all users
  and tenants, and a slot left behind held up the thumbnails of every user,
  not only its owner's
  ([#3143](https://github.com/denisvmedia/inventario/issues/3143)).

### Operators

- On PostgreSQL, thumbnail generation now runs as many jobs at once as the
  per-user cap allows, `INVENTARIO_RUN_THUMBNAIL_MAX_CONCURRENT_PER_USER`
  (Helm `app.thumbnailMaxConcurrentPerUser`, 5 by default), for each user.
  Before, the whole installation ran one at a time. Each job decodes and
  resizes one image, so on worker pods with a tight CPU limit you may want to
  lower the cap; across all users, a worker takes up to
  `--thumbnail-batch-size` jobs (10 by default) per batch
  ([#3143](https://github.com/denisvmedia/inventario/issues/3143)).
- `INVENTARIO_RUN_THUMBNAIL_SLOT_DURATION` (Helm `app.thumbnailSlotDuration`)
  is removed. PostgreSQL never read it, the server now ignores it, and the
  chart, the compose files and the example setup no longer set it. A job holds
  its concurrency slot until its run ends; the thumbnail cleanup removes the
  slot of a run that died once the slot is twice
  `--detached-thumbnail-job-timeout` old, and at least 70 seconds older than
  that timeout (4 minutes by default)
  ([#3143](https://github.com/denisvmedia/inventario/issues/3143)).
