#!/usr/bin/env bash
# Installs the simulator runtime of tools/ios26-runtime.txt, a download of several gigabytes, and creates the
# simulators ios26-iphone and ios26-ipad on it, or only the one that is named: ios26-simulators.sh [iphone|ipad]
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

only="${1:-}"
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

# Creates a simulator: name, device.
create() {
  if [[ -n "$only" && "ios26-$only" != "$1" ]]; then return; fi
  echo "== Create $1"
  # The runtime is away for a moment when macOS mounts it again.
  local udid=""
  for _ in {1..12}; do
    if udid="$(xcrun simctl create "$1" "$2" "$runtime")"; then break; fi
    sleep 10
  done
  [[ -n "$udid" ]] || give_up "The simulator $1 could not be created."
  # On CI the first boot belongs to the test retry loop. A runtime lost here would abort installation
  # before the workflow has a chance to restart the simulator service.
  if [[ -z "${CI:-}" ]]; then
    tools/password-autofill-off.sh "$udid" || give_up "The simulator $1 is not ready."
  fi
  echo "Runtime ${runtime##*.} ($build) on: $2" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
}

echo "== Install the iOS runtime $build"
if ! installed >/dev/null; then
  # A runtime of this age that Xcode installs is mounted anew again and again, often every ten minutes: macOS tries a
  # newer way first, which fails. That shuts down the simulators on it. The image that simctl adds should stay mounted.
  images="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/ios26.XXXXXX")"
  trap 'rm -rf "$images"' EXIT
  # The variant for Apple silicon is smaller than the universal one.
  download=(xcodebuild -downloadPlatform iOS -buildVersion "$build" -architectureVariant arm64 -exportPath "$images")
  # A long download can break off, so it gets a second try.
  "${download[@]}" || "${download[@]}" ||
    give_up "The iOS runtime $build could not be downloaded."
  image="$(find "$images" -name '*.dmg' -print -quit)"
  [[ -n "$image" ]] || give_up "The download has no disk image, but: $(ls "$images")."
  xcrun simctl runtime add --move "$image" || give_up "The iOS runtime $build could not be added."
fi
# It takes a moment until a new runtime can be used.
for ((second = 0; ; second += 5)); do
  if runtime="$(installed)"; then break; fi
  ((second < 120)) || give_up "The iOS runtime $build is downloaded, and simctl does not offer it."
  sleep 5
done
xcrun simctl runtime list -v

# macOS makes a cache of the libraries of a new runtime. Until it is there, a simulator starts slowly.
echo "== Make the cache of the runtime"
for try in 1 2; do
  # It ends after 20 minutes.
  if perl -e 'alarm shift; exec @ARGV' 1200 xcrun simctl runtime dyld_shared_cache update "$runtime"; then break; fi
  if ((try == 2)); then echo "The runtime has no cache."; fi
  sleep 30
done
date

create ios26-iphone "$iphone"
create ios26-ipad "$ipad"
