# Inventario - Your Personal Inventory

[![Go Test](https://github.com/denisvmedia/inventario/actions/workflows/go-test.yml/badge.svg?branch=master)](https://github.com/denisvmedia/inventario/actions/workflows/go-test.yml)
[![Go Lint](https://github.com/denisvmedia/inventario/actions/workflows/go-lint.yml/badge.svg?branch=master)](https://github.com/denisvmedia/inventario/actions/workflows/go-lint.yml)
[![Frontend Test](https://github.com/denisvmedia/inventario/actions/workflows/frontend-test.yml/badge.svg?branch=master)](https://github.com/denisvmedia/inventario/actions/workflows/frontend-test.yml)
[![Release](https://img.shields.io/github/v/release/denisvmedia/inventario?sort=semver)](https://github.com/denisvmedia/inventario/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Welcome to Inventario - the ultimate app for managing and organizing your personal inventory.

Note, the project is still under development.

## Quick Start

**Want to get started immediately?** See the [Quick Start Guide](QUICKSTART.md) for step-by-step instructions to run Inventario with Docker Compose in under 5 minutes.

```bash
git clone https://github.com/denisvmedia/inventario.git
cd inventario
docker-compose up -d
# Open http://localhost:3333
# Login with credentials from .env.example: admin@example.com / Change-Me-Admin-1
```

> The default compose leaves `JWT_SECRET`, `FILE_SIGNING_KEY` and
> `BACKUP_SIGNING_KEY` unset, so the backend auto-generates an ephemeral random
> key on each start — fine for local dev only. Without a fixed
> `BACKUP_SIGNING_KEY`, a backup made before a restart no longer imports. For
> any real or network-exposed deployment, set all three to your own secrets
> (`openssl rand -hex 32`).

**Going to production on Kubernetes?** Follow the [Production Release & Deployment Runbook](PRODUCTION.md) — a step-by-step checklist that cuts a release and deploys to any Kubernetes distribution (k3s, GKE, DigitalOcean DOKS).

## Future Features

- **Inventory Management**: Easily create, update, and delete items in your inventory. Add essential details such as item name, description, location, purchase date, and more.

- **Categorization and Tags**: Categorize your items into different areas, such as rooms in your house, storage units, or any custom locations you prefer. Assign tags to items for easy filtering and organization.

- **Commodity Tracking**: Track the status of your items, including whether they are in use, sold, lost, disposed of, or written off. Monitor the purchase and registration dates, as well as any comments or additional information.

- **Price and Currency Management**: Keep track of the original and current prices of your items. Inventario supports multiple currencies, allowing you to monitor the value of your inventory in your preferred currency.

- **Attachments and Documentation**: Attach images, manuals, invoices, and other important documents to your items for easy reference and documentation.

- **User-friendly Interface**: Inventario offers a clean and intuitive interface that makes managing your inventory a breeze. The app is designed with a focus on simplicity and efficiency, ensuring that you can easily navigate and access all the necessary features.

- **Locations and Areas**: Organize your items into locations and areas to create a structured inventory. Define custom locations such as rooms, storage spaces, or any other relevant categories that suit your needs.

- **Secure File Access**: Advanced signed URL system for secure file downloads without exposing authentication tokens. Files are protected with time-limited, tamper-proof URLs that automatically expire.

## Building and Running

Inventario is a Go application with a frontend built using web technologies. The following instructions will help you set up and run the application on your system.

## Database Support

Inventario supports multiple database backends:

- **Memory**: In-memory database (default, data is lost when the application is restarted)
- **PostgreSQL**: Full-featured SQL database (recommended for production use)

You can specify the database to use with the `--db-dsn` flag when running the application:

```bash
# Memory database (default)
./inventario run --db-dsn memory://

# PostgreSQL database
./inventario run --db-dsn postgres://username:password@localhost:5432/inventario
```

For PostgreSQL, you need to create the database before running the application:

```bash
# Create the database
createdb inventario

# Or using psql
psql -c "CREATE DATABASE inventario;"
```

The application will automatically create the necessary tables and indexes when it starts.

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
and applied with `./inventario db migrate up`. See [AGENTS.md](AGENTS.md) for the
migration workflow.

Dry run mode is especially useful for:
- Testing configurations before applying to production
- Reviewing changes in CI/CD pipelines
- Learning what operations each command performs
- Debugging schema generation issues

## CLI Commands

Inventario provides comprehensive command-line tools for system administration and initial setup.

### User and Tenant Management

Complete CRUD (Create, Read, Update, Delete) operations for users and tenants:

#### Tenant Management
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
[the admin runbook](devdocs/admin-runbook.md#11-managing-tenants-1037).

#### User Management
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
# items, files, places or exports, created a group nobody else is in, or are
# the only owner of a group that has other members)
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

#### System Administrators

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
See the [System Admin Operations Runbook](devdocs/admin-runbook.md) for
bootstrapping the first admin, audit-log inspection, lockout recovery, and
the [admin threat model](devdocs/security/admin-threat-model.md).

#### Background Worker Control (#1308)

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
[System Admin Operations Runbook §7](devdocs/admin-runbook.md) for the
canonical worker types, the equivalent admin REST API, and the
`inventario_worker_paused` metric.

#### Failed Background Jobs (#1307)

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
[System Admin Operations Runbook §10](devdocs/admin-runbook.md) for the job
types, what a retry does for each, the admin REST API and the
`inventario_jobs_dead_lettered_total` and `inventario_jobs_dead_letter_depth`
metrics.

#### Command Options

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

### Database Management

```bash
# Run database migrations
./inventario db migrate up --db-dsn postgres://user:pass@localhost/db

# Initialize configuration
./inventario init-config

# Start the web server
./inventario run --db-dsn postgres://user:pass@localhost/db
```

### Prerequisites

- **Go**: Version 1.26 or higher
- **Node.js and npm**: Managed via [mise](https://mise.jdx.dev/), with versions
  pinned in [`mise.toml`](mise.toml)
- **Git**: For cloning the repository

The root `mise.toml` applies to `frontend/`, `e2e/` and `docs/site/`.
The commands below use `mise exec --` to select the pinned tools. For automatic
selection in interactive shells, follow the
[shell setup instructions in CONTRIBUTING.md](CONTRIBUTING.md#prerequisites).

### macOS

1. **Install prerequisites**:
   ```bash
   # Install Homebrew if not already installed
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

   # Install Go
   brew install go

   # Install mise (Node.js and npm version manager)
   brew install mise
   ```

2. **Clone and build the application**:
   ```bash
   git clone git@github.com:denisvmedia/inventario.git
   cd inventario
   mise trust
   mise install
   mise exec -- make all
   ```

3. **Run the application** (`--enable-seed-endpoint` mounts the public
   `/api/v1/seed` route used by the next step — it is OFF by default and
   must stay off in production):
   ```bash
   cd bin && ./inventario run --enable-seed-endpoint
   ```

4. **Seed the database** (optional, for development):
   ```bash
   curl -X POST http://localhost:3333/api/v1/seed
   ```

5. **Access the application**:
   Open your browser and navigate to http://localhost:3333/

### Linux

1. **Install prerequisites**:
   ```bash
   # Install Go (Ubuntu/Debian example)
   sudo apt update
   sudo apt install golang-go

   # Install mise (Node.js and npm version manager)
   curl -fsSL https://mise.run | sh
   export PATH="$HOME/.local/bin:$PATH"
   ```

2. **Clone and build the application**:
   ```bash
   git clone git@github.com:denisvmedia/inventario.git
   cd inventario
   mise trust
   mise install
   mise exec -- make all
   ```

3. **Run the application** (`--enable-seed-endpoint` mounts the public
   `/api/v1/seed` route used by the next step — it is OFF by default and
   must stay off in production):
   ```bash
   cd bin && ./inventario run --enable-seed-endpoint
   ```

4. **Seed the database** (optional, for development):
   ```bash
   curl -X POST http://localhost:3333/api/v1/seed
   ```

5. **Access the application**:
   Open your browser and navigate to http://localhost:3333/

### Windows

1. **Install prerequisites**:
   - Install Go from [golang.org](https://golang.org/dl/)
   - Install Git from [git-scm.com](https://git-scm.com/download/win)
   - Install mise using one of the following methods:
     - [Official installer](https://mise.jdx.dev/installing-mise.html#windows)
     - Using Scoop: `scoop install mise`
     - Using winget: `winget install jdx.mise`
   - Install Make separately and use Git Bash or WSL for the build commands
     below; the Makefile requires a POSIX shell.

2. **Clone and build the application**:
   ```bash
   git clone git@github.com:denisvmedia/inventario.git
   cd inventario
   mise trust
   mise install
   mise exec -- make all
   ```

3. **Run the application** (`--enable-seed-endpoint` mounts the public
   `/api/v1/seed` route used by the next step — it is OFF by default and
   must stay off in production):
   ```powershell
   cd bin
   .\inventario.exe run --enable-seed-endpoint
   ```

4. **Seed the database** (optional, for development):
   ```powershell
   Invoke-RestMethod -Method POST -Uri "http://localhost:3333/api/v1/seed"
   ```
   or using curl if installed:
   ```
   curl -X POST http://localhost:3333/api/v1/seed
   ```

5. **Access the application**:
   Open your browser and navigate to http://localhost:3333/

## Testing

### Unit Tests

Run the unit test suite:

```bash
cd go
go test ./...
```

### Integration Tests

For integration tests with PostgreSQL:

```bash
export POSTGRES_TEST_DSN="postgres://user:password@localhost:5432/test_db?sslmode=disable"
cd go && go test ./...
```

Integration tests gate on the `POSTGRES_TEST_DSN` environment variable: when it
is unset, the relevant tests call `t.Skip`. There is no build tag to enable them.

### CLI Workflow Integration Test

A comprehensive integration test validates the complete workflow from fresh database setup through CLI operations to API access:

```bash
# Set PostgreSQL DSN
export POSTGRES_TEST_DSN="postgres://user:password@localhost:5432/test_db?sslmode=disable"

# Run the CLI workflow integration test
cd go
go test ./integration/ -run TestCLIWorkflowIntegration -v

# Or use the provided scripts
./scripts/run-integration-tests.sh  # Linux/macOS
.\scripts\run-integration-tests.ps1  # Windows PowerShell
```

This test validates:
- Fresh database setup with bootstrap and migrations
- CLI tenant and user creation commands
- Authentication flow (login failure/success)
- API access with JWT tokens
- Complete end-to-end workflow for CI/CD pipelines

## Documentation

- [Changelog](CHANGELOG.md) - What changed in each release, newest first
- [API reference](https://denisvmedia.github.io/inventario/edge/api/) - The HTTP API, generated from the shipped OpenAPI spec
- [User Guide](https://denisvmedia.github.io/inventario/) - End-user documentation: items, locations, files & photos, warranties, reports, backups, and sharing
- [Production Release & Deployment Runbook](PRODUCTION.md) - Cut a release and deploy to Kubernetes (k3s/GKE/DOKS), distribution-agnostic
- [Production Deployment (bare-metal / systemd)](DEPLOYMENT.md) - Single-host install without Kubernetes
- [Disaster Recovery Runbook](devdocs/disaster-recovery.md) - RPO/RTO, the restore drill to run before go-live, and what to do on the day
- [Email Deliverability Runbook](devdocs/email-deliverability.md) - SPF/DKIM/DMARC for the sending domain, and how to check that verification and invite mail lands
- [System Admin Operations Runbook](devdocs/admin-runbook.md) - Bootstrapping system admins, audit-log inspection, lockout recovery
- [Admin Section Threat Model](devdocs/security/admin-threat-model.md) - Security model for the cross-tenant admin surface
- [Logging Guideline](devdocs/logging.md) - Log levels, field names, what never goes into a log, and request ids

## Security

See [SECURITY.md](SECURITY.md) for the security policy and how to report a vulnerability.

## Getting help

See [SUPPORT.md](SUPPORT.md) for where to ask and what to include so the answer
is useful. Contributions are welcome — [CONTRIBUTING.md](CONTRIBUTING.md) covers
the workflow, and everyone taking part is expected to follow the
[Code of Conduct](CODE_OF_CONDUCT.md).

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for how to set up your environment and submit changes.

## License
This module is licensed under the MIT License. See the [LICENSE](LICENSE) file for details. You are free to use, modify, and distribute this software in accordance with the terms of the license.

## Author

[Denis Voytyuk](https://github.com/denisvmedia)
