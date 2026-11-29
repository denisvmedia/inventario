### Security

- `X-Forwarded-Proto` and `X-Forwarded-Host` are read only from a trusted
  proxy, by the same rule as `X-Forwarded-For`. Any client could send them
  before: `X-Forwarded-Proto` decided the `Secure` flag of the auth cookies,
  the HSTS header and the scheme of the links the server builds, and
  `X-Forwarded-Host` the host of the invite link emailed when `--public-url`
  is not set. With the trusted proxy list empty, `X-Forwarded-Proto: https`
  from any peer still counts, so an installation behind a TLS-terminating
  proxy that has not set the list keeps its `Secure` cookies and HSTS. Such a
  claim can only add protections to the response to the request that carries
  it ([#3103](https://github.com/denisvmedia/inventario/issues/3103)).
- The per-address rate limits on sign-in, token refresh, registration,
  resending the verification email, the public photo scan, the global limit
  and API tokens count an IPv6 client by its /64 network instead of its full
  address. A client with native IPv6 usually holds a whole /64 and could take
  a fresh sign-in budget from every address in it. Devices that share a /64,
  usually one home or office, now share these limits, as devices behind one
  IPv4 address already do. IPv4 clients, IPv4-mapped IPv6 addresses included,
  are counted by address as before, and the address the audit log, the
  session list and the sign-in history record does not change
  ([#3104](https://github.com/denisvmedia/inventario/issues/3104)).

### Operators

- When `--trusted-proxies` (`INVENTARIO_RUN_TRUSTED_PROXIES`, Helm
  `app.trustedProxies`) is set, make sure it covers the proxy or ingress
  controller that terminates TLS. The server now ignores `X-Forwarded-Proto`
  from a peer outside the list, so behind an unlisted proxy the auth cookies
  lose `Secure` and HSTS is not sent. The `Forwarding headers ignored` warning
  names such a peer in `ip` and the headers it ignored in `headers`.
  [PRODUCTION.md §B8](PRODUCTION.md#b8-ingress--tls) has the details
  ([#3103](https://github.com/denisvmedia/inventario/issues/3103)).
