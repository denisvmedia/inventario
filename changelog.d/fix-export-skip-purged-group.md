### Fixed

- **Download my data** no longer fails when a group you belonged to is
  removed for good while your copy is being prepared. A deleted group stays
  until the server's next cleanup, which runs every 5 minutes; a copy prepared
  during that cleanup failed with "failed to get group: not found", and the
  daily limit kept you from requesting another until the next day. The copy
  now leaves the removed group out.
