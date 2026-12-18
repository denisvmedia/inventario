---
title: Troubleshooting
description: Symptoms and fixes for the things that actually go wrong, on your own server or on someone else's.
---

The problems below are the ones people hit first. Each starts with what you
see, not with what is wrong, because the symptom is the only part you have
when you arrive.

If you run the server yourself, the log is worth reading before anything else:
configuration mistakes almost always name the setting they are about.

```bash
docker compose logs inventario                       # Docker Compose
kubectl -n <namespace> logs deploy/<release>-inventario   # Kubernetes
```

To find the lines of one failed request, open the browser's developer tools,
find the request in the Network tab and copy its `X-Request-ID` response
header. The lines the server logged for that request carry the same value as
`request_id`, so searching the log for it finds them.

## Sign-in and email

### The verification email never arrived

In order of how often each is the cause:

1. **The server is not sending mail at all.** The default email provider is a
   stub that accepts every message and delivers none. It exists so a
   development instance needs no mail server, and it is the single most common
   reason mail "does not arrive" on a fresh install. Ask whoever runs the
   server whether a real provider is configured.
2. **It went to spam.** Check the spam folder before assuming it was never
   sent. Then check it for the next one too — it is not a one-off.
3. **The sending domain is not authenticated.** Operators: publish SPF, DKIM
   and DMARC for the `email.from` domain. The
   [deliverability runbook](https://github.com/denisvmedia/inventario/blob/master/devdocs/email-deliverability.md)
   walks through it and shows how to read the headers of a test message.

A password-reset or invitation mail that does not arrive has the same three
causes in the same order.

To get a new verification link, sign in with your email and password. The
sign-in page says that the account is not active and offers **Send a new
verification link**; the page it opens has your address filled in, and
**Send link** sends the new link. The page answers the same way for every
address, so it does not say whether an account waits for its confirmation.
Signing up and asking for a new link share a limit of three requests an hour
from one IP address (over IPv6, from one network); after that, the page asks
you to try again in an hour.

### The verification link says it is invalid or expired

A verification link is valid for 24 hours, and a new link replaces the ones
sent before it. Within those 24 hours, a link that already confirmed your
address says so when you open it again; after that it reports an invalid link
like any other old one. So try signing in first.

If sign-in says that the account is not active, choose **Request new link** on
the page the link opened, enter the address you signed up with and choose
**Send link**. Open the link from the newest email.

### The link confirmed my address, but I cannot sign in

Confirming the address activates an account only when that was the last step.
If an administrator deactivated your account, or the server approves new
accounts by hand, the page confirms the address and says that an administrator
has to activate the account. Ask the server's administrator.

### A new account never confirmed its email address

Operators: on a server that accepts sign-ups without approval, a new account
stays inactive until its owner opens the link in the verification email. In
the back office, the tenant's **Users** tab and the user's page show such an
account as **Waiting for email confirmation**, not **Blocked**, and the
**Inactive only** filter lists both. On the user's page,
**Activate without confirmation** lets the person sign in without the link,
and **Block user** keeps the account inactive even if they open the link
later. `inventario users get` and `inventario users list` show the same state
as **Awaits Email Confirmation**.

### Sign-in works, then immediately signs me out

Usually the server is behind a proxy that is not forwarding
`X-Forwarded-Proto: https`. Session cookies are marked `Secure`, the browser
declines to store them over what looks like plain HTTP, and the next request
arrives unauthenticated. Operators: enable the header on your ingress
controller or reverse proxy.

### Sign-in refuses me with a rate-limit message after one or two tries

Sign-in allows 5 attempts per 15 minutes from one address, and successful
sign-ins count. Over IPv6 the limit applies to the whole network your address
belongs to (its first 64 bits, usually one home or office), so several devices
there share it. When the server has not been told which proxy sits in front of
it, it sees every request as coming from the proxy, so all users share those 5
attempts and a few people signing in close together use them up for everyone.
**Active sessions** then shows the same IP address on every device. Wait 15
minutes and sign in again.

Operators: set `app.trustedProxies` in the Helm chart, or
`INVENTARIO_RUN_TRUSTED_PROXIES`, to the address range of your ingress
controller or reverse proxy. The
[production guide](https://github.com/denisvmedia/inventario/blob/master/PRODUCTION.md#b8-ingress--tls)
says what to set for k3s and other ingress controllers, and how to check it.

### I was signed out and sign-in says my Inventario site is suspended

The sign-in page says "The Inventario site this account belongs to is
suspended". The server's operator has suspended the tenant your account belongs
to. While it is suspended, everyone in it is signed out, and nobody can sign in,
use an API token or download a personal data export. Inventario sends no
reminder, storage, weekly digest or export emails while it is suspended. Your
items and files are kept. Ask the server's administrator; once they reactivate
the tenant, sign in again and create new API tokens, because the suspension
revoked the old ones. Reminders that are still due are sent after the
reactivation.

An operator also suspends a tenant when they delete it: the tenant stays
suspended until the deletion finishes, and then the accounts in it are gone.

Operators: suspend, reactivate and delete tenants in the back office, on the
tenant's page; the
[admin runbook](https://github.com/denisvmedia/inventario/blob/master/devdocs/admin-runbook.md)
describes the rules.

### Signing in with Google, GitHub or single sign-on brings me back to the sign-in page

The sign-in page then shows a message that says why:

- **"This server isn't accepting new accounts."** No Inventario account uses
  that provider account or its email address yet, so the sign-in would have
  created one, and this server does not accept new sign-ups. Provider
  sign-in works for accounts that already exist. If you were invited, open the
  invite link and sign up with your email and a password; you can link the
  provider afterwards in
  [Preferences → Privacy & security](../settings-and-account/#connected-accounts).
- **"Your account has been created. You can sign in once an administrator
  approves it."** This server approves new accounts by hand. Your account and
  the provider link already exist. Once an administrator activates the
  account, the same button signs you in.
- **"This account is disabled or still waiting for an administrator's
  approval."** Ask the server's administrator.
- **"Your sign-in provider hasn't verified this email address."** Verify the
  address in your account settings at the provider and try again.
- **"Your sign-in provider returned a profile Inventario can't use."** Sign
  up with your email and a password instead.
- **"This account belongs to a different Inventario site."** Open the
  address you signed up on and sign in there.
- **"Sign-in with *name* failed."** Inventario could not reach the single
  sign-on provider. Operators: the log says why; see
  [Sign-in providers](../sign-in-providers/#your-own-openid-connect-provider).

Operators: sign-ups through Google, GitHub or single sign-on follow the same
registration mode as the sign-up form. In `closed` mode they are refused, in `approval` mode the
new account stays inactive until an administrator activates it, and in `open`
mode it is active at once (the provider has already verified the email
address). Set the mode with `inventario tenants update <tenant>
--registration-mode=open|approval|closed`.

### The app does not load, or sign-in fails although your details are right

The server may be down rather than anything on your side. If the sign-in page
shows **Service status** under the form, open it: it leads to the page where
the server's operator reports whether the server is up. Not every server has
one; without it, ask the server's administrator. When the sign-in page itself
does not load, the server or the network in front of it is down, and only its
administrator can fix that.

Operators: [Self-hosting, "Monitoring your instance"](../self-hosting/#monitoring-your-instance)
shows how to get an alert when the server is down and how to add the
**Service status** link.

## Adding and editing items

### "Fill with AI" is not offered, or says AI scanning is not available

AI scanning works only when your group has an AI provider: the group's own,
the organization's own, or the server's. Each scan costs money, so none is set
up by default, and a group administrator can also turn scanning off for the
group. Without a provider, the item form opens on its fields and says that AI
scanning is not available.

When the organization lets groups choose, a group administrator or owner can
add the group's own provider (see
[Choose the group's AI scanning](../groups-and-sharing/#choose-the-groups-ai-scanning)).
Otherwise ask the server's administrator.

Operators: set `aivision.provider` to `anthropic` or `openai` and supply the
matching key, or give an organization its own providers on its **AI** tab in
the back office. `mock` gives a deterministic canned result with no network
call, which is useful for trying the flow out.

### The AI scan says I have been rate-limited

Scans are capped per user and per hour to bound the cost. The cap counts the
scans of the last hour, so it frees up as they age;
fill the form by hand in the meantime. Nothing is lost — the manual form has
every field the scan would have filled.

### A file upload fails

There is a size cap on uploads (1 GB by default, and your operator may have
lowered it). A file over the cap is refused rather than truncated.

If the file is comfortably under the cap and the upload still fails, the usual
cause is a proxy in front of the server with its own, smaller limit —
nginx defaults to 1 MB. Operators: raise
`nginx.ingress.kubernetes.io/proxy-body-size` or your proxy's equivalent to
match the application's cap.

## Backups and restore

### The restore did not do what I expected

Restore has three strategies, and they differ in the part that matters:

- **Merge add** adds what is new and keeps the existing records as they are.
- **Merge update** adds what is new and updates the existing records in place.
  Both leave everything else alone.
- **Full replace** wipes the destination scope first. Everything: items with
  no area, files attached to a location or an area, standalone files, and the
  Trash. Then it restores from the backup.

Full replace is the right choice when you want the backup to become the truth,
and the wrong one when you meant to add to what is there.

**Dry run is on by default — leave it on the first time.** It produces the same
step-by-step report the real run would, changes nothing, and is the only way
to find out what "full replace" means for your data before it means it. Read
the report, then turn dry run off.

See [Backup & restore](../backup-and-restore/) for the whole flow.

### A restored file will not download

The archive carries the file metadata and the bytes separately. If the bytes
were missing from the original storage when the backup was taken, the restore
recreates a row pointing at nothing. The restore log flags these; it is worth
reading rather than skimming.

## Running your own server

### Pods will not start: ImagePullBackOff

The image tag the chart resolves does not exist. Check the chart's
`appVersion` against the [published releases](https://github.com/denisvmedia/inventario/releases),
or pass the tag explicitly:

```bash
helm upgrade --install inventario ./helm/inventario \
  -n inventario -f values-prod.yaml --set image.tag=vX.Y.Z
```

### The container starts and exits, complaining about the admin password

The initial admin password goes through the same
[rules](../getting-started/#create-your-account) as any other when the setup
creates the admin: 8 to 256 characters, and not a common password, the word
"inventario", the admin's email or name, or a simple pattern. A password that
fails them stops the setup before the first user exists, which reads as a
container that will not boot; the log names the rule. Once the admin exists,
the setup does not change its password and checks only the length of the
configured one.

### The server stops at start: "cannot read the password blocklist file"

The [extra list of refused passwords](../self-hosting/#refuse-more-passwords)
is set, and the server cannot open or read the file it names. Check the path
inside the container, that the file is mounted and readable, and, for a name
ending in `.gz`, that the file is gzip. Remove the setting to run with the
built-in list only.

### The server refuses the database URL: "has an @ after the host"

A character that a URL reserves in the database password cuts the URL short.
In `postgres://app:12/secret@db/inventario` the `/` ends the host part, and
the rest of the password becomes the database name. The server and every
`inventario db` command refuse such a URL before they connect.

Percent-encode `/`, `?` and `#` in the password of `--db-dsn`
(`INVENTARIO_DB_DSN`) as `%2F`, `%3F` and `%23`. The URL above becomes
`postgres://app:12%2Fsecret@db/inventario`. Encoding only the `@` does not
help: the host part still ends at the `/`. A literal `@` in the database
name or in a query value is written as `%40`.

### Everything works, then every restart loses the data

The server fell back to the in-memory database. That backend exists for trying
things out and forgets everything when the process stops.

It happens when the database URL is not set under the name the binary reads:
`--db-dsn` or `INVENTARIO_DB_DSN`, with no `RUN_` in the name, unlike most
server settings. Without either the server uses `memory://`. The startup log
shows the `db_dsn` the server opened. With Docker Compose you don't set it
yourself:
[`docker-compose.yaml`](https://github.com/denisvmedia/inventario/blob/master/docker-compose.yaml)
builds `INVENTARIO_DB_DSN` from the `POSTGRES_*` values in `.env`.

### A migration failed and the deploy is stuck

Read the migration log first: the error usually names the statement. Four
specific cases:

- **A missing PostgreSQL extension.** `pg_trgm` backs the search indexes and
  is created by `inventario db bootstrap`, not by the migration chain. Skipping
  bootstrap, or running it as a role without the rights, leaves the chain to
  fail on it. The migrator checks up front and names the extension.
- **A migration recorded as dirty.** A previous attempt failed in a
  migration, and the migrator will not retry it on its own: the same error
  would come back, or the schema may be between two states. This one needs a
  human to fix the cause and reconcile the schema against the migration file;
  retrying will not clear it. `inventario db migrate up` exits with status 3,
  and the deploy stops instead of retrying. A migration that fails on a
  conflict with another session (a deadlock, a serialization failure, or a
  lock it waited for too long) is not left dirty: its transaction rolls back,
  the migrator forgets the attempt, and the deploy's next try runs the
  migration again.
- **A migration history the release does not match.** The database records
  migrations the release cannot account for: a newer release migrated it but
  one of this release's migrations is missing, an applied migration's file
  changed, or the database and the release disagree on the order. The error
  names the migration, `inventario db migrate up` exits with status 4, and the
  deploy stops instead of retrying, because a retry gets the same answer.
  Deploy the release whose migrations the database records, or restore the
  backup taken before the upgrade.
- **File attachments still in the old columns.** v0.2.x kept each file's
  attachment in columns of the `files` table, and v0.3.0 moves them to their
  own table when it starts. v0.4.0 drops those columns, so
  its migrator stops before it changes anything while a file still has a
  value there, and says how many. This happens when the server skipped
  v0.3.0, or left it before the move finished. Run v0.3.0 until the move is
  done, then upgrade again;
  [PRODUCTION.md](https://github.com/denisvmedia/inventario/blob/master/PRODUCTION.md)
  ("Upgrading from v0.3.x") has the query that tells you when it is.

The [chart README](https://github.com/denisvmedia/inventario/blob/master/helm/inventario/README.md#database-migrations)
covers what runs when, how to preview pending migrations before you deploy,
and why rolling a schema back is rarely the right move.

### Log warns about an in-memory blacklist or rate limiter

You are running more than one replica without Redis, so each replica keeps its
own state: a token revoked on one is still accepted by another until it
expires. Configure Redis, or run a single replica.

## Still stuck

[SUPPORT.md](https://github.com/denisvmedia/inventario/blob/master/SUPPORT.md)
says where to ask and what to include so the answer is useful — briefly: which
install path, which version, and the server log around the failure, with
secrets removed.
