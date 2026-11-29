### Fixed

- With `--tenant-base-domain` set, the links in the mail sent for a tenant
  without its own domain point at the tenant's subdomain,
  `<slug>.<base domain>`, with the scheme and the port of `--public-url`.
  Before, they
  pointed at `--public-url`, which serves the default tenant there, so a
  sign-in link or an invite was refused, and after a verification or a
  password reset the sign-in page belonged to the wrong tenant. The subdomain
  follows the rule the server resolves a request host with, and it comes from
  the tenant's slug, never from the request. The default tenant keeps a
  `--public-url` that names the base domain or `www`, and a slug that makes no
  host serving the tenant, such as `www` on another tenant, keeps
  `--public-url` and logs a warning
  ([#3124](https://github.com/denisvmedia/inventario/issues/3124)).
