### Changed

- A new password is refused when it is easy to guess: one of about 144,000
  common passwords, also typed with the keyboard set to another layout (US,
  Russian or Czech, including the Czech number row without Shift, so
  `heslo+ěš` counts as `heslo123`) or written without accents; the word
  "inventario", the account's email or name, or a part of them; or one
  character or group of characters repeated, a sequence such as `abcdefgh`,
  or a row of keys such as `qwertyui`. Digits or symbols added at the start
  or the end do not help when at least four characters remain: `Password123`
  is refused, `cat2024!!` is not. Full-width letters and invisible characters
  such as a zero-width space do not hide a refused password either. This
  holds at sign-up, password reset, password change and set password, in the
  `inventario users create`, `users update`, `backoffice bootstrap` and
  `db migrate data` commands, and for the initial admin password. Existing
  passwords keep working. The list joins the 100,000 most frequent passwords
  of Mark Burnett's 10 million (SecLists) and the 100,000 the UK NCSC
  published from Have I Been Pwned.
- The API refuses such a password with 400 and a JSON:API error whose code
  names the rule: `validation_password_common`,
  `validation_password_personal` or `validation_password_pattern`, and
  `validation_password_too_short` or `validation_password_too_long` for the
  length rule, which was a plain-text 400. The sign-up, password reset,
  change password and set password forms show the reason under the password
  field.
- The documented default admin password is `Change-Me-Admin-1` instead of
  `Admin123`, which the new rule refuses: in `docker-compose.yaml`,
  `.env.example`, the `inventario db migrate data` default, the kind dev
  stack, QUICKSTART and the README. A new install signs in with it; an
  install that already has an admin keeps that admin's password.

### Added

- `--password-blocklist-file`, the `INVENTARIO_PASSWORD_BLOCKLIST_FILE`
  variable or the top-level `password_blocklist_file` config key names a file
  of more passwords to refuse: UTF-8, one per line, read as gzip when the
  name ends in `.gz`. `inventario run` and the commands that set passwords
  read it at start and log how many passwords it holds; a file that cannot be
  read stops the command.

### Operators

- An admin that already exists keeps its password: `db migrate data` applies
  the whole password rule only when it creates the admin, so a deploy that
  runs it again with a refused admin password still succeeds. On a new
  install, an `ADMIN_PASSWORD`, `INVENTARIO_MIGRATE_DATA_ADMIN_PASSWORD` or
  `setupJob.initData.adminPassword` that the rule refuses stops the setup step
  with the reason in its log, and so does `backoffice bootstrap --password`
  for a new operator.
