### Security

- Confirming an email address no longer changes whether a deactivated or
  approval-pending account can sign in. Such an account stays inactive until
  an administrator activates it, and a request for a new verification link
  sends it nothing
  ([#3342](https://github.com/denisvmedia/inventario/pull/3342)).

### Operators

- An account that registered in `open` mode before the upgrade finished and
  has not confirmed its email address yet is not activated by its
  confirmation link and gets no new link. An administrator activates it:
  **Unblock user** in the back office, or
  `inventario users update <email> --active=true`
  ([#3342](https://github.com/denisvmedia/inventario/pull/3342)).
