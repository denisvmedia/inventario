### Added

- The API can link items to a shared external document without copying the file.
  Signed group backups carry those references and restore the links to the
  included items. (#3427)

### Operators

- The document reference migration breaks full compatibility with v0.7.0.
  Once a new pod creates references, old pods can leave links behind when
  moving or purging items, and the database can refuse deletion of a linked
  account, group, or tenant. Finish the rollout before using these operations
  on linked data. Going back to v0.7.0 with these operations fully supported
  requires restoring the pre-upgrade backup, which discards references
  created after the upgrade. (#3427)
