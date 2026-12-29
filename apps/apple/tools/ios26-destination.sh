#!/usr/bin/env bash
# Succeed only for Xcode's preflight error about this exact simulator. A matching
# id in the list of other available destinations does not identify the lost device.
set -euo pipefail
awk -v udid="$1" '
  /^xcodebuild: error: Unable to find a device matching the provided destination specifier:$/ {
    missing++
    nextLine = NR + 1
    next
  }
  NR == nextLine && $1 == "{" && $2 == "id:" udid && $3 == "}" && NF == 3 { matched = 1 }
  /^[[:space:]]*The requested device could not be found because no available devices matched the request\.$/ { unavailable = 1 }
  /(^|[[:space:]])error: |Testing started|Test Suite |Test Case |Test run started|[Tt]est .* (started|failed|passed)|\*\* TEST/ { other = 1 }
  /[Cc]rashed|[Ee]xpectation failed|recorded an issue|encountered an error/ { other = 1 }
  END { exit !(missing == 1 && matched && unavailable && !other) }
' "$2"
