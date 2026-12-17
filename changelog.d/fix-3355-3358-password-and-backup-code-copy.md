### Fixed

- The hint under a new password states the rule the server applies: at least
  8 characters with an upper-case letter, a lower-case letter and a digit.
  The sign-up, password reset, change password and set password forms check
  the rule before they send anything and name the class that is missing, in
  English, Czech and Russian. Letters and digits of any script count. Before,
  a password the strength meter rated well could pass the form and be refused
  by the server
  ([#3355](https://github.com/denisvmedia/inventario/issues/3355)).
- The two-factor authentication copy no longer offers to regenerate backup
  codes, which no control does. It says how to get a new set: turn two-factor
  authentication off and set it up again. The **Two-factor authentication**
  row warns when three or fewer of the ten backup codes are left, not after
  the first one is used
  ([#3358](https://github.com/denisvmedia/inventario/issues/3358)).
