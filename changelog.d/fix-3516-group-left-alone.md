### Fixed

- Deleting your account now also deletes a shared group that its last other
  member leaves at the same moment, together with the files of the group.
  Before, the group stayed on the server without members. If you had created it,
  the deletion also stopped halfway: your sign-in methods and memberships were
  gone, the account was not, and another attempt failed the same way. The last
  two members of a group can now delete their accounts at the same time, too
  ([#3516](https://github.com/denisvmedia/inventario/issues/3516)).
- Nobody can join a group that is being deleted any more. Before, whoever
  accepted an invitation while the only member of the group was deleting their
  account lost the group and everything in it a moment later. The group now
  stays when somebody joins it before its deletion starts. After that, the
  invitation is refused with an explanation and stays unused
  ([#3516](https://github.com/denisvmedia/inventario/issues/3516)).
- An account deletion that was interrupted while it deleted a group can be
  repeated. Before, the account could be refused forever with the message that
  you still own content in a shared group
  ([#3516](https://github.com/denisvmedia/inventario/issues/3516)).
- The deletion of a user is one transaction. Before, something you created or a
  sign-in on another device at the same moment could stop it halfway, with your
  sign-in methods and memberships gone and the account still there
  ([#3516](https://github.com/denisvmedia/inventario/issues/3516)).

### Operators

- `inventario users delete` refuses a user who is the only member of a group,
  whoever created it, and names the group. Before, it deleted the user when
  somebody else had created the group, which left the group without members. Add
  another owner to the group, or delete it in the back office and wait until the
  group purge worker has removed it. The command also refuses, changing
  nothing, when the last other member of a group leaves while it runs
  ([#3516](https://github.com/denisvmedia/inventario/issues/3516)).
