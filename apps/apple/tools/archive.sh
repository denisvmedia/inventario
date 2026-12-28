#!/usr/bin/env bash
# Package the same Release configuration for Xcode and Simulator without an Apple account.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

version="$(awk '$1 == "MARKETING_VERSION" {print $3}' version.xcconfig)"
build="$(awk '$1 == "CURRENT_PROJECT_VERSION" {print $3}' version.xcconfig)"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || ! "$build" =~ ^[1-9][0-9]*$ ]]; then
  echo "Expected a three-part version and a positive build number in version.xcconfig." >&2
  exit 1
fi

# Keep earlier local builds in their own directories. CI uses a clean checkout.
out="$PWD/build/release-v$version-$build"
if [[ -e "$out" ]]; then
  echo "Move $out aside before rebuilding." >&2
  exit 1
fi

tools/generate.sh
mkdir -p build
work="$(mktemp -d "$PWD/build/archive.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir "$work/dist"

package() {
  local product="$1" app="$2" platform="$3" name="$4" key expected
  local info="$app/Info.plist"
  for key in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion CFBundleSupportedPlatforms.0; do
    case "$key" in
      CFBundleIdentifier) expected="$identifier" ;;
      CFBundleShortVersionString) expected="$version" ;;
      CFBundleVersion) expected="$build" ;;
      CFBundleSupportedPlatforms.0) expected="$platform" ;;
    esac
    if [[ "$(plutil -extract "$key" raw "$info")" != "$expected" ]]; then
      echo "$info must have $key = $expected" >&2
      exit 1
    fi
  done
  ditto -c -k --keepParent "$product" "$work/dist/$name.zip"
  unzip -tq "$work/dist/$name.zip"
}

for scheme in Inventario InventarioAdmin; do
  identifier=uk.vojt.denis.inventario
  name=inventario
  if [[ "$scheme" == InventarioAdmin ]]; then
    identifier+=.admin
    name+=-admin
  fi
  common=(-project Inventario.xcodeproj -scheme "$scheme" -configuration Release
    -jobs 2 -derivedDataPath "$work/DerivedData" COMPILER_INDEX_STORE_ENABLE=NO DEVELOPMENT_TEAM=)
  archive="$work/$scheme.xcarchive"
  xcodebuild "${common[@]}" archive -destination 'generic/platform=iOS' -archivePath "$archive" CODE_SIGNING_ALLOWED=NO
  app="$archive/Products/Applications/$scheme.app"
  if [[ -d "$app/_CodeSignature" || -f "$app/embedded.mobileprovision" ]]; then
    echo "$app must be unsigned." >&2
    exit 1
  fi
  package "$archive" "$app" iPhoneOS "$name-v$version-unsigned.xcarchive"

  # Simulator uses Xcode's ad hoc signature for Keychain access. It needs no signing identity.
  xcodebuild "${common[@]}" build -destination 'generic/platform=iOS Simulator'
  app="$work/DerivedData/Build/Products/Release-iphonesimulator/$scheme.app"
  package "$app" "$app" iPhoneSimulator "$name-v$version-simulator.app"
done

(
  cd "$work/dist"
  shasum -a 256 ./*.zip > SHA256SUMS
  shasum -a 256 -c SHA256SUMS
)
mv "$work/dist" "$out"
echo "Release files in $out"
