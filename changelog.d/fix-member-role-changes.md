### Fixed

- The server now applies the rule of the guide for the members of a group: only an
  owner can make someone an owner, change an owner's role, or remove an owner.
  Administrators manage everyone else, as before. The API answers such a request
  of an administrator with 403 and the code `group.owner_required`, and an
  invitation never gives the owner role
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- Changing the role of a person who is no longer in the group, or removing them,
  says so and shows the current members. The API answers with 404 and the code
  `group.member_not_found`. Before, it was an internal server error
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- A group with several members keeps an owner when one owner leaves while the
  account of the other one is being deleted. The deletion stops and asks to make
  someone else an owner first
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
- In the Android app, the **Members** screen says why a change of a role failed
  ([#0000](https://github.com/denisvmedia/inventario/pull/0000)).
