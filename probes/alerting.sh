#!/usr/bin/env bash
#
# Probe 4, alerting: the rules Prometheus has loaded, the receivers
# Alertmanager has, and whether a notification reaches a person.
# Runbook: devdocs/alpha-exit-probes.md, "Probe 4".
#
# Usage:
#   probes/alerting.sh rules            Prometheus: the Inventario alerts, their timings, the targets
#   probes/alerting.sh receivers        Alertmanager: every receiver sends somewhere
#   probes/alerting.sh deliver          Alertmanager: post two test alerts, ask whether they arrived
#   probes/alerting.sh manifest         print a PrometheusRule that fires at once, for the full path
#   probes/alerting.sh watch ALERT      follow ALERT from pending to Alertmanager, with timings
#
# Reach Prometheus and Alertmanager through a port-forward, for example
#   kubectl -n monitoring port-forward svc/prometheus-operated 9090 &
#   kubectl -n monitoring port-forward svc/alertmanager-operated 9093 &

PROBE_NAME=alerting
# shellcheck source=probes/lib.sh
. "$(dirname "$0")/lib.sh"

usage() {
	sed -n '3,17p' "$0" | sed 's/^# \{0,1\}//' >&2
	exit 2
}

cmd=${1:-}
[ -n "$cmd" ] || usage
shift

need_cmd curl jq awk
namespace=${PROBE_NAMESPACE:-inventario}
prom=${PROBE_PROMETHEUS_URL:-http://localhost:9090}
am=${PROBE_ALERTMANAGER_URL:-http://localhost:9093}
prom=${prom%/}
am=${am%/}
# The alerts the chart renders, with the `for` of its default values in
# seconds. The two backup alerts exist only with backup.enabled=true.
expected=${PROBE_EXPECTED_ALERTS:-InventarioTargetDown=120 InventarioHighErrorRate=600 InventarioHighLatencyP95=600 InventarioBackupStale=1800 InventarioBackupNeverRan=93600}
group_wait=${PROBE_GROUP_WAIT_SECONDS:-30}

# get URL saves the body to $HTTP_BODY_FILE and stops on a transport error
# or a non-2xx answer.
get() {
	api_request GET "$1"
	case "$HTTP_STATUS" in
	2??) ;;
	*) die "GET $1 answered $HTTP_STATUS: $(body_excerpt)" ;;
	esac
}

# prom_query EXPR prints the instant-query result as JSON.
prom_query() {
	local out
	out=$(curl ${PROBE_CURL_EXTRA[@]+"${PROBE_CURL_EXTRA[@]}"} -sS -G "$prom/api/v1/query" \
		--data-urlencode "query=$1") || die "cannot reach Prometheus at $prom"
	printf '%s\n' "$out" | jq -c '.data.result'
}

# iso_in SECONDS prints the UTC time SECONDS from now in RFC 3339.
iso_in() {
	date -u -d "+$1 seconds" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -v+"$1"S +%Y-%m-%dT%H:%M:%SZ
}

cmd_rules() {
	get "$prom/api/v1/rules?type=alert"
	jq -c --arg ns "$namespace" '[.data.groups[] | .interval as $i | .rules[]
		| select(.labels.namespace == $ns and (.name | startswith("Inventario")))
		| {name, duration, health, state, severity: .labels.severity, interval: $i, lastError}]' \
		"$HTTP_BODY_FILE" >"$PROBE_TMP/rules.json"
	log "alert rules loaded for namespace $namespace:"
	jq -r '.[] | "    \(.name)  for=\(.duration)s  severity=\(.severity)  health=\(.health)  state=\(.state)  eval=\(.interval)s"' \
		"$PROBE_TMP/rules.json" >&2
	local found=0 entry name want got health
	for entry in $expected; do
		name=${entry%%=*}
		want=${entry#*=}
		got=$(jq -r --arg n "$name" '[.[] | select(.name == $n)][0].duration // empty' "$PROBE_TMP/rules.json")
		health=$(jq -r --arg n "$name" '[.[] | select(.name == $n)][0].health // empty' "$PROBE_TMP/rules.json")
		if [ -z "$got" ]; then
			fail "$name is not loaded (backup alerts need backup.enabled=true; the rule needs metrics.prometheusRule.enabled=true and the operator's rule selector labels)"
			continue
		fi
		found=$((found + 1))
		[ "$health" = ok ] || fail "$name health is $health: $(jq -r --arg n "$name" '[.[] | select(.name == $n)][0].lastError // ""' "$PROBE_TMP/rules.json")"
		if [ "$got" = "$want" ]; then
			pass "$name fires after ${got}s"
		else
			fail "$name fires after ${got}s, expected ${want}s (set PROBE_EXPECTED_ALERTS if the values were changed on purpose)"
		fi
	done
	summary_add "rules_found=$found"

	# The targets InventarioTargetDown watches.
	local up down scrape eval
	up=$(prom_query "count(up{namespace=\"$namespace\"} == 1)" | jq -r '.[0].value[1] // "0"')
	down=$(prom_query "count(up{namespace=\"$namespace\"} == 0)" | jq -r '.[0].value[1] // "0"')
	summary_add "targets_up=$up targets_down=$down"
	if [ "$up" -eq 0 ] && [ "$down" -eq 0 ]; then
		fail "Prometheus scrapes no target in $namespace, so InventarioTargetDown can never fire"
	elif [ "$down" -gt 0 ]; then
		fail "$down of $((up + down)) targets in $namespace are down"
	else
		pass "$up targets in $namespace are up"
	fi

	# Backup alerts read kube-state-metrics; without it they stay silent.
	case " $expected " in
	*" InventarioBackupStale="* | *" InventarioBackupNeverRan="*)
		if [ "$(prom_query "count(kube_job_owner{namespace=\"$namespace\", owner_kind=\"CronJob\"})" | jq 'length')" -gt 0 ]; then
			pass "kube-state-metrics reports the jobs of $namespace"
		else
			fail "no kube_job_owner series for $namespace: kube-state-metrics is missing or has seen no backup job. InventarioBackupStale cannot fire, and InventarioBackupNeverRan fires only after its 26h 'for'"
		fi
		;;
	esac

	# How long an outage of a target takes to reach a receiver.
	get "$prom/api/v1/targets?state=active"
	scrape=$(jq -r --arg ns "$namespace" '[.data.activeTargets[] | select(.labels.namespace == $ns) | .scrapeInterval][0] // "30s"' "$HTTP_BODY_FILE")
	scrape=$(printf '%s' "$scrape" | awk '/m$/ { print $0 * 60; next } { print $0 + 0 }')
	eval=$(jq -r '[.[] | select(.name == "InventarioTargetDown") | .interval][0] // 30' "$PROBE_TMP/rules.json")
	want=$(jq -r '[.[] | select(.name == "InventarioTargetDown") | .duration][0] // 120' "$PROBE_TMP/rules.json")
	local best=$((want + group_wait)) worst=$((scrape + eval + want + eval + group_wait))
	log "a target that stops answering reaches the receiver after ${best}s to ${worst}s (scrape ${scrape}s, evaluation ${eval}s, for ${want}s, group_wait ${group_wait}s)"
	log "nothing fires when Postgres stops or the deployment scales to zero; see the runbook"
	summary_add "target_down_notify=${best}-${worst}s"
	finish
}

cmd_receivers() {
	get "$am/api/v2/status"
	jq -r '.config.original' "$HTTP_BODY_FILE" >"$PROBE_TMP/am.yml"
	# One line per receiver: its name and how many *_configs it has.
	awk '
		/^receivers:/ { in_r = 1; next }
		in_r && /^[^ #-]/ { in_r = 0 }
		in_r && /^[ ]*- name:/ { if (n != "") print n, c; n = $3; gsub(/["'\'']/, "", n); c = 0; next }
		in_r && /_configs:/ { c++ }
		END { if (n != "") print n, c }' "$PROBE_TMP/am.yml" >"$PROBE_TMP/receivers"
	[ -s "$PROBE_TMP/receivers" ] || die "no receivers found in the Alertmanager configuration"
	local name count silent=0 total=0
	while read -r name count; do
		total=$((total + 1))
		if [ "$count" -gt 0 ]; then
			pass "receiver $name sends to $count integration(s)"
		else
			silent=$((silent + 1))
			fail "receiver $name has no *_configs: alerts routed to it reach nobody"
		fi
	done <"$PROBE_TMP/receivers"
	summary_add "receivers=$total silent=$silent"
	finish
}

cmd_deliver() {
	local id ends payload
	id=alpha-probe-$(random_suffix)
	ends=$(iso_in 600)
	# One alert for each route of deploy/monitoring/alertmanager/alertmanager.yml:
	# the backup route (alertname InventarioBackup...) and the critical route.
	payload=$(jq -cn --arg id "$id" --arg ns "$namespace" --arg ends "$ends" '[
		{labels: {alertname: "InventarioBackupProbe", severity: "critical", namespace: $ns, probe_id: $id},
		 annotations: {summary: "Delivery test from probes/alerting.sh, ignore"}, endsAt: $ends},
		{labels: {alertname: "InventarioProbe", severity: "critical", namespace: $ns, probe_id: $id},
		 annotations: {summary: "Delivery test from probes/alerting.sh, ignore"}, endsAt: $ends}]')
	api_request POST "$am/api/v2/alerts" "$payload"
	[ "$HTTP_STATUS" = 200 ] || die "posting the test alerts answered $HTTP_STATUS: $(body_excerpt)"
	log "posted InventarioBackupProbe and InventarioProbe with probe_id=$id; they resolve by themselves at $ends"
	sleep 2
	get "$am/api/v2/alerts?filter=probe_id%3D%22$id%22"
	jq -r '.[] | "    \(.labels.alertname): \(.status.state), receivers \([.receivers[].name] | join(","))"' "$HTTP_BODY_FILE" >&2
	local active
	active=$(jq '[.[] | select(.status.state == "active")] | length' "$HTTP_BODY_FILE")
	summary_add "accepted=$active/2 group_wait=${group_wait}s"
	[ "$active" = 2 ] || fail "Alertmanager holds $active of the 2 test alerts as active (silenced or inhibited?)"
	[ "$PROBE_FAILURES" -eq 0 ] || finish

	local verdict=${PROBE_ALERT_DELIVERED:-}
	if [ -z "$verdict" ] && [ -t 0 ]; then
		printf 'Wait about %ss. Did both notifications arrive (email, Telegram, ...)? [yes/no] ' "$group_wait" >&2
		read -r verdict
	fi
	case "$verdict" in
	yes | y)
		summary_add "delivered=yes"
		pass "both test notifications arrived"
		;;
	no | n)
		summary_add "delivered=no"
		fail "the test notifications did not arrive; check the receivers ('$0 receivers') and amtool config routes test"
		;;
	*)
		summary_add "delivered=unconfirmed"
		log "check the receivers, then rerun with PROBE_ALERT_DELIVERED=yes or no"
		pending
		;;
	esac
	finish
}

cmd_manifest() {
	local labels=${PROBE_RULE_LABELS:-release=kps} key value
	cat <<EOF
# Apply, follow with 'probes/alerting.sh watch InventarioProbeAlwaysFiring',
# then delete it again:
#   kubectl -n $namespace apply -f probe-rule.yaml
#   kubectl -n $namespace delete -f probe-rule.yaml
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: inventario-alpha-probe
  labels:
EOF
	for entry in $labels; do
		key=${entry%%=*}
		value=${entry#*=}
		printf '    %s: "%s"\n' "$key" "$value"
	done
	cat <<EOF
spec:
  groups:
    - name: inventario-alpha-probe
      rules:
        - alert: InventarioProbeAlwaysFiring
          expr: vector(1)
          for: 0m
          labels:
            severity: critical
            namespace: $namespace
          annotations:
            summary: "Delivery test from probes/alerting.sh, delete the inventario-alpha-probe PrometheusRule"
EOF
}

cmd_watch() {
	local alert=${1:-}
	[ -n "$alert" ] || die "usage: $0 watch ALERT"
	local deadline=${PROBE_ALERT_DEADLINE_SECONDS:-300} interval=5
	local started now elapsed prom_state am_state last=""
	local t_pending="" t_firing="" t_am=""
	started=$(date +%s)
	log "following $alert in $namespace for up to ${deadline}s; start the outage now"
	while :; do
		now=$(date +%s)
		elapsed=$((now - started))
		get "$prom/api/v1/alerts"
		prom_state=$(jq -r --arg a "$alert" --arg ns "$namespace" \
			'[.data.alerts[] | select(.labels.alertname == $a and .labels.namespace == $ns) | .state] | if length == 0 then "none" else (if index("firing") then "firing" else .[0] end) end' \
			"$HTTP_BODY_FILE")
		get "$am/api/v2/alerts?filter=alertname%3D%22$alert%22&filter=namespace%3D%22$namespace%22"
		am_state=$(jq -r 'if length == 0 then "none" else .[0].status.state end' "$HTTP_BODY_FILE")
		if [ "$prom_state $am_state" != "$last" ]; then
			log "t+${elapsed}s prometheus=$prom_state alertmanager=$am_state"
			last="$prom_state $am_state"
		fi
		[ -n "$t_pending" ] || [ "$prom_state" = none ] || t_pending=$elapsed
		[ -n "$t_firing" ] || [ "$prom_state" != firing ] || t_firing=$elapsed
		if [ "$am_state" = active ]; then
			t_am=$elapsed
			break
		fi
		[ "$elapsed" -lt "$deadline" ] || break
		sleep "$interval"
	done
	summary_add "alert=$alert pending_at=${t_pending:-never}s firing_at=${t_firing:-never}s alertmanager_at=${t_am:-never}s"
	if [ -n "$t_am" ]; then
		pass "$alert reached Alertmanager after ${t_am}s; the receiver gets it about ${group_wait}s later"
	else
		fail "$alert did not reach Alertmanager within ${deadline}s"
	fi
	finish
}

case "$cmd" in
rules) cmd_rules ;;
receivers) cmd_receivers ;;
deliver) cmd_deliver ;;
manifest) cmd_manifest ;;
watch) cmd_watch "$@" ;;
-h | --help) usage ;;
*) die "unknown command: $cmd" ;;
esac
