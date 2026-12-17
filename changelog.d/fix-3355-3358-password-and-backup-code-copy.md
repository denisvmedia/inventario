### Fixed

- The hint under a new password states the rule the server applies: at least
  8 characters with an upper-case letter, a lower-case letter and a digit.
  The sign-up, password reset, change password and set password forms check
  the rule before they send anything and name the class that is missing, in
  English, Czech and Russian. Letters and digits of any script count. Before,
  a password the strength meter rated well could pass the form and be refused
  by the server
  ([#3355](https://github.com/denisvmedia/inventario/issues/3355)).
