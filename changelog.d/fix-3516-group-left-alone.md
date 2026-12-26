### Fixed

- Deleting your account now also deletes a shared group that its last other
  member leaves at the same moment, together with the files of the group.
  Before, the group stayed on the server without members. If you had created it,
  the deletion also stopped halfway: your sign-in methods and memberships were
  gone, the account was not, and another attempt failed the same way. The last
  two members of a group can now delete their accounts at the same time, too
  ([#3516](https://github.com/denisvmedia/inventario/issues/3516)).

### Operators

- `inventario users delete` refuses a user who is the only member of a group,
  whoever created it, and names the group. Before, it deleted the user when
  somebody else had created the group, which left the group without members. Add
  another owner to the group or delete it first. The command also refuses,
  changing nothing, when the last other member of a group leaves while it runs
  ([#3516](https://github.com/denisvmedia/inventario/issues/3516)).
