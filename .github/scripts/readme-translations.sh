#!/bin/bash
# readme-translations.sh — Fail when README.cs.md or README.ru.md was not
# updated after a change to README.md.
#
# Usage:
#   ./.github/scripts/readme-translations.sh [--root DIR]
#
# The first line of each translation is `<!-- sourceHash: <sha> -->`, where
# <sha> is `git hash-object README.md` of the English file it was translated
# from, the same idea as `sourceHash` in the user guide's frontmatter. The
# script compares it with the hash of README.md as it is now and fails when
# they differ, printing the command that shows what changed in English.
#
# A pull request that changes README.md updates both translations in the same
# pull request (CONTRIBUTING.md, "Translating the README"). A change that needs
# no translation, such as a typo fix, still bumps both hashes after checking
# that the translations stay as they are. Markdown Lint runs this script.
#
# --root DIR checks DIR/README.md and its translations instead of the
# repository's own.
set -euo pipefail

LOCALES="cs ru"

root=""
while [ $# -gt 0 ]; do
  case "$1" in
    --root)
      if [ $# -lt 2 ]; then
        echo "readme-translations.sh: --root needs a directory" >&2
        exit 2
      fi
      root="$2"
      shift 2
      ;;
    -h | --help)
      sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "readme-translations.sh: unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

root="${root:-$(git rev-parse --show-toplevel)}"
source="$root/README.md"
if [ ! -f "$source" ]; then
  echo "readme-translations.sh: $source does not exist" >&2
  exit 2
fi
# hash-object hashes the content as git stores it, so CRLF line endings in
# the working tree give the same value as in the repository.
current="$(git hash-object --path=README.md "$source")"

failed=0
for locale in $LOCALES; do
  file="README.$locale.md"
  path="$root/$file"
  if [ ! -f "$path" ]; then
    echo "::error file=$file::$file is missing."
    failed=1
    continue
  fi
  first="$(head -n 1 "$path" | tr -d '\r')"
  recorded="$(printf '%s\n' "$first" | sed -n 's/^<!-- sourceHash: \([0-9a-f]\{40\}\) -->$/\1/p')"
  if [ -z "$recorded" ]; then
    echo "::error file=$file,line=1::$file must start with <!-- sourceHash: <sha> -->, where <sha> is the output of: git hash-object README.md"
    failed=1
    continue
  fi
  if [ "$recorded" != "$current" ]; then
    echo "::error file=$file,line=1::$file was translated from another version of README.md."
    echo "  $file records README.md as $recorded; README.md is now $current."
    echo "  To see what changed in English:  git diff $recorded -- README.md"
    echo "  Update $file to match, then set its first line to:  <!-- sourceHash: $current -->"
    failed=1
    continue
  fi
  echo "$file matches README.md ($current)."
done

exit "$failed"
