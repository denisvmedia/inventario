#!/usr/bin/env bash
# Runs the previous release's PostgreSQL registry tests against the schema this
# checkout's migrations build, and fails when a test fails that does not fail
# against the schema of the base commit.
#
# Each release's migrations must keep working with the previous release's code
# (PRODUCTION.md, Appendix C). The old pods serve against the new schema during
# a rolling upgrade, and the previous release's `migrate up` accepts a database
# the next release migrated, so going back to it needs no restore. A migration
# that breaks the previous release passes every other gate: a NOT NULL column
# without a default, a new CHECK, foreign key or unique constraint, a changed
# row security policy or SQL function, a dropped column the old code reads.
#
# How the old code meets the new schema. The previous release's registry tests
# build their schema themselves: the first test drops every table, bootstraps,
# and runs `migrate up` from the migrations embedded in the test binary. So
# this script copies this checkout's migration directory into the previous
# release's tree before it builds those tests. The old migrator applies the
# new chain, and the old registry code runs its whole suite against the
# result. Starting the old binary against a database the new binary migrated
# would cover only what a smoke test touches.
#
# Before that, this checkout's own binary bootstraps the database and applies
# its migrations. That proves the chain applies with the binary that ships it,
# and leaves the roles and extensions of the newer bootstrap in place for the
# replay.
#
# Failures already present at the base commit are not this change's: a merged
# migration may break the previous release on purpose, declared in its
# `### Operators` entry. When the run against the new schema fails, the failed
# tests run again against the base commit's schema, and only the tests that
# pass there count. Without --base every failure counts.
#
# Usage:
#   POSTGRES_TEST_DSN=postgres://... previous-release-compat.sh \
#     [--previous <tag>] [--base <commit>] [--allow-failure] [--workdir <dir>]
#
#   --previous       the release whose tests run; the newest vX.Y.Z tag by default
#   --base           the commit whose schema the failures are compared with
#   --allow-failure  report the failures, exit 0 (the `breaks-previous-release` label)
#   --workdir        where to put the previous release's tree; a temporary
#                    directory, removed on exit, by default
#
# POSTGRES_TEST_DSN names a database the run may wipe, as
# `go test ./registry/postgres/...` does, through a role that may create
# extensions and roles. Needs git, go and jq. Writes a Markdown report to
# $GITHUB_STEP_SUMMARY when it is set.

set -euo pipefail
# sort and comm compare the test lists; they must agree on the order.
export LC_ALL=C

die() {
  echo "previous-release-compat: $*" >&2
  exit 2
}

previous=""
base=""
allow_failure=false
workdir=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --previous) previous="${2:?--previous needs a tag}"; shift 2 ;;
    --base) base="${2:?--base needs a commit}"; shift 2 ;;
    --allow-failure) allow_failure=true; shift ;;
    --workdir) workdir="${2:?--workdir needs a directory}"; shift 2 ;;
    -h|--help) sed -n '2,/^$/s/^# \{0,1\}//p' "$0"; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

dsn="${POSTGRES_TEST_DSN:?POSTGRES_TEST_DSN must name the database to test against}"
for tool in git go jq; do
  command -v "$tool" >/dev/null || die "$tool is required"
done

root="$(git rev-parse --show-toplevel)"
migrations_rel="go/schema/migrations/_sqldata"

if [ -z "$previous" ]; then
  # A release tag is vX.Y.Z; a pre-release such as v1.0.0-rc.1 is not a
  # release anyone rolls back to.
  previous="$(git -C "$root" tag --list 'v*' --sort=-v:refname |
    grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sed -n 1p || true)"
  [ -n "$previous" ] || die "no vX.Y.Z tag found; fetch the tags first (git fetch --tags)"
fi
git -C "$root" rev-parse --verify --quiet "${previous}^{commit}" >/dev/null ||
  die "$previous is not a commit here; fetch the tags first (git fetch --tags)"
if [ -n "$base" ]; then
  git -C "$root" rev-parse --verify --quiet "${base}^{commit}" >/dev/null ||
    die "base $base is not a commit here"
fi

if [ -z "$workdir" ]; then
  workdir="$(mktemp -d)"
  trap 'rm -rf "$workdir"' EXIT
fi
mkdir -p "$workdir"
tree="$workdir/previous"
rm -rf "$tree"
mkdir -p "$tree"

echo "::group::Apply this checkout's migrations with its own binary"
(cd "$root/go" && go build -o "$workdir/inventario" ./cmd/inventario)
# The registry tests bootstrap with the DSN's role for every role, so the
# replay below runs as the same role whatever this step creates.
db_user="$(printf '%s' "$dsn" | sed -E 's#^[a-z]+://([^:@/]+).*#\1#')"
"$workdir/inventario" db bootstrap apply --db-dsn="$dsn" \
  --username="$db_user" \
  --username-for-migrations="$db_user" \
  --username-for-background-worker="$db_user"
# reset drops every table and runs `migrate up`, so a rerun against the same
# database starts from an empty schema too.
"$workdir/inventario" db reset --confirm --db-dsn="$dsn"
echo "::endgroup::"

echo "::group::Check out $previous"
# The go module and the Go files of the frontend module, which go.mod replaces
# with ../frontend. The rest of the frontend is not needed to build the tests.
git -C "$root" archive "$previous" go | tar -x -C "$tree"
frontend_module="$(git -C "$root" ls-tree --name-only "$previous" frontend/ |
  grep -E '(\.go|/go\.mod|/go\.sum)$' || true)"
if [ -n "$frontend_module" ]; then
  # One file name per word; the names have no spaces.
  # shellcheck disable=SC2086
  git -C "$root" archive "$previous" $frontend_module | tar -x -C "$tree"
fi
[ -d "$tree/$migrations_rel" ] ||
  die "$previous has no $migrations_rel; this script needs updating for its layout"
(cd "$tree/go" && go mod download)
echo "::endgroup::"

# use_migrations replaces the previous release's migration directory with the
# one in $1. The test binary embeds the directory, so the next build of the
# tests carries it.
use_migrations() {
  rm -rf "${tree:?}/$migrations_rel"
  cp -R "$1" "$tree/$migrations_rel"
}

# run_tests runs the previous release's registry tests, writing go test's JSON
# events to $1. Further arguments go to go test. It returns go test's status.
# The packages share one database, so they run one at a time. Vet is off: the
# old code is not what this lints, and a newer toolchain's vet can flag it.
run_tests() {
  local out="$1"
  shift
  (cd "$tree/go" && go test -count=1 -json -p 1 -vet=off -timeout 20m "$@" ./registry/postgres/...) >"$out"
}

# failed_tests lists the tests that failed in the JSON events of $1, subtests
# included, one per line.
failed_tests() {
  jq -r 'select(.Action == "fail" and .Test != null) | .Test' "$1" | sort -u
}

# package_failures lists the packages that failed in $1 without a failed test:
# a build failure, a panic outside a test, a timeout.
package_failures() {
  jq -rs '
    (map(select(.Action == "fail" and .Test != null) | .Package) | unique) as $with_tests
    | map(select(.Action == "fail" and .Test == null) | .Package)
    | unique | map(select(. as $p | $with_tests | index($p) | not)) | .[]
  ' "$1"
}

# bullets turns lines into a Markdown list of code spans, the first 50.
bullets() {
  local line count=0
  while read -r line; do
    count=$((count + 1))
    if [ "$count" -le 50 ]; then
      printf -- "- \`%s\`\n" "$line"
    fi
  done
  if [ "$count" -gt 50 ]; then
    echo "- and $((count - 50)) more"
  fi
}

# top_level keeps the names of top-level tests from a list of test names. A
# failed subtest fails its parent, so the parents name every failure.
top_level() {
  grep -v / || true
}

# test_output prints what the failed test $2 and its subtests wrote, from the
# JSON events of $1: from the first assertion on, since the test that builds
# the schema also carries the migrator's log, or the end when no assertion
# printed (a panic, a timeout).
test_output() {
  local all from_assertion
  all="$(jq -r --arg test "$2" '
    select(.Action == "output" and (.Test == $test or (.Test // "" | startswith($test + "/"))))
    | .Output' "$1" |
    grep -v -E '^ *(=== (RUN|PAUSE|CONT|NAME)|--- (PASS|SKIP))|^[[:space:]]*$' || true)"
  from_assertion="$(printf '%s\n' "$all" |
    awk 'found || /^[[:space:]]+[^[:space:]]+_test\.go:[0-9]+:/ { found = 1 } found')"
  if [ -n "$from_assertion" ]; then
    printf '%s\n' "$from_assertion" | sed -n 1,40p
  else
    printf '%s\n' "$all" | tail -n 40
  fi
}

echo "::group::Run the $previous registry tests against this checkout's schema"
head_events="$workdir/head.json"
use_migrations "$root/$migrations_rel"
head_status=0
run_tests "$head_events" || head_status=$?
echo "::endgroup::"

head_failed="$(failed_tests "$head_events")"
broken_packages="$(package_failures "$head_events")"
passed="$(jq -r 'select(.Action == "pass" and .Test != null) | .Test' "$head_events" | grep -c -v / || true)"

new_failed="$head_failed"
known_failed=""
if [ "$head_status" -ne 0 ] && [ -z "$broken_packages" ] && [ -n "$head_failed" ] && [ -n "$base" ]; then
  echo "::group::Run the failed tests against the schema of $base"
  base_migrations="$workdir/base-migrations"
  rm -rf "$base_migrations"
  mkdir -p "$base_migrations"
  git -C "$root" archive "$base" "$migrations_rel" | tar -x -C "$base_migrations"
  use_migrations "$base_migrations/$migrations_rel"
  top_level="$(printf '%s\n' "$head_failed" | top_level | paste -s -d '|' -)"
  base_events="$workdir/base.json"
  run_tests "$base_events" -run "^(${top_level})\$" || true
  echo "::endgroup::"
  known_failed="$(comm -12 <(printf '%s\n' "$head_failed") <(failed_tests "$base_events"))"
  new_failed="$(comm -23 <(printf '%s\n' "$head_failed") <(printf '%s\n' "$known_failed"))"
fi

verdict="passed"
if [ -n "$broken_packages" ] || [ -n "$new_failed" ] ||
  { [ "$head_status" -ne 0 ] && [ -z "$head_failed" ]; }; then
  verdict="failed"
fi

{
  echo "## Previous release compatibility: $previous"
  echo
  echo "The registry tests of $previous ran against the schema this change's migrations build: $passed top-level tests passed."
  if [ -n "$broken_packages" ]; then
    echo
    echo "These packages failed outside any test (build failure, panic, timeout); see the log:"
    echo
    printf '%s\n' "$broken_packages" | bullets
  fi
  if [ -n "$new_failed" ]; then
    echo
    echo "Tests that fail against this change's schema$([ -n "$base" ] && echo ", and pass against the schema of the base commit"):"
    echo
    printf '%s\n' "$new_failed" | top_level | bullets
  fi
  if [ -n "$known_failed" ]; then
    echo
    echo "Tests that fail against the base commit's schema too, so not because of this change:"
    echo
    printf '%s\n' "$known_failed" | top_level | bullets
  fi
  if [ "$verdict" = "failed" ]; then
    echo
    if [ "$allow_failure" = true ]; then
      echo "The \`breaks-previous-release\` label accepts this: going back to $previous after these migrations ran needs the backup restored, and the \`### Operators\` entry says so."
    else
      echo "Change the migration so the previous release keeps working (PRODUCTION.md, Appendix C), or, if it is meant to break $previous, say so in the \`### Operators\` changelog entry and label the pull request \`breaks-previous-release\`."
    fi
  fi
} >"$workdir/report.md"

cat "$workdir/report.md"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  cat "$workdir/report.md" >>"$GITHUB_STEP_SUMMARY"
fi

if [ -n "$new_failed" ]; then
  # The first ten: one incompatible change usually fails many tests the same
  # way.
  printf '%s\n' "$new_failed" | top_level | sed -n 1,10p | while read -r test; do
    echo "::group::Output of $test"
    test_output "$head_events" "$test"
    echo "::endgroup::"
  done || true
fi

if [ "$verdict" = "passed" ]; then
  exit 0
fi
if [ "$allow_failure" = true ]; then
  echo "::warning::$previous fails against this change's schema; accepted by the breaks-previous-release label."
  exit 0
fi
echo "::error::$previous fails against this change's schema."
exit 1
