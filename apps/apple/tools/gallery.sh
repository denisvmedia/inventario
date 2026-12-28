#!/usr/bin/env bash
# Run from apps/apple for one form in both appearances. A dedicated simulator is discarded on exit.
# Pass the absolute path to the smoke server executable, e.g. the output of tools/released-server.sh.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

usage() {
  echo "Usage: tools/gallery.sh phone-portrait|tablet-portrait|tablet-landscape /path/to/inventario" >&2
  exit 2
}
[[ $# == 2 && "$2" == /* && -x "$2" ]] || usage
form="$1"
binary="$2"
case "$form" in
  phone-portrait) model="iPhone 18 Pro" ;;
  tablet-portrait|tablet-landscape) model="iPad Pro 11-inch (M5)" ;;
  *) usage ;;
esac

# #3482 also bounds the initial boot that sets up password autofill.
[[ -x tools/simulator-start.sh ]] || { echo "The gallery requires the simulator tools from #3482." >&2; exit 1; }
build="$PWD/build/gallery"
mkdir -p "$build"
work="$(mktemp -d "$build/$form.XXXXXX")"
echo "Gallery results in $work"
udid=""
pid=""
stop_server() {
  if [[ -n "$pid" ]]; then
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    pid=""
  fi
}
cleanup() {
  stop_server
  if [[ -n "$udid" ]]; then
    INVENTARIO_SIMULATOR_TIMEOUT=60 tools/simulator-start.sh shutdown "$udid" || true
    INVENTARIO_SIMULATOR_TIMEOUT=60 tools/simulator-start.sh delete "$udid"
  fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
tools/generate.sh
udid="$(xcrun simctl create "Inventario gallery $form" "$model")"
tools/password-autofill-off.sh "$udid"
tools/simulator-start.sh bootstatus "$udid" -b
options=(-project Inventario.xcodeproj -jobs 2 -destination "id=$udid" -derivedDataPath "$build/DerivedData")
for app in Inventario InventarioAdmin; do
  xcodebuild build-for-testing -quiet "${options[@]}" -scheme "$app" COMPILER_INDEX_STORE_ENABLE=NO
done

export TEST_RUNNER_INVENTARIO_GALLERY="$form"
port=33470
export TEST_RUNNER_INVENTARIO_SERVER="http://127.0.0.1:$port"
# ScenarioTestCase requires both names. These tests never use the second server of the upload scenario.
export TEST_RUNNER_INVENTARIO_QUIET_SERVER="$TEST_RUNNER_INVENTARIO_SERVER"
for theme in light dark; do
  folder="$form-$theme"
  echo "== $folder"
  xcrun simctl ui "$udid" appearance "$theme"
  [[ "$(xcrun simctl ui "$udid" appearance)" == "$theme" ]]
  tools/smoke-server.sh --port "$port" --ready "$work/$theme.ready" --log "$work/$theme.log" "$binary" &
  pid=$!
  # smoke-server.sh bounds readiness and seeding separately.
  until [[ -e "$work/$theme.ready" ]]; do
    kill -0 "$pid"
    sleep 1
  done
  for app in Inventario InventarioAdmin; do
    result="$work/$theme-$app"
    xcodebuild test-without-building -quiet "${options[@]}" -scheme "$app" -parallel-testing-enabled NO \
      "-only-testing:${app}UITests/GalleryTests" -resultBundlePath "$result.xcresult"
    xcrun xcresulttool export attachments --path "$result.xcresult" --output-path "$result" >/dev/null
  done
  stop_server
  python3 -B tools/gallery.py "$work/screenshots/$folder" "$work/$theme-Inventario" "$work/$theme-InventarioAdmin"
done
