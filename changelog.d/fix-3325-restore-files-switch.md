### Removed

- The restore form's **Restore attached files** switch. Turning it off never
  left the files out: a restore always brings back the files the backup holds
  with the records. The restore API drops the `include_file_data` option from
  its responses and ignores it in a request, so older clients that send it
  keep working
  ([#3325](https://github.com/denisvmedia/inventario/issues/3325)).
