### Fixed

- The **Model** field of the AI provider form shows the models that **Load
  models** found, as a list under the field. Before, browsers with a password
  manager took the form for a login and showed saved logins there instead. The
  API key field no longer counts as a password field, so password managers
  leave the form alone
  ([#3241](https://github.com/denisvmedia/inventario/pull/3241)).
