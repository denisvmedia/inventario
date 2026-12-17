### Security

- Confirming an email address no longer changes whether a deactivated or
  approval-pending account can sign in. Such an account stays inactive until
  an administrator activates it, and a request for a new verification link
  sends it nothing.

### Operators

- An account that registered in `open` mode before this release and has not
  confirmed its email address yet is not activated by its confirmation link.
  An administrator activates it: **Unblock user** in the back office, or
  `inventario users update <email> --active=true`.
