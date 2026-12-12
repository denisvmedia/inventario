### Added

- A group can have its own AI photo scan setting, which replaces the
  organization's for scans in the group. In **Group settings → AI** an
  administrator or owner chooses the organization's setting, the group's own
  providers (Anthropic or OpenAI, with fallback in the listed order, **Test**
  and **Load models**), or no AI scanning. A platform admin allows this per
  organization with **Let groups set their own AI providers** on the
  tenant's **AI** tab in the back office; it is off until then
  ([#3169](https://github.com/denisvmedia/inventario/issues/3169)).

### Operators

- A migration adds `location_groups.settings` (JSONB, default `{}`), where a
  group's AI providers are stored with their API keys encrypted under the
  JWT secret, as a tenant's are. The previous release keeps working against
  the new schema. `INVENTARIO_RUN_AI_VISION_DISABLE_TENANT_PROVIDERS=true`
  turns group providers off as well
  ([#3169](https://github.com/denisvmedia/inventario/issues/3169)).
