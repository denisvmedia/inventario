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
# Before that, this checkout's own binary bootstraps a database and applies its
# migrations, which proves the chain applies with the binary that ships it.
# Every run gets a new database: dropping the tables leaves SQL functions
# behind, and a chain replayed over another chain's functions can fail for
# reasons that have nothing to do with the change.
#
# Failures already present at the base commit are not this change's: a merged
# migration may break the previous release on purpose, declared in its
# `### Operators` entry. When the run against the new schema fails, the failed
# tests run again against the base commit's schema, and only the tests that
# pass there count. One test that passed runs with them, so a base run that
# fails as a whole does not pass every failure off as known. The failures left
# then run once more against the new schema, and a test that passes the second
# time is reported as unstable rather than counted. Without --base every
# failure counts.
#
# The run also fails when it cannot vouch for the result: a package failed
# outside a test, no test passed, or a test never reported (a panic in an
# earlier test stops the rest of the package).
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
# POSTGRES_TEST_DSN names a database the script connects to, through a role
# that may create databases, roles and extensions. The script leaves that
# database alone; it creates its own next to it, named after it with a
# `_compat_` suffix, and drops them on exit. Needs git, go, jq and psql.
# Writes a Markdown report to $GITHUB_STEP_SUMMARY when it is set.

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

dsn="${POSTGRES_TEST_DSN:?POSTGRES_TEST_DSN must name the database to connect to}"
for tool in git go jq psql; do
  command -v "$tool" >/dev/null || die "$tool is required"
done
db_name="$(printf '%s' "$dsn" | sed -n -E 's#^[a-z]+://[^/]+/([^/?]+).*#\1#p')"
[ -n "$db_name" ] || die "POSTGRES_TEST_DSN must name a database: postgres://user:pass@host:port/name"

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

created_dbs=""
own_workdir=false
# shellcheck disable=SC2329 # invoked by the EXIT trap
cleanup() {
  local name
  for name in $created_dbs; do
    psql "$dsn" -q -v ON_ERROR_STOP=1 -c "DROP DATABASE IF EXISTS \"$name\" WITH (FORCE)" >/dev/null 2>&1 || true
  done
  if [ "$own_workdir" = true ]; then
    rm -rf "$workdir"
  fi
}
trap cleanup EXIT

if [ -z "$workdir" ]; then
  workdir="$(mktemp -d)"
  own_workdir=true
fi
mkdir -p "$workdir"
tree="$workdir/previous"
rm -rf "$tree"
mkdir -p "$tree"

# fresh_database creates the empty database ${db_name}_compat_$1, dropping one
# a previous run left, and sets fresh_dsn to its DSN. It sets a variable rather
# than printing, so the name it records for the cleanup survives.
fresh_database() {
  local name="${db_name}_compat_$1"
  psql "$dsn" -q -v ON_ERROR_STOP=1 -c 'SET client_min_messages = warning' \
    -c "DROP DATABASE IF EXISTS \"$name\" WITH (FORCE)" \
    -c "CREATE DATABASE \"$name\"" >/dev/null
  created_dbs="$created_dbs $name"
  fresh_dsn="$(printf '%s' "$dsn" | sed -E "s#^([a-z]+://[^/]+/)[^/?]+#\1$name#")"
}

# The registry tests bootstrap with the DSN's role for every role, so this
# step does the same.
db_user="$(psql "$dsn" -At -v ON_ERROR_STOP=1 -c 'SELECT current_user')"

echo "::group::Apply this checkout's migrations with its own binary"
(cd "$root/go" && go build -o "$workdir/inventario" ./cmd/inventario)
fresh_database apply
apply_dsn="$fresh_dsn"
"$workdir/inventario" db bootstrap apply --db-dsn="$apply_dsn" \
  --username="$db_user" \
  --username-for-migrations="$db_user" \
  --username-for-background-worker="$db_user"
"$workdir/inventario" db migrate up --db-dsn="$apply_dsn"
echo "::endgroup::"

echo "::group::Check out $previous"
# The go module and the Go files of the frontend module, which go.mod replaces
# with ../frontend. The rest of the frontend is not needed to build the tests.
git -C "$root" archive "$previous" go | tar -x -C "$tree"
frontend_module="$(git -C "$root" ls-tree -r --name-only "$previous" frontend/ |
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

# run_tests runs the previous release's registry tests against the database
# $2 with the time limit $3, writing go test's JSON events to $1. Further
# arguments go to go test. It returns go test's status. The packages share one
# database, so they run one at a time. Vet is off: the old code is not what
# this lints, and a newer toolchain's vet can flag it.
run_tests() {
  local out="$1" test_dsn="$2" limit="$3"
  shift 3
  (cd "$tree/go" && POSTGRES_TEST_DSN="$test_dsn" \
    go test -count=1 -json -p 1 -vet=off -timeout "$limit" "$@" ./registry/postgres/...) >"$out"
}

# nonempty drops the empty lines an empty variable leaves in a list.
nonempty() {
  sed '/^$/d'
}

# lines prints the list in $1 one entry per line, without empty lines.
lines() {
  printf '%s\n' "$1" | nonempty
}

# failed_tests lists the tests that failed in the JSON events of $1, subtests
# included, one per line.
failed_tests() {
  jq -r 'select(.Action == "fail" and .Test != null) | .Test' "$1" | sort -u
}

# passed_top_level lists the top-level tests that passed in $1.
passed_top_level() {
  jq -r 'select(.Action == "pass" and .Test != null) | .Test' "$1" | grep -v / | sort -u || true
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

# parents maps test names to their top-level tests. A failed subtest fails its
# parent, so the parents name every failure.
parents() {
  nonempty | sed 's#/.*##' | sort -u
}

# run_pattern turns a list of top-level tests into a -run pattern.
run_pattern() {
  printf '^(%s)$' "$(nonempty | paste -s -d '|' -)"
}

# bullets turns lines into a Markdown list of code spans, the first 50.
bullets() {
  local line count=0
  while read -r line; do
    [ -n "$line" ] || continue
    count=$((count + 1))
    if [ "$count" -le 50 ]; then
      printf -- "- \`%s\`\n" "$line"
    fi
  done
  if [ "$count" -gt 50 ]; then
    echo "- and $((count - 50)) more"
  fi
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
use_migrations "$root/$migrations_rel"
expected="$( (cd "$tree/go" && go test -list . -vet=off ./registry/postgres/...) | grep '^Test' | sort -u || true)"
head_events="$workdir/head.json"
head_status=0
fresh_database head
run_tests "$head_events" "$fresh_dsn" 15m || head_status=$?
echo "::endgroup::"

head_failed="$(failed_tests "$head_events")"
broken_packages="$(package_failures "$head_events")"
head_passed="$(passed_top_level "$head_events")"
passed="$(lines "$head_passed" | grep -c . || true)"
reported="$(jq -r 'select((.Action == "pass" or .Action == "fail" or .Action == "skip") and .Test != null) | .Test' "$head_events" |
  grep -v / | sort -u || true)"
never_ran="$(comm -23 <(lines "$expected") <(lines "$reported"))"

new_failed="$head_failed"
known_failed=""
base_inconclusive=false
if [ -n "$head_failed" ] && [ -z "$broken_packages" ] && [ -n "$base" ]; then
  echo "::group::Run the failed tests against the schema of $base"
  base_migrations="$workdir/base-migrations"
  rm -rf "$base_migrations"
  mkdir -p "$base_migrations"
  git -C "$root" archive "$base" "$migrations_rel" | tar -x -C "$base_migrations"
  use_migrations "$base_migrations/$migrations_rel"
  canary="$(lines "$head_passed" | sed -n 1p)"
  base_events="$workdir/base.json"
  fresh_database base
  run_tests "$base_events" "$fresh_dsn" 10m \
    -run "$( { lines "$head_failed" | parents; lines "$canary"; } | run_pattern)" || true
  echo "::endgroup::"
  base_passed="$(passed_top_level "$base_events")"
  if [ -n "$canary" ] && [ -z "$(lines "$base_passed" | grep -F -x -- "$canary" || true)" ]; then
    base_inconclusive=true
  else
    known_failed="$(comm -12 <(lines "$head_failed") <(failed_tests "$base_events"))"
    new_failed="$(comm -23 <(lines "$head_failed") <(lines "$known_failed"))"
  fi
fi
new_top="$(lines "$new_failed" | parents)"

unstable=""
if [ -n "$new_top" ] && [ -z "$broken_packages" ] && [ "$base_inconclusive" = false ]; then
  echo "::group::Run the new failures against this checkout's schema again"
  use_migrations "$root/$migrations_rel"
  recheck_events="$workdir/recheck.json"
  recheck_status=0
  fresh_database recheck
  run_tests "$recheck_events" "$fresh_dsn" 10m \
    -run "$(lines "$new_top" | run_pattern)" || recheck_status=$?
  echo "::endgroup::"
  recheck_failed_top="$(failed_tests "$recheck_events" | parents)"
  # A second run that failed as a whole says nothing about single tests.
  if [ "$recheck_status" -eq 0 ] || [ -n "$recheck_failed_top" ]; then
    unstable="$(comm -23 <(lines "$new_top") <(lines "$recheck_failed_top"))"
    new_top="$(comm -12 <(lines "$new_top") <(lines "$recheck_failed_top"))"
  fi
fi
known_top="$(comm -23 <(lines "$known_failed" | parents) <(lines "$new_top"))"

verdict="passed"
if [ -n "$broken_packages" ] || [ -n "$new_top" ] || [ -n "$never_ran" ] ||
  [ "$passed" -eq 0 ] || [ "$base_inconclusive" = true ] ||
  { [ "$head_status" -ne 0 ] && [ -z "$head_failed" ]; }; then
  verdict="failed"
fi

{
  echo "## Previous release compatibility: $previous"
  echo
  echo "The registry tests of $previous ran against the schema this change's migrations build: $passed top-level tests passed."
  if [ "$passed" -eq 0 ]; then
    echo
    echo "No test passed, so the run proves nothing. The previous release may be unable to build its schema from this chain; the output of the first failed test says why."
  fi
  if [ -n "$broken_packages" ]; then
    echo
    echo "These packages failed outside any test (build failure, panic, timeout); see the log:"
    echo
    lines "$broken_packages" | bullets
  fi
  if [ -n "$never_ran" ]; then
    echo
    echo "These tests never reported a result, usually because an earlier test panicked; see the log:"
    echo
    lines "$never_ran" | bullets
  fi
  if [ "$base_inconclusive" = true ]; then
    echo
    echo "The run against the base commit's schema failed as a whole (\`$canary\`, which passed against this change's schema, did not pass there), so no failure could be checked against it; see the log."
  fi
  if [ -n "$new_top" ]; then
    echo
    echo "Tests that fail against this change's schema$([ -n "$base" ] && [ "$base_inconclusive" = false ] && echo ", and pass against the schema of the base commit"):"
    echo
    lines "$new_top" | bullets
  fi
  if [ -n "$unstable" ]; then
    echo
    echo "Tests that failed once against this change's schema and passed when run again, so not counted:"
    echo
    lines "$unstable" | bullets
  fi
  if [ -n "$known_top" ]; then
    echo
    echo "Tests that fail against the base commit's schema too, so not because of this change:"
    echo
    lines "$known_top" | bullets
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

# The output of the first ten new failures, or of the first ten failures when
# none could be checked: one incompatible change usually fails many tests the
# same way.
shown="$new_top"
if [ -z "$shown" ]; then
  shown="$(lines "$head_failed" | parents)"
fi
if [ "$verdict" = "failed" ] && [ -n "$shown" ]; then
  lines "$shown" | sed -n 1,10p | while read -r test; do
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
