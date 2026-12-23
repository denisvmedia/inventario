#!/usr/bin/env bash
# Run only against an isolated runner with an in-memory database.
set -euo pipefail
binary="$(realpath "${1:?Inventario binary path required}")"
root="$(mktemp -d)"
pid=""
log="${INVENTARIO_SMOKE_SERVER_LOG:-$root/server.log}"
cleanup() {
  if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi
  rm -rf "$root"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
export INVENTARIO_RUN_MEMORY_TENANT_SLUG=test-org INVENTARIO_RUN_MEMORY_TENANT_REGISTRATION_MODE=open
# The admin app signs in as one of the seeded operators.
export INVENTARIO_SEED_BACKOFFICE_FIXTURE=true
export INVENTARIO_RUN_AUTH_RATE_LIMIT_DISABLED=true INVENTARIO_RUN_GLOBAL_RATE_LIMIT_DISABLED=true
"$binary" run --db-dsn memory:// --addr 127.0.0.1:33450 --probe-addr 127.0.0.1:33451 \
  --enable-seed-endpoint --upload-location "file://$root/uploads?create_dir=1" > "$log" 2>&1 &
pid=$!
for _ in $(seq 1 60); do
  if curl --silent --fail http://127.0.0.1:33451/readyz -o /dev/null; then break; fi
  if ! kill -0 "$pid" 2>/dev/null; then cat "$log" >&2; exit 1; fi
  sleep 1
done
curl --silent --fail --request POST http://127.0.0.1:33450/api/v1/seed -o /dev/null
test -z "${INVENTARIO_SMOKE_READY:-}" || touch "$INVENTARIO_SMOKE_READY"
wait "$pid"
