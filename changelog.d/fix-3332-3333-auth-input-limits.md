### Fixed

- A NUL character anywhere in an API request, such as in an item name, a tag,
  a note, a user name or an id in the address, is refused with 400 and the
  code `request.nul_character` before the request reaches the database. It
  used to fail with 500, because PostgreSQL cannot store NUL in text. Document
  deliveries from other systems keep their 422 that names the field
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
  as `č` or `ж` takes two bytes, so such a password reaches the limit sooner
  ([#3333](https://github.com/denisvmedia/inventario/issues/3333)).
