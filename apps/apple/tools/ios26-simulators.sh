#!/usr/bin/env bash
# Installs the simulator runtime of tools/ios26-runtime.txt, a download of several gigabytes, and creates the
# simulators ios26-iphone and ios26-ipad on it.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

build="$(grep -v '^#' tools/ios26-runtime.txt)"
iphone="iPhone 17"
# The smallest screen of an iPad with iOS 26.
ipad="iPad mini (5th generation)"

# Says why there is no test result. On GitHub this is the first thing that the page of the run shows.
give_up() {
  local prefix=""
  if [[ -n "${GITHUB_ACTIONS:-}" ]]; then prefix="::error::"; fi
  echo "$prefix$1 No test has run on iOS 26."
  exit 1
}

# Prints the identifier of the installed runtime.
installed() {
  xcrun simctl list runtimes --json |
    jq -er --arg build "$build" '.runtimes[] | select(.isAvailable and .buildversion == $build).identifier'
}

echo "== Install the iOS runtime $build"
# The variant for Apple silicon is smaller than the universal one.
download=(xcodebuild -downloadPlatform iOS -buildVersion "$build" -architectureVariant arm64)
# A long download can break off, so it gets a second try.
"${download[@]}" || "${download[@]}" ||
  give_up "The iOS runtime $build could not be downloaded."
# It takes a moment until a new runtime can be used.
for ((second = 0; ; second += 5)); do
  if runtime="$(installed)"; then break; fi
  ((second < 120)) || give_up "The iOS runtime $build is downloaded, and simctl does not offer it."
  sleep 5
done

xcrun simctl create ios26-iphone "$iphone" "$runtime"
xcrun simctl create ios26-ipad "$ipad" "$runtime"
echo "Runtime ${runtime##*.} ($build) on: $iphone, $ipad" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
