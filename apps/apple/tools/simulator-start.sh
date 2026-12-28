#!/usr/bin/env bash
# A detached runtime can leave bootstatus printing progress forever. Bound the total time, including
# the first boot for the password settings. The iOS 26 workflow retries status 124 with a fresh service.
set -euo pipefail

limit="${INVENTARIO_SIMULATOR_TIMEOUT:-900}"
[[ "$limit" =~ ^[1-9][0-9]*$ ]] || { echo "Invalid simulator timeout: $limit" >&2; exit 1; }
status=0
# shellcheck disable=SC2016
perl -e 'alarm shift; exec @ARGV or die $!' "$limit" xcrun simctl "$@" >/dev/null || status=$?
if ((status == 142)); then
  echo "simctl $* took longer than $limit seconds." >&2
  exit 124
fi
exit "$status"
