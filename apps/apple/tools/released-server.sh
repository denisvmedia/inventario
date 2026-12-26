#!/usr/bin/env bash
# Downloads the server of an Inventario release for this Mac, and prints where the program is. A version that is there
# already is not downloaded again.
set -euo pipefail

[[ $# -eq 2 && "$1" == v[0-9]* ]] || { echo "Usage: tools/released-server.sh VERSION DIRECTORY, such as v0.11.0 build" >&2; exit 2; }
mkdir -p "$2"
target="$(cd "$2" && pwd)"
name="inventario-${1#v}"
program="$target/$name-darwin-arm64/inventario"

if [[ ! -x "$program" ]]; then
  # The program gets its final place only after everything has worked.
  new="$(mktemp -d "$target/new.XXXXXX")"
  trap 'rm -rf "$new"' EXIT
  cd "$new"
  for file in "$name-darwin-arm64.tar.gz" "$name-checksums.txt"; do
    curl -sSfL --retry 3 -O "https://github.com/denisvmedia/inventario/releases/download/$1/$file"
    # With --retry the curl of macOS exits with 0 after an HTTP error, too.
    [[ -f "$file" ]] || { echo "$1 has no $file." >&2; exit 1; }
  done
  # Without a line for the archive there is nothing to check, which grep reports as a failure.
  grep " $name-darwin-arm64.tar.gz\$" "$name-checksums.txt" | shasum -a 256 --check >&2
  tar -xzf "$name-darwin-arm64.tar.gz"
  rm -rf "$target/$name-darwin-arm64"
  mv "$name-darwin-arm64" "$target"
fi
echo "$program"
