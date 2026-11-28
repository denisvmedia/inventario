#!/usr/bin/env bash
#
# Probe 6, tenant onboarding: a new tenant, the emailed link, sign-in, CRUD,
# sign-in again, with no psql.
# Runbook: devdocs/alpha-exit-probes.md, "Probe 6".
#
# Usage: probes/onboarding.sh [--keep]
#
# Creates a tenant with `inventario tenants create` (open registration),
# registers a user on the tenant's host, waits for the verification link from
# the email, verifies, signs in, creates a group, a location, an area and an
# item, edits the item, signs out, signs in again, checks the item, deletes
# it, and finally deletes the tenant it created with `inventario tenants
# delete`. --keep leaves the tenant in place, closes its registration and
# removes its domain instead. A tenant that existed before the run is never
# deleted. PROBE_BASE_URL is the address users reach; the probe refuses to put
# its tenant there.

PROBE_NAME=onboarding
# shellcheck source=probes/lib.sh
. "$(dirname "$0")/lib.sh"

keep=0
while [ $# -gt 0 ]; do
	case "$1" in
	--keep) keep=1 ;;
	-h | --help)
		sed -n '3,17p' "$0" | sed 's/^# \{0,1\}//' >&2
		exit 2
		;;
	*) die "unknown argument: $1" ;;
	esac
	shift
done

need_cmd curl jq awk
need_env PROBE_TENANT_URL PROBE_BASE_URL PROBE_EMAIL PROBE_INVENTARIO

tenant_url=${PROBE_TENANT_URL%/}
slug=${PROBE_TENANT_SLUG:-alpha-probe-$(random_suffix)}
host=$(url_host "$tenant_url")
domain=${PROBE_TENANT_DOMAIN-${host%%:*}}
password=${PROBE_PASSWORD:-Probe-$(random_suffix)-Aa1}
currency=${PROBE_CURRENCY:-EUR}
read -r -a inventario <<<"$PROBE_INVENTARIO"

# A tenant's domain wins over every other way to pick a tenant, so a probe
# tenant on the host the users reach would take their sign-in away.
users_host=$(url_host "${PROBE_BASE_URL%/}")
[ "${host%%:*}" != "${users_host%%:*}" ] ||
	die "PROBE_TENANT_URL is on the host users reach ($users_host); give the probe tenant a host of its own"
[ -z "$domain" ] || [ "$domain" != "${users_host%%:*}" ] ||
	die "PROBE_TENANT_DOMAIN is the host users reach ($users_host)"

# cli runs the inventario CLI through PROBE_INVENTARIO, for example
# "kubectl -n inventario exec deploy/inventario -- inventario".
cli() {
	log "\$ inventario $*"
	"${inventario[@]}" "$@"
}

created_tenant=0

# cleanup_tenant removes the tenant this run created, or closes its
# registration with --keep. It runs once: at the end of a run, or from the
# EXIT trap when the run stops early.
cleanup_tenant() {
	[ "$created_tenant" = 1 ] || return 0
	created_tenant=0
	if [ "$keep" = 1 ]; then
		if cli tenants update "$slug" --registration-mode closed --domain= >&2; then
			log "kept tenant $slug, closed its registration and removed its domain"
		else
			fail "could not close the registration of $slug"
		fi
	elif cli tenants delete "$slug" --force >&2; then
		pass "tenant $slug deleted"
	else
		fail "could not delete tenant $slug; delete it by hand: inventario tenants delete $slug"
	fi
}
# shellcheck disable=SC2329 # run by the EXIT trap
on_exit() {
	cleanup_tenant || true
	probe_cleanup_tmp
}
trap on_exit EXIT

started=$(date +%s)

# 1. The tenant.
create_args=(tenants create --no-interactive --name "Alpha probe $slug" --slug "$slug" --registration-mode open)
[ -z "$domain" ] || create_args+=(--domain "$domain")
cli "${create_args[@]}" >"$PROBE_TMP/create.out" 2>&1 || {
	cat "$PROBE_TMP/create.out" >&2
	die "tenants create failed; nothing was created"
}
created_tenant=1
pass "tenant $slug created${domain:+ with domain $domain}"

# 2. Registration on the tenant's host.
register=$(PROBE_JSON_PASSWORD=$password jq -cn --arg e "$PROBE_EMAIL" '{email: $e, password: env.PROBE_JSON_PASSWORD, name: "Alpha Probe"}')
api_request POST "$tenant_url/api/v1/register" "$register"
case "$HTTP_STATUS" in
200) pass "registered $PROBE_EMAIL on $host" ;;
403) die "registration on $host is closed: the host did not resolve to tenant $slug. Check DNS, the ingress host and PROBE_TENANT_DOMAIN." ;;
429) die "registration is rate limited for this address (3 per hour); Retry-After: $(header Retry-After)s" ;;
*) die "registration answered $HTTP_STATUS: $(body_excerpt)" ;;
esac

api_request POST "$tenant_url/api/v1/auth/login" "$(PROBE_JSON_PASSWORD=$password jq -cn --arg e "$PROBE_EMAIL" '{email: $e, password: env.PROBE_JSON_PASSWORD}')"
if [ "$HTTP_STATUS" = 403 ]; then
	pass "sign-in before verification is refused (403)"
elif [ "$HTTP_STATUS" = 429 ]; then
	die "the sign-in budget of this address is spent (Retry-After: $(header Retry-After)s); wait and rerun"
else
	fail "sign-in before verification answered $HTTP_STATUS, expected 403"
fi

# 3. The emailed link.
link=${PROBE_VERIFY_LINK:-}
if [ -z "$link" ] && [ -n "${PROBE_VERIFY_LINK_CMD:-}" ]; then
	tries=0
	while [ -z "$link" ] && [ "$tries" -lt 30 ]; do
		link=$(bash -c "$PROBE_VERIFY_LINK_CMD" 2>/dev/null | grep -o 'https\{0,1\}://[^ "<>]*verify-email?token=[A-Za-z0-9_%=-]*' | tail -n 1 || true)
		[ -n "$link" ] || sleep 2
		tries=$((tries + 1))
	done
fi
if [ -z "$link" ] && [ -t 0 ]; then
	printf 'Paste the verification link from the email sent to %s: ' "$PROBE_EMAIL" >&2
	read -r link
fi
[ -n "$link" ] || die "no verification link: set PROBE_VERIFY_LINK or PROBE_VERIFY_LINK_CMD, or run on a terminal"
token=$(printf '%s\n' "$link" | sed -n 's/.*[?&]token=\([^&]*\).*/\1/p')
[ -n "$token" ] || die "no token in the link: $link"
case "$link" in
http://* | https://*) link_origin=$(url_origin "$link") ;;
*) link_origin=$tenant_url ;;
esac
if [ "$(url_host "$link_origin")" != "$host" ]; then
	log "the link points at $(url_host "$link_origin") (the instance's public URL), not the tenant host $host"
fi
summary_add "link_host=$(url_host "$link_origin")"
api_request GET "$link_origin/api/v1/verify-email?token=$token"
if [ "$HTTP_STATUS" = 200 ]; then
	pass "email verified through the link"
else
	die "verify-email answered $HTTP_STATUS: $(body_excerpt)"
fi

# 4. Sign in and CRUD.
api_login "$tenant_url" "$PROBE_EMAIL" "$password" || die "sign-in after verification failed"
pass "signed in on $host"

group=$(first_group_slug "$tenant_url")
if [ -z "$group" ]; then
	api_request POST "$tenant_url/api/v1/groups" \
		"$(jq -cn --arg c "$currency" '{data: {type: "groups", attributes: {name: "Probe home", group_currency: $c}}}')"
	[ "$HTTP_STATUS" = 201 ] || [ "$HTTP_STATUS" = 200 ] || die "creating a group answered $HTTP_STATUS: $(body_excerpt)"
	group=$(jq -r '.data.attributes.slug' "$HTTP_BODY_FILE")
	pass "group created"
fi
g="$tenant_url/api/v1/g/$group"

# create TYPE JSON_ATTRIBUTES prints the id of the new resource.
create() {
	api_request POST "$g/$1" "$(jq -cn --arg t "$1" --argjson a "$2" '{data: {type: $t, attributes: $a}}')"
	case "$HTTP_STATUS" in
	200 | 201) jq -r '.data.id' "$HTTP_BODY_FILE" ;;
	*) die "creating $1 answered $HTTP_STATUS: $(body_excerpt)" ;;
	esac
}

location=$(create locations '{"name": "Probe flat", "address": "1 Probe Street"}')
area=$(create areas "$(jq -cn --arg l "$location" '{name: "Probe shelf", location_id: $l}')")
item=$(create commodities "$(jq -cn --arg a "$area" --arg c "$currency" '{
	name: "Probe kettle", short_name: "Kettle", type: "other", status: "in_use",
	area_id: $a, count: 1, purchase_date: "2026-01-01",
	original_price: 25, original_price_currency: $c, current_price: 25, draft: false}')")
pass "location, area and item created"

api_request GET "$g/commodities/$item"
[ "$HTTP_STATUS" = 200 ] || fail "reading the item answered $HTTP_STATUS"
jq -c --arg id "$item" '{data: {id: $id, type: "commodities", attributes: (.data.attributes | .name = "Probe kettle, edited")}}' \
	"$HTTP_BODY_FILE" >"$PROBE_TMP/update.json"
api_request PUT "$g/commodities/$item" "$(cat "$PROBE_TMP/update.json")"
if [ "$HTTP_STATUS" = 200 ]; then
	pass "item edited"
else
	fail "editing the item answered $HTTP_STATUS: $(body_excerpt)"
fi

# 5. Sign out, then sign in again.
api_logout "$tenant_url"
[ "$HTTP_STATUS" = 200 ] || [ "$HTTP_STATUS" = 204 ] || fail "sign-out answered $HTTP_STATUS"
API_TOKEN=$API_TOKEN_REVOKED
api_request GET "$g/commodities/$item"
API_TOKEN=""
if [ "$HTTP_STATUS" = 401 ]; then
	pass "the signed-out access token is refused"
else
	fail "the signed-out access token answered $HTTP_STATUS, expected 401"
fi

api_login "$tenant_url" "$PROBE_EMAIL" "$password" || die "second sign-in failed"
api_request GET "$g/commodities/$item"
name=$(jq -r '.data.attributes.name // empty' "$HTTP_BODY_FILE")
if [ "$HTTP_STATUS" = 200 ] && [ "$name" = "Probe kettle, edited" ]; then
	pass "after signing in again the item is there with the edit"
else
	fail "after signing in again the item answered $HTTP_STATUS with name '$name'"
fi

api_request DELETE "$g/commodities/$item"
case "$HTTP_STATUS" in
200 | 204) pass "item deleted" ;;
*) fail "deleting the item answered $HTTP_STATUS: $(body_excerpt)" ;;
esac
api_request GET "$g/commodities/$item"
if [ "$HTTP_STATUS" = 404 ]; then
	pass "the deleted item is gone from the group"
else
	fail "the deleted item answered $HTTP_STATUS, expected 404"
fi

cleanup_tenant
summary_add "tenant=$slug seconds=$(($(date +%s) - started))"
finish
