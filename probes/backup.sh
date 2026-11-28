#!/usr/bin/env bash
#
# Probe 2, backup: restore a backup into a scratch database and diff its
# schema and data against the live database. This is steps 1, 2 and 4a-b of
# the drill in devdocs/disaster-recovery.md; sign-in and the file download
# (4c-d) stay manual. Runbook: devdocs/alpha-exit-probes.md, "Probe 2".
#
# Usage: probes/backup.sh [--keep] [--allow-drift]
#
# With PROBE_BACKUP_FILE (a pg_dump file, as the chart's backup CronJob
# writes):
# Creates a new database on the scratch server, restores the dump into it,
# brings its schema forward with `inventario db migrate up` when the dump is
# older than the release, compares it with the live database, and drops the
# scratch database again (--keep leaves it for the manual checks). It only
# reads the live database, in read-only transactions, and never drops a
# database it did not create.
#
# With PROBE_RESTORED_DSN instead (a database the operator restored from a
# managed snapshot): compares that database with the live one and changes
# nothing in either.
#
# Data that changed between the dump and the run shows up as a difference.
# --allow-drift reports such differences without failing on them, for the
# nightly backup of an instance people use. pg_dump runs with row security
# off and stops on a table it cannot read in full, so a dump that restores
# does not silently lack rows.

PROBE_NAME=backup
# shellcheck source=probes/lib.sh
. "$(dirname "$0")/lib.sh"

keep=0
allow_drift=0
while [ $# -gt 0 ]; do
	case "$1" in
	--keep) keep=1 ;;
	--allow-drift) allow_drift=1 ;;
	-h | --help)
		sed -n '3,28p' "$0" | sed 's/^# \{0,1\}//' >&2
		exit 2
		;;
	*) die "unknown argument: $1" ;;
	esac
	shift
done

need_cmd psql awk diff sort
need_env PROBE_SOURCE_DSN
if [ -n "${PROBE_RESTORED_DSN:-}" ]; then
	from_dump=0
else
	from_dump=1
	need_cmd pg_restore
	need_env PROBE_BACKUP_FILE PROBE_SCRATCH_DSN
	[ -r "$PROBE_BACKUP_FILE" ] || die "cannot read $PROBE_BACKUP_FILE"
fi

source_role=${PROBE_SOURCE_ROLE-inventario_admin}
max_age_hours=${PROBE_MAX_BACKUP_AGE_HOURS:-36}
scratch_db=${PROBE_SCRATCH_DB:-inventario_drill_$(date +%Y%m%d%H%M%S)}
# Tables that sign-ins, these probes and the background workers write to
# without anyone editing data, and the migration bookkeeping that migrate up
# rewrites (the schema version check covers it). A difference here is
# reported, not failed.
volatile=${PROBE_VOLATILE_TABLES:-audit_logs backoffice_refresh_tokens commodity_reminder_sends commodity_scan_audits email_verifications login_events magic_link_tokens operation_slots password_resets refresh_tokens schema_migrations schema_migrations_log thumbnail_generation_jobs user_concurrency_slots weekly_digest_sends worker_control}
# Columns that change on a sign-in or a background touch; left out of the
# row checksums so a sign-in does not count as a data difference.
ignored_columns="'updated_at','last_login_at','last_used_at','last_seen_at'"

case "$scratch_db" in
*[!a-z0-9_]*) die "PROBE_SCRATCH_DB may hold only lowercase letters, digits and _" ;;
esac

# dsn_with_db DSN DB prints DSN pointing at database DB. URL-form DSNs only.
dsn_with_db() {
	local dsn=$1 db=$2 scheme rest authority query=""
	case "$dsn" in
	postgres://* | postgresql://*) ;;
	*) die "use the URL form postgres://user:password@host:port/db for the DSNs" ;;
	esac
	scheme=${dsn%%://*}
	rest=${dsn#*://}
	case "$rest" in
	*\?*) query="?${rest#*\?}" rest=${rest%%\?*} ;;
	esac
	authority=${rest%%/*}
	printf '%s://%s/%s%s\n' "$scheme" "$authority" "$db" "$query"
}

sql_scratch_admin() {
	psql -X -q -v ON_ERROR_STOP=1 -At "$PROBE_SCRATCH_DSN" -c "$1"
}
sql_scratch() {
	psql -X -q -v ON_ERROR_STOP=1 -At "$scratch_dsn" -c "$1"
}
# The live database: read-only transactions, and the role pg_dump uses so row
# security does not hide rows.
sql_source() {
	local args=(-X -q -v ON_ERROR_STOP=1 -At "$PROBE_SOURCE_DSN")
	[ -z "$source_role" ] || args+=(-c "SET ROLE $source_role")
	PGOPTIONS='-c default_transaction_read_only=on' psql "${args[@]}" -c "$1"
}

if [ "$from_dump" = 1 ]; then
	scratch_dsn=$(dsn_with_db "$PROBE_SCRATCH_DSN" "$scratch_db")
	if [ "$(url_host "$PROBE_SCRATCH_DSN" | sed 's/.*@//')" = "$(url_host "$PROBE_SOURCE_DSN" | sed 's/.*@//')" ]; then
		log "warning: the scratch server is the live server; the restore runs next to production in database $scratch_db"
	fi
else
	scratch_dsn=$PROBE_RESTORED_DSN
	[ "$scratch_dsn" != "$PROBE_SOURCE_DSN" ] || die "PROBE_RESTORED_DSN is the live database"
fi

created_db=0
drop_scratch() {
	[ "$created_db" = 1 ] || return 0
	created_db=0
	if [ "$keep" = 1 ]; then
		log "kept scratch database $scratch_db on the scratch server"
		log "drop it when done: psql \"\$PROBE_SCRATCH_DSN\" -c 'DROP DATABASE $scratch_db WITH (FORCE)'"
	elif sql_scratch_admin "DROP DATABASE \"$scratch_db\" WITH (FORCE)"; then
		log "dropped scratch database $scratch_db"
	else
		fail "could not drop scratch database $scratch_db"
	fi
}
# shellcheck disable=SC2329 # run by the EXIT trap
on_exit() {
	drop_scratch || true
	probe_cleanup_tmp
}
trap on_exit EXIT

if [ "$from_dump" = 1 ]; then
	log "pg_restore $(pg_restore --version | awk '{ print $NF }'), dump $PROBE_BACKUP_FILE ($(wc -c <"$PROBE_BACKUP_FILE" | tr -d ' ') bytes)"

	# 1. How old the backup is.
	if pg_restore --list "$PROBE_BACKUP_FILE" >"$PROBE_TMP/toc" 2>"$PROBE_TMP/toc.err"; then
		format=custom
		created_at=$(sed -n 's/^; *Archive created at //p' "$PROBE_TMP/toc" | head -n 1)
		[ -n "$created_at" ] || die "no creation time in the archive's table of contents"
		age_seconds=$(sql_scratch_admin "SELECT floor(extract(epoch FROM now() - timestamptz '$created_at'))")
	else
		format=plain
		head -c 4096 "$PROBE_BACKUP_FILE" | grep -q 'PostgreSQL database dump' ||
			die "neither a pg_dump archive nor a plain SQL dump: $(head -n 1 "$PROBE_TMP/toc.err")"
		mtime=$(stat -c %Y "$PROBE_BACKUP_FILE" 2>/dev/null || stat -f %m "$PROBE_BACKUP_FILE")
		age_seconds=$(($(date +%s) - mtime))
		created_at="file modified $(date -u -d "@$mtime" 2>/dev/null || date -u -r "$mtime")"
	fi
	age_hours=$(awk -v s="$age_seconds" 'BEGIN { printf "%.1f", s / 3600 }')
	log "backup created at $created_at, ${age_hours}h ago"
	summary_add "format=$format age=${age_hours}h"
	if awk -v s="$age_seconds" -v m="$max_age_hours" 'BEGIN { exit !(s <= m * 3600) }'; then
		pass "the backup is ${age_hours}h old (limit ${max_age_hours}h)"
	else
		fail "the backup is ${age_hours}h old, over ${max_age_hours}h: the backups have stopped"
	fi

	# 2. Restore into a new database.
	sql_scratch_admin "CREATE DATABASE \"$scratch_db\"" || die "cannot create database $scratch_db on the scratch server"
	created_db=1
	log "created scratch database $scratch_db"
	if [ -n "${PROBE_INVENTARIO_BIN:-}" ]; then
		# The schema's row security policies name the inventario_* roles; a fresh
		# server has none of them until the bootstrap creates them.
		"$PROBE_INVENTARIO_BIN" db bootstrap apply --db-dsn "$scratch_dsn" \
			${PROBE_BOOTSTRAP_USERNAME:+--username "$PROBE_BOOTSTRAP_USERNAME"} >"$PROBE_TMP/bootstrap.log" 2>&1 ||
			{
				tail -n 20 "$PROBE_TMP/bootstrap.log" >&2
				die "inventario db bootstrap apply failed on the scratch database"
			}
		log "bootstrap applied (roles and extensions)"
	fi

	restore_started=$(date +%s)
	if [ "$format" = custom ]; then
		pg_restore --exit-on-error --no-owner --no-privileges --dbname="$scratch_dsn" \
			"$PROBE_BACKUP_FILE" 2>"$PROBE_TMP/restore.err" && restored=1 || restored=0
	else
		psql -X -q -v ON_ERROR_STOP=1 "$scratch_dsn" -f "$PROBE_BACKUP_FILE" \
			>/dev/null 2>"$PROBE_TMP/restore.err" && restored=1 || restored=0
	fi
	restore_seconds=$(($(date +%s) - restore_started))
	summary_add "restore_seconds=$restore_seconds"
	if [ "$restored" = 1 ]; then
		pass "restored in ${restore_seconds}s"
	else
		head -n 20 "$PROBE_TMP/restore.err" >&2
		if grep -q 'role "inventario_' "$PROBE_TMP/restore.err"; then
			log "the scratch server lacks the inventario_* roles; set PROBE_INVENTARIO_BIN so the probe runs the bootstrap first"
		fi
		fail "the restore stopped on an error"
		finish
	fi
else
	log "comparing the restored database with the live one; check the snapshot's time in the provider's console"
	summary_add "format=snapshot"
fi

# Bring an older backup's schema forward, as the release's migrate step would.
version_query="SELECT coalesce(max(version)::text, 'none') FROM schema_migrations"
source_version=$(sql_source "$version_query")
restored_version=$(sql_scratch "$version_query")
log "schema version: live $source_version, backup $restored_version"
if [ "$restored_version" != "$source_version" ]; then
	if [ "$from_dump" = 0 ]; then
		log "the restored database is at another schema version; run 'inventario db migrate up' on it and rerun"
	elif [ -n "${PROBE_INVENTARIO_BIN:-}" ]; then
		"$PROBE_INVENTARIO_BIN" db migrate up --db-dsn "$scratch_dsn" >"$PROBE_TMP/migrate.log" 2>&1 || {
			tail -n 20 "$PROBE_TMP/migrate.log" >&2
			fail "inventario db migrate up failed on the restored backup"
			finish
		}
		restored_version=$(sql_scratch "$version_query")
		pass "migrate up brought the backup to $restored_version"
	else
		log "set PROBE_INVENTARIO_BIN to bring the backup's schema forward before comparing"
	fi
fi
summary_add "schema_version=$restored_version"

# 4a. Schema: every column, index, constraint, policy, function and trigger.
schema_query="
SELECT 'column ' || table_name || '.' || column_name || ' ' || data_type
	|| ' null=' || is_nullable || ' default=' || coalesce(column_default, '')
	FROM information_schema.columns WHERE table_schema = 'public'
UNION ALL SELECT 'index ' || indexname || ' ' || indexdef
	FROM pg_indexes WHERE schemaname = 'public'
UNION ALL SELECT 'constraint ' || conrelid::regclass || ' ' || conname || ' ' || pg_get_constraintdef(oid)
	FROM pg_constraint WHERE connamespace = 'public'::regnamespace
UNION ALL SELECT 'policy ' || tablename || ' ' || policyname || ' ' || cmd || ' '
	|| array_to_string(roles, ',') || ' ' || coalesce(qual, '') || ' ' || coalesce(with_check, '')
	FROM pg_policies WHERE schemaname = 'public'
UNION ALL SELECT 'rls ' || relname || ' ' || relrowsecurity || ' ' || relforcerowsecurity
	FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relkind IN ('r', 'p')
UNION ALL SELECT 'function ' || proname || '(' || pg_get_function_identity_arguments(oid) || ') ' || md5(prosrc)
	FROM pg_proc WHERE pronamespace = 'public'::regnamespace
UNION ALL SELECT 'trigger ' || tgrelid::regclass || ' ' || pg_get_triggerdef(oid)
	FROM pg_trigger WHERE NOT tgisinternal
	AND tgrelid IN (SELECT oid FROM pg_class WHERE relnamespace = 'public'::regnamespace)
UNION ALL SELECT 'extension ' || extname FROM pg_extension
UNION ALL SELECT 'grant ' || c.relname || ' ' || r.rolname || ' '
	|| has_table_privilege(r.oid, c.oid, 'SELECT') || has_table_privilege(r.oid, c.oid, 'INSERT')
	|| has_table_privilege(r.oid, c.oid, 'UPDATE') || has_table_privilege(r.oid, c.oid, 'DELETE')
	FROM pg_class c CROSS JOIN pg_roles r
	WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p')
	AND r.rolname IN ('inventario_app', 'inventario_background_worker', 'inventario_admin')
ORDER BY 1"
sql_source "$schema_query" >"$PROBE_TMP/schema.live"
sql_scratch "$schema_query" >"$PROBE_TMP/schema.backup"
schema_lines=$(wc -l <"$PROBE_TMP/schema.live" | tr -d ' ')
if diff -u "$PROBE_TMP/schema.live" "$PROBE_TMP/schema.backup" >"$PROBE_TMP/schema.diff"; then
	pass "schema identical ($schema_lines objects)"
	schema_diff=0
else
	schema_diff=$(grep -c '^[-+][^-+]' "$PROBE_TMP/schema.diff" || true)
	head -n 40 "$PROBE_TMP/schema.diff" >&2
	fail "schema differs in $schema_diff lines (live -, backup +)"
fi
summary_add "schema_objects=$schema_lines schema_diff=$schema_diff"

# 4b. Data: row count and a checksum of every table.
tables_query="SELECT relname FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relkind IN ('r', 'p') ORDER BY 1"
sql_source "$tables_query" >"$PROBE_TMP/tables"
table_stats() { # table_stats SQL_FUNCTION TABLE
	"$1" "SELECT count(*) || ' ' || coalesce(md5(string_agg(h, '' ORDER BY h)), '-')
		FROM (SELECT md5((to_jsonb(t) - ARRAY[$ignored_columns])::text) AS h FROM public.\"$2\" t) s"
}
is_volatile() {
	case " $volatile " in
	*" $1 "*) return 0 ;;
	esac
	return 1
}
tables=0
identical=0
drift=0
drift_volatile=0
missing=0
printf '%-36s %12s %12s  %s\n' table live backup result >"$PROBE_TMP/data.report"
while read -r table; do
	tables=$((tables + 1))
	live=$(table_stats sql_source "$table")
	backup=$(table_stats sql_scratch "$table" 2>/dev/null || echo "missing -")
	if [ "$live" = "$backup" ]; then
		identical=$((identical + 1))
		result=identical
	elif [ "${backup%% *}" = missing ]; then
		missing=$((missing + 1))
		result=MISSING
	elif is_volatile "$table"; then
		drift_volatile=$((drift_volatile + 1))
		result="differs (volatile)"
	elif [ "${live%% *}" = "${backup%% *}" ]; then
		drift=$((drift + 1))
		result="DIFFERS (same count, other content)"
	else
		drift=$((drift + 1))
		result=DIFFERS
	fi
	printf '%-36s %12s %12s  %s\n' "$table" "${live%% *}" "${backup%% *}" "$result" >>"$PROBE_TMP/data.report"
done <"$PROBE_TMP/tables"
cat "$PROBE_TMP/data.report" >&2
summary_add "tables=$tables identical=$identical drift=$drift drift_volatile=$drift_volatile missing=$missing"
[ "$missing" -eq 0 ] || fail "$missing tables are missing from the backup"
if [ "$drift" -eq 0 ]; then
	pass "every non-volatile table matches the live database"
elif [ "$allow_drift" = 1 ]; then
	log "$drift tables differ from the live database; --allow-drift reports them without failing"
else
	fail "$drift tables differ from the live database; data changed since the backup, or the backup is incomplete. Take a fresh backup while nobody edits and rerun (runbook, Probe 2)"
fi

drop_scratch
finish
