#!/usr/bin/env bash
#
# Probe 1, auth: the sign-in rate limit, its logs and its metrics.
# Runbook: devdocs/alpha-exit-probes.md, "Probe 1".
#
# Usage:
#   probes/auth.sh --confirm      full run: sequential attempts, then a burst
#   probes/auth.sh --peek         one bad sign-in, to run from a second network
#
# The full run spends the sign-in budget of the address the server sees for
# 15 minutes. Behind an ingress that address can be the ingress itself, which
# would refuse every user's sign-in for those 15 minutes; hence --confirm.
# It signs in as PROBE_AUTH_EMAIL, a random @example.invalid address unless
# set; the five failures lock that address for 15 minutes, so never point it
# at a real account.

PROBE_NAME=auth
# shellcheck source=probes/lib.sh
. "$(dirname "$0")/lib.sh"

usage() {
	sed -n '3,15p' "$0" | sed 's/^# \{0,1\}//' >&2
	exit 2
}

mode=""
confirmed=0
while [ $# -gt 0 ]; do
	case "$1" in
	--confirm) confirmed=1 mode=${mode:-full} ;;
	--peek) mode=peek ;;
	-h | --help) usage ;;
	*) die "unknown argument: $1" ;;
	esac
	shift
done
[ -n "$mode" ] || usage

need_cmd curl jq awk
need_env PROBE_BASE_URL

base=${PROBE_BASE_URL%/}
login_url="$base/api/v1/auth/login"
email=${PROBE_AUTH_EMAIL:-alpha-probe-$(random_suffix)@example.invalid}
limit=${PROBE_AUTH_LIMIT:-5}
burst_seconds=${PROBE_AUTH_BURST_SECONDS:-60}
concurrency=${PROBE_AUTH_CONCURRENCY:-20}
payload=$(jq -cn --arg e "$email" '{email: $e, password: "alpha-probe-wrong-password"}')
# When the full run ended, for --peek on the same machine.
stamp_file=${PROBE_AUTH_STAMP:-${TMPDIR:-/tmp}/inventario-probe-auth.stamp}

# bad_login sends one sign-in with a wrong password.
bad_login() {
	api_request POST "$login_url" "$payload"
}

if [ "$mode" = peek ]; then
	if [ -f "$stamp_file" ]; then
		age=$(($(date +%s) - $(cat "$stamp_file")))
		[ "$age" -lt 840 ] || die "the full run ended ${age}s ago and its 15-minute window is over; run --confirm again, then --peek right after"
		log "the full run ended ${age}s ago"
	else
		log "warning: no full run recorded on this machine; --peek proves something only within 15 minutes of one"
	fi
	bad_login
	log "status=$HTTP_STATUS X-RateLimit-Remaining=$(header X-RateLimit-Remaining) Retry-After=$(header Retry-After)"
	summary_add "status=$HTTP_STATUS"
	if [ "$HTTP_STATUS" = 429 ]; then
		fail "a second address is refused too: the limit is keyed on an address every client shares (the ingress or a proxy), so all users share one budget; set app.trustedProxies (PRODUCTION.md, B8)"
	else
		pass "this address has its own budget"
	fi
	finish
fi

confirm_or_die "$confirmed" "This run blocks sign-in from this address for 15 minutes, and for everyone if the server sees all clients behind one proxy address."

# metric_value NAME_AND_LABELS prints the value of one sample from
# PROBE_METRICS_URL, or 0 when the sample is absent. It stops when the URL
# does not answer with Inventario's metrics.
metric_value() {
	local args=(-sSf -o "$PROBE_TMP/metrics")
	if [ -n "${PROBE_METRICS_TOKEN:-}" ]; then
		printf 'Authorization: Bearer %s\n' "$PROBE_METRICS_TOKEN" >"$PROBE_TMP/metrics-headers"
		args+=(-H "@$PROBE_TMP/metrics-headers")
	fi
	curl ${PROBE_CURL_EXTRA[@]+"${PROBE_CURL_EXTRA[@]}"} "${args[@]}" "$PROBE_METRICS_URL" ||
		die "cannot read $PROBE_METRICS_URL (the metrics listen on the probe port, 3334; PROBE_METRICS_TOKEN when a token is set)"
	grep -q '^# TYPE inventario_' "$PROBE_TMP/metrics" ||
		die "$PROBE_METRICS_URL answers, but not with Inventario's metrics (the metrics listen on the probe port, 3334)"
	awk -v want="$1" '$1 == want { print $2; found = 1 } END { if (!found) print 0 }' "$PROBE_TMP/metrics"
}

# audit_count prints the number of failed sign-ins in audit_logs, read
# through PROBE_AUDIT_DSN in a read-only session.
audit_count() {
	local args=(-X -q -v ON_ERROR_STOP=1 -At "$PROBE_AUDIT_DSN")
	[ -z "${PROBE_AUDIT_ROLE-inventario_admin}" ] || args+=(-c "SET ROLE ${PROBE_AUDIT_ROLE-inventario_admin}")
	PGOPTIONS='-c default_transaction_read_only=on' psql "${args[@]}" \
		-c "SELECT count(*) FROM audit_logs WHERE action = 'login' AND NOT success"
}
if [ -n "${PROBE_AUDIT_DSN:-}" ]; then
	need_cmd psql
	audit_before=$(audit_count) || die "cannot read audit_logs through PROBE_AUDIT_DSN"
fi

metric_bad="inventario_auth_login_attempts_total{method=\"password\",outcome=\"bad_password\"}"
metric_rejected="inventario_rate_limit_rejections_total{scope=\"auth\"}"
if [ -n "${PROBE_METRICS_URL:-}" ]; then
	bad_before=$(metric_value "$metric_bad") || exit 2
	rejected_before=$(metric_value "$metric_rejected") || exit 2
fi

log "signing in as $email with a wrong password until the first 429 (expected after $limit)"
attempts=0
first_429=0
unauthorized=0
limit_header=""
while [ "$attempts" -lt $((limit + 3)) ]; do
	bad_login
	attempts=$((attempts + 1))
	[ -n "$limit_header" ] || limit_header=$(header X-RateLimit-Limit)
	if [ "$HTTP_STATUS" = 429 ]; then
		first_429=$attempts
		retry_after=$(header Retry-After)
		break
	fi
	[ "$HTTP_STATUS" = 401 ] && unauthorized=$((unauthorized + 1))
	log "attempt $attempts: $HTTP_STATUS (remaining $(header X-RateLimit-Remaining))"
done

if [ "$first_429" = 1 ]; then
	die "the first attempt was already refused (Retry-After: ${retry_after}s). The budget of this address is spent; wait and rerun."
fi
if [ "$first_429" = 0 ]; then
	fail "no 429 after $attempts attempts"
else
	log "attempt $first_429: 429, Retry-After ${retry_after}s"
	if [ $((first_429 - 1)) -eq "$limit" ]; then
		pass "429 after $limit attempts"
	else
		fail "429 after $((first_429 - 1)) attempts, expected $limit"
	fi
	if [ "${retry_after:-0}" -gt 0 ] 2>/dev/null; then
		pass "Retry-After is ${retry_after}s"
	else
		fail "the 429 carries no positive Retry-After"
	fi
fi
if [ "$unauthorized" -ne $((first_429 > 0 ? first_429 - 1 : attempts)) ]; then
	fail "only $unauthorized of the allowed attempts answered 401"
fi
[ "$limit_header" = "$limit" ] || fail "X-RateLimit-Limit is '$limit_header', expected $limit"
summary_add "limit=$limit_header first_429_after=$((first_429 > 0 ? first_429 - 1 : -1)) retry_after=${retry_after:-none}s"

# The burst: everything inside the window must be refused.
codes="$PROBE_TMP/burst-codes"
: >"$codes"
if command -v hey >/dev/null 2>&1 && [ "${PROBE_AUTH_TOOL:-hey}" = hey ]; then
	log "burst: hey -z ${burst_seconds}s -c $concurrency"
	hey -z "${burst_seconds}s" -c "$concurrency" -m POST -T application/json -d "$payload" \
		"$login_url" >"$PROBE_TMP/hey.out"
	# "Status code distribution:" holds "  [429]	1234 responses" lines, and
	# "Error distribution:" holds "  [22]	Post ...: timeout" lines; the errors
	# count as "err", which is not a 429.
	awk '
		/^Status code distribution:/ { block = "status"; next }
		/^Error distribution:/ { block = "error"; next }
		/^[^ ]/ { block = "" }
		block == "status" && /^ *\[[0-9]+\]/ { gsub(/[\[\]]/, "", $1); n[$1] += $2 }
		block == "error" && /^ *\[[0-9]+\]/ { gsub(/[\[\]]/, "", $1); n["err"] += $1 }
		END { for (c in n) print c, n[c] }' "$PROBE_TMP/hey.out" >"$PROBE_TMP/burst-counts"
else
	log "burst: $concurrency curl loops for ${burst_seconds}s (install hey to use it instead)"
	end=$(($(date +%s) + burst_seconds))
	worker() {
		while [ "$(date +%s)" -lt "$end" ]; do
			curl ${PROBE_CURL_EXTRA[@]+"${PROBE_CURL_EXTRA[@]}"} -s -o /dev/null -w '%{http_code}\n' \
				-X POST -H 'Content-Type: application/json' --data-binary "$payload" "$login_url" ||
				echo 000
		done >>"$codes.$1"
	}
	i=0
	while [ "$i" -lt "$concurrency" ]; do
		worker "$i" &
		i=$((i + 1))
	done
	wait
	cat "$codes".* >"$codes"
	sort "$codes" | uniq -c | awk '{ print $2, $1 }' >"$PROBE_TMP/burst-counts"
fi
burst_total=$(awk '{ s += $2 } END { print s + 0 }' "$PROBE_TMP/burst-counts")
burst_429=$(awk '$1 == "429" { print $2 + 0; f = 1 } END { if (!f) print 0 }' "$PROBE_TMP/burst-counts")
burst_other=$((burst_total - burst_429))
log "burst status codes: $(tr '\n' ',' <"$PROBE_TMP/burst-counts" | sed 's/,$//')"
summary_add "burst_requests=$burst_total burst_429=$burst_429 burst_other=$burst_other"
if [ "$burst_total" -eq 0 ]; then
	fail "the burst sent no requests"
elif [ "$burst_other" -eq 0 ]; then
	pass "all $burst_total burst requests answered 429"
else
	fail "$burst_other of $burst_total burst requests got past the limit"
fi

if [ -n "${PROBE_METRICS_URL:-}" ]; then
	bad_after=$(metric_value "$metric_bad") || exit 2
	rejected_after=$(metric_value "$metric_rejected") || exit 2
	bad_delta=$(awk -v a="$bad_after" -v b="$bad_before" 'BEGIN { print a - b }')
	rejected_delta=$(awk -v a="$rejected_after" -v b="$rejected_before" 'BEGIN { print a - b }')
	summary_add "metric_bad_password_delta=$bad_delta metric_auth_rejections_delta=$rejected_delta"
	if [ "$bad_delta" = "$unauthorized" ]; then
		pass "inventario_auth_login_attempts_total{outcome=bad_password} grew by $bad_delta"
	else
		fail "inventario_auth_login_attempts_total{outcome=bad_password} grew by $bad_delta, expected $unauthorized (several replicas each count their own)"
	fi
	log "inventario_rate_limit_rejections_total{scope=auth} grew by $rejected_delta; it counts account lockouts only, not the per-address 429s"
fi

if [ -n "${PROBE_AUDIT_DSN:-}" ]; then
	audit_delta=$(($(audit_count) - audit_before))
	summary_add "audit_failed_logins=$audit_delta"
	if [ "$audit_delta" -ge "$unauthorized" ]; then
		pass "audit_logs gained $audit_delta failed sign-ins (action=login, success=false); the refused ones write none"
	else
		fail "audit_logs gained $audit_delta failed sign-ins, expected at least $unauthorized"
	fi
fi

if [ -n "${PROBE_LOGS_CMD:-}" ]; then
	log "reading server logs: $PROBE_LOGS_CMD"
	bash -c "$PROBE_LOGS_CMD" >"$PROBE_TMP/server.log" 2>&1 || die "PROBE_LOGS_CMD failed"
	n_rejected=$(grep -c 'Login rate limit exceeded' "$PROBE_TMP/server.log" || true)
	n_failed=$(grep -c 'Failed login attempt' "$PROBE_TMP/server.log" || true)
	n_json=$(grep 'Login rate limit exceeded' "$PROBE_TMP/server.log" | grep -c '^{' || true)
	summary_add "log_rate_limited=$n_rejected log_failed_login=$n_failed"
	if [ "$n_rejected" -gt 0 ] && [ "$n_failed" -gt 0 ]; then
		pass "server log has $n_failed 'Failed login attempt' and $n_rejected 'Login rate limit exceeded' lines ($n_json of the latter JSON)"
	else
		fail "server log has $n_failed 'Failed login attempt' and $n_rejected 'Login rate limit exceeded' lines; expected both"
	fi
else
	log "PROBE_LOGS_CMD is not set; check the server log by hand (runbook, Probe 1)"
fi

date +%s >"$stamp_file"
log "next: run 'probes/auth.sh --peek' from another network within 15 minutes"
finish
