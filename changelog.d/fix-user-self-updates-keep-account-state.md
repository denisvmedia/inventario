### Fixed

- Signing in, saving your profile, changing your password or profile photo,
  and joining or leaving a group no longer overwrite account changes an
  administrator made at the same moment. Blocking, unblocking or editing a
  user no longer undoes a password or profile change the user made at the
  same moment
  ([#3373](https://github.com/denisvmedia/inventario/pull/3373)).
- A sign-in or session renewal that runs while an administrator blocks the
  account now ends with the block
  ([#3373](https://github.com/denisvmedia/inventario/pull/3373)).
