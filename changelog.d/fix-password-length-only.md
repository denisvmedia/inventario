### Changed

- A password needs 8 to 256 characters and nothing else: no upper-case
  letter, lower-case letter or digit is required, and the limit counts
  characters, not bytes, so a Czech or Russian password is as long as an
  English one may be. This holds at sign-up, password reset, password change,
  in the `inventario users` and `backoffice bootstrap` commands, in
  `example/setup.sh` and for the initial admin password. Existing passwords
  keep working.

### Operators

- A password set or changed on this release is stored in a new form (bcrypt
  of an HMAC-SHA-256 of the password, marked `hmac-sha256:`), and an earlier
  release cannot check it. Going back to an earlier release locks out every
  user who signed up, reset or changed a password after the upgrade, until
  they reset it again; during a rolling upgrade, a sign-in that reaches a pod
  of the earlier release fails for them the same way. Passwords stored before
  the upgrade keep working on both releases.
