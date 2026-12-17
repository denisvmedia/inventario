### Added

- `POST /api/v1/register` and `GET /api/v1/verify-email` answer with a
  `status` next to the English `message`: `verification_required`,
  `approval_required` or `active` for a registration, and `verified` or
  `already_verified` for a verification
  ([#3291](https://github.com/denisvmedia/inventario/issues/3291)).

### Fixed

- On a 320 to 390 px phone, the sign-up form fits the screen in every
  language and at larger text sizes. The consent sentence and its links wrap
  ([#3290](https://github.com/denisvmedia/inventario/issues/3290)).
- The screens after sign-up and email verification show the next step in
  the language you use, and an account that waits for approval says so.
  The verified screen's button reads **Sign in**, which is where it leads
  ([#3291](https://github.com/denisvmedia/inventario/issues/3291)).
- The insurance report's Print / Save PDF button keeps its name for screen
  readers on phones, where it shows only the printer icon
  ([#3292](https://github.com/denisvmedia/inventario/issues/3292)).
- On a phone or a tablet, the insurance report shows the full generation
  date and long names instead of clipping them. Amounts stay on one line
  on screen and on paper, up to 9,999,999.99 with a currency code
  ([#3293](https://github.com/denisvmedia/inventario/issues/3293)).
