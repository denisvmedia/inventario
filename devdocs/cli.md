# Inventario CLI reference

The `inventario` binary runs the server and administers it. This page covers
the commands an operator uses: databases, tenants, users, system
administrators, background workers and failed jobs. `inventario <command>
--help` lists every flag of a command. For a first install, follow
[DEPLOYMENT.md](../DEPLOYMENT.md) or [PRODUCTION.md](../PRODUCTION.md), which
run these commands in order.

## Database Support

Inventario supports two database backends:

- **Memory**: an in-memory database, the default. Data is lost when the
  application stops, so use it only for development and tests.
- **PostgreSQL**: the database for any real use.

Pass the database with `--db-dsn` (or `INVENTARIO_DB_DSN`):

```bash
# Memory database (default)
./inventario run --db-dsn memory://

# PostgreSQL database
./inventario run --db-dsn postgres://username:password@localhost:5432/inventario
```

The server does not create or migrate tables. Prepare a PostgreSQL database
first, in the order [DEPLOYMENT.md, "Database Setup"](../DEPLOYMENT.md#database-setup)
describes: create the database and its users, then run
`inventario db bootstrap apply`, `inventario db migrate up` and
`inventario db migrate data`. On PostgreSQL, `inventario run` refuses to start
while the schema is behind the binary; run `inventario db migrate up` with the
new binary first.

## Dry Run Mode

Inventario supports dry run mode for all database operations, allowing you to preview changes before they are executed:

```bash
# Preview database migrations without executing them
./inventario db migrate up --db-dsn postgres://user:pass@localhost/db --dry-run

# Create tenants and users for initial setup
./inventario tenants create --name="My Organization" --slug="my-org" --dry-run
./inventario users create --email="admin@example.com" --tenant="my-org" --dry-run
```

Schema migrations are generated from the Go model annotations (Ptah is an
external module — `github.com/stokaro/ptah`) via `scripts/generate-migration.sh`
and applied with `./inventario db migrate up`. See [AGENTS.md](../AGENTS.md) for the
migration workflow.

Dry run mode is especially useful for:
- Testing configurations before applying to production
- Reviewing changes in CI/CD pipelines
- Learning what operations each command performs
- Debugging schema generation issues

## User and Tenant Management

Create, list, inspect, update and delete tenants and users:

### Tenant Management
```bash
# Create a tenant (organization)
./inventario tenants create --name="Acme Corporation" --slug="acme" --domain="acme.com"

# Create a tenant interactively (similar to Linux adduser)
./inventario tenants create

# List all tenants
./inventario tenants list

# List active tenants only
./inventario tenants list --status=active

# Search tenants
./inventario tenants list --search=acme

# Get detailed tenant information
./inventario tenants get acme

# Update tenant registration mode (open, approval, closed)
./inventario tenants update acme --registration-mode=approval

# Give a tenant its own domain. Point that name at the server and it resolves
# this tenant; a lowercase hostname with no scheme and no port is required,
# because it is matched against the request Host exactly. Links in the mail
# sent for this tenant then point at this domain. See PRODUCTION.md,
# "Hostnames and tenants".
./inventario tenants update acme --domain=inventory.acme.com

# Remove the tenant's domain
./inventario tenants update acme --domain=

# Delete tenant with confirmation (type the tenant's slug to confirm)
./inventario tenants delete acme

# Preview operations without making changes
./inventario tenants create --dry-run --name="Test Org"
./inventario tenants delete acme --dry-run
```

A back-office `platform_admin` can do the same in the browser: create, edit,
suspend, reactivate and delete tenants. Suspending a tenant signs its users
out and keeps them out until it is reactivated; a status change made with
`tenants update` does the same. `tenants update` writes only the fields you
pass, so a change made to another field in the meantime stays. The rules are in
[the admin runbook](admin-runbook.md#11-managing-tenants-1037).

### User Management
```bash
# Create a user
./inventario users create --email="admin@acme.com" --tenant="acme"

# Create a user interactively with secure password input
./inventario users create

# List all users
./inventario users list

# List users in specific tenant
./inventario users list --tenant=acme

# List active users only
./inventario users list --active=true

# Search users
./inventario users list --search=john

# Get detailed user information
./inventario users get admin@acme.com

# Update a user (only the flags you pass are changed)
./inventario users update admin@acme.com --name="New Name"
./inventario users update admin@acme.com --active=false      # block / deactivate
./inventario users update admin@acme.com --password          # prompts securely
./inventario users update new@acme.com --tenant=acme --upload-location=s3://bucket   # move to another tenant

# Remove a user's second factor (lost authenticator); signs them out everywhere
./inventario users mfa-reset admin@acme.com

# Delete user with confirmation (refused, changing nothing, while they own
# items, files, places or exports, are the only member of a group, or are the
# only owner of a group that has other members; the error names the group: add
# another owner to it, or, if nobody else is in it, delete it in the back
# office and wait until the group purge worker has removed it)
./inventario users delete admin@acme.com

# Preview operations without making changes
./inventario users create --dry-run --email="test@example.com" --tenant="acme"
./inventario users update admin@acme.com --name="New Name" --dry-run
./inventario users delete admin@acme.com --dry-run
```

> **Note:** `users update` changes user-row fields only (email, name, active
> status, tenant, password). To grant platform-wide system-admin privileges,
> use `admin grant-system-admin` (see
> [System Administrators](#system-administrators) below) — that privilege is
> not a user-row field.

> **Deactivating a user, setting their password or resetting their second
> factor:** `users update --active=false`, `users update --password` and
> `users mfa-reset` revoke the user's sessions and personal API tokens. A
> deactivated user's access tokens are refused at once. After `--password`
> or `mfa-reset`, the access tokens the user holds are refused at once too
> when the server keeps its token blacklist in Redis: the commands stamp
> the user in the blacklist the server's `--token-blacklist-redis-url`
> setting names (`INVENTARIO_RUN_TOKEN_BLACKLIST_REDIS_URL` or
> `run.token_blacklist_redis_url`), or in the one their own
> `--token-blacklist-redis-url` flag names. Without a Redis blacklist the
> server keeps it in its own memory, which the commands cannot reach, and
> an access token the user already holds keeps working until it expires,
> at most 15 minutes (30 for an administrator's impersonation session of
> the user). When the blacklist does not answer, the command still makes
> the change and ends the sessions, then exits with an error saying the
> access tokens were not stamped. A status change away from active made
> with `tenants update` stamps the tenant's users the same way. A stamp
> carries the time of the host the command runs on, so that host's clock
> has to agree with the servers'; the commands print a warning to stderr
> when it differs from the clock of the blacklist's Redis by more than a
> second.

> **Moving a user to another tenant:** `--tenant` moves only a user who
> belongs to no group and owns or authored nothing in their tenant, typically
> an account created in the wrong tenant. Otherwise the command refuses and
> lists what blocks the move (for example "member of 2 groups, 14 items, 3
> files"), and nothing changes. The target tenant must be active and must
> have no user with the same email. `--dry-run` runs the same checks, the
> photo storage included. A move signs
> the user out everywhere (sessions and API tokens are deleted) and stamps
> the user in the server's Redis token blacklist as `--password` does, so the
> access tokens they hold are refused at once; without one, such a token
> works until it expires. It keeps
> their password, second factor, linked sign-in accounts, language and other
> settings. The profile photo is copied into the new tenant's storage, so pass
> `--upload-location` (or `INVENTARIO_USERS_UPDATE_UPLOAD_LOCATION`) with the
> server's upload location. Moving a user together with their content is not
> supported.

> **Deleting a user** also deletes their profile photo from storage, so pass
> `--upload-location` (or `INVENTARIO_USERS_DELETE_UPLOAD_LOCATION`) with the
> server's upload location, as for a move.

**Important**: User and tenant commands only work with PostgreSQL databases. Memory databases are not supported for persistent operations.

### System Administrators

System administrators are platform operators with cross-tenant privileges
(access to the `/api/v1/admin/*` API and the `/admin/*` UI). The privilege
is stored in the dedicated `system_admin_grants` table (#1784) — a user
is an admin iff they have a row there — and is structurally separate
from any field on the `users` row. In production, the `admin` command
group is the only mutation path; the table has no authenticated HTTP
write surface. (The debug `/api/v1/seed` endpoint can also mint a grant
via the seed-fixture flow, but only when `INVENTARIO_SEED_SYSTEM_ADMIN_FIXTURE`
is set — that opt-in is off by default and never enabled in production
deployments. The e2e harness uses it; nothing else does.)

```bash
# Grant platform-wide system-admin to a user
./inventario admin grant-system-admin --email="admin@acme.com"

# Revoke system-admin (refuses to revoke the last remaining admin)
./inventario admin revoke-system-admin --email="admin@acme.com"

# Revoke even if it would leave zero admins (deliberate decommission)
./inventario admin revoke-system-admin --email="admin@acme.com" --allow-zero

# List current system administrators
./inventario admin list-system-admins
```

These commands require a PostgreSQL DSN (`--db-dsn` or `INVENTARIO_DB_DSN`).
See the [System Admin Operations Runbook](admin-runbook.md) for
bootstrapping the first admin, audit-log inspection, lockout recovery, and
the [admin threat model](security/admin-threat-model.md).

### Background Worker Control (#1308)

Soft-pause / resume Inventario's polling background workers without a
restart. Pausing keeps a worker's run loop ticking but stops it claiming
new work; in-flight jobs finish, the state persists in the database, and
every replica is coordinated via the shared `worker_control` table.

```bash
# Pause a worker (optionally record a reason)
./inventario workers pause --type export --reason "maintenance window"

# Resume it
./inventario workers resume --type export

# Show the pause state of every worker
./inventario workers status
```

These commands require a PostgreSQL DSN (the pause state must persist in
a database shared with the worker process; `memory://` is rejected). This
is distinct from `run workers`, which *starts* the worker process. See the
[System Admin Operations Runbook §7](admin-runbook.md) for the
canonical worker types, the equivalent admin REST API, and the
`inventario_worker_paused` metric.

### Failed Background Jobs (#1307)

List, retry and discard the background jobs that failed for good, across
every tenant. A discarded job keeps its row and its error; it only leaves
the failed list.

```bash
# List the failed jobs nobody retried or discarded, newest first
./inventario jobs failed list --type export --tenant acme

# Put a job back in its queue
./inventario jobs failed retry --type thumbnail <job-id>

# Discard a job (restores and currency migrations can only be discarded)
./inventario jobs failed discard --type restore <job-id>
```

These commands require a PostgreSQL DSN. See the
[System Admin Operations Runbook §10](admin-runbook.md) for the job
types, what a retry does for each, the admin REST API and the
`inventario_jobs_dead_lettered_total` and `inventario_jobs_dead_letter_depth`
metrics.

### Command Options

**Tenant Commands:**
- `create`: Create new tenants with validation and auto-generated slugs
- `list`: List tenants with filtering by status, search, and pagination
- `get`: Get detailed tenant information including user count
- `update`: Update tenant properties with validation
- `delete`: Delete tenants with confirmation and impact assessment

**User Commands:**
- `create`: Create new users with secure password input and validation
- `list`: List users with filtering by tenant, active status, and search
- `get`: Get detailed user information including tenant details
- `update`: Update user-row fields (email, name, active status, tenant, password); only the flags you pass are changed
- `delete`: Delete users with confirmation prompts

**Common Flags:**
- `--dry-run`: Preview operations without making changes
- `--interactive`: Enable guided prompts for all fields
- `--no-interactive`: Disable interactive prompts (use flags only)
- `--output`: Output format (table, json) for list and get commands
- `--force`: Skip confirmation prompts for delete operations

**Filtering and Pagination:**
- `--limit`: Maximum number of results (default: 50)
- `--offset`: Number of results to skip (default: 0)
- `--search`: Search by name, slug, or email
- `--status`: Filter by status (tenants: active, suspended, inactive)
- `--active`: Filter by active status (users: true, false)
- `--tenant`: Filter by tenant (users only)

## Server and Database Commands

```bash
# Run database migrations
./inventario db migrate up --db-dsn postgres://user:pass@localhost/db

# Initialize configuration
./inventario init-config

# Start the web server
./inventario run --db-dsn postgres://user:pass@localhost/db
```
