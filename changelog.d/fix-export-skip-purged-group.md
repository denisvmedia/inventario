### Fixed

- **Download my data** no longer fails when a group you belonged to is
  removed for good while your copy is being prepared. A deleted group stays
  until the server's next cleanup, every 5 minutes by default; a copy prepared
  while that cleanup ran could show as **Failed**, and the daily limit kept you
  from requesting another until the next day. The copy now leaves the removed
  group out
  ([#3149](https://github.com/denisvmedia/inventario/issues/3149)).
