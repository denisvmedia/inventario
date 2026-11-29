### Fixed

- Links in the mail sent for a tenant with its own domain point at that domain
  instead of `--public-url`: email verification, password reset, sign-in
  links, group invites, reminders, the weekly digest and the personal data
  export email. The public URL serves another tenant or none, so a sign-in link
  or an invite was refused there, and after a verification or a password reset
  the sign-in page belonged to the wrong tenant. The link takes the scheme of
  `--public-url` and its host from the tenant's stored domain, never from the
  request. A tenant without a domain, and so every single-tenant installation,
  keeps its links on `--public-url`
  ([#3101](https://github.com/denisvmedia/inventario/issues/3101)).
