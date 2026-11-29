### Fixed

- A thumbnail job whose run takes longer than
  `--detached-thumbnail-job-timeout` (2 minutes by default) now records the
  failed attempt and frees its concurrency slot. Before, the job stayed in
  progress, and once the cleanup put it back in the queue, the slot its run
  never freed kept it from running again for up to an hour. On PostgreSQL that
  slot held up the thumbnails of every other file too. A file whose thumbnails
  always took too long was tried again about once an hour, forever, and never
  showed as failed; now its job fails after three attempts and is listed with
  the failed jobs. The cleanup that puts a job left in progress back in the
  queue also frees the job's slot and counts the interrupted run as a failed
  attempt, so a job that keeps stopping its process fails after three attempts
  as well. A slot left behind by a run that ended any other way is removed once
  it is twice `--detached-thumbnail-job-timeout` old (4 minutes by default)
  instead of after an hour
  ([#3134](https://github.com/denisvmedia/inventario/issues/3134)).
