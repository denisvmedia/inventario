<h1 align="center">
  <img src=".github/readme/logo.svg" alt="" width="72"><br>
  Inventario
</h1>

<p align="center">A self-hosted inventory of everything you own, with photos, receipts, warranties and where each thing is.</p>

<p align="center"><b>English</b> · <a href="README.cs.md">Čeština</a> · <a href="README.ru.md">Русский</a></p>

<p align="center">
  <a href="https://denisvmedia.github.io/inventario/">User guide</a> ·
  <a href="#quick-start">Quick start</a> ·
  <a href="https://github.com/denisvmedia/inventario/releases">Releases</a> ·
  <a href="CHANGELOG.md">Changelog</a>
</p>

<p align="center">
  <a href="https://github.com/denisvmedia/inventario/releases/latest"><img src="https://img.shields.io/github/v/release/denisvmedia/inventario?sort=semver" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/denisvmedia/inventario" alt="MIT license for the server and web app"></a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/readme/items-dark.png">
  <img src=".github/readme/items-light.png" alt="Screenshot of All Items: item cards with photos, tags, warranty status and prices, with filters above and the sidebar on the left.">
</picture>

> [!NOTE]
> Inventario has not reached 1.0; [#2458](https://github.com/denisvmedia/inventario/issues/2458) tracks what 1.0 needs. A release can change the database, so take a backup and read the [changelog](CHANGELOG.md) before you upgrade: going back can need that backup.

## What it does

- **[Items](https://denisvmedia.github.io/inventario/edge/items/).** Each item has photos, a [location and area](https://denisvmedia.github.io/inventario/edge/locations-and-areas/), [tags](https://denisvmedia.github.io/inventario/edge/tags/), an [item type](https://denisvmedia.github.io/inventario/edge/item-types/) with its own [custom fields](https://denisvmedia.github.io/inventario/edge/custom-fields/), a [seller](https://denisvmedia.github.io/inventario/edge/sellers/) and prices in several currencies, and prints as a page or a QR label.
- **[Add from photos and receipts](https://denisvmedia.github.io/inventario/edge/getting-started/#fill-with-ai).** When the server has an AI provider, a photo or a receipt fills in a new item; you can also [add many items from files](https://denisvmedia.github.io/inventario/edge/items/#add-items-from-files) and finish the drafts in the [inbox](https://denisvmedia.github.io/inventario/edge/inbox/).
- **[Documents](https://denisvmedia.github.io/inventario/edge/files-and-photos/).** Receipts, invoices and manuals stay with their item, and [Paperless-ngx or another system can send documents](https://denisvmedia.github.io/inventario/edge/documents-from-other-systems/) straight to Inventario.
- **[Warranties, loans and maintenance](https://denisvmedia.github.io/inventario/edge/warranties-loans-maintenance/).** See which warranties run out, what you lent out and what needs service, with email reminders before each date.
- **[Reports](https://denisvmedia.github.io/inventario/edge/reports/).** Group totals by type and value, and a printable insurance report for one item or a whole location.
- **[Sharing](https://denisvmedia.github.io/inventario/edge/groups-and-sharing/).** Keep separate inventories in groups, each with its own currency, and invite people with a role that decides what they can do.
- **Your data.** Download a signed [backup](https://denisvmedia.github.io/inventario/edge/backup-and-restore/) and restore it, and bring deleted items and files back from the [trash](https://denisvmedia.github.io/inventario/edge/trash/).
- **[Account](https://denisvmedia.github.io/inventario/edge/settings-and-account/).** Two-factor authentication, your signed-in sessions, [sign-in with Google, GitHub or OpenID Connect](https://denisvmedia.github.io/inventario/edge/sign-in-providers/) and [API tokens](https://denisvmedia.github.io/inventario/edge/api-tokens/) for scripts.
- **[Languages and devices](https://denisvmedia.github.io/inventario/edge/settings-and-account/#appearance-and-preferences).** The app is in English, Czech and Russian, has light and dark themes, and works on a phone.
- **For operators.** Release binaries for Linux, macOS and Windows, a container image for amd64 and arm64, a Helm chart, PostgreSQL, files on disk or in S3, Azure Blob Storage or Google Cloud Storage, health checks, Prometheus metrics, and several tenants run from a back office. See [Self-hosting](https://denisvmedia.github.io/inventario/edge/self-hosting/), [PRODUCTION.md](PRODUCTION.md) and [DEPLOYMENT.md](DEPLOYMENT.md).

<table>
  <tr>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset=".github/readme/item-dark.png">
        <img src=".github/readme/item-light.png" alt="Screenshot of an item, Desktop PC: its photo, status and warranty days left, then area, purchase date, prices in two currencies, serial number and tags.">
      </picture>
    </td>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset=".github/readme/add-item-ai-dark.png">
        <img src=".github/readme/add-item-ai-light.png" alt="Screenshot of the Fill with AI dialog with a photo of headphones staged and a Scan files button.">
      </picture>
    </td>
  </tr>
  <tr>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset=".github/readme/reports-dark.png">
        <img src=".github/readme/reports-light.png" alt="Screenshot of Analytics: what needs attention, totals for items, warranty cover, expired warranties and estimated value, and the items by type.">
      </picture>
    </td>
    <td width="50%">
      <picture>
        <source media="(prefers-color-scheme: dark)" srcset=".github/readme/phone-dark.png">
        <img src=".github/readme/phone-light.png" alt="Three phone screenshots: All Items as cards, the Desktop PC item, and the navigation menu open.">
      </picture>
    </td>
  </tr>
</table>

## Quick start

You need Git and Docker with Docker Compose v2. These commands start the latest release with demo data on port 3333:

```sh
git clone https://github.com/denisvmedia/inventario.git
cd inventario/example
./setup.sh --mode image --image-tag latest -y --seed
```

The first run downloads the images and takes about a minute. At the end the script prints the administrator's email and a generated password, which it also keeps in `example/.env`. Open <http://localhost:3333>, choose **I already have an account** and sign in with them.

To stop it, run `docker compose down` in `example/`; add `-v` to delete the data too. `./setup.sh --help` lists the other options, such as your own email, another port or a build from source. The `docker-compose.yaml` at the repository root is the development stack, described in [DOCKER.md](DOCKER.md).

## Run it for real

| How | Guide |
| --- | --- |
| Docker Compose on one host, from the prebuilt image or from source | [example/README.md](example/README.md) |
| Kubernetes, with the Helm chart `oci://ghcr.io/denisvmedia/charts/inventario` | [PRODUCTION.md](PRODUCTION.md) |
| A release binary run by systemd | [DEPLOYMENT.md](DEPLOYMENT.md) |
| From source | [CONTRIBUTING.md](CONTRIBUTING.md#building) |

A deployment needs PostgreSQL, a directory or an object store for files, and a mail service for registration, password reset and invitation mail; Redis is recommended. The [Self-hosting](https://denisvmedia.github.io/inventario/edge/self-hosting/) page covers the rest.

## Documentation

- [User guide](https://denisvmedia.github.io/inventario/): using the app, from the first item to backups, also in [Czech](https://denisvmedia.github.io/inventario/cs/) and [Russian](https://denisvmedia.github.io/inventario/ru/).
- [API reference](https://denisvmedia.github.io/inventario/edge/api/): the HTTP API, generated from the shipped OpenAPI spec.
- [CLI reference](devdocs/cli.md): the `inventario` commands for tenants, users, system administrators, workers and failed jobs.
- [Production runbook](PRODUCTION.md): cut a release and deploy it to Kubernetes.
- [Single-host deployment](DEPLOYMENT.md): install a release binary without Kubernetes.
- [Disaster recovery](devdocs/disaster-recovery.md): recovery targets, the restore drill and what to do on the day.
- [Email deliverability](devdocs/email-deliverability.md): SPF, DKIM and DMARC for the sending domain.
- [System admin operations](devdocs/admin-runbook.md): system administrators, the audit log and lockout recovery.
- [Admin threat model](devdocs/security/admin-threat-model.md): the security model of the cross-tenant admin surface.
- [Logging guideline](devdocs/logging.md): log levels, field names and what never goes into a log.
- [Changelog](CHANGELOG.md): what changed in each release, newest first.

## Languages

The app and the user guide are available in English, Czech and Russian. To help translate the guide, see [Translating a page](CONTRIBUTING.md#translating-a-page) in CONTRIBUTING.md; the app's strings are in [`frontend/src/i18n/locales/`](frontend/src/i18n/locales/).

## Contributing

Contributions are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) covers the setup, the checks and the pull request workflow. Everyone taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## Support

[SUPPORT.md](SUPPORT.md) says where to ask and what to include so that the answer is useful.

## Security

Report a vulnerability privately, as [SECURITY.md](SECURITY.md) describes, and never in a public issue.

## License

The Inventario server and web app are released under the [MIT License](LICENSE)
by [Denis Voytyuk](https://github.com/denisvmedia). The Android app is distributed
under the [PolyForm Strict License 1.0.0](apps/android/LICENSE). The
[Android v0.1.0 release](https://github.com/denisvmedia/inventario/releases/tag/android/v0.1.0)
was published under MIT.

[Inventario](https://denisvmedia.github.io/inventario/edge/ios/) and
[Inventario Admin](https://denisvmedia.github.io/inventario/edge/ios-admin/)
for iPhone and iPad use the [PolyForm Strict License 1.0.0](apps/apple/LICENSE).
