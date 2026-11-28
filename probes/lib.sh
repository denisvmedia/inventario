# shellcheck shell=bash
#
# Shared helpers for the alpha exit probes. Sourced by the probe scripts, never
# run on its own. The runbook is devdocs/alpha-exit-probes.md.
#
# Written for bash 3.2 (the macOS default) as well as bash 5: no mapfile, no
# associative arrays, no ${var,,}.
#
# Exit codes shared by every probe:
#   0  PASS
#   1  FAIL: the probe ran and a check did not hold
#   2  the probe could not run (missing tool, missing setting, setup error)
#   3  the automated checks passed and a human verdict is still missing

set -euo pipefail

PROBE_NAME=${PROBE_NAME:-probe}
PROBE_FAILURES=0
PROBE_SUMMARY=""

PROBE_TMP=$(mktemp -d "${TMPDIR:-/tmp}/inventario-probe.XXXXXX")
probe_cleanup_tmp() {
	rm -rf "${PROBE_TMP:?}"
}
trap probe_cleanup_tmp EXIT

log() {
	printf '[%s] %s\n' "$PROBE_NAME" "$*" >&2
}

die() {
	log "error: $*"
	exit 2
}

pass() {
	log "ok: $*"
}

fail() {
	log "FAIL: $*"
	PROBE_FAILURES=$((PROBE_FAILURES + 1))
}

# summary_add key=value appends a measured number to the final result line.
summary_add() {
	PROBE_SUMMARY="${PROBE_SUMMARY:+$PROBE_SUMMARY }$*"
}

# finish prints the result line and exits with the matching code. The result
# line goes to stdout so a caller can capture it; everything else is stderr.
finish() {
	if [ "$PROBE_FAILURES" -eq 0 ]; then
		printf 'PASS probe=%s %s\n' "$PROBE_NAME" "$PROBE_SUMMARY"
		exit 0
	fi
	printf 'FAIL probe=%s failures=%d %s\n' "$PROBE_NAME" "$PROBE_FAILURES" "$PROBE_SUMMARY"
	exit 1
}

# pending prints the result line for a run whose automated checks passed but
# which still needs a human verdict.
pending() {
	printf 'PENDING probe=%s %s\n' "$PROBE_NAME" "$PROBE_SUMMARY"
	exit 3
}

need_cmd() {
	local c
	for c in "$@"; do
		command -v "$c" >/dev/null 2>&1 || die "missing dependency: $c"
	done
}

need_env() {
	local v
	for v in "$@"; do
		[ -n "${!v:-}" ] || die "set $v (see devdocs/alpha-exit-probes.md)"
	done
}

# url_host prints the host[:port] of a URL.
url_host() {
	local rest=${1#*://}
	printf '%s\n' "${rest%%/*}"
}

# url_origin prints scheme://host[:port] of a URL.
url_origin() {
	local scheme=${1%%://*}
	printf '%s://%s\n' "$scheme" "$(url_host "$1")"
}

# random_suffix prints 8 lowercase hex characters.
random_suffix() {
	od -An -N4 -tx1 /dev/urandom | tr -d ' \n'
}

# p95 reads one number per line on stdin and prints the nearest-rank 95th
# percentile. With fewer than 20 samples that is the largest value.
p95() {
	sort -n | awk '{ v[NR] = $1 } END {
		if (NR == 0) { print "nan"; exit }
		i = int(NR * 0.95); if (i < NR * 0.95) i++; if (i < 1) i = 1
		print v[i]
	}'
}

# ---------------------------------------------------------------------------
# HTTP
#
# PROBE_CURL_OPTS adds options to every request, for example "-k" for a
# self-signed certificate or "--resolve host:443:10.0.0.1" to skip DNS. It is
# split on spaces. PROBE_CURL_TIMEOUT caps every request, in seconds.
#
# Request bodies and the session headers go to curl through files in
# PROBE_TMP (mode 0700), so no password or token shows in the process list.
# ---------------------------------------------------------------------------

PROBE_CURL_EXTRA=(--max-time "${PROBE_CURL_TIMEOUT:-120}")
if [ -n "${PROBE_CURL_OPTS:-}" ]; then
	read -r -a PROBE_CURL_OPTS_ARRAY <<<"$PROBE_CURL_OPTS"
	PROBE_CURL_EXTRA+=("${PROBE_CURL_OPTS_ARRAY[@]}")
fi

HTTP_STATUS=""
HTTP_BODY_FILE="$PROBE_TMP/body"
HTTP_HEADERS_FILE="$PROBE_TMP/headers"
HTTP_TIME=""

# Session state set by api_login and sent by api_request.
API_TOKEN=""
API_TOKEN_REVOKED=""
API_CSRF=""
API_COOKIES="$PROBE_TMP/cookies"
: >"$API_COOKIES"
API_HEADERS_FILE="$PROBE_TMP/session-headers"
REQUEST_BODY_FILE="$PROBE_TMP/request-body"

# write_session_headers writes the Authorization and X-CSRF-Token headers of
# the current session to $API_HEADERS_FILE, for curl -H @file.
write_session_headers() {
	: >"$API_HEADERS_FILE"
	if [ -n "$API_TOKEN" ]; then
		printf 'Authorization: Bearer %s\n' "$API_TOKEN" >>"$API_HEADERS_FILE"
	fi
	if [ -n "$API_CSRF" ]; then
		printf 'X-CSRF-Token: %s\n' "$API_CSRF" >>"$API_HEADERS_FILE"
	fi
}

# api_request METHOD URL [JSON_BODY]
#
# Sends one request with the current session, if any. Sets HTTP_STATUS,
# HTTP_TIME (seconds), and leaves the body in $HTTP_BODY_FILE and the
# response headers in $HTTP_HEADERS_FILE. Never fails on an HTTP error
# status; the caller checks HTTP_STATUS.
api_request() {
	local method=$1 url=$2 body=${3:-}
	local args=(-sS -X "$method" -o "$HTTP_BODY_FILE" -D "$HTTP_HEADERS_FILE"
		-w '%{http_code} %{time_total}' -b "$API_COOKIES" -c "$API_COOKIES"
		-H 'Accept: application/json')
	write_session_headers
	args+=(-H "@$API_HEADERS_FILE")
	if [ -n "$body" ]; then
		printf '%s' "$body" >"$REQUEST_BODY_FILE"
		args+=(-H 'Content-Type: application/json' --data-binary "@$REQUEST_BODY_FILE")
	fi
	local out
	out=$(curl ${PROBE_CURL_EXTRA[@]+"${PROBE_CURL_EXTRA[@]}"} "${args[@]}" "$url") ||
		die "request failed: $method $url"
	HTTP_STATUS=${out%% *}
	# shellcheck disable=SC2034 # read by the probe scripts
	HTTP_TIME=${out#* }
}

# header NAME prints the value of a response header of the last request.
header() {
	awk -v name="$1" 'BEGIN { name = tolower(name) }
		{ sub(/\r$/, "") }
		tolower(substr($0, 1, index($0, ":") - 1)) == name {
			v = substr($0, index($0, ":") + 1); sub(/^ +/, "", v); print v; exit
		}' "$HTTP_HEADERS_FILE"
}

# body prints the body of the last request.
body() {
	cat "$HTTP_BODY_FILE"
}

# body_excerpt prints the first 300 bytes of the last body on one line.
body_excerpt() {
	head -c 300 "$HTTP_BODY_FILE" | tr '\n' ' '
}

# api_login ORIGIN EMAIL PASSWORD
#
# Signs in and stores the access token, CSRF token and refresh cookie for the
# following api_request calls. Every call counts against the login rate
# limit (5 per 15 minutes per client address), so the probes sign in once.
api_login() {
	local origin=$1 email=$2 password=$3 payload
	# The password goes to jq through its environment, not its arguments.
	payload=$(PROBE_JSON_PASSWORD=$password jq -cn --arg e "$email" '{email: $e, password: env.PROBE_JSON_PASSWORD}')
	API_TOKEN=""
	API_CSRF=""
	api_request POST "$origin/api/v1/auth/login" "$payload"
	case "$HTTP_STATUS" in
	200) ;;
	429)
		log "sign-in refused with 429; Retry-After: $(header Retry-After)s"
		return 1
		;;
	*)
		log "sign-in as $email answered $HTTP_STATUS: $(body_excerpt)"
		return 1
		;;
	esac
	API_TOKEN=$(jq -r '.access_token // empty' "$HTTP_BODY_FILE")
	API_CSRF=$(jq -r '.csrf_token // empty' "$HTTP_BODY_FILE")
	if [ -z "$API_TOKEN" ]; then
		log "sign-in answered 200 without an access_token"
		return 1
	fi
}

# api_logout ORIGIN ends the current session.
api_logout() {
	api_request POST "$1/api/v1/auth/logout"
	# shellcheck disable=SC2034 # read by the probe scripts
	API_TOKEN_REVOKED=$API_TOKEN
	API_TOKEN=""
	API_CSRF=""
}

# first_group_slug ORIGIN prints the slug of the first group of the signed-in
# user, or nothing.
first_group_slug() {
	api_request GET "$1/api/v1/groups"
	[ "$HTTP_STATUS" = 200 ] || die "listing groups answered $HTTP_STATUS: $(body_excerpt)"
	jq -r '.data[0].attributes.slug // empty' "$HTTP_BODY_FILE"
}

# confirm_or_die FLAG_VALUE MESSAGE stops unless the destructive or disruptive
# step was confirmed with --confirm.
confirm_or_die() {
	[ "$1" = 1 ] || die "$2 Rerun with --confirm to go ahead."
}
