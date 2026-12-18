### Added

- The sign-in, sign-up and password reset screens can link to a status page for
  the server, so a user who cannot sign in can check whether the server is down.
  The operator sets its address with `--status-page-url`
  (`INVENTARIO_RUN_STATUS_PAGE_URL`, `STATUS_PAGE_URL` in the Docker Compose
  `.env`, or the Helm value `app.statusPageUrl`), and the screens then show a
  **Service status** link that opens it in a new tab. The address must be an
  absolute `http` or `https` URL without a user name or password, or the server
  refuses to start; empty shows no link. The self-hosting guide has a new
  section, "Monitoring your instance", on what `/healthz` and `/readyz` report,
  watching them with an external monitor and getting the alert
  ([#2150](https://github.com/denisvmedia/inventario/issues/2150)).
