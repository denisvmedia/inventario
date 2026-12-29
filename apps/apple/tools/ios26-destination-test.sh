#!/usr/bin/env bash
# Replay the preflight diagnostic without needing a broken simulator.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
udid=11111111-2222-3333-4444-555555555555
missing="xcodebuild: error: Unable to find a device matching the provided destination specifier:
        { id:$udid }

    The requested device could not be found because no available devices matched the request."
./ios26-destination.sh "$udid" - <<< "$missing"

reject() {
  local status=0
  ./ios26-destination.sh "$udid" - <<< "$1" || status=$?
  if ((status != 1)); then
    echo "Expected status 1, got $status for $1" >&2
    exit 1
  fi
}
reject ""
reject "${missing%%$'\n'*}"
reject "${missing/$udid/another-device}
        { platform:iOS Simulator, id:$udid }"
reject "$missing
xcodebuild: error: Failed to build the app."
reject "Testing started
$missing"
reject "Test Case '-[Example testOpen]' failed (1.0 seconds).
$missing"
reject "Test crashed with signal abrt while preparing to run tests.
$missing"
