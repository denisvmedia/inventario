### Added

- A platform admin decides on the tenant's new **AI** tab in the back
  office whether a tenant uses the server's AI provider, its own providers,
  or no AI scanning at all. A tenant can have its own AI photo scan
  providers: Anthropic or OpenAI, each
  with its API key, model and optional endpoint, in the order a scan tries
  them. When a provider cannot be reached, times out, refuses the key, the
  model or the request, or answers with something unreadable, the scan moves
  on to the next one, and the audit row names the provider that answered. A
  **Test** button sends a small image through a provider, and **Load
  models** lists the models the provider's key may use. The keys are stored
  encrypted and never shown again
  ([#3169](https://github.com/denisvmedia/inventario/issues/3169)).

### Changed

- The add item dialog knows before anything is uploaded whether AI scanning
  is available. When the organization has no AI provider, neither its own nor
  the server's, the dialog opens on the form and says that AI scanning is not
  available, instead of failing the first scan
  ([#3169](https://github.com/denisvmedia/inventario/issues/3169)).

### Operators

- A tenant's own AI providers replace the server's provider
  (`INVENTARIO_RUN_AI_VISION_PROVIDER`) for that tenant; a tenant without them
  uses the server's; with neither, AI scanning is off for the tenant. They are
  stored in `tenants.settings` under `ai_vision`, with each API key encrypted
  (AES-256-GCM) with a key derived from the JWT secret. Set
  `INVENTARIO_RUN_JWT_SECRET`: a generated secret changes on every start and
  leaves the stored keys unreadable, and the scan then skips those providers.
  A stored key is reused only for the same kind of provider at the same
  endpoint; a new endpoint needs the key again.
  `INVENTARIO_RUN_AI_VISION_DISABLE_TENANT_PROVIDERS=true` (Helm
  `aivision.tenantProviders: false`) turns tenant providers off. A tenant endpoint
  must be a public https URL; the server refuses private, loopback,
  link-local and 100.64.0.0/10 addresses when the entry is saved and again
  when it connects, and does not follow redirects, unless `INVENTARIO_RUN_AI_VISION_ALLOW_PRIVATE_ENDPOINTS`
  (Helm `aivision.allowPrivateEndpoints`) is true. The intake worker now
  starts whenever tenants may have providers, even with no server provider.
  A batch source whose tenant has no provider waits (`ai_off`) without using
  an attempt, instead of failing
  ([#3169](https://github.com/denisvmedia/inventario/issues/3169)).
