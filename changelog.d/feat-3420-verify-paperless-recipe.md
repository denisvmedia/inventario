### Added

- Document deliveries can fill in the warranty end date, serial number and
  notes. The sender can also set the kind tag on an attached file
  ([#3421](https://github.com/denisvmedia/inventario/issues/3421)).

- **Deliver documents only** limits a personal API token to the document
  intake endpoint of one chosen group. It suits Paperless-ngx and other
  document senders ([#3424](https://github.com/denisvmedia/inventario/issues/3424)).

### Operators

- When rolling back to a release before the `intake` API token scope,
  requests authenticated with one of those tokens are denied until the server
  supports the scope again.
