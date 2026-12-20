#!/usr/bin/env bash
# Run from any directory. The dedicated Compose project is removed on exit.
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
docker_context="${PAPERLESS_RECIPE_DOCKER_CONTEXT:-remote-dev-container}"
project="inventario-paperless-recipe-$(openssl rand -hex 6)"
export PAPERLESS_RECIPE_PASSWORD PAPERLESS_RECIPE_SECRET_KEY
PAPERLESS_RECIPE_PASSWORD="$(openssl rand -hex 24)"
PAPERLESS_RECIPE_SECRET_KEY="$(openssl rand -hex 48)"
export PAPERLESS_URL="https://paperless.example.test"
compose=(docker --context "$docker_context" compose --project-name "$project" --file "$script_dir/compose.yaml")

cleanup() {
  local status="$?"
  trap - EXIT
  if (( status != 0 )); then
    "${compose[@]}" logs --no-color --tail=80 paperless inventario |
      sed '/INVENTARIO_RUN_[A-Z_]*=/d' >&2 || true
  fi
  if ! "${compose[@]}" down --volumes --rmi local; then
    printf 'Could not remove Compose project %s from %s\n' "$project" "$docker_context" >&2
    if (( status == 0 )); then status=1; fi
  fi
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

"${compose[@]}" up --build --wait --wait-timeout 300
"${compose[@]}" exec -T paperless python3 - with-url < "$script_dir/probe.py"

unset PAPERLESS_URL
"${compose[@]}" up --wait --wait-timeout 300 --force-recreate --no-deps paperless
"${compose[@]}" exec -T paperless python3 - without-url < "$script_dir/probe.py"
