#!/usr/bin/env bash
# Checks and tests the Apple apps. Run with --help for the options.
set -euo pipefail
# A relative folder starts at the folder of the caller.
build="${INVENTARIO_APPLE_BUILD:-}"
if [[ -n "$build" && "$build" != /* ]]; then build="$PWD/$build"; fi
cd "$(dirname "${BASH_SOURCE[0]}")/.."
# shellcheck source=tools/pinned.sh
source tools/pinned.sh

usage() {
  cat <<'EOF'
Usage: tools/test.sh [--lint] [--core] [--unit] [--ui] [--iphone NAME] [--ipad NAME]
                     [--only iphone|ipad]

Without a part it runs all of them:
  --lint    SwiftLint
  --core    the tests of InventarioCore, on this Mac
  --unit    the tests of the interface modules and those that run inside the app, on an iPhone
            and an iPad simulator
  --ui      the UI tests of both apps, on the same simulators

  --iphone NAME, --ipad NAME
            the simulator to use, by name or UDID. The default is the first one of the newest
            installed iOS runtime.
  --only iphone|ipad
            run the tests of --unit and --ui on this simulator only

INVENTARIO_APPLE_BUILD is the folder for build output and result bundles. The default is
apps/apple/build.
EOF
}

lint="" core="" unit="" ui="" iphone="" ipad="" devices=(iphone ipad)
while [[ $# -gt 0 ]]; do
  case "$1" in
    --lint) lint=1 ;;
    --core) core=1 ;;
    --unit) unit=1 ;;
    --ui) ui=1 ;;
    --iphone | --ipad)
      [[ $# -ge 2 ]] || { usage >&2; exit 2; }
      if [[ "$1" == --iphone ]]; then iphone="$2"; else ipad="$2"; fi
      shift
      ;;
    --only)
      case "${2:-}" in
        iphone | ipad) devices=("$2") ;;
        *) usage >&2; exit 2 ;;
      esac
      shift
      ;;
    --help | -h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
  shift
done
if [[ -z "$lint$core$unit$ui" ]]; then lint=1 core=1 unit=1 ui=1; fi

build="${build:-$PWD/build}"
derived="$build/DerivedData"
results="$build/results"

# Prints the UDID of a simulator. FAMILY is "iPhone" or "iPad"; NAME is a name, a UDID or empty.
simulator() {
  local family="$1" name="$2"
  xcrun simctl list devices available --json | jq -er --arg family "$family" --arg name "$name" '
    [ .devices | to_entries[]
      | (.key | capture("\\.iOS-(?<version>[0-9-]+)$").version | split("-") | map(tonumber)) as $version
      | .value | to_entries[]
      | select(if $name == "" then .value.name | startswith($family)
               else .value.name == $name or .value.udid == $name end)
      | { order: [$version, -.key], udid: .value.udid } ]
    | max_by(.order).udid' || {
    echo "No available iOS simulator for ${name:-$family}. See: xcrun simctl list devices available" >&2
    return 1
  }
}

# The Release configuration has no App Transport Security exception.
check_release_plists() {
  local app plist
  for app in Inventario InventarioAdmin; do
    plist="$(xcodebuild -project Inventario.xcodeproj -scheme "$app" -configuration Release \
      -destination 'generic/platform=iOS' -derivedDataPath "$derived" -showBuildSettings -json |
      jq -er --arg app "$app" '.[] | select(.target == $app).buildSettings.INFOPLIST_FILE')"
    plutil -lint -s "$plist"
    if plutil -extract NSAppTransportSecurity xml1 -o /dev/null "$plist" >/dev/null 2>&1; then
      echo "$plist, the Info.plist of $app in Release, has an App Transport Security exception." >&2
      return 1
    fi
  done
}

# Runs test targets of SCHEME on the simulator UDID. A target without a test that ran is a failure.
run_tests() {
  local scheme="$1" device="$2" udid="$3" target count bundle only=()
  shift 3
  for target in "$@"; do only+=("-only-testing:$target"); done
  bundle="$results/$scheme-$device.xcresult"
  rm -rf "$bundle"
  echo "== $* on $device"
  xcodebuild test-without-building -quiet -project Inventario.xcodeproj -scheme "$scheme" \
    -destination "id=$udid" -derivedDataPath "$derived" -resultBundlePath "$bundle" "${only[@]}" || {
    xcrun xcresulttool get test-results summary --path "$bundle" --compact |
      jq -r '.testFailures[]? | "\(.targetName) \(.testName): \(.failureText)"' >&2
    return 1
  }
  for target in "$@"; do
    count="$(xcrun xcresulttool get test-results tests --path "$bundle" --compact | jq --arg target "$target" '
      [ .. | objects | select(.name? == $target and (.nodeType? // "" | endswith("test bundle")))
        | .. | objects | select(.nodeType? == "Test Case" and .result? == "Passed") ] | length')" || return 1
    echo "$target: $count passed"
    if [[ "$count" == 0 ]]; then
      echo "$target ran no test." >&2
      return 1
    fi
  done
}

if [[ -n "$lint" ]]; then
  echo "== SwiftLint"
  require_pinned swiftlint
  swiftlint lint --strict --quiet
fi

if [[ -n "$core" ]]; then
  echo "== InventarioCore on this Mac"
  mkdir -p "$build"
  # Only this product: the interface modules are for iOS and need not compile for macOS.
  swift test --package-path InventarioKit --scratch-path "$build/core" --test-product InventarioCoreTests 2>&1 |
    tee "$build/core-tests.log"
  # swift test succeeds when the target has no test.
  if ! grep -qE 'Test run with [1-9][0-9]* tests? ' "$build/core-tests.log"; then
    echo "InventarioCoreTests ran no test." >&2
    exit 1
  fi
fi

if [[ -n "$unit$ui" ]]; then
  for device in "${devices[@]}"; do
    case "$device" in
      iphone) iphone="$(simulator iPhone "$iphone")" ;;
      ipad) ipad="$(simulator iPad "$ipad")" ;;
    esac
  done
  tools/generate.sh
  check_release_plists

  for scheme in Inventario InventarioAdmin; do
    echo "== Build $scheme"
    xcodebuild build-for-testing -quiet -project Inventario.xcodeproj -scheme "$scheme" \
      -destination "id=${!devices[0]}" -derivedDataPath "$derived" COMPILER_INDEX_STORE_ENABLE=NO
  done
  if [[ -n "${CI:-}" ]]; then
    # A runner has little free disk, and the tests need the built products only.
    rm -rf "$derived"/{Build/Intermediates.noindex,ModuleCache.noindex,Index.noindex}
  fi

  failed=""
  for device in "${devices[@]}"; do
    udid="${!device}"
    if [[ -n "${CI:-}" ]]; then
      # The first start of a simulator takes minutes on a runner, longer than a UI test waits for it.
      echo "== Start the $device"
      xcrun simctl bootstatus "$udid" -b >/dev/null
    fi
    for app in Inventario InventarioAdmin; do
      targets=()
      if [[ -n "$unit" ]]; then
        case "$app" in
          Inventario) targets+=(InventarioAppTests InventarioHostedTests) ;;
          InventarioAdmin) targets+=(InventarioAdminAppTests) ;;
        esac
      fi
      if [[ -n "$ui" ]]; then targets+=("${app}UITests"); fi
      run_tests "$app" "$device" "$udid" "${targets[@]}" || failed="$failed $app-$device"
    done
  done
  if [[ -n "$failed" ]]; then
    echo "Failed:$failed" >&2
    exit 1
  fi
fi
