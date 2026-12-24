# shellcheck shell=bash
# Sourced by the scripts beside it, with apps/apple as the current directory.

# Prints the version of TOOL in mise.toml.
pinned_version() {
  sed -n "s/^$1 = \"\(.*\)\"\$/\1/p" mise.toml
}

# Stops unless the TOOL on PATH has the version of mise.toml.
require_pinned() {
  local want got
  want="$(pinned_version "$1")"
  got="$("$1" --version 2>/dev/null | sed 's/^Version: //')" || got=""
  if [[ "$got" != "$want" ]]; then
    echo "$1 $want is needed, found ${got:-none}. Install it with: cd apps/apple && mise install" >&2
    exit 1
  fi
}
