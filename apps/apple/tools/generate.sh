#!/usr/bin/env bash
# Writes Inventario.xcodeproj and the Info.plist files from project.yml.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
# shellcheck source=tools/pinned.sh
source tools/pinned.sh

require_pinned xcodegen
xcodegen generate --quiet
