#!/usr/bin/env bash
# Downloads XcodeGen and SwiftLint into a folder and prints the two folders to add to PATH. For CI, whose
# image has neither. On your own Mac use mise.
#
# The versions are in mise.toml. A new version needs its new checksum here.
set -euo pipefail

XCODEGEN_SHA256=620c9f0dc10849f94728ab5df52d225ebab8187439dd6fee1925e59e80dff892
SWIFTLINT_SHA256=c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0

[[ $# -eq 1 ]] || { echo "Usage: tools/install-tools.sh DIRECTORY" >&2; exit 2; }
mkdir -p "$1"
target="$(cd "$1" && pwd)"
cd "$(dirname "${BASH_SOURCE[0]}")/.."
# shellcheck source=tools/pinned.sh
source tools/pinned.sh

xcodegen="$(pinned_version xcodegen)"
swiftlint="$(pinned_version swiftlint)"
cd "$target"
curl -sSfL --retry 3 -o xcodegen.zip \
  "https://github.com/yonaskolb/XcodeGen/releases/download/$xcodegen/xcodegen.zip"
curl -sSfL --retry 3 -o swiftlint.zip \
  "https://github.com/realm/SwiftLint/releases/download/$swiftlint/portable_swiftlint.zip"
printf '%s  %s\n' "$XCODEGEN_SHA256" xcodegen.zip "$SWIFTLINT_SHA256" swiftlint.zip | shasum -a 256 --check >&2
unzip -qo xcodegen.zip
unzip -qo swiftlint.zip swiftlint -d swiftlint-bin
rm xcodegen.zip swiftlint.zip
printf '%s\n' "$target/xcodegen/bin" "$target/swiftlint-bin"
