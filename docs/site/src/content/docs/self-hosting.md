---
title: Self-hosting
description: Run your own Inventario instance with Docker Compose, plus pointers to the operator runbooks.
---

Inventario is open source, so you can run it on your own machine or server and keep your inventory entirely under your control. This page gets you started and points you to the deeper operator guides.

:::note[Some technical comfort needed]
Self-hosting means running and maintaining the app yourself. You'll be comfortable with a terminal, Docker, and editing a config file. If that's not for you, an instance someone else runs works exactly the same once you're logged in — see [Getting started](../getting-started/).
:::

## Quick start with Docker Compose

The fastest way to try Inventario on your own machine is Docker Compose. You'll need [Docker](https://docs.docker.com/get-docker/) with Docker Compose, plus Git to clone the repository.

:::caution[Other machines can reach the trial]
The Compose file publishes the app (port 3333), PostgreSQL (5432), Redis (6379)
and the Mailpit inbox (8025) on every network interface, with known default
passwords for the admin and the database. Redis has no password, and anyone who
opens Mailpit reads every email the app sends, password-reset links included.
On a machine that other people can reach, put these lines in a `.env` file
next to `docker-compose.yaml` before the first start, so that only this machine
can connect:

```bash
INVENTARIO_PORT=127.0.0.1:3333
POSTGRES_PORT=127.0.0.1:5432
REDIS_PORT=127.0.0.1:6379
MAILPIT_UI_PORT=127.0.0.1:8025
```

A firewall such as ufw does not help here: Docker routes the ports it
publishes around it.
:::

1. Clone the repository:

   ```bash
   git clone https://github.com/denisvmedia/inventario.git
   cd inventario
   ```

2. Start everything:

   ```bash
   docker-compose up -d
   ```

   The first start takes a few minutes while it builds the image, sets up PostgreSQL, runs migrations, and creates a default admin user.

3. Open `http://localhost:3333` and sign in with the default credentials (`admin@example.com` / `Change-Me-Admin-1`).

The full walkthrough — configuration variables, where your data lives, upgrades, and troubleshooting — is in the repository's [QUICKSTART.md](https://github.com/denisvmedia/inventario/blob/master/QUICKSTART.md).

:::caution[Change the defaults before going live]
The out-of-the-box setup is for local trials only. Before exposing Inventario to a network, set your own `JWT_SECRET` and `FILE_SIGNING_KEY`, change the admin password, and put HTTPS in front of it. The quick start covers each step. Set a fixed [backup signing key](#the-backup-signing-key) too.
:::

## Going to production

Once you've outgrown the quick start, pick the runbook that matches how you want to run Inventario. These are the authoritative operator guides — this page only orients you toward them.

- **Docker Compose, in depth** — environment variables, data persistence, external PostgreSQL, cloud storage, and monitoring: [DOCKER.md](https://github.com/denisvmedia/inventario/blob/master/DOCKER.md).
- **Bare-metal / systemd** — running the binary directly with your own PostgreSQL, secrets, email, and Redis: [DEPLOYMENT.md](https://github.com/denisvmedia/inventario/blob/master/DEPLOYMENT.md).
- **Kubernetes / Helm release runbook** — cutting a release and deploying to a cluster, with upgrade and rollback steps: [PRODUCTION.md](https://github.com/denisvmedia/inventario/blob/master/PRODUCTION.md).
- **Email deliverability** — SPF, DKIM, DMARC and how to check that verification and invite mail actually reaches inboxes: [devdocs/email-deliverability.md](https://github.com/denisvmedia/inventario/blob/master/devdocs/email-deliverability.md).
- **Sign-in providers** — sign-in with Google, GitHub, or your own OpenID Connect provider such as Authelia: [Sign-in providers](../sign-in-providers/).
- **The back office on your phone** — tenants, users, and failed tasks in an app for operators: [Inventario Admin for Android](../android-admin/).

:::caution[Mail that goes to spam is an invisible failure]
Inventario sends verification, password-reset and invitation mail, and a user
who never sees it usually gives up rather than telling you. Two things are
worth doing before you invite anyone: replace the default email provider (it is
a stub that silently drops every message), and publish SPF, DKIM and DMARC for
the sending domain. The deliverability runbook linked above walks through both,
including how to read the headers of a test message.
:::

:::tip[Back up your data]
Whichever route you choose, set up regular backups of your database and uploaded files early. Inventario also has its own portable export format — see [Backup & restore](../backup-and-restore/) for the in-app side of this.
:::

## The backup signing key

The server signs each [backup](../backup-and-restore/) it makes with its backup
signing key, and it imports only a backup that this key verifies. When no key
is set, the server makes a new one each time it starts and then refuses the
backups it made before. Set a fixed key before anyone relies on backups, and
store it with your other secrets. A backup made on another server imports only
when both servers use the same key.

With Docker Compose, put the key in the `.env` file next to
`docker-compose.yaml` and run `docker-compose up -d` again:

```bash
# 64 hex characters, for example from `openssl rand -hex 32`
BACKUP_SIGNING_KEY=<your key>
```

With the Helm chart, set `secrets.backupSigningKey`, or the
`INVENTARIO_RUN_BACKUP_SIGNING_KEY` key of the Secret that
`secrets.existingSecret` names. Otherwise, set the
`INVENTARIO_RUN_BACKUP_SIGNING_KEY` variable, `--backup-signing-key` on
`inventario run`, or `backup_signing_key` in the `run` section of the config
file.

A server without a fixed key prints the key it makes at each start as
`INVENTARIO_RUN_BACKUP_SIGNING_KEY=...` in its output
(`docker-compose logs inventario`). To keep the backups made since the last
start, set the key printed then. To import a backup signed with another key,
re-sign it under the current key with `inventario backup resign <file>`, which
needs only the current key; re-sign only a file you trust.

## Refuse more passwords

Inventario refuses a [common password](../getting-started/#create-your-account)
by a built-in list of about 144,000: the 100,000 most frequent passwords of a
leaked corpus of 10 million, collected by Mark Burnett, and the 100,000 that
the UK National Cyber Security Centre published from Have I Been Pwned. To
refuse more, such as the name of your organization and its products, or a
larger leaked list, give the server a file of them:

- the `INVENTARIO_PASSWORD_BLOCKLIST_FILE` variable, `--password-blocklist-file`,
  or the top-level `password_blocklist_file` key of the config file;
- UTF-8 text, one password per line. Blank lines are skipped and case does not
  matter. A file whose name ends in `.gz` is read as gzip.

The file adds to the built-in list, and the same variants apply to its entries:
an entry `acme` also refuses `Acme2024!`, and `acme` typed with the keyboard
set to Russian. An entry of fewer than four characters never matches: a
password has at least 8, and the rule looks past digits or symbols only when
four remain. `inventario run` reads the file when it starts and logs how many
passwords it holds; each takes 8 bytes of memory, so 10 million take about
80 MB. A file it cannot read stops it. The commands that set passwords take the
same setting: `inventario users create`, `users update`, `backoffice bootstrap`
and `db migrate data`.

With Docker Compose, mount the file and set the variable in a
`docker-compose.override.yaml`:

```yaml
services:
  inventario:
    volumes:
      - ./password-blocklist.txt.gz:/etc/inventario/password-blocklist.txt.gz:ro
    environment:
      INVENTARIO_PASSWORD_BLOCKLIST_FILE: /etc/inventario/password-blocklist.txt.gz
```

With the Helm chart, mount it with `extraVolumes` and `extraVolumeMounts`, and
set the variable through a ConfigMap in `extraEnvFrom`.

`extraEnvFrom` reaches only the server's Deployments, and the override above
only the `inventario` service. The setup steps (the setup Jobs of the chart,
`inventario-init-data` in Compose) run without the extra list; they only
create the admin and the back-office operator from passwords you set
yourself, and the built-in list still applies to those.

## Monitoring your instance

Your users find out first when the server is down, and they cannot tell an
outage from a problem on their side. An external monitor tells you instead, and
a status page tells them.

### What the health checks report

The server answers two health checks on the same address and port as the app,
for example `https://inventario.example.com/readyz`. It also serves them on the
probe port, `3334` by default (`--probe-addr`), which can stay off the public
network.

- `/healthz` answers `200` with `{"status":"alive"}` while the process serves
  HTTP. It checks nothing else.
- `/readyz` checks the database and the Redis connections the server uses for
  revoked sessions, rate limits and CSRF tokens, one after the other within 5
  seconds in total. It answers `200` with `"status":"ready"` when all of them
  respond, and `503` with `"status":"not_ready"` when one does not. The
  `checks` object lists `database` and `redis` as `ok` (with the latency),
  `error`, or `skipped` when the server uses no Redis. The cause of a failure
  goes to the server log, not into the response.

Watch `/readyz`: it fails when the server is unreachable and also when it runs
but cannot reach its database, which is the outage your users notice.

### Watch it from outside

Run the monitor outside the network the server runs in, so it also catches a
failed proxy, an expired certificate or a lost connection. Any service that
polls an HTTP address and alerts on a non-`200` answer works; both checks
answer `GET` and `HEAD`. Some common choices:

- [Upptime](https://upptime.js.org/) checks the address from GitHub Actions in
  a repository of yours, opens an issue there when it is down, and publishes a
  status page on GitHub Pages.
- [UptimeRobot](https://uptimerobot.com/) and similar hosted services poll the
  address every few minutes, send the alert by email or chat, and can publish a
  status page.
- [Healthchecks.io](https://healthchecks.io/) alerts when a regular ping stops
  arriving. Pair it with a cron job on another machine that pings it only while
  `curl -fsS https://inventario.example.com/readyz` succeeds.
- On Kubernetes, the Helm chart already points the liveness probe at `/healthz`
  and the readiness probe at `/readyz`. They restart a pod or take it out of
  service, but they alert nobody and cannot see the ingress or the network
  outside the cluster. Alerts from inside the cluster are covered in
  [PRODUCTION.md, "Monitoring & alerting"](https://github.com/denisvmedia/inventario/blob/master/PRODUCTION.md#b10-monitoring--alerting--required-go-live-gate).

### Make sure the alert reaches you

Send the alert to a channel you read every day, such as your email, a chat or
your phone. Then test it once: stop the server during a quiet hour, or point
the monitor at a port nothing listens on, and check that the alert arrives. A
path that does not exist is no test: the server answers it with the app's start
page and `200`.

### Show your users the status page

Set the address of the status page and the sign-in screens show a
**Service status** link under the form, which opens the page in a new tab.
Host the status page somewhere other than the Inventario server, or it goes
down together with it.

- Docker Compose: `STATUS_PAGE_URL=https://status.example.com` in `.env`.
- The binary or the image: `--status-page-url` on `inventario run`, or the
  `INVENTARIO_RUN_STATUS_PAGE_URL` variable, or `status_page_url` in the `run`
  section of the config file.
- Helm: `app.statusPageUrl`.

The address must be an absolute `http` or `https` URL without a user name or
password; the server refuses to start with anything else. Leave it empty and no
link is shown.

The link is served by Inventario itself, so it helps when the sign-in page
loads but signing in fails. When the server is down entirely the sign-in page
does not load either, so give your users the status page address directly as
well, for example in the message you send with an invitation.

## Subscription plans

Subscription plans are on hold, so a server hides them unless the operator turns them on: users see no plan badge, no Upgrade link and no plans page, the group settings card shows only what the group holds, and the admin tenant page has no Plan tile. Turning them on only shows those screens again. With Docker Compose, set `ENABLE_PLANS=true` in `.env`; Compose passes it to the server as `INVENTARIO_RUN_ENABLE_PLANS`, which is the variable to set when you run the binary or the image yourself. The binary also takes `--enable-plans` on `inventario run`, and the Helm chart has `features.plans`. No plan limit is applied either way, and the group storage quota and its reminder emails do not depend on it.

## Where to next

With your instance running, the rest of this guide applies just the same as a hosted one:

- [Getting started](../getting-started/) — your first sign-in and a tour of the app
- [Items](../items/) — add and organize what you own
- [Settings & account](../settings-and-account/) — currency, profile, and preferences
- [Troubleshooting](../troubleshooting/) — symptoms and fixes for the things that actually go wrong

Found a bug or have a question? Open an issue on the [GitHub repository](https://github.com/denisvmedia/inventario/issues).
