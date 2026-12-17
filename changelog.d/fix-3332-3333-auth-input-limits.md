### Fixed

- A NUL character anywhere in an API request, such as in an item name, a tag,
  a note, a user name or an id in the address, is refused with 400 and the
  code `request.nul_character` before the request reaches the database. Most
  such requests failed with 500, because PostgreSQL cannot store NUL in text;
  a custom field name or option with a NUL got 422
  `custom_field_invalid_character` and now gets the same 400. A password
  with a NUL, which only a hand-made API request could set, no longer signs
  in; a password reset replaces it. Document deliveries from other systems
  keep their 422 that names the field. An address or a query that decodes to
  bytes that are not UTF-8, such as `/commodities/%FF`, is refused the same
  way with the code `request.invalid_utf8` instead of 500
  ([#3332](https://github.com/denisvmedia/inventario/issues/3332)).
- A user name with a control character, such as a tab or a line break, is
  refused with 400 at sign-up and on the profile, and a sign-up refuses it
  the same way whether the email has an account or not. A name from Google,
  GitHub or single sign-on has such characters replaced by spaces and is cut
  to 100 characters, instead of failing the sign-up
  ([#3332](https://github.com/denisvmedia/inventario/issues/3332)).
- A password over 72 bytes, the most bcrypt can hash, is refused with 400 and
  "password must be at most 72 bytes long" at sign-up, password reset and
  password change, instead of failing with 500, and the `inventario` commands
  that set a password refuse it with the same message. The sign-up, reset and
  password forms say so in the app's language before sending; a letter such
  as `č` or `ж` takes two bytes, so such a password reaches the limit sooner.
  The 8-character minimum counts characters, not bytes, and the upper-case
  letter, lower-case letter and digit a password needs can be of any script,
  so `Пароль2024` and `Žluťoučký7` are accepted; before, only A to Z, a to z
  and 0 to 9 counted. The strength meter counts such letters as letters too
  ([#3333](https://github.com/denisvmedia/inventario/issues/3333)).

### Operators

- `inventario users update` refuses to change a user whose stored name has a
  tab, a line break or another control character, which sign-up, the profile
  and single sign-on could save before this release, until the same call
  sets a new name with `--name`. The error names the field. Blocking such a
  user in the back office is not affected
  ([#3332](https://github.com/denisvmedia/inventario/issues/3332)).
