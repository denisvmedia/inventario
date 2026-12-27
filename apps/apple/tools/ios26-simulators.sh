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

# Turns off that iOS fills in passwords. While it does, a new password that is typed on the simulator of iOS 26.0 keeps
# only its first letter, also in a form that has nothing but the fields. An iPad with iOS 26.7 does not have this fault.
turn_password_autofill_off() {
  local setting=restrictedBool.allowPasswordAutoFill.value file changed=0
  # The first start writes the files with the settings. macOS can mount the runtime again during it, which shuts the
  # simulator down.
  for _ in 1 2 3; do
    if xcrun simctl bootstatus "$1" -b >/dev/null; then break; fi
    sleep 30
  done
  xcrun simctl shutdown "$1" || true
  while read -r file; do
    if plutil -extract "$setting" raw "$file" &>/dev/null; then
      plutil -replace "$setting" -bool NO "$file"
      changed=$((changed + 1))
    fi
  done < <(find "$HOME/Library/Developer/CoreSimulator/Devices/$1/data" -name '*UserSettings.plist')
  ((changed > 0)) || give_up "The simulator $1 has no setting for filling in passwords."
}

# Creates a simulator: name, device.
create() {
  if [[ -n "$only" && "ios26-$only" != "$1" ]]; then return; fi
  echo "== Create $1"
  turn_password_autofill_off "$(xcrun simctl create "$1" "$2" "$runtime")"
  echo "Runtime ${runtime##*.} ($build) on: $2" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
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

create ios26-iphone "$iphone"
create ios26-ipad "$ipad"
