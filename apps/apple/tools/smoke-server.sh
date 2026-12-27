#!/usr/bin/env bash
# Runs an Inventario server for tests, with seeded data and everything in memory, until it is stopped.
# Every start is a new server, and nothing is left after it.
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: tools/smoke-server.sh [--port PORT] [--log FILE] [--ready FILE] BINARY

  BINARY         an Inventario server, such as the one that tools/released-server.sh prints
  --port PORT    the port on 127.0.0.1, 33460 without this option. The port after it is used, too, so two
                 servers need numbers that are at least 2 apart.
  --log FILE     where the server writes its log. Without it the log is lost, except when the start fails.
  --ready FILE   an empty file that appears when the server is seeded and can be used

The accounts and the data are those of go/debug/seeddata.
USAGE
}

port=33460 log="" ready="" binary=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --port) port="${2:-}"; shift ;;
    --log) log="${2:-}"; shift ;;
    --ready) ready="${2:-}"; shift ;;
    --help | -h) usage; exit 0 ;;
    -*) usage >&2; exit 2 ;;
    *) binary="$1" ;;
  esac
  # There is nothing left to shift when the value of the last option is missing.
  shift || { usage >&2; exit 2; }
done
[[ -n "$binary" && "$port" =~ ^[0-9]+$ ]] || { usage >&2; exit 2; }
[[ -x "$binary" ]] || { echo "$binary is not a program." >&2; exit 1; }

root="$(mktemp -d)"
log="${log:-$root/server.log}"
pid=""
cleanup() {
  # The signal of Ctrl-C can come twice: from the terminal, and from test.sh.
  trap '' INT TERM HUP
  if [[ -n "$pid" ]]; then
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  fi
  rm -rf "$root"
  if [[ -n "$ready" ]]; then rm -f "$ready"; fi
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

give_up() {
  echo "$1" >&2
  tail -n 50 "$log" >&2
  exit 1
}

# Another server on the port would answer in the place of this one.
for used in "$port" "$((port + 1))"; do
  if nc -z 127.0.0.1 "$used" 2>/dev/null; then
    echo "The port $used is in use. Choose another one with --port." >&2
    exit 1
  fi
done

export INVENTARIO_RUN_MEMORY_TENANT_SLUG=test-org INVENTARIO_RUN_MEMORY_TENANT_REGISTRATION_MODE=open
# The operators of the admin app.
export INVENTARIO_SEED_BACKOFFICE_FIXTURE=true
export INVENTARIO_RUN_AUTH_RATE_LIMIT_DISABLED=true INVENTARIO_RUN_GLOBAL_RATE_LIMIT_DISABLED=true
"$binary" run --db-dsn memory:// --addr "127.0.0.1:$port" --probe-addr "127.0.0.1:$((port + 1))" \
  --enable-seed-endpoint --upload-location "file://$root/uploads?create_dir=1" >"$log" 2>&1 &
pid=$!

for ((second = 0; ; second++)); do
  kill -0 "$pid" 2>/dev/null || give_up "The server has ended:"
  if curl --silent --fail --max-time 5 --output /dev/null "http://127.0.0.1:$((port + 1))/readyz"; then break; fi
  ((second < 300)) || give_up "The server is not ready after five minutes:"
  sleep 1
done
# A runner on which a simulator has just started needs more than a minute for the passwords of the seeded people.
curl --silent --show-error --fail --max-time 300 --output /dev/null --request POST "http://127.0.0.1:$port/api/v1/seed" ||
  give_up "The server could not be seeded:"
if [[ -n "$ready" ]]; then touch "$ready"; fi
echo "Inventario runs on http://127.0.0.1:$port"
wait "$pid"
