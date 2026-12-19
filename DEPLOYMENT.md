# Inventario Bare-Metal / systemd Deployment Guide

This guide covers how to deploy and run the Inventario application directly on a
single host (bare metal or VM) under systemd.

> **Kubernetes is the canonical production target.** For a Helm/Kubernetes deploy
> — including the full configuration surface, secret handling, Redis, object
> storage, email, AI vision, ingress/TLS, monitoring, and backups — use the
> [`PRODUCTION.md`](PRODUCTION.md) runbook. The authoritative source of truth for
> every config key and env var is [`helm/inventario/values.yaml`](helm/inventario/values.yaml)
> and the `run` config in `go/cmd/inventario/run/bootstrap/config.go`. This bare-metal
> guide mirrors the same env vars; where it is terser, defer to `PRODUCTION.md`.

## Prerequisites

### System Requirements

- **Operating System**: Linux, macOS, or Windows
- **PostgreSQL**: Version 12 or higher (`memory://` is dev-only — data is lost on restart)
- **Redis**: Recommended. Backs the token blacklist, auth + global rate limiting, CSRF,
  and the email queue. Without it the app uses an in-memory fallback that logs a
  "not suitable for multi-instance" warning and loses that state on restart.
- **Object storage**: `file://` (single host) or S3/R2/GCS/Azure for the upload location
- **SMTP / email provider**: Required for real email (registration, password reset,
  invites, magic-link). The default `stub` provider only logs.
- **Disk Space**: Minimum 1GB for application and initial data storage
- **Memory**: Minimum 512MB RAM (1GB+ recommended)
- **Network**: Access to PostgreSQL database, Redis, and the file storage location

### Required Tools

- PostgreSQL client tools (`psql`, `createdb`)
- OpenSSL (for generating JWT secrets)
- Compiled Inventario binary

## Database Setup

### 1. Create Database and Users

First, create the PostgreSQL database and required users. Connect to PostgreSQL as a superuser:

```bash
# Connect as postgres superuser
psql -U postgres

# Create the database
CREATE DATABASE inventario;

# Create operational user (for running the application)
CREATE USER inventario WITH PASSWORD 'your_secure_password_here';

# Create migration user (for running database migrations)
CREATE USER inventario_migrator WITH PASSWORD 'your_migration_password_here';

# Grant database access
GRANT CONNECT ON DATABASE inventario TO inventario;
GRANT CONNECT ON DATABASE inventario TO inventario_migrator;

# Exit psql
\q
```

### 2. Run Bootstrap Migrations

Bootstrap migrations set up database extensions and roles. Run these with a privileged database user:

```bash
# Apply bootstrap migrations (requires superuser privileges)
./inventario db bootstrap apply \
  --db-dsn="postgres://postgres:password@localhost:5432/inventario?sslmode=disable" \
  --username=inventario \
  --username-for-migrations=inventario_migrator
```

**Note**: Bootstrap migrations are idempotent and can be run multiple times safely.

### 3. Run Schema Migrations

Apply the database schema migrations:

```bash
# Run schema migrations
./inventario db migrate up \
  --db-dsn="postgres://inventario_migrator:migration_password@localhost:5432/inventario?sslmode=disable"
```

### 4. Setup Initial Dataset

Create the initial tenant and admin user:

```bash
# Setup initial dataset with default values
./inventario db migrate data \
  --db-dsn="postgres://inventario_migrator:migration_password@localhost:5432/inventario?sslmode=disable"

# Or with custom values
./inventario db migrate data \
  --db-dsn="postgres://inventario_migrator:migration_password@localhost:5432/inventario?sslmode=disable" \
  --admin-email="admin@yourcompany.com" \
  --admin-password="secure_admin_password" \
  --admin-name="System Administrator" \
  --default-tenant-name="Your Organization"
```

### 5. Create the Back-Office (Platform-Operator) Account

`db migrate data` creates the **tenant** and the tenant **admin** user. The
**back-office / platform-operator** account lives in a separate auth plane and
is created with the `backoffice` CLI (run it on the application host with the
DB DSN available in the environment, e.g. `INVENTARIO_DB_DSN`):

```bash
# Create the operator account (a strong random password is generated if --password is omitted)
./inventario backoffice bootstrap \
  --email="ops@yourcompany.com" \
  --name="Operations"

# Enroll TOTP for the operator (required by default — bootstrap sets --mfa-enforced=true)
./inventario backoffice mfa setup --email="ops@yourcompany.com"
```

Replacing an operator's enrollment (`backoffice mfa setup --force`) or
removing it (`backoffice mfa disable --confirm`) signs the operator out of
the back office everywhere: their back-office refresh tokens are revoked.
When the server keeps its token blacklist in Redis
(`INVENTARIO_RUN_TOKEN_BLACKLIST_REDIS_URL`, read by the commands too, or
their `--token-blacklist-redis-url` flag), the back-office access tokens
the operator holds are refused at once. Without one, an access token the
operator already holds keeps working until it expires, at most 15 minutes.
When the blacklist does not answer, the command still makes the change,
revokes the sessions and exits with an error saying the access tokens were
not stamped.

## Application Configuration

### Environment Variables

Create a production configuration using environment variables:

```bash
# Database configuration (top-level key — NOT under a run/ prefix)
export INVENTARIO_DB_DSN="postgres://inventario:your_secure_password@localhost:5432/inventario?sslmode=disable"

# Server configuration
# The default port is :3333. The run server reads its settings under the
# INVENTARIO_RUN_ prefix; INVENTARIO_ADDR / INVENTARIO_UPLOAD_LOCATION (no prefix)
# are NOT consumed.
export INVENTARIO_RUN_ADDR=":3333"
export INVENTARIO_RUN_UPLOAD_LOCATION="file:///var/lib/inventario/uploads?create_dir=1"
# Used in email links. A tenant with its own domain gets its links on that
# domain instead, with the scheme of this URL and no port or path. With
# INVENTARIO_RUN_TENANT_BASE_DOMAIN set, a tenant without one gets them on its
# subdomain, with the scheme and the port of this URL.
export INVENTARIO_RUN_PUBLIC_URL="https://inventario.example.com"

# Status page of this instance (optional). When set, the sign-in screens show a
# "Service status" link to it. It must be an absolute http or https URL, or the
# server refuses to start. Same as `--status-page-url`. See "External uptime
# monitoring" below.
# export INVENTARIO_RUN_STATUS_PAGE_URL="https://status.example.com"

# Tenant of last resort. The server resolves the tenant from the request Host;
# a host it cannot resolve is refused. Naming a tenant here serves that tenant
# instead, which is what a single-tenant install reachable under an arbitrary
# hostname wants, and what local development against localhost wants. Leave it
# empty on a deployment whose tenants are separated by domain: with it set,
# every unknown host is served this tenant. The server warns at startup when
# it is on.
# export INVENTARIO_RUN_TENANT_CATCH_ALL_SLUG="your-org"

# Subdomain-per-tenant resolution. Set this and `acme.<domain>` resolves the
# tenant whose slug is `acme`; leave it empty and every host is served the
# tenant marked default, which is what a single-tenant install wants. It does
# not gate per-tenant custom domains: a tenant reached by the domain on its own
# row resolves either way. What it adds is the slug scheme, and with it the
# redirect from a slug host to that tenant's own domain.
# export INVENTARIO_RUN_TENANT_BASE_DOMAIN="inventario.example.com"

# Weekly digest schedule. The worker wakes up on the interval below; the send
# window opens on Monday at the given UTC hour and stays open until the week
# ends, so an instance that was down or paused at that hour catches up on its
# next tick instead of skipping the week. At most one digest per user per week
# either way. The digest itself is opt-in: a user has to switch it on per group,
# so changing these does not start mailing anybody who did not ask.
# export INVENTARIO_RUN_WEEKLY_DIGEST_INTERVAL="1h"
# export INVENTARIO_RUN_WEEKLY_DIGEST_SEND_HOUR_UTC="9"

# Subscription plans (#1389). The plans feature is frozen, so the UI hides
# every plan surface by default: the plan badge and Upgrade links, the /plans
# page, the plan part of the group settings card and the plan in the admin
# tenant pages. Nothing enforces plan limits whether this is on or off, and
# storage quotas do not come from plans. Same as `--enable-plans`.
# export INVENTARIO_RUN_ENABLE_PLANS="false"

# Object storage instead of a local directory. A non-AWS S3 endpoint needs
# `endpoint` and `use_path_style=true` alongside `region`; credentials come from
# AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY rather than the URL. See DOCKER.md,
# "S3-compatible storage", and PRODUCTION.md section B4 for the R2 checklist.
# export INVENTARIO_RUN_UPLOAD_LOCATION="s3://inventario?prefix=uploads/&region=auto&endpoint=https://<account-id>.r2.cloudflarestorage.com&use_path_style=true"

# Security configuration (BOTH REQUIRED for production)
# If either is left empty the app auto-generates an ephemeral key at boot and logs
# it — that breaks user sessions / MFA (JWT) and every signed file URL (file signing
# key) across restarts, so set stable values and keep them constant forever.
export INVENTARIO_RUN_JWT_SECRET="$(openssl rand -hex 32)"
export INVENTARIO_RUN_FILE_SIGNING_KEY="$(openssl rand -hex 32)"

# Backup signing key: the app signs each backup with it and imports only a
# backup that it verifies. Left empty, it makes a new key at every start, so a
# backup made before a restart no longer imports. Generate it once with
# `openssl rand -hex 32` (64 hex characters), store it with your other secrets
# and a copy next to your backups, and put that value here; the app refuses to
# start on the placeholder.
export INVENTARIO_RUN_BACKUP_SIGNING_KEY="<64 hex characters, generated once>"

# CORS (the bundled SPA is same-origin; leave empty to deny cross-origin)
export INVENTARIO_RUN_ALLOWED_ORIGINS=""

# Redis (recommended). Wire each Redis-backed feature to your Redis instance;
# without these the app uses single-instance in-memory fallbacks.
export INVENTARIO_RUN_TOKEN_BLACKLIST_REDIS_URL="redis://localhost:6379/0"
export INVENTARIO_RUN_AUTH_RATE_LIMIT_REDIS_URL="redis://localhost:6379/0"
export INVENTARIO_RUN_GLOBAL_RATE_LIMIT_REDIS_URL="redis://localhost:6379/0"
export INVENTARIO_RUN_CSRF_REDIS_URL="redis://localhost:6379/0"
export INVENTARIO_RUN_EMAIL_QUEUE_REDIS_URL="redis://localhost:6379/0"

# Email provider (default "stub" only logs; use "smtp" for real delivery)
export INVENTARIO_RUN_EMAIL_PROVIDER="smtp"
export INVENTARIO_RUN_EMAIL_FROM="no-reply@example.com"
export INVENTARIO_RUN_SMTP_HOST="smtp.example.com"
export INVENTARIO_RUN_SMTP_PORT="587"
export INVENTARIO_RUN_SMTP_USERNAME="smtp-user"
export INVENTARIO_RUN_SMTP_PASSWORD="smtp-password"
export INVENTARIO_RUN_SMTP_USE_TLS="true"

# Worker configuration (optional)
export INVENTARIO_RUN_MAX_CONCURRENT_EXPORTS="3"
export INVENTARIO_RUN_MAX_CONCURRENT_IMPORTS="1"

# Thumbnail generation configuration (optional). Each user runs up to
# INVENTARIO_RUN_THUMBNAIL_MAX_CONCURRENT_PER_USER thumbnail jobs at once.
# Each job decodes and resizes one image, so lower it on a host with little
# CPU; across all users, a worker takes up to --thumbnail-batch-size jobs
# (10 by default) per batch. A job holds its concurrency slot until its run
# ends; the thumbnail cleanup removes the slot of a run that died once the
# slot is twice --detached-thumbnail-job-timeout old, and at least 70 seconds
# older than that timeout (4 minutes by default).
export INVENTARIO_RUN_THUMBNAIL_MAX_CONCURRENT_PER_USER="5"
export INVENTARIO_RUN_THUMBNAIL_RATE_LIMIT_PER_MINUTE="50"

# Timezone (optional)
export TZ="UTC"
```

### Configuration File (Alternative)

Instead of environment variables, you can put the settings in a `config.yaml`
file. `inventario` reads it from the user config directory:
`$XDG_CONFIG_HOME/inventario/config.yaml` on Linux (usually
`~/.config/inventario/config.yaml`) and
`~/Library/Application Support/inventario/config.yaml` on macOS.
`inventario init-config` writes a commented sample there.

Keys are written with underscores. Most keys under `run` are the
`inventario run` flag name with dashes replaced by underscores
(`--upload-location` is `upload_location`), and their environment variable is
`INVENTARIO_RUN_` followed by the key in upper case (`upload_location` is
`INVENTARIO_RUN_UPLOAD_LOCATION`; the top-level `db_dsn` is
`INVENTARIO_DB_DSN`). A key written with dashes is ignored without a warning,
and the setting keeps its default.
Environment variables override the file, and flags override both.

A value in the file wins over the default, also when it is `false`, `0` or an
empty string, and it means what the same value in the environment variable
means: `smtp_use_tls: false` turns TLS off, `weekly_digest_send_hour_utc: 0`
sends the digest at midnight UTC. A key with no value (`smtp_port:`) keeps the
default. A value that cannot be parsed, such as `smtp_port: "abc"`, or a key
written twice stops every `inventario` command with an error that names the
key; so does an environment variable that cannot be parsed, such as
`INVENTARIO_RUN_SMTP_PORT=abc`. An environment variable set to an empty string
counts as unset for a number, a true/false or a duration setting, and for
`backup_signing_key`, so the file value or the default applies; for another
text setting it is a value and replaces the value in the file with an empty
one. Help and shell completion still work.

```yaml
# db_dsn is a top-level key (not nested under a "database:" key).
db_dsn: "postgres://inventario:your_secure_password@localhost:5432/inventario?sslmode=disable"

run:
  addr: ":3333"
  upload_location: "file:///var/lib/inventario/uploads?create_dir=1"
  public_url: "https://inventario.example.com"
  jwt_secret: "your-secure-32-byte-secret-here"
  file_signing_key: "your-secure-32-byte-file-signing-key-here"
  backup_signing_key: "your-64-hex-character-backup-signing-key"
  allowed_origins: ""
  token_blacklist_redis_url: "redis://localhost:6379/0"
  csrf_redis_url: "redis://localhost:6379/0"
  email_provider: "smtp"
  email_from: "no-reply@example.com"
  smtp_host: "smtp.example.com"
  smtp_port: 587
  smtp_username: "smtp-user"
  smtp_use_tls: true
  max_concurrent_exports: 3
  max_concurrent_imports: 1
  thumbnail_max_concurrent_per_user: 5
  thumbnail_rate_limit_per_minute: 50
```

The settings of other commands are in sections of their own. The name of
such a section is one top-level key with dots in it, such as
`backoffice.bootstrap` for `inventario backoffice bootstrap` and
`migrate.data` for `inventario db migrate data`, and its environment
variables start with `INVENTARIO_` and the section name in upper case, with
underscores for the dots (`INVENTARIO_BACKOFFICE_BOOTSTRAP_EMAIL`). The same
section written as nested keys (`backoffice:` with `bootstrap:` under it) is
an error that stops the command.

```yaml
backoffice.bootstrap:
  email: "ops@example.com"
  name: "Platform Operator"
```

### Security Considerations

1. **JWT Secret & File Signing Key**: Both are required in production. Generate
   each as a secure 32+ byte value and keep them constant across restarts:
   ```bash
   openssl rand -hex 32   # INVENTARIO_RUN_JWT_SECRET
   openssl rand -hex 32   # INVENTARIO_RUN_FILE_SIGNING_KEY
   ```
   Leaving either empty makes the app auto-generate an ephemeral key at boot:
   rotating the JWT secret invalidates all sessions and MFA enrollments, and a
   changing file signing key breaks every outstanding signed download URL.

2. **Backup Signing Key**: The app signs each backup with
   `INVENTARIO_RUN_BACKUP_SIGNING_KEY` and imports or restores only a backup
   that this key verifies. Set it to 64 hex characters (`openssl rand -hex 32`)
   before anyone relies on backups, keep it, and store a copy next to your
   backups: a backup imports only on a server with the same key. Left empty,
   the app makes a new key at every start and prints it to stderr as
   `INVENTARIO_RUN_BACKUP_SIGNING_KEY=...`; to keep the backups made since the
   last start, set the key printed then. A malformed value stops the app at
   startup rather than replacing the key.

3. **Database Passwords**: Use strong, unique passwords for database users

4. **File Permissions**: Ensure upload directory has appropriate permissions:
   ```bash
   sudo mkdir -p /var/lib/inventario/uploads
   sudo chown inventario:inventario /var/lib/inventario/uploads
   sudo chmod 755 /var/lib/inventario/uploads
   ```

5. **Network Security**: Configure firewall rules to restrict database access

6. **SSL/TLS**: Use SSL connections to PostgreSQL in production:
   ```
   postgres://user:pass@host:5432/db?sslmode=require
   ```

## Running the Application

### Direct Execution

```bash
# Run with environment variables
./inventario run

# Or with command line flags
./inventario run \
  --addr=":3333" \
  --db-dsn="postgres://inventario:password@localhost:5432/inventario?sslmode=disable" \
  --upload-location="file:///var/lib/inventario/uploads?create_dir=1"
```

### Systemd Service (Linux)

Create a systemd service file at `/etc/systemd/system/inventario.service`:

```ini
[Unit]
Description=Inventario Personal Inventory Service
After=network.target postgresql.service
Requires=postgresql.service

[Service]
Type=simple
User=inventario
Group=inventario
WorkingDirectory=/opt/inventario
ExecStart=/opt/inventario/inventario run
Restart=always
RestartSec=5

# Environment variables
Environment=INVENTARIO_DB_DSN=postgres://inventario:password@localhost:5432/inventario?sslmode=disable
Environment=INVENTARIO_RUN_ADDR=:3333
Environment=INVENTARIO_RUN_UPLOAD_LOCATION=file:///var/lib/inventario/uploads?create_dir=1
Environment=INVENTARIO_RUN_JWT_SECRET=your-secure-32-byte-secret-here
Environment=INVENTARIO_RUN_FILE_SIGNING_KEY=your-secure-32-byte-file-signing-key-here
Environment=INVENTARIO_RUN_BACKUP_SIGNING_KEY=your-64-hex-character-backup-signing-key

# Security settings
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=/var/lib/inventario

[Install]
WantedBy=multi-user.target
```

Enable and start the service:

```bash
sudo systemctl daemon-reload
sudo systemctl enable inventario
sudo systemctl start inventario
sudo systemctl status inventario
```

## Verification

### Health Check

Once the application is running, verify it's working:

```bash
# Check liveness endpoint (the process serves HTTP; checks nothing else)
curl http://localhost:3333/healthz

# Check readiness endpoint (DB/Redis dependencies reachable; 503 when not)
curl http://localhost:3333/readyz

# Check web interface
curl http://localhost:3333/
```

### External uptime monitoring

Point a monitor outside your network at `https://<your host>/readyz`, so that
an outage of the server, its database, the proxy or the network raises an
alert. Upptime, UptimeRobot, Healthchecks.io and similar services all work, and
most of them can publish a status page. Set `INVENTARIO_RUN_STATUS_PAGE_URL` to
that page and the sign-in screens link to it. The user guide covers what each
endpoint reports and how to set this up:
[Self-hosting, "Monitoring your instance"](https://denisvmedia.github.io/inventario/edge/self-hosting/#monitoring-your-instance).

### Database Connection

Verify database connectivity:

```bash
# Check migration status
./inventario db status \
  --db-dsn="postgres://inventario:password@localhost:5432/inventario?sslmode=disable"
```

### Log Monitoring

Monitor application logs:

```bash
# For systemd service
sudo journalctl -u inventario -f

# For direct execution
./inventario run 2>&1 | tee /var/log/inventario.log
```

### Observability

Prometheus metrics are **always on** at `/metrics` — on the API HTTP port (`3333`) and, in split deployments, on each worker's probe port (`3334`). No flag is required to expose them.

```bash
# Scrape metrics from a running instance
curl http://localhost:3333/metrics
```

- **Local / docker-compose:** a ready-to-run Prometheus + Grafana stack lives at [`deploy/monitoring/`](deploy/monitoring/README.md) (`docker compose --profile monitoring up -d`).
- **Kubernetes:** the Helm chart can emit `prometheus.io/*` pod annotations (operator-less discovery) or a ServiceMonitor (Prometheus Operator). Both default off — see [`helm/inventario/README.md`](helm/inventario/README.md) → "Metrics & scraping".

## Maintenance

### Database Backups

Regular database backups are essential:

```bash
# Create backup
pg_dump -U inventario -h localhost inventario > inventario_backup_$(date +%Y%m%d_%H%M%S).sql

# Restore from backup
psql -U inventario -h localhost inventario < inventario_backup_20240101_120000.sql
```

### Application Updates

When updating the application:

1. Stop the service
2. Backup the database
3. Replace the binary
4. Run any new migrations
5. Start the service

```bash
sudo systemctl stop inventario
# Replace binary and run migrations if needed
./inventario db migrate up --db-dsn="postgres://inventario_migrator:password@localhost:5432/inventario"
sudo systemctl start inventario
```

### Multi-Factor Authentication (MFA)

Inventario supports time-based one-time passwords (TOTP, RFC 6238) as a
second authentication factor. The feature is enabled out of the box —
users opt in from `Settings → Privacy & Security`.

**Operational notes:**

- **Secret storage:** TOTP secrets are stored encrypted-at-rest in the
  `user_mfa_secrets` table. Encryption keys are derived from `JWT_SECRET`
  via HKDF, so rotating `JWT_SECRET` will render every existing MFA
  enrollment unreadable. If you rotate the JWT secret, plan to reset
  every enrolled user's MFA (see "User recovery" below) and notify them
  to re-enroll. Sessions are likewise invalidated by the rotation.
- **Backup codes:** Each user receives 10 single-use backup codes at
  enrollment, stored as bcrypt hashes. Once consumed they cannot be
  recovered; users regenerate them from the same Settings page.
- **Login history:** Failed second-factor attempts surface as
  `bad_mfa` rows in `login_events`; step-1 password successes that
  required MFA surface as `mfa_required`. Operator-driven resets land
  as `mfa_admin_reset`.

**User recovery (lost authenticator):**

The supported v1 recovery flow is "contact support, the operator
clears your enrollment, you re-enroll." Run on the application host:

```bash
# Preview the reset (no changes)
./inventario users mfa-reset alex@example.com --dry-run

# Perform the reset (prompts for confirmation)
./inventario users mfa-reset alex@example.com

# Or skip the prompt (automation)
./inventario users mfa-reset alex@example.com --force
```

The user keeps their password — they just stop being challenged for a
second factor on next sign-in, and can re-enable MFA from Settings.

The reset also signs the user out everywhere, as turning MFA off in
Settings does: their refresh tokens and personal API tokens are revoked.
When the server keeps its token blacklist in Redis
(`INVENTARIO_RUN_TOKEN_BLACKLIST_REDIS_URL`, read by the command too, or
its `--token-blacklist-redis-url` flag), the access tokens the user holds
are refused at once. Without one, the server's blacklist is in its own
memory, which the command cannot reach, and an access token the user
already holds keeps working until it expires, at most 15 minutes (30 for
an administrator's impersonation session of the user). When the blacklist
does not answer, the reset still goes through and the command exits with
an error saying the access tokens were not stamped.

## Troubleshooting

### Common Issues

1. **Database Connection Failed**: Check DSN format and user permissions
2. **Permission Denied on Upload Directory**: Verify directory ownership and permissions
3. **JWT Token Issues**: Ensure JWT secret is set and consistent across restarts
4. **Migration Failures**: Check database user permissions and run bootstrap migrations first

### Logs and Debugging

Two knobs, both read from the environment at startup:

```bash
export INVENTARIO_LOG_FORMAT=json   # text (default) or json
export INVENTARIO_LOG_LEVEL=debug   # debug, info (default), warn, error
./inventario run
```

`INVENTARIO_LOG_LEVEL` also takes the offset form slog understands — `debug+2`,
`info-4` — for verbosity between the named levels. A value that is not a level
name is reported on stderr and the server starts at info rather than refusing
to boot.

Debug is genuinely verbose: it includes a line per registry read. Turn it on to
answer a question, not as a standing setting.

Every API response carries an `X-Request-ID` header, and the lines the server
logs while handling that request carry the same value as `request_id` (the
access log prints it in brackets at the start of the line). To find the lines
of one failed request, take the header from the browser's network panel and
search the log for it. An `X-Request-ID` set by a proxy in front of the server
is kept when it is at most 128 characters of letters, digits and `-_.:/+=`;
otherwise the server generates its own. The
[logging guideline](devdocs/logging.md) has the details.

For more detailed troubleshooting, check the application logs and PostgreSQL logs.
