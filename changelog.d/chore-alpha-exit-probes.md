### Operators

- The six private-alpha exit probes have a runbook,
  [devdocs/alpha-exit-probes.md](https://github.com/denisvmedia/inventario/blob/master/devdocs/alpha-exit-probes.md),
  and scripts in `probes/` that run them against a live instance and end
  with a PASS or FAIL line carrying the measured numbers: the sign-in rate
  limit, a backup restored and diffed against the live database, a Playwright
  subset, the alert rules and their delivery, photo-scan latency, and a tenant
  onboarded from `inventario tenants create` to its deletion
  ([#2458](https://github.com/denisvmedia/inventario/issues/2458)).
- The restore drill in `devdocs/disaster-recovery.md` runs
  `inventario db bootstrap apply` before the restore, since a fresh server
  lacks the roles the row security policies name, and deploys the scratch
  copy with the API only, no ingress and stub email, so it sends no mail to
  real users and purges no files from the shared object store
  ([#2458](https://github.com/denisvmedia/inventario/issues/2458)).
