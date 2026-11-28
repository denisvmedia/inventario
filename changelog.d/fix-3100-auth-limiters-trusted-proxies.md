### Fixed

- Behind an ingress or another reverse proxy, users no longer share one
  sign-in budget. The per-address limits on sign-in (magic links and the back
  office included), token refresh, registration, resending the verification
  email and the public photo scan counted the proxy's address for every
  request, so the sixth sign-in within 15 minutes, by anyone, was refused with
  429. They now count the client address resolved through the trusted proxies,
  as the global limit does; see Operators for the setting
  ([#3100](https://github.com/denisvmedia/inventario/issues/3100)).

### Security

- The audit log, the session list and the sign-in history no longer record an
  address that a client writes into `X-Forwarded-For` or `X-Real-IP`. They
  record the client address the rate limits use: the TCP peer, or the client a
  trusted proxy names
  ([#3100](https://github.com/denisvmedia/inventario/issues/3100)).

### Operators

- `--trusted-proxies` (`INVENTARIO_RUN_TRUSTED_PROXIES`, Helm
  `app.trustedProxies`) lists the reverse proxies whose `X-Forwarded-For` and
  `X-Real-IP` the server reads. The client address it resolves keys every
  per-address rate limit and is the IP the audit log, sessions and sign-in
  history record. Behind an ingress, set it to the controller's pod CIDR:
  `10.42.0.0/16` on k3s, where the Traefik Service also needs
  `externalTrafficPolicy: Local`.
  [PRODUCTION.md §B8](PRODUCTION.md#b8-ingress--tls) has the steps and a
  check. Left empty, every user shares the controller's sign-in budget and the
  records show the controller's address. `--global-rate-trusted-proxies`,
  `INVENTARIO_RUN_GLOBAL_RATE_TRUSTED_PROXIES` and
  `app.globalRateTrustedProxies` keep working as the older name of the same
  setting; when both names are set, their lists are merged
  ([#3100](https://github.com/denisvmedia/inventario/issues/3100)).
