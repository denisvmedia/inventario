#!/bin/bash
# generate-migration.sh — Generate a timestamped migration pair using a
# short-lived Docker PostgreSQL container.
#
# Usage:
#   ./scripts/generate-migration.sh [migration-name]
#
# Examples:
#   ./scripts/generate-migration.sh                          # name defaults to "migration"
#   ./scripts/generate-migration.sh add_email_verifications
#
# Prerequisites: docker, go
#
# The script:
#   1. Spins up a fresh postgres container on a Docker-assigned random host port
#   2. Builds inventool from source
#   3. Runs bootstrap to create required roles and extensions
#   4. Applies all existing migrations (so the generator can diff)
#   5. Runs "inventool db migrations generate" to create the UP/DOWN files.
#      Each file with a statement states `-- +ptah lock_timeout=` and
#      `-- +ptah statement_timeout=`; inventool adds them where Ptah leaves
#      them out, except in a file that runs outside a transaction
#      (go/schema/migrations/generator/timeouts.go)
#   6. Refreshes ptah.sum so the new pair is covered by the integrity file
#   7. Removes the container on exit (even on error)

set -euo pipefail

MIGRATION_NAME="${1:-migration}"

# ---------------------------------------------------------------------------
# Paths (all relative to the repository root)
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
GO_DIR="${REPO_ROOT}/go"
BIN_DIR="${REPO_ROOT}/bin"
INVENTOOL="${BIN_DIR}/inventool"
MODELS_DIR="${GO_DIR}/models"
MIGRATIONS_DIR="${GO_DIR}/schema/migrations/_sqldata"

# ---------------------------------------------------------------------------
# Ephemeral Postgres settings
# ---------------------------------------------------------------------------
CONTAINER_NAME="inventario-migrate-gen-$$"
POSTGRES_USER=inventario_gen
POSTGRES_PASSWORD=inventario_gen_pw
POSTGRES_DB=inventario_gen
# POSTGRES_PORT and DSN are populated after the container starts (Docker
# assigns a free host port automatically — see step 1).

# ---------------------------------------------------------------------------
# Cleanup — runs on EXIT so the container is always removed
# ---------------------------------------------------------------------------
cleanup() {
    echo ""
    echo "🧹  Removing temporary container ${CONTAINER_NAME}..."
    docker rm -f "${CONTAINER_NAME}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

# ---------------------------------------------------------------------------
# 1. Start postgres
# ---------------------------------------------------------------------------
echo "🐘  Starting temporary PostgreSQL container..."
docker run -d \
    --name  "${CONTAINER_NAME}" \
    -e      POSTGRES_USER="${POSTGRES_USER}" \
    -e      POSTGRES_PASSWORD="${POSTGRES_PASSWORD}" \
    -e      POSTGRES_DB="${POSTGRES_DB}" \
    -p      "127.0.0.1::5432" \
    postgres:17-alpine \
    >/dev/null

# Read the host port Docker assigned to container port 5432/tcp.
# - Binding to 127.0.0.1 above keeps the random port off other interfaces.
# - The `with ... end` template produces empty output if the port mapping is
#   missing rather than the literal "<no value>" Docker emits otherwise.
# - `|| true` keeps `set -e` from killing the script before our explicit
#   non-empty check below runs (e.g. if `docker inspect` itself errors).
POSTGRES_PORT="$(docker inspect \
    --format='{{with index .NetworkSettings.Ports "5432/tcp"}}{{(index . 0).HostPort}}{{end}}' \
    "${CONTAINER_NAME}" 2>/dev/null || true)"
if [ -z "${POSTGRES_PORT}" ]; then
    echo "❌  Failed to determine host port for ${CONTAINER_NAME}"
    exit 1
fi
DSN="postgres://${POSTGRES_USER}:${POSTGRES_PASSWORD}@localhost:${POSTGRES_PORT}/${POSTGRES_DB}?sslmode=disable"
echo "🔌  PostgreSQL listening on host port ${POSTGRES_PORT}"

# ---------------------------------------------------------------------------
# 2. Wait for postgres to accept connections
# ---------------------------------------------------------------------------
echo "⏳  Waiting for PostgreSQL to be ready..."
for i in $(seq 1 30); do
    if docker exec "${CONTAINER_NAME}" \
            pg_isready -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" \
            >/dev/null 2>&1; then
        echo "✅  PostgreSQL is ready"
        break
    fi
    if [ "${i}" -eq 30 ]; then
        echo "❌  Timed out waiting for PostgreSQL to start"
        exit 1
    fi
    sleep 1
done

# ---------------------------------------------------------------------------
# 3. Build inventool
# ---------------------------------------------------------------------------
echo ""
echo "🔨  Building inventool..."
mkdir -p "${BIN_DIR}"
(cd "${GO_DIR}/cmd/inventool" && go build -o "${INVENTOOL}" .)
echo "✅  inventool built: ${INVENTOOL}"

# ---------------------------------------------------------------------------
# 4. Bootstrap — creates the roles the migrations reference (inventario_app,
#    inventario_background_worker, inventario_migrator, etc.)
# ---------------------------------------------------------------------------
echo ""
echo "🔧  Running bootstrap (creating required roles/extensions)..."
"${INVENTOOL}" db bootstrap apply \
    --db-dsn="${DSN}" \
    --username="${POSTGRES_USER}"
echo "✅  Bootstrap complete"

# ---------------------------------------------------------------------------
# 5. Apply existing migrations so the generator has something to diff against
# ---------------------------------------------------------------------------
echo ""
echo "📦  Applying existing migrations..."
"${INVENTOOL}" db migrations up --db-dsn="${DSN}"
echo "✅  Existing migrations applied"

# ---------------------------------------------------------------------------
# 6. Generate the new migration
# ---------------------------------------------------------------------------
echo ""
echo "✨  Generating migration: ${MIGRATION_NAME}"
"${INVENTOOL}" db migrations generate "${MIGRATION_NAME}" \
    --db-dsn="${DSN}" \
    --go-entities-dir="${MODELS_DIR}" \
    --migrations-dir="${MIGRATIONS_DIR}"

# ---------------------------------------------------------------------------
# 7. Refresh the migration directory's integrity file
# ---------------------------------------------------------------------------
# inventool writes the .up.sql/.down.sql pair but does not touch ptah.sum, so
# the new files would be reported as "added (not in ptah.sum)" by every Ptah
# verb that verifies the directory. The CLI version is read from go.mod so the
# hash always comes from the same Ptah the library code is built against, and
# `go run pkg@version` resolves outside the main module, so this adds nothing
# to go.mod/go.sum.
echo ""
echo "🔏  Refreshing ptah.sum..."
PTAH_VERSION="$(cd "${GO_DIR}" && go list -m -f '{{.Version}}' ptah.run)"
(cd "${GO_DIR}" && go run "ptah.run/cmd/ptah@${PTAH_VERSION}" migrations hash --dir "${MIGRATIONS_DIR}")

echo ""
echo "🎉  Done! Check ${MIGRATIONS_DIR} for the new files."

