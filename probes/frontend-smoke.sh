#!/usr/bin/env bash
#
# Probe 3, frontend smoke: a subset of the Playwright suite in e2e/ against
# the live instance, signed in as a throwaway account in a group of its own.
# Runbook: devdocs/alpha-exit-probes.md, "Probe 3".
#
# Usage:
#   probes/frontend-smoke.sh --plan       print the batches and the waits, run nothing
#   probes/frontend-smoke.sh --confirm    run them
#
# The specs sign in as admin@test-org.com with the password TestPassword123;
# both are fixed in e2e/tests/includes/auth.ts. Create that account in the
# tenant the base URL serves right before the run and deactivate it right
# after (the script does the latter when PROBE_INVENTARIO is set, however the
# run ends). Before
# running anything the script checks that the account is the only member of
# its only group, so the specs cannot reach anybody else's data.
#
# Every spec signs in through the UI once per test, and every sign-in counts
# against the limit of 5 per 15 minutes per client address. The script runs
# the specs in batches that fit the budget and waits a full window between
# batches. Set PROBE_E2E_LOGINS_PER_WINDOW=0 when the limit is off.

PROBE_NAME=frontend-smoke
# shellcheck source=probes/lib.sh
. "$(dirname "$0")/lib.sh"

plan_only=0
confirmed=0
while [ $# -gt 0 ]; do
	case "$1" in
	--plan) plan_only=1 ;;
	--confirm) confirmed=1 ;;
	-h | --help)
		sed -n '3,22p' "$0" | sed 's/^# \{0,1\}//' >&2
		exit 2
		;;
	*) die "unknown argument: $1" ;;
	esac
	shift
done

e2e_email=admin@test-org.com
e2e_password=TestPassword123
e2e_currency=CZK
e2e_dir=$(cd "$(dirname "$0")/../e2e" && pwd)
window=${PROBE_E2E_WINDOW_SECONDS:-905}

# The subset: sign-ins per run, spec, and a title filter (empty for the whole
# file). Sign-ins are one per test plus whatever the test does itself.
plan="$PROBE_TMP/plan"
cat >"$plan" <<'EOF'
2|tests/locations-crud.spec.ts|
1|tests/commodity-simple-crud.spec.ts|full CRUD operations
3|tests/ai-scan.spec.ts|
1|tests/ai-scan-file-suggestions.spec.ts|
1|tests/item-photo-cards.spec.ts|switches layouts and page sizes
2|tests/sessions-and-login-history.spec.ts|two sessions visible
3|tests/sessions-and-login-history.spec.ts|failed sign-in attempts
EOF

# batches BUDGET USED prints "batch|logins|spec|grep" lines: the plan packed
# into windows of BUDGET sign-ins, the first one already holding USED.
batches() {
	awk -F'|' -v budget="$1" -v used="$2" '
		BEGIN { b = 1 }
		{
			if (budget > 0 && used + $1 > budget) { b++; used = 0 }
			used += $1
			print b "|" $1 "|" $2 "|" $3
		}' "$plan"
}

if [ "$plan_only" = 1 ]; then
	budget=${PROBE_E2E_LOGINS_PER_WINDOW:-5}
	batches "$budget" 1 | awk -F'|' -v w="$window" '
		{ printf "batch %d: %s%s (sign-ins: %d)\n", $1, $3, ($4 == "" ? "" : " -g \"" $4 "\""), $2; n = $1 }
		END { printf "%d batches, about %d minutes of waiting\n", n, (n - 1) * w / 60 }' >&2
	exit 0
fi

confirm_or_die "$confirmed" "The run spends the sign-in budget of this address and creates data in the e2e account's group."

# The account's password is public: deactivate it however the run ends.
deactivate_pending=1
deactivate_account() {
	[ "$deactivate_pending" = 1 ] || return 0
	deactivate_pending=0
	if [ -z "${PROBE_INVENTARIO:-}" ]; then
		log "deactivate the account now: inventario users update $e2e_email --active=false"
		return 0
	fi
	local inventario
	read -r -a inventario <<<"$PROBE_INVENTARIO"
	if "${inventario[@]}" users update "$e2e_email" --active=false >&2; then
		pass "$e2e_email deactivated"
	else
		fail "could not deactivate $e2e_email; do it by hand: inventario users update $e2e_email --active=false"
	fi
}
# shellcheck disable=SC2329 # run by the EXIT trap
on_exit() {
	deactivate_account || true
	probe_cleanup_tmp
}
trap on_exit EXIT
need_cmd curl jq npx
need_env PROBE_BASE_URL
[ -d "$e2e_dir/node_modules/@playwright/test" ] ||
	die "install the e2e dependencies first: cd e2e && npm ci && npx playwright install chromium"

base=${PROBE_BASE_URL%/}

# Preflight: the account, its group, and the sign-in budget.
api_login "$base" "$e2e_email" "$e2e_password" ||
	die "cannot sign in as $e2e_email; create it first (runbook, Probe 3)"
limit=$(header X-RateLimit-Limit)
remaining=$(header X-RateLimit-Remaining)
budget=${PROBE_E2E_LOGINS_PER_WINDOW:-${limit:-5}}
used=$((${limit:-5} - ${remaining:-4}))

api_request GET "$base/api/v1/groups"
[ "$HTTP_STATUS" = 200 ] || die "listing groups answered $HTTP_STATUS"
groups=$(jq '.data | length' "$HTTP_BODY_FILE")
if [ "$groups" = 0 ]; then
	api_request POST "$base/api/v1/groups" \
		"$(jq -cn --arg c "$e2e_currency" '{data: {type: "groups", attributes: {name: "E2E smoke", group_currency: $c}}}')"
	[ "$HTTP_STATUS" = 201 ] || [ "$HTTP_STATUS" = 200 ] || die "creating the e2e group answered $HTTP_STATUS: $(body_excerpt)"
	log "created group 'E2E smoke' ($e2e_currency) for $e2e_email"
	api_request GET "$base/api/v1/groups"
	groups=$(jq '.data | length' "$HTTP_BODY_FILE")
fi
[ "$groups" = 1 ] || die "$e2e_email belongs to $groups groups; it must belong to exactly one, its own"
group_id=$(jq -r '.data[0].id' "$HTTP_BODY_FILE")
currency=$(jq -r '.data[0].attributes.group_currency // empty' "$HTTP_BODY_FILE")
[ "$currency" = "$e2e_currency" ] ||
	die "the e2e group's currency is '$currency'; the specs expect $e2e_currency. Delete the group and rerun, the script then creates one."
api_request GET "$base/api/v1/groups/$group_id/members"
[ "$HTTP_STATUS" = 200 ] || die "listing members answered $HTTP_STATUS"
members=$(jq '.data | length' "$HTTP_BODY_FILE")
[ "$members" = 1 ] || die "the e2e group has $members members; it must have only $e2e_email"
pass "$e2e_email is the only member of its only group ($currency)"

batches "$budget" "$used" >"$PROBE_TMP/batches"
total=$(wc -l <"$PROBE_TMP/batches" | tr -d ' ')
passed=0
failed=0
current=1
started=$(date +%s)
while IFS='|' read -r batch _ spec grep_title; do
	if [ "$batch" != "$current" ]; then
		log "batch $current done; waiting ${window}s for the sign-in window to clear"
		sleep "$window"
		current=$batch
	fi
	args=(playwright test --project=chromium --workers=1 --retries=0 --reporter=line "$spec")
	[ -z "$grep_title" ] || args+=(-g "$grep_title")
	log "batch $batch: $spec${grep_title:+ -g \"$grep_title\"}"
	if (cd "$e2e_dir" && E2E_BASE_URL=$base npx "${args[@]}" </dev/null >&2); then
		passed=$((passed + 1))
		pass "$spec${grep_title:+ ($grep_title)}"
	else
		failed=$((failed + 1))
		fail "$spec${grep_title:+ ($grep_title)}"
	fi
done <"$PROBE_TMP/batches"
summary_add "runs=$total passed=$passed failed=$failed minutes=$((($(date +%s) - started) / 60))"

deactivate_account
finish
