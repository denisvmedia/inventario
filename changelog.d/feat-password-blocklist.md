### Changed

- A new password is refused when it is easy to guess: one of about 144,000
  common passwords, also with digits or symbols added at the start or the
  end, typed with the keyboard set to another layout (US, Russian or Czech)
  or written without accents; the word "inventario", the account's email or
  name, or a part of them; or one character or group of characters repeated,
  a sequence such as `abcdefgh`, or a row of keys such as `qwertyui`. This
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

### Added

- `--password-blocklist-file`, the `INVENTARIO_PASSWORD_BLOCKLIST_FILE`
  variable or the top-level `password_blocklist_file` config key names a file
  of more passwords to refuse: UTF-8, one per line, read as gzip when the
  name ends in `.gz`. `inventario run` and the commands that set passwords
  read it at start and log how many passwords it holds; a file that cannot be
  read stops the command.

### Operators

- The default admin password of `docker-compose.yaml`, `.env.example`,
  `inventario db migrate data` and the kind dev stack is now
  `Change-Me-Admin-1`, because the new rule refuses `Admin123`. An admin that
  already exists keeps its password: `db migrate data` applies the whole rule
  only when it creates the admin, so a deploy that runs it again with a
  refused admin password still succeeds. On a new install, an
  `ADMIN_PASSWORD`, `INVENTARIO_MIGRATE_DATA_ADMIN_PASSWORD` or
  `setupJob.initData.adminPassword` that the rule refuses stops the setup
  step with the reason in its log, and so does
  `backoffice bootstrap --password` for a new operator.
