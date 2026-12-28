#!/usr/bin/env bash
# Turns off that iOS fills in passwords on a simulator: password-autofill-off.sh UDID
#
# Otherwise iOS asks at some moment after a sign-in whether it should save the password, and the question takes the tap
# of a test. It also offers a strong password in the form for a new account, and on the simulator of iOS 26.0 only the
# first letter of a new password arrives then, also in a form that has nothing but the fields.
set -euo pipefail

udid="$1"
start="$(dirname "${BASH_SOURCE[0]}")/simulator-start.sh"
setting=restrictedBool.allowPasswordAutoFill.value

# Prints the files of the simulator that have the setting, each with its value.
settings() {
  local file value
  while read -r file; do
    if value="$(plutil -extract "$setting" raw "$file" 2>/dev/null)"; then echo "$value $file"; fi
  done < <(find "$HOME/Library/Developer/CoreSimulator/Devices/$udid/data" -name '*UserSettings.plist')
}

found="$(settings)"
if [[ -n "$found" ]] && ! grep -q '^true ' <<< "$found"; then exit 0; fi

# The first start writes the files. macOS can mount the runtime again during it, which shuts the simulator down. The
# system reads the files when it starts, so they change while it is off.
for _ in 1 2 3; do
  status=0
  "$start" bootstatus "$udid" -b || status=$?
  if ((status == 124)); then exit 124; fi
  if ((status == 0)); then break; fi
  sleep 30
done
# It can already be off if the runtime was unmounted.
status=0
"$start" shutdown "$udid" || status=$?
if ((status == 124)); then exit 124; fi
found="$(settings)"
if [[ -z "$found" ]]; then
  echo "The simulator $udid has no setting for filling in passwords." >&2
  exit 1
fi
while read -r _ file; do plutil -replace "$setting" -bool NO "$file"; done <<< "$found"
