### Added

- The API can link items to a shared external document without copying the file.
  Signed group backups carry those references and restore the links to the
  included items. (#3427)

### Operators

- After a new pod creates external document references, previous-version pods
  can leave links behind when moving or purging items, and deletion of a linked
  account, group, or tenant can be refused by the database. Finish the rollout
  before using these operations on linked data. Going back while keeping new
  links means those operations still need the new version. Restoring the
  pre-upgrade backup removes that new data. (#3427)
