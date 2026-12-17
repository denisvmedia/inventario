### Added

- A verification link that expired or was replaced by a newer one is no
  longer a dead end: the page it opens offers **Request new link**, which asks
  for the address and sends a new link. When sign-in refuses an account that
  is not active, the sign-in page says so in your language instead of the
  server's English text and offers **Send a new verification link**. The page
  answers every address the same way
  ([#3343](https://github.com/denisvmedia/inventario/issues/3343)).

### Fixed

- The back office showed an account that signed up without approval and has
  not confirmed its email address as **Blocked** and offered only
  **Unblock user**. It now shows **Waiting for email confirmation** and offers
  **Activate without confirmation** and **Block user**. The admin API returns
  the state as `awaits_email_confirmation`, and `inventario users get` and
  `inventario users list` print it
  ([#3344](https://github.com/denisvmedia/inventario/issues/3344)).
- `inventario users list -o json` printed each user without the tenant the
  command adds to it; the tenant is now included
  ([#3344](https://github.com/denisvmedia/inventario/issues/3344)).
