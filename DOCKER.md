# Docker Setup for Inventario

This document describes how to run Inventario using Docker and Docker Compose with PostgreSQL.

## Quick Start

1. **Copy the environment file**:
   ```bash
   cp .env.example .env
   ```

   > `JWT_SECRET`, `FILE_SIGNING_KEY` and `BACKUP_SIGNING_KEY` are left unset
   > by default, so the backend auto-generates an ephemeral random key on each
   > start — fine for local dev only. Without a fixed `BACKUP_SIGNING_KEY`, a
   > backup made before a restart no longer imports. For any real or
   > network-exposed deployment, set all three in `.env` to your own secrets
   > (`openssl rand -hex 32`).

2. **Start the services**:
   ```bash
   docker-compose up -d
   ```

3. **Access the application**:
   Open your browser and navigate to http://localhost:3333

4. **Seed the database** (optional):

   The compose stack seeds automatically: the `inventario-init-data` service
   boots a throwaway server with the seed route enabled and POSTs `/seed`
   when `SEED_DATABASE=true` (the default in `.env.example`). The long-running
   `inventario` service deliberately does NOT expose `/api/v1/seed` — that
   route runs a privileged, RLS-bypassing operation and is off by default
   (#2039). To re-seed manually, set `SEED_DATABASE=true` and recreate the
   `inventario-init-data` service rather than curling the app service.

## Configuration

### Environment Variables

The application can be configured using environment variables in the `.env` file:

| Variable | Default | Description |
|----------|---------|-------------|
| `POSTGRES_DB` | `inventario` | PostgreSQL database name |
| `POSTGRES_USER` | `inventario` | PostgreSQL username |
| `POSTGRES_PASSWORD` | `inventario_password` | PostgreSQL password |
| `POSTGRES_PORT` | `5432` | PostgreSQL port (host mapping) |
| `INVENTARIO_PORT` | `3333` | Inventario application port (host mapping) |
| `INVENTARIO_UPLOAD_LOCATION` | `file:///app/uploads?create_dir=1` | Upload storage location |
| `TZ` | `UTC` | Timezone |

> The `run` server reads its settings under the `INVENTARIO_RUN_` prefix. The
> `.env` file only fills in `docker-compose.yaml`, so a variable in it reaches
> the server only when `docker-compose.yaml` passes it on:
> `INVENTARIO_UPLOAD_LOCATION` reaches it as `INVENTARIO_RUN_UPLOAD_LOCATION`.
> The server listens on `:3333` inside the container; `INVENTARIO_PORT` changes
> the port on the host.

### Data Persistence

Data is stored in the `.docker` directory:

- **PostgreSQL data**: `.docker/postgresql/`
- **Uploaded files**: `.docker/inventario/uploads/`
- **Init/seed state**: `.docker/init-state/` (mounted into the `inventario-init-data` service at `/app/state`)

These directories are automatically created when you start the services.

## Docker Commands

### Build and Start Services
```bash
# Build and start all services
docker-compose up -d

# Build and start with logs
docker-compose up --build

# Start only specific service
docker-compose up -d postgres
```

### View Logs
```bash
# View all logs
docker-compose logs

# View logs for specific service
docker-compose logs inventario
docker-compose logs postgres

# Follow logs
docker-compose logs -f inventario
```

### Stop and Remove Services
```bash
# Stop services
docker-compose stop

# Stop and remove containers
docker-compose down

# Stop, remove containers and volumes
docker-compose down -v
```

### Database Operations
```bash
# Connect to PostgreSQL
docker-compose exec postgres psql -U inventario -d inventario

# Create database backup
docker-compose exec postgres pg_dump -U inventario inventario > backup.sql

# Restore database backup
docker-compose exec -T postgres psql -U inventario -d inventario < backup.sql
```

### Application Operations
```bash
# Execute commands in the application container
# (the binary is on PATH at /usr/local/bin/inventario; WORKDIR is /app)
docker-compose exec inventario inventario --help

# Seed the database (handled automatically by the inventario-init-data
# service; the long-running inventario service does NOT expose /api/v1/seed —
# it is off by default, #2039). Re-seed by recreating inventario-init-data
# with SEED_DATABASE=true.

# Run database migrations
docker-compose exec inventario inventario db migrate up
```

## Development

### Building the Image Locally
```bash
# Build the Docker image
docker build -t inventario:latest .

# Build with specific tag
docker build -t inventario:dev .
```

### Using Custom Configuration
Create a `docker-compose.override.yml` file for development-specific settings:

```yaml
services:
  inventario:
    environment:
      # Output format: text (default) or json.
      INVENTARIO_LOG_FORMAT: json
      # Threshold: debug, info (default), warn, error. Debug includes a line
      # per registry read, so it is for answering a question, not for leaving on.
      INVENTARIO_LOG_LEVEL: info
    volumes:
      - ./custom-config:/app/config
```

## Troubleshooting

### Common Issues

1. **Port already in use**:
   Change the port mapping in `.env`:
   ```
   INVENTARIO_PORT=8080
   POSTGRES_PORT=5433
   ```

2. **Permission issues with volumes**:
   The inventario container runs as uid 1001, but the `postgres:17-alpine` image
   runs as uid 70. Each bind-mounted subdirectory needs the matching owner:
   ```bash
   sudo chown -R 1001:1001 .docker/inventario .docker/init-state
   sudo chown -R 70:70 .docker/postgresql
   ```
   A blanket `chown -R 1001:1001 .docker/` will leave postgres unable to read
   its own data files (`could not open file "global/pg_filenode.map": Permission denied`).

3. **Database connection issues**:
   Check if PostgreSQL is healthy:
   ```bash
   docker-compose ps
   docker-compose logs postgres
   ```

4. **Application won't start**:
   Check application logs:
   ```bash
   docker-compose logs inventario
   ```

### Health Checks

Both services include health checks:

- **PostgreSQL**: Checks if the database accepts connections
- **Inventario**: Checks if the API responds to requests

View health status:
```bash
docker-compose ps
```

## Monitoring (optional)

Inventario exposes Prometheus metrics at `/metrics` (API port `3333`). A self-contained Prometheus + Grafana stack for local development ships under [`deploy/monitoring/`](deploy/monitoring/README.md) and is wired into this compose project behind a profile:

```bash
docker compose --profile monitoring up -d
```

See [`deploy/monitoring/README.md`](deploy/monitoring/README.md) for the dashboards, scrape config, and access URLs.

## Production Deployment

For production deployment, consider:

1. **Use external PostgreSQL**: Set `INVENTARIO_DB_DSN` to point to your production database
2. **Use cloud storage**: Set `INVENTARIO_RUN_UPLOAD_LOCATION` to S3, GCS, or Azure Blob
3. **Enable HTTPS**: Use a reverse proxy like nginx or Traefik, and set `INVENTARIO_RUN_TRUSTED_PROXIES` to its address (or its Docker network's subnet); nginx must also send `proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;` and `proxy_set_header X-Forwarded-Proto $scheme;`. Otherwise every user shares the proxy's sign-in rate limit and the audit log records the proxy's address. The server reads `X-Forwarded-Proto`, which decides the `Secure` cookie flag and HSTS, only from a listed proxy; with the list empty, any peer's `X-Forwarded-Proto: https` still counts
4. **Set strong passwords**: Generate secure passwords for database access
5. **Regular backups**: Implement automated database and file backups
6. **Resource limits**: Add resource constraints to docker-compose.yaml

Example production override:
```yaml
services:
  inventario:
    environment:
      INVENTARIO_DB_DSN: "postgres://user:pass@prod-db:5432/inventario"
      INVENTARIO_RUN_UPLOAD_LOCATION: "s3://my-bucket/uploads?region=us-east-1"
    deploy:
      resources:
        limits:
          memory: 512M
          cpus: '0.5'
```

### S3-compatible storage (R2, MinIO, Backblaze, Wasabi)

The `s3://` location is not AWS-only. A non-AWS endpoint needs three more query
parameters, because `region` alone tells the SDK nothing about where to send
the request:

```text
s3://<bucket>?prefix=uploads/&region=auto&endpoint=https://<host>&use_path_style=true
```

- `endpoint` — the provider's S3 API host. For Cloudflare R2 that is
  `https://<account-id>.r2.cloudflarestorage.com`.
- `region` — `auto` for R2; whatever the provider names otherwise. It is part
  of the request signature, so it has to be set even where it means nothing.
- `use_path_style=true` — addresses the bucket as `<endpoint>/<bucket>/<key>`
  instead of `<bucket>.<endpoint>/<key>`. R2 accepts both, but a provider that
  does not publish per-bucket DNS (MinIO, for one) fails to resolve the
  virtual-hosted form, so path style is the portable choice.
- `disable_https=true` — only for a plain-HTTP endpoint such as a local MinIO.

Credentials come from the environment, not the URL:
`AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`. For R2 these are the access
key id and secret of an R2 API token with Object Read & Write.

```yaml
services:
  inventario:
    environment:
      INVENTARIO_RUN_UPLOAD_LOCATION: "s3://inventario?prefix=uploads/&region=auto&endpoint=https://<account-id>.r2.cloudflarestorage.com&use_path_style=true"
      AWS_ACCESS_KEY_ID: "<r2-access-key-id>"
      AWS_SECRET_ACCESS_KEY: "<r2-secret-access-key>"
```

Downloads do not depend on the provider being able to presign. Inventario's
signed URL is its own: an HMAC over the path, file id, user and expiry that
points back at `/api/v1/files/download/...`, and the handler streams the object
out of the bucket. Any backend that can serve a plain read works, and the
object store itself never needs to be reachable from the browser.

See [`PRODUCTION.md`](PRODUCTION.md) for the R2 checklist, including the
`aws-sdk-go-v2` checksum settings some accounts need.
