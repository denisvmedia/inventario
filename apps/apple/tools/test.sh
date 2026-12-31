#!/usr/bin/env bash
# Checks and tests the Apple apps. Run with --help for the options.
set -euo pipefail
# Relative paths start at the folder of the caller.
caller="$PWD"
build="${INVENTARIO_APPLE_BUILD:-}"
if [[ -n "$build" && "$build" != /* ]]; then build="$caller/$build"; fi
cd "$(dirname "${BASH_SOURCE[0]}")/.."
# shellcheck source=tools/pinned.sh
source tools/pinned.sh

usage() {
  cat <<'EOF'
Usage: tools/test.sh [--lint] [--core] [--unit] [--ui] [--audit] [--iphone NAME] [--ipad NAME]
                     [--smoke] [--only iphone|ipad] [--app inventory|admin] [--server SERVER] [--port PORT]

Without a part it runs --lint --core --unit --ui. Add --audit explicitly for the audit matrix.
  --lint    SwiftLint
  --core    the tests of InventarioCore, on this Mac
  --audit   check both appearances at default and maximum text sizes on the selected simulators.
            A test that fails runs one more time.
  --unit    the tests of the interface modules and those that run inside the app, on an iPhone
            and an iPad simulator
  --ui      the UI tests of the apps, on the same simulators. A test that fails runs one more
            time. The scenario tests get two new Inventario servers on each simulator, and
            apps/parity/tools/oracle.py checks what they left there.

  --smoke   run only S01 and S02 on a fresh server in the inventory app. Use instead of --ui.
  --iphone NAME, --ipad NAME
            the simulator to use, by name or UDID. The default is the first one of the newest
            installed iOS runtime.
  --only iphone|ipad
            run the tests of --unit and --ui on this simulator only
  --app inventory|admin
            build and test this app only
  --server SERVER
            the server for --ui: the version of a release, such as v0.11.0, or a program for this
            Mac. The default is the first version in tools/fixture.txt.
  --port PORT
            the port of the first server, 33460 without this option. The three ports after it are
            used, too.

INVENTARIO_APPLE_BUILD is the folder for build output and result bundles. The default is
apps/apple/build. INVENTARIO_TEST_SILENCE is the number of seconds after which tests that write
nothing are ended, and then this script ends, too, with the status 124, or with 1 when a test had
failed before. Without it there is no limit on test silence. On CI, INVENTARIO_SIMULATOR_TIMEOUT
limits each boot to 900 seconds by default, including a boot that still prints progress.
CI allows 180 seconds for shutdown after a successful run and 60 after a failure or timeout.
The iOS 26 job sets INVENTARIO_RETRY_MISSING_DESTINATION=1 to request status 75 if Xcode
loses the selected simulator before the first unit test starts.
EOF
}

smoke=""
lint="" core="" unit="" audit="" ui="" iphone="" ipad="" devices=(iphone ipad) only_app="" server="" port=33460
while [[ $# -gt 0 ]]; do
  case "$1" in
    --smoke) smoke=1 ;;
    --lint) lint=1 ;;
    --core) core=1 ;;
    --unit) unit=1 ;;
    --ui) ui=1 ;;
    --audit) audit=1 ;;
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
    --app)
      case "${2:-}" in
        inventory | admin) only_app="$2" ;;
        *) usage >&2; exit 2 ;;
      esac
      shift
      ;;
    --server | --port)
      [[ $# -ge 2 ]] || { usage >&2; exit 2; }
      if [[ "$1" == --server ]]; then server="$2"; else port="$2"; fi
      shift
      ;;
    --help | -h) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
  shift
done
if [[ -n "$smoke" ]]; then
  if [[ -n "$ui$audit" || "$only_app" == admin ]]; then
    echo "--smoke runs only the inventory sign-in checks. Leave out --ui, --audit and --app admin." >&2
    exit 2
  fi
  only_app=inventory
  ui=smoke
fi
if [[ -z "$lint$core$unit$ui$audit" ]]; then lint=1 core=1 unit=1 ui=1; fi
# The names of the schemes.
case "$only_app" in
  inventory) apps=(Inventario) ;;
  admin) apps=(InventarioAdmin) ;;
  *) apps=(Inventario InventarioAdmin) ;;
esac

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

# Prints each test that failed first and passed the second time, with the reason of the failure. On GitHub that is a
# warning, because nobody reads the log of a job that succeeds.
print_unstable() {
  local prefix=""
  if [[ -n "${GITHUB_ACTIONS:-}" ]]; then prefix="::warning::"; fi
  xcrun xcresulttool get test-results tests --path "$1" --compact | jq -r --arg prefix "$prefix" '
    .. | objects | select(.nodeType? == "Test Case" and .result? == "Passed")
    | select(any(.children[]?; .nodeType == "Repetition" and .result == "Failed"))
    | (.nodeIdentifierURL | split("/")[4]) as $target
    | [.. | objects | select(.nodeType? == "Failure Message").name][0] as $reason
    | "\($prefix)Unstable: \($target) \(.name) passed only the second time. First: \($reason)"'
}

# Prints the names of the tests that passed. NAME is the end of the name of their test target or test class.
passed_tests() {
  local bundle="$1" name="$2"
  xcrun xcresulttool get test-results tests --path "$bundle" --compact | jq -r --arg name "$name" '
    .. | objects
    | select((.nodeType? // "" | test("test bundle$|^Test Suite$")) and (.name? // "" | endswith($name)))
    | .. | objects | select(.nodeType? == "Test Case" and .result? == "Passed").name'
}

# The crash check and screenshot collector read the same attachments. A failed test can skip the
# crash check, so either caller can export them. A partial export never counts as a complete one.
attachments() {
  local files="${1%.xcresult}-attachments"
  if [[ -f "$files/.complete" ]]; then return; fi
  rm -rf "$files"
  xcrun xcresulttool export attachments --path "$1" --output-path "$files" >/dev/null || return 1
  touch "$files/.complete"
}

# Whether no app has crashed. A test that passes the second time keeps the crash report of its first try. When the
# reports cannot be read, the answer is no.
is_without_crash() {
  local files="${1%.xcresult}-attachments"
  attachments "$1" || return 1
  jq -e '[.. | objects | .suggestedHumanReadableName? // empty | select(endswith(".ips"))] | length == 0' \
    "$files/manifest.json" >/dev/null
}

# Runs a command, and ends it with the status 124 when it writes nothing for the time of INVENTARIO_TEST_SILENCE. When
# a simulator is lost, xcodebuild can wait for it for good.
unless_silent() {
  # shellcheck disable=SC2016 # The variables are those of Perl.
  perl -e '
    my $limit = shift;
    my $pid = open(my $output, "-|", @ARGV) or exit 127;
    $SIG{ALRM} = sub { kill "KILL", $pid; exit 124 };
    $| = 1;
    while (alarm($limit), defined($_ = <$output>)) { print }
    alarm 0;
    close $output;
    exit($? & 127 ? 1 : $? >> 8);
  ' "${INVENTARIO_TEST_SILENCE:-0}" "$@"
}

# Runs test targets of SCHEME on the simulator UDID. A target without a test that ran is a failure. KIND is "unit" or
# "ui", or "audit-" with the appearance and the text size. A busy simulator sometimes does not start an app or loses a
# tap, and XCTest sometimes loses a label when it changes the text size. So a UI test or an audit that fails runs one
# more time. A fault of the app fails both times.
run_tests() {
  local scheme="$1" device="$2" udid="$3" kind="$4" target passed bundle log status options=()
  shift 4
  if [[ "$kind" == ui && "$ui" == smoke ]]; then
    options+=(-only-testing:InventarioUITests/InventoryScenarioTests/testS01AboutOpensBeforeAServerIsChosen
      -only-testing:InventarioUITests/InventoryScenarioTests/testS02ThePasswordSignsIn)
  else
    for target in "$@"; do options+=("-only-testing:$target"); done
  fi
  if [[ "$kind" != unit ]]; then options+=(-retry-tests-on-failure -test-iterations 2); fi
  bundle="$results/$scheme-$device-$kind.xcresult"
  log="$results/$scheme-$device-$kind.log"
  mkdir -p "$results"
  rm -rf "$bundle" "${bundle%.xcresult}-attachments"
  echo "== $* on $device"
  # Each UI test gets a line as soon as it ends, so that a run which is cut off shows how far it came.
  unless_silent xcodebuild test-without-building -project Inventario.xcodeproj -scheme "$scheme" \
    -destination "id=$udid" -derivedDataPath "$derived" -resultBundlePath "$bundle" "${options[@]}" 2>&1 |
    tee "$log" | sed -lnE "s/^Test Case '-\\[[^ ]+ (.*)\\]' (passed|failed|skipped) \\((.*) seconds\\)\\.\$/\\2 \\1 \\3 s/p" || {
    status=$?
    # An xcodebuild that was ended leaves a bundle without this file.
    [[ -e "$bundle/Info.plist" ]] || tail -n 30 "$log" >&2
    if ((status == 124)); then
      echo "$scheme on $device: xcodebuild wrote nothing for $INVENTARIO_TEST_SILENCE seconds, so the tests end." >&2
      # Let the audit restore simulator settings before shutdown.
      if [[ "$kind" == audit-* ]]; then return 124; fi
      INVENTARIO_SIMULATOR_TIMEOUT=60 tools/simulator-start.sh shutdown "$udid" || true
      # Whoever starts the tests again after a hang must not lose a test that has failed before it.
      if [[ -n "$failed${failed_audit:-}" ]]; then
        echo "Failed before that:$failed${failed_audit:-}" >&2
        exit 1
      fi
      exit 124
    fi
    # A runtime can disappear between bootstatus and the first test. Don't spend the rest
    # of the job on UI tests and scenario checks against a simulator that never ran the app.
    if [[ "${INVENTARIO_RETRY_MISSING_DESTINATION:-}" == 1 && "$kind" == unit &&
          "$scheme" == Inventario && "$device" == "${devices[0]}" && -z "$failed" ]] &&
      tools/ios26-destination.sh "$udid" "$log"; then
      echo "Xcode lost the $device destination before testing began." >&2
      exit 75
    fi
    print_unstable "$bundle" >&2
    xcrun xcresulttool get test-results summary --path "$bundle" --compact |
      jq -r '.testFailures[]? | "\(.targetName) \(.testName): \(.failureText)"' >&2
    return 1
  }
  print_unstable "$bundle"
  if [[ "$kind" != unit ]] && ! is_without_crash "$bundle"; then
    echo "The app has crashed in a UI test, or its reports cannot be read. See ${bundle%.xcresult}-attachments." >&2
    return 1
  fi
  for target in "$@"; do
    passed="$(passed_tests "$bundle" "${target##*/}")" || return 1
    if [[ -z "$passed" ]]; then
      echo "$target ran no test." >&2
      return 1
    fi
    echo "$target: $(wc -l <<< "$passed" | tr -d ' ') passed"
  done
}

# The second server is for S13, which wants one that got no upload.
quiet_port=$((port + 2))
server_pids=()
# Starts a new server with the log LOG on PORT.
start_server() {
  local log="$1" on="$2" ready="$build/server-ready-$2" pid
  mkdir -p "$results"
  rm -f "$ready"
  tools/smoke-server.sh --port "$on" --log "$results/$log.log" --ready "$ready" "$server" &
  pid=$!
  server_pids+=("$pid")
  until [[ -e "$ready" ]]; do
    kill -0 "$pid" 2>/dev/null || return 1
    sleep 1
  done
}

# Starts the servers for the scenario tests on DEVICE. They get the addresses from the environment.
start_servers() {
  start_server "server-$1" "$port"
  export TEST_RUNNER_INVENTARIO_SERVER="http://127.0.0.1:$port"
  if [[ "$ui" == smoke ]]; then
    # ScenarioTestCase checks both names. Only S13 needs a second server.
    export TEST_RUNNER_INVENTARIO_QUIET_SERVER="$TEST_RUNNER_INVENTARIO_SERVER"
  else
    start_server "quiet-server-$1" "$quiet_port"
    export TEST_RUNNER_INVENTARIO_QUIET_SERVER="http://127.0.0.1:$quiet_port"
  fi
}

stop_servers() {
  local pid
  for pid in ${server_pids[@]+"${server_pids[@]}"}; do
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
  done
  server_pids=()
}
trap stop_servers EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Copies the pictures of the UI tests on DEVICE to results/screenshots/DEVICE. No picture is a failure.
export_pictures() {
  local device="$1" bundle="$2" pictures="$results/screenshots/$1" exported="${2%.xcresult}-attachments"
  rm -rf "$pictures"
  mkdir -p "$pictures"
  attachments "$bundle" || return 1
  # The name in the list is the one that the test gave, then a number and a UUID. A second try has the later picture.
  jq -r '.[].attachments[] | [.exportedFileName, .suggestedHumanReadableName] | @tsv' "$exported/manifest.json" |
    while IFS=$'\t' read -r file name; do
      if [[ "$name" =~ ^(([A-Z][0-9]{2}|admin)-.*)_[0-9]+_[0-9A-F-]{36}\.png$ ]]; then
        cp "$exported/$file" "$pictures/${BASH_REMATCH[1]}.png" || exit 1
      fi
    done || return 1
  if [[ "$ui" == smoke ]]; then
    for name in S01-notices S02-server S02-sign-in S02-signed-in; do
      if [[ ! -s "$pictures/$name.png" ]]; then
        echo "Missing smoke screenshot on $device: $name" >&2
        return 1
      fi
    done
  fi
  if [[ -z "$(ls "$pictures")" ]]; then
    echo "The scenario tests on the $device have kept no picture." >&2
    return 1
  fi
}

# Checks that each scenario that is done has a test that passed on DEVICE, and that the server is in the state that the
# scenarios leave. The name of the test starts with "test" and the id, such as testS02ThePasswordSignsIn.
check_scenarios() {
  local device="$1" app finished passed="" scenario missing="" which=(--done apple)
  if [[ -n "$only_app" ]]; then which+=(--app "$only_app"); fi
  if [[ "$ui" == smoke ]]; then
    # S02 must be the only sign-in on this server. Another scenario could satisfy its oracle.
    finished=$'S01\nS02'
  else
    finished="$(python3 -B ../parity/tools/oracle.py list "${which[@]}")" || return 1
  fi
  if [[ -z "$finished" ]]; then
    echo "== No scenario of this app is done"
    return
  fi
  for app in "${apps[@]}"; do
    passed+="$(passed_tests "$results/$app-$device-ui.xcresult" ScenarioTests)"$'\n' || return 1
  done
  echo "== Tests of the scenarios on $device"
  for scenario in $finished; do
    if ! grep -qE "^test$scenario([^0-9]|$)" <<< "$passed"; then
      echo "$scenario: FAILED, no test with a name like test$scenario... has passed on the $device" >&2
      missing=1
    fi
  done
  if [[ -z "$missing" ]]; then echo "Each scenario has a test that passed: ${finished//$'\n'/ }"; fi
  echo "== What they left on $server"
  # shellcheck disable=SC2046 # Each id is an argument.
  python3 -B ../parity/tools/oracle.py check $(grep -vx S13 <<< "$finished") --server "http://127.0.0.1:$port" ||
    return 1
  if grep -qx S13 <<< "$finished"; then
    python3 -B ../parity/tools/oracle.py check S13 --server "http://127.0.0.1:$quiet_port" || return 1
  fi
  [[ -z "$missing" ]]
}

# Use the simulator settings for both the app and UIKit. A launch override pins the
# app's text size even while an audit tries to change it.
run_audits() (
  local device="$1" udid="$2" original original_size theme size app kind status failed_audit="" timed_out=""
  original="$(xcrun simctl ui "$udid" appearance)" || return 1
  case "$original" in light|dark) ;; *) echo "Unexpected appearance: $original" >&2; return 1 ;; esac
  original_size="$(xcrun simctl ui "$udid" content_size)" || return 1
  case "$original_size" in unknown|unsupported|"") echo "Cannot read simulator text size" >&2; return 1 ;; esac
  trap '
    status=$?
    xcrun simctl ui "$udid" content_size "$original_size" || { ((status != 0)) || status=1; }
    xcrun simctl ui "$udid" appearance "$original" || { ((status != 0)) || status=1; }
    if [[ -n "$timed_out" ]]; then INVENTARIO_SIMULATOR_TIMEOUT=60 tools/simulator-start.sh shutdown "$udid" || true; fi
    exit "$status"
  ' EXIT
  for theme in light dark; do
    xcrun simctl ui "$udid" appearance "$theme" || return 1
    [[ "$(xcrun simctl ui "$udid" appearance)" == "$theme" ]] || return 1
    for size in large accessibility-extra-extra-extra-large; do
      xcrun simctl ui "$udid" content_size "$size" || return 1
      [[ "$(xcrun simctl ui "$udid" content_size)" == "$size" ]] || return 1
      export TEST_RUNNER_INVENTARIO_AUDIT_SIZE="$size"
      kind="audit-$theme-$size"
      for app in "${apps[@]}"; do
        run_tests "$app" "$device" "$udid" "$kind" "${app}UITests/AccessibilityTests" || {
          status=$?
          if ((status == 124)); then
            timed_out=1
            # A retry cannot erase a previous failure.
            [[ -z "$failed$failed_audit" ]] || return 1
            return 124
          fi
          failed_audit=1
        }
        export_pictures "$device/$app-$kind" "$results/$app-$device-$kind.xcresult" || failed_audit=1
      done
    done
  done
  [[ -z "$failed_audit" ]]
)

if [[ -n "$lint" ]]; then
  echo "== Simulator destination checks"
  tools/ios26-destination-test.sh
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

if [[ -n "$unit$ui$audit" ]]; then
  for device in "${devices[@]}"; do
    case "$device" in
      iphone) iphone="$(simulator iPhone "$iphone")" ;;
      ipad) ipad="$(simulator iPad "$ipad")" ;;
    esac
  done
  if [[ -n "$ui$audit" ]]; then
    python3 -c 'import sys; sys.exit(sys.version_info < (3, 11))' || {
      echo "Python 3.11 or newer is needed for the scenario tests, found $(python3 --version)." >&2
      exit 1
    }
    server="${server:-$(grep -m 1 '^v' tools/fixture.txt)}"
    case "$server" in
      v[0-9]*) server="$(tools/released-server.sh "$server" "$build/servers")" ;;
      /*) ;;
      *) server="$caller/$server" ;;
    esac
  fi
  tools/generate.sh
  check_release_plists

  for scheme in "${apps[@]}"; do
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
      tools/password-autofill-off.sh "$udid"
      tools/simulator-start.sh bootstatus "$udid" -b
    fi
    if [[ -n "$ui$audit" ]]; then start_servers "$device"; fi
    for app in "${apps[@]}"; do
      if [[ -n "$unit" ]]; then
        case "$app" in
          Inventario) targets=(InventarioAppTests InventarioHostedTests) ;;
          InventarioAdmin) targets=(InventarioAdminAppTests) ;;
        esac
        run_tests "$app" "$device" "$udid" unit "${targets[@]}" || failed="$failed $app-$device-unit"
      fi
      if [[ -n "$ui" ]]; then
        run_tests "$app" "$device" "$udid" ui "${app}UITests" || failed="$failed $app-$device-ui"
      fi
    done
    if [[ -n "$ui" ]]; then
      if [[ "$only_app" != admin ]]; then
        export_pictures "$device" "$results/Inventario-$device-ui.xcresult" || failed="$failed $device-pictures"
      fi
      if [[ "$only_app" != inventory ]]; then
        export_pictures "$device/admin" "$results/InventarioAdmin-$device-ui.xcresult" || failed="$failed $device-admin-pictures"
      fi
      check_scenarios "$device" || failed="$failed $device-scenarios"
    fi
    if [[ -n "$audit" ]]; then
      if [[ -z "${CI:-}" ]]; then unless_silent xcrun simctl bootstatus "$udid" -b >/dev/null; fi
      run_audits "$device" "$udid" || {
        status=$?
        if ((status == 124)); then exit 124; fi
        failed="$failed $device-audits"
      }
    fi
    if [[ -n "$ui$audit" ]]; then stop_servers; fi
    if [[ -n "${CI:-}" ]]; then
      # Two simulators at once are too much for a runner.
      # A shutdown timeout must not turn a failed test into a retry of the entire suite.
      if [[ -z "$failed" ]]; then
        # The first shutdown after the UI tests can take over a minute on a hosted Mac.
        # Keep a hard limit and propagate any failure before starting another device.
        INVENTARIO_SIMULATOR_TIMEOUT=180 tools/simulator-start.sh shutdown "$udid"
      else
        INVENTARIO_SIMULATOR_TIMEOUT=60 tools/simulator-start.sh shutdown "$udid" || true
      fi
    fi
  done
  if [[ -n "$failed" ]]; then
    echo "Failed:$failed" >&2
    exit 1
  fi
fi
