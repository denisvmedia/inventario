#!/usr/bin/env bash
#
# Probe 5, AI: photo-scan latency and the prefills it returns.
# Runbook: devdocs/alpha-exit-probes.md, "Probe 5".
#
# Usage: probes/ai-scan.sh
#
# Signs in once, sends each photo to POST /api/v1/g/{group}/commodities/scan
# (one photo per request, as a user does), prints the prefilled fields and the
# latency of every request, and checks the p95. A scan stores nothing: no item,
# no file, only a row in commodity_scan_audits. It does spend provider tokens
# and counts against the per-user hourly scan limit
# (INVENTARIO_RUN_AI_VISION_RATE_LIMIT_PER_HOUR, 30 by default).
#
# Whether a prefill is reasonable stays a human judgement: the script asks on a
# terminal, or reads the count from PROBE_AI_REASONABLE.

PROBE_NAME=ai-scan
# shellcheck source=probes/lib.sh
. "$(dirname "$0")/lib.sh"

case "${1:-}" in
-h | --help)
	sed -n '3,16p' "$0" | sed 's/^# \{0,1\}//' >&2
	exit 2
	;;
"") ;;
*) die "unknown argument: $1" ;;
esac

need_cmd curl jq awk sort
need_env PROBE_BASE_URL PROBE_EMAIL PROBE_PASSWORD

base=${PROBE_BASE_URL%/}
photos_dir=${PROBE_PHOTOS_DIR:-$(cd "$(dirname "$0")/.." && pwd)/go/debug/seeddata/_files}
count=${PROBE_AI_PHOTOS:-5}
p95_max=${PROBE_AI_P95_MAX_SECONDS:-8}
min_reasonable=${PROBE_AI_MIN_REASONABLE:-4}

[ -d "$photos_dir" ] || die "no directory $photos_dir (set PROBE_PHOTOS_DIR)"
photos="$PROBE_TMP/photos"
find "$photos_dir" -maxdepth 1 -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \
	-o -iname '*.webp' -o -iname '*.heic' \) | sort | awk -v n="$count" 'NR <= n' >"$photos"
found=$(wc -l <"$photos" | tr -d ' ')
[ "$found" -eq "$count" ] || die "found $found files in $photos_dir, need $count (set PROBE_PHOTOS_DIR)"

api_login "$base" "$PROBE_EMAIL" "$PROBE_PASSWORD" || die "cannot sign in as $PROBE_EMAIL"
slug=${PROBE_GROUP_SLUG:-$(first_group_slug "$base")}
[ -n "$slug" ] || die "$PROBE_EMAIL belongs to no group; create one or set PROBE_GROUP_SLUG"
log "scanning $count files from $photos_dir in group $slug"

mime_of() {
	case "$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')" in
	*.png) echo image/png ;;
	*.webp) echo image/webp ;;
	*.heic) echo image/heic ;;
	*) echo image/jpeg ;;
	esac
}

latencies="$PROBE_TMP/latencies"
: >"$latencies"
ok=0
n=0
write_session_headers
while read -r photo; do
	n=$((n + 1))
	out=$(curl ${PROBE_CURL_EXTRA[@]+"${PROBE_CURL_EXTRA[@]}"} -sS -o "$HTTP_BODY_FILE" \
		-w '%{http_code} %{time_total}' -X POST \
		-H "@$API_HEADERS_FILE" \
		-F "photos=@$photo;type=$(mime_of "$photo")" \
		"$base/api/v1/g/$slug/commodities/scan") || die "request failed for $photo"
	status=${out%% *}
	seconds=${out#* }
	echo "$seconds" >>"$latencies"
	printf '\n[%s] %d/%d %s: HTTP %s in %ss\n' "$PROBE_NAME" "$n" "$count" "$(basename "$photo")" "$status" "$seconds" >&2
	if [ "$status" != 200 ]; then
		fail "$(basename "$photo") answered $status: $(body_excerpt)"
		continue
	fi
	jq -r '.data.attributes as $a
		| ($a.fields // {} | to_entries | sort_by(.key)[]
			| "    \(.key) = \(.value.value | if type == "string" then . else tojson end)  (confidence \(.value.confidence))"),
		  (if ($a.items // []) | length > 0 then "    items: \($a.items | length) products" else empty end),
		  (($a.warnings // [])[] | "    warning: \(tojson)"),
		  "    provider latency: \($a.latency_ms // "n/a") ms, tokens: \($a.used_tokens // "n/a")"' \
		"$HTTP_BODY_FILE" >&2
	jq -r '.data.attributes.fields.name.value // empty' "$HTTP_BODY_FILE" >>"$PROBE_TMP/names"
	if [ -n "$(jq -r '.data.attributes.fields.name.value // empty' "$HTTP_BODY_FILE")" ]; then
		ok=$((ok + 1))
	else
		log "no name was prefilled for $(basename "$photo")"
	fi
done <"$photos"

p95_value=$(p95 <"$latencies")
if [ "$ok" -gt 1 ] && [ "$(sort -u "$PROBE_TMP/names" | grep -c .)" -eq 1 ]; then
	log "warning: every scan returned the same name; the instance may run the mock provider (INVENTARIO_RUN_AI_VISION_PROVIDER)"
fi
max_value=$(sort -n "$latencies" | tail -n 1)
echo >&2
log "latencies (s): $(sort -n "$latencies" | tr '\n' ' ')"
summary_add "scans=$count ok=$ok p95=${p95_value}s max=${max_value}s"
if awk -v p="$p95_value" -v m="$p95_max" 'BEGIN { exit !(p <= m) }'; then
	pass "p95 ${p95_value}s <= ${p95_max}s"
else
	fail "p95 ${p95_value}s > ${p95_max}s"
fi
[ "$ok" -ge "$min_reasonable" ] || fail "only $ok of $count scans prefilled a name"

if [ "$PROBE_FAILURES" -gt 0 ]; then
	finish
fi

verdict=${PROBE_AI_REASONABLE:-}
if [ -z "$verdict" ] && [ -t 0 ]; then
	printf 'How many of the %d prefills above are reasonable? ' "$count" >&2
	read -r verdict
fi
if [ -z "$verdict" ]; then
	summary_add "reasonable=unjudged"
	log "rerun on a terminal and answer, or set PROBE_AI_REASONABLE=<count> for the prefills that run prints"
	pending
fi
summary_add "reasonable=$verdict/$count"
if [ "$verdict" -ge "$min_reasonable" ] 2>/dev/null; then
	pass "$verdict of $count prefills judged reasonable"
else
	fail "$verdict of $count prefills judged reasonable, need $min_reasonable"
fi
finish
