### Added

- The Compose files pass `BACKUP_SIGNING_KEY` from `.env` to the app as
  `INVENTARIO_RUN_BACKUP_SIGNING_KEY`, and both `.env.example` files list it
  with the command that makes one. `example/setup.sh` generates it with the
  other secrets and never replaces the key the app uses, `--force` and
  `--ephemeral-secrets` included
  ([#3395](https://github.com/denisvmedia/inventario/issues/3395)).
- The Helm chart takes the backup signing key as `secrets.backupSigningKey`,
  or as `INVENTARIO_RUN_BACKUP_SIGNING_KEY` in `secrets.existingSecret`. The
  chart writes the key to its Secret only when the value is set, and refuses
  a value that is not 64 hex characters or 32 bytes, and any value together
  with `secrets.existingSecret`
  ([#3395](https://github.com/denisvmedia/inventario/issues/3395)).

### Changed

- An empty `INVENTARIO_RUN_BACKUP_SIGNING_KEY` counts as unset, as an empty
  number or duration variable does, so `backup_signing_key` from the config
  file applies. The Compose files pass the variable empty when `.env` has no
  key; before, that replaced a key kept in the config file, and the server
  made a new one at every start
  ([#3395](https://github.com/denisvmedia/inventario/issues/3395)).

### Operators

- A server without a backup signing key makes a new one at every start, and
  a backup made before the restart no longer imports. To keep the backups
  made since the last start, pin the key the server printed then, before the
  next restart. Take the line `INVENTARIO_RUN_BACKUP_SIGNING_KEY=<key>` from
  the app's log (`docker compose logs inventario`, or `kubectl logs` of the
  combined Deployment or of the `archive` worker in split mode). With
  Compose, put `BACKUP_SIGNING_KEY=<key>` in `.env` and run
  `docker compose up -d`. `example/setup.sh` adds the line by itself when it
  reuses a `.env` from which Compose gives the app no key: with a key set in
  its `docker-compose.override.yaml`, else with the key the app printed at
  its last start, else with a new one. It warns when the log holds keys from
  earlier starts, which signed the backups made before, and when it cannot
  read the log; it stops when Compose cannot resolve the configuration or
  when the override and `.env` set different keys. With Helm, set
  `secrets.backupSigningKey`, or the key in `secrets.existingSecret`, and
  restart the app's Deployments: a changed Secret does not restart them. A key set in your own override of the root
  `docker-compose.yaml` or through the chart's `extraEnvFrom` keeps working
  and wins over the new settings. A backup signed with another key imports
  after `inventario backup resign <file>` signs it again under the current
  key ([#3395](https://github.com/denisvmedia/inventario/issues/3395)).
