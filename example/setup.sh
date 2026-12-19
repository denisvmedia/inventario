#!/usr/bin/env bash
#
# setup.sh — one-command deployment preparer for the Inventario example stack.
#
# Generates secrets, writes .env and docker-compose.override.yaml for the
# chosen run mode (prebuilt ghcr image, or build from local source), validates
# the resulting Compose configuration, and optionally brings the stack up.
#
# Run it from anywhere; it resolves and operates in its own directory.
#
#   ./setup.sh --help
#   ./setup.sh                       # interactive
#   ./setup.sh --mode image -y       # non-interactive, prebuilt image, no start
#   ./setup.sh --mode source --start # build from source and start
#
set -euo pipefail

# ---------------------------------------------------------------------------
# Resolve script directory and operate there.
# ---------------------------------------------------------------------------
SCRIPT_SOURCE="${BASH_SOURCE[0]}"
while [ -h "$SCRIPT_SOURCE" ]; do
  dir="$(cd -P "$(dirname "$SCRIPT_SOURCE")" >/dev/null 2>&1 && pwd)"
  SCRIPT_SOURCE="$(readlink "$SCRIPT_SOURCE")"
  [[ "$SCRIPT_SOURCE" != /* ]] && SCRIPT_SOURCE="$dir/$SCRIPT_SOURCE"
done
SCRIPT_DIR="$(cd -P "$(dirname "$SCRIPT_SOURCE")" >/dev/null 2>&1 && pwd)"
cd "$SCRIPT_DIR"

ENV_FILE="$SCRIPT_DIR/.env"
OVERRIDE_FILE="$SCRIPT_DIR/docker-compose.override.yaml"
COMPOSE_FILE="$SCRIPT_DIR/docker-compose.yaml"

IMAGE_REPO="ghcr.io/denisvmedia/inventario"

# Track temp files for guaranteed cleanup on any exit (set -u safe on bash 3.2).
TMP_FILES=()
# Set to 1 while the (unauthenticated) seed endpoint is enabled on the running
# stack, so an interrupted/failed run never silently leaves it live.
SEED_ENDPOINT_LIVE=0
cleanup() {
  if [ "${#TMP_FILES[@]}" -gt 0 ]; then
    rm -f "${TMP_FILES[@]+"${TMP_FILES[@]}"}"
  fi
  if [ "${SEED_ENDPOINT_LIVE:-0}" = "1" ]; then
    err "WARNING: the seed endpoint may still be ENABLED on the running stack"
    err "(POST /api/v1/seed is unauthenticated + RLS-bypassing). Disable it with:"
    err "  ${COMPOSE[*]:-docker compose} up -d --no-build   (after re-running setup.sh, which regenerates a clean override)"
  fi
}
trap cleanup EXIT

# ---------------------------------------------------------------------------
# Colored logging (to stderr so stdout stays clean for any captured values).
# ---------------------------------------------------------------------------
if [ -t 2 ]; then
  C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'
  C_BLUE=$'\033[34m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'; C_RED=$'\033[31m'; C_CYAN=$'\033[36m'
else
  C_RESET=''; C_BOLD=''; C_BLUE=''; C_GREEN=''; C_YELLOW=''; C_RED=''; C_CYAN=''
fi

log()      { printf '%s\n' "${C_BLUE}==>${C_RESET} $*" >&2; }
section()  { printf '\n%s\n' "${C_BOLD}${C_CYAN}== $* ==${C_RESET}" >&2; }
info()     { printf '%s\n' "    $*" >&2; }
success()  { printf '%s\n' "${C_GREEN}[ok]${C_RESET} $*" >&2; }
warn()     { printf '%s\n' "${C_YELLOW}[warn]${C_RESET} $*" >&2; }
err()      { printf '%s\n' "${C_RED}[error]${C_RESET} $*" >&2; }
die()      { err "$*"; exit 1; }

# ---------------------------------------------------------------------------
# Defaults (overridable via flags).
# ---------------------------------------------------------------------------
MODE=""                       # image | source ; empty => prompt/derive
IMAGE_TAG="edge"
PORT="3333"
ADMIN_EMAIL="admin@example.com"
ADMIN_PASSWORD=""             # empty => generate
ADMIN_PASSWORD_GENERATED=0
TENANT_NAME="Default Organization"
TENANT_SLUG="default"
EPHEMERAL_SECRETS=0
START=""                      # "" => prompt ; 1 => start ; 0 => no-start
SEED=""                       # "" => prompt ; 1 => seed ; 0 => no-seed
SEEDED=0                      # 1 once demo data has been seeded this run
ASSUME_YES=0
FORCE=0
ENV_FLAGS_SUPPLIED=0          # 1 if any .env-only value flag was passed

# Back-office (platform operator) — auto-provisioned by init-data on first run.
BACKOFFICE_EMAIL="backoffice@example.com"
BACKOFFICE_NAME="Platform Admin"
BACKOFFICE_PASSWORD=""        # empty => generate
BACKOFFICE_PASSWORD_GENERATED=0
BACKOFFICE_MFA_ENFORCED="false"   # demo default: password-only login

usage() {
  cat >&2 <<EOF
${C_BOLD}Inventario deployment setup${C_RESET}

Prepares this directory for a Docker Compose deployment: generates secrets,
writes .env and docker-compose.override.yaml for the chosen run mode, validates
the configuration, and optionally starts the stack.

${C_BOLD}Usage:${C_RESET}
  ./setup.sh [options]

${C_BOLD}Options:${C_RESET}
  --mode <image|source>     Run mode. 'image' runs the prebuilt ghcr image with
                            no local compilation; 'source' builds from the local
                            repository. Default: prompt ('image' preselected);
                            with -y defaults to 'image'.
  --image-tag <tag>         Image tag for image mode (edge|latest|vX.Y.Z|sha-...).
                            Default: edge. Only meaningful in image mode.
  --port <port>             Host port to publish. Default: 3333.
  --admin-email <email>     Initial admin email. Default: admin@example.com.
  --admin-password <pw>     Initial admin password. If omitted, a strong random
                            password is generated and printed once at the end.
  --tenant-name <name>      Default organization name. Default: "Default Organization".
  --tenant-slug <slug>      Default tenant slug. Default: default.
  --backoffice-email <e>    Back-office (platform operator) email. Default: backoffice@example.com.
  --backoffice-password <p> Back-office password. If omitted, a strong random one
                            is generated and printed once at the end.
  --ephemeral-secrets       Do NOT persist the JWT and file-signing keys; leave
                            them empty so the app auto-generates throwaway keys
                            per restart (fine for local testing, not
                            production). A backup signing key already set is
                            kept; with none, a new .env leaves it empty too.
  --start                   Bring the stack up after preparing.
  --no-start                Do not start the stack (just prepare files).
                            Default: prompt; with -y defaults to --no-start.
  --seed                    After start, seed the database with demo data so the
                            app is not empty. Enables the seed endpoint only for
                            the seeding step, then disables it again. Implies --start.
  --no-seed                 Do not seed. Default: prompt when starting; no with -y.
  -y, --yes                 Non-interactive; accept all defaults.
  --force                   Overwrite existing .env/override, backing up the old
                            file to <file>.bak.<n> first. The backup signing key
                            the app uses is kept.
  -h, --help                Show this help and exit.

${C_BOLD}Examples:${C_RESET}
  ./setup.sh
  ./setup.sh --mode image -y
  ./setup.sh --mode image --image-tag latest --port 8080 --start
  ./setup.sh --mode source --admin-email me@example.com --start
EOF
}

# ---------------------------------------------------------------------------
# Argument parsing — supports both "--flag value" and "--flag=value".
# ---------------------------------------------------------------------------
parse_args() {
  while [ "$#" -gt 0 ]; do
    local arg="$1"
    local key="$arg" val="" has_val=0
    if [[ "$arg" == --*=* ]]; then
      key="${arg%%=*}"
      val="${arg#*=}"
      has_val=1
    fi
    case "$key" in
      --mode)
        if [ "$has_val" -eq 0 ]; then [ "$#" -ge 2 ] || die "Option '$key' requires a value."; val="$2"; shift; fi
        [ -n "$val" ] || die "--mode must not be empty (expected 'image' or 'source')."
        MODE="$val" ;;
      --image-tag)
        if [ "$has_val" -eq 0 ]; then [ "$#" -ge 2 ] || die "Option '$key' requires a value."; val="$2"; shift; fi
        IMAGE_TAG="$val" ;;
      --port)
        if [ "$has_val" -eq 0 ]; then [ "$#" -ge 2 ] || die "Option '$key' requires a value."; val="$2"; shift; fi
        PORT="$val"; ENV_FLAGS_SUPPLIED=1 ;;
      --admin-email)
        if [ "$has_val" -eq 0 ]; then [ "$#" -ge 2 ] || die "Option '$key' requires a value."; val="$2"; shift; fi
        ADMIN_EMAIL="$val"; ENV_FLAGS_SUPPLIED=1 ;;
      --admin-password)
        if [ "$has_val" -eq 0 ]; then [ "$#" -ge 2 ] || die "Option '$key' requires a value."; val="$2"; shift; fi
        ADMIN_PASSWORD="$val"; ENV_FLAGS_SUPPLIED=1 ;;
      --tenant-name)
        if [ "$has_val" -eq 0 ]; then [ "$#" -ge 2 ] || die "Option '$key' requires a value."; val="$2"; shift; fi
        TENANT_NAME="$val"; ENV_FLAGS_SUPPLIED=1 ;;
      --tenant-slug)
        if [ "$has_val" -eq 0 ]; then [ "$#" -ge 2 ] || die "Option '$key' requires a value."; val="$2"; shift; fi
        TENANT_SLUG="$val"; ENV_FLAGS_SUPPLIED=1 ;;
      --backoffice-email)
        if [ "$has_val" -eq 0 ]; then [ "$#" -ge 2 ] || die "Option '$key' requires a value."; val="$2"; shift; fi
        BACKOFFICE_EMAIL="$val"; ENV_FLAGS_SUPPLIED=1 ;;
      --backoffice-password)
        if [ "$has_val" -eq 0 ]; then [ "$#" -ge 2 ] || die "Option '$key' requires a value."; val="$2"; shift; fi
        BACKOFFICE_PASSWORD="$val"; ENV_FLAGS_SUPPLIED=1 ;;
      --ephemeral-secrets)
        EPHEMERAL_SECRETS=1 ;;
      --start)
        START=1 ;;
      --no-start)
        START=0 ;;
      --seed)
        SEED=1 ;;
      --no-seed)
        SEED=0 ;;
      -y|--yes)
        ASSUME_YES=1 ;;
      --force)
        FORCE=1 ;;
      -h|--help)
        usage; exit 0 ;;
      *)
        die "Unknown option: $arg (try --help)" ;;
    esac
    shift
  done
}

# ---------------------------------------------------------------------------
# Interactive prompts (skipped entirely with -y).
# ---------------------------------------------------------------------------
prompt_default() {
  # $1 = prompt text, $2 = default ; echoes the answer
  local text="$1" def="$2" ans=""
  if [ "$ASSUME_YES" -eq 1 ] || [ ! -t 0 ]; then
    printf '%s' "$def"
    return 0
  fi
  read -r -p "$text [$def]: " ans </dev/tty || ans=""
  printf '%s' "${ans:-$def}"
}

prompt_yes_no() {
  # $1 = prompt text, $2 = default (y|n) ; returns 0 for yes, 1 for no
  local text="$1" def="$2" ans=""
  if [ "$ASSUME_YES" -eq 1 ] || [ ! -t 0 ]; then
    [ "$def" = "y" ] && return 0 || return 1
  fi
  local hint="y/N"; [ "$def" = "y" ] && hint="Y/n"
  read -r -p "$text [$hint]: " ans </dev/tty || ans=""
  ans="${ans:-$def}"
  case "$ans" in
    y|Y|yes|YES|Yes) return 0 ;;
    *) return 1 ;;
  esac
}

# ---------------------------------------------------------------------------
# Preflight: docker, docker compose v2, reachable daemon.
# ---------------------------------------------------------------------------
COMPOSE=()   # filled with the working compose invocation

preflight() {
  section "Preflight"

  command -v docker >/dev/null 2>&1 || die "'docker' is not installed or not on PATH."
  success "docker found: $(docker --version 2>/dev/null || echo unknown)"

  # Prefer Compose v2 plugin ('docker compose'); fall back to legacy 'docker-compose'.
  if docker compose version >/dev/null 2>&1; then
    COMPOSE=(docker compose)
  elif command -v docker-compose >/dev/null 2>&1 && docker-compose version >/dev/null 2>&1; then
    COMPOSE=(docker-compose)
    warn "Using legacy 'docker-compose' (v1). Consider upgrading to the Compose v2 plugin."
  else
    die "Docker Compose v2 is required ('docker compose'). Neither it nor legacy 'docker-compose' was found."
  fi
  success "compose found: $("${COMPOSE[@]}" version 2>/dev/null | head -n1 || echo unknown)"

  # Daemon must be reachable.
  if ! docker info >/dev/null 2>&1; then
    die "The Docker daemon is not reachable. Start Docker and try again."
  fi
  success "Docker daemon is reachable."
}

# ---------------------------------------------------------------------------
# Secret generation: 64-hex chars. Prefer openssl; fall back to /dev/urandom.
# ---------------------------------------------------------------------------
gen_secret() {
  local s=""
  if command -v openssl >/dev/null 2>&1; then
    s="$(openssl rand -hex 32 2>/dev/null || true)"
  fi
  if [ "${#s}" -ne 64 ]; then
    s="$(LC_ALL=C tr -dc 'a-f0-9' </dev/urandom 2>/dev/null | head -c 64 || true)"
  fi
  [ "${#s}" -eq 64 ] || die "Failed to generate a 64-hex secret (no openssl and /dev/urandom unavailable)."
  printf '%s' "$s"
}

# Returns 0 only if the password has 8 to 256 characters (the length part of
# the backend's password rule, models.ValidatePassword; the server checks the
# rest when it creates the account) and .env carries it unchanged. Used in an `if` so
# `set -e` is exempt. It counts UTF-8 code points, as the server counts
# characters, by dropping continuation bytes, so the shell locale does not
# change the count. write_env stores the value unquoted, and Compose drops
# the spaces around an unquoted value and reads " #" as the start of a
# comment, so a password with either would reach the server changed.
password_meets_policy() {
  case "$1" in
    [[:space:]]*|*[[:space:]]|*[[:space:]]'#'*) return 1 ;;
  esac
  local n
  n="$(printf '%s' "$1" | LC_ALL=C tr -d '\200-\277' | wc -c)"
  n=$((n))
  [ "$n" -ge 8 ] && [ "$n" -le 256 ]
}

gen_password() {
  # Strong, shell/URL-safe alphanumeric password (no special chars that need
  # quoting) of 20 to 24 characters, which the backend's 8-to-256 rule takes.
  local p=""
  if command -v openssl >/dev/null 2>&1; then
    p="$(openssl rand -base64 24 2>/dev/null | LC_ALL=C tr -dc 'A-Za-z0-9' | head -c 24 || true)"
  fi
  if [ "${#p}" -lt 20 ]; then
    p="$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom 2>/dev/null | head -c 24 || true)"
  fi
  [ "${#p}" -ge 20 ] || die "Failed to generate an admin password."
  printf '%s' "$p"
}

# ---------------------------------------------------------------------------
# Escape '$' -> '$$' for values written into .env. Docker Compose runs its own
# ${VAR} interpolation over .env values, so an unescaped '$' is treated as a
# variable reference and would silently corrupt the value (e.g. an admin
# password). Compose un-escapes '$$' back to a literal '$' on substitution.
# ---------------------------------------------------------------------------
esc_env() {
  local s="$1"
  printf '%s' "${s//\$/\$\$}"
}

unesc_env() {
  local s="$1"
  printf '%s' "${s//\$\$/\$}"
}

# Reject newline/CR in operator-supplied values: a newline would write an extra
# KEY=value line into .env and (Compose .env is last-wins) could override a
# generated secret. esc_env neutralizes '$' but not newlines.
reject_ctrl() {
  case "$1" in
    *$'\n'*|*$'\r'*) die "$2 must not contain newline or carriage-return characters." ;;
  esac
}

# Read the last KEY=... value from the existing .env (empty if absent).
read_env_value() {
  local key="$1" line=""
  [ -f "$ENV_FILE" ] || return 0
  line="$(grep -E "^${key}=" "$ENV_FILE" 2>/dev/null | tail -n1 || true)"
  line="${line#*=}"
  line="${line%$'\r'}"                        # strip trailing CR (CRLF .env)
  line="${line#"${line%%[![:space:]]*}"}"     # strip leading whitespace
  line="${line%"${line##*[![:space:]]}"}"     # strip trailing whitespace
  printf '%s' "$line"
}

# ---------------------------------------------------------------------------
# Backup signing key. A backup imports only on a server with the key it was
# signed with, so the key outlives any one .env or override. setup.sh never
# replaces the key Compose passes to the app now, wherever it is set: .env in
# any form Compose reads, the shell, or docker-compose.override.yaml, which
# write_override is about to replace. With no key set, it takes the key the
# app printed at its last start (it prints one when none is set), so the
# backups made since then keep importing; otherwise it generates one.
# ---------------------------------------------------------------------------
BACKUP_KEY=""          # the key setup.sh writes to .env, if any
BACKUP_KEY_SOURCE=""
BACKUP_KEY_IN_ENV=0    # 1 once .env gives the app a backup key
CONFIGURED_KEY=""      # the key Compose passes to the app with the current files
ENV_KEY=""             # the same without docker-compose.override.yaml
COMPOSE_KEY=""
LOG_KEY=""
LOG_ERROR=""
RUN_OUT=""
RUN_ERR=""

# Runs a command; sets RUN_OUT to its output and RUN_ERR to the last line of
# its error output, and returns its status.
run_capture() {
  local errf status=0
  errf="$(mktemp "${TMPDIR:-/tmp}/inventario-run.XXXXXX")"
  TMP_FILES+=("$errf")
  RUN_OUT="$("$@" 2>"$errf")" || status=$?
  RUN_ERR="$(tail -n1 "$errf" 2>/dev/null || true)"
  rm -f "$errf"
  return "$status"
}

# The base file requires ADMIN_PASSWORD and BACKOFFICE_PASSWORD, which do not
# matter for the backup key. A shell value wins over .env, so supplying them
# lets Compose read a missing .env, or an old one that lacks them and that
# --force is about to replace. With ENV_FILE_ONLY=1 a BACKUP_SIGNING_KEY
# exported in the shell is left out, to see what .env itself holds.
compose_config() {
  local -a unset_key=()
  [ "${ENV_FILE_ONLY:-0}" -eq 1 ] && unset_key=(-u BACKUP_SIGNING_KEY)
  env ${unset_key[@]+"${unset_key[@]}"} ADMIN_PASSWORD=unused BACKOFFICE_PASSWORD=unused \
    "${COMPOSE[@]}" "$@" config
}

# Sets COMPOSE_KEY to the INVENTARIO_RUN_BACKUP_SIGNING_KEY of the inventario
# service in the configuration Compose resolves with the given arguments.
# Dies when Compose cannot resolve it: a guess could lose the key.
compose_backup_key() {
  local raw
  if ! run_capture compose_config "$@"; then
    err "Could not read the Compose configuration to find the backup signing key: ${RUN_ERR}"
    die "Fix the configuration and re-run. setup.sh does not guess the key, since a wrong one leaves the existing backups unimportable."
  fi
  # 'config' prints normalized YAML: two spaces per level, and environment as
  # a map, quoted where YAML needs it and with '$' written as '$$'.
  raw="$(printf '%s\n' "$RUN_OUT" | awk '
    /^[^ ]/ { in_services = ($0 ~ /^services:[[:space:]]*$/); in_app = 0; in_env = 0; next }
    in_services && /^  [^ ]/ { in_app = ($0 ~ /^  inventario:[[:space:]]*$/); in_env = 0; next }
    in_app && /^    [^ ]/ { in_env = ($0 ~ /^    environment:[[:space:]]*$/); next }
    in_env && /^      INVENTARIO_RUN_BACKUP_SIGNING_KEY:/ {
      sub(/^      INVENTARIO_RUN_BACKUP_SIGNING_KEY:[[:space:]]*/, ""); print; exit
    }')"
  case "$raw" in
    \"*\")
      raw="${raw#\"}"; raw="${raw%\"}"
      raw="${raw//\\\"/\"}"; raw="${raw//\\\\/\\}" ;;
    \'*\')
      raw="${raw#\'}"; raw="${raw%\'}"
      raw="${raw//\'\'/\'}" ;;
    null|'~')
      raw="" ;;
  esac
  COMPOSE_KEY="$(unesc_env "$raw")"
}

# The app takes 64 hex characters, or a string of exactly 32 bytes.
valid_backup_key() {
  case "$1" in
    *[!0-9a-fA-F]*) ;;
    *) [ "${#1}" -eq 64 ] && return 0 ;;
  esac
  [ "$(printf '%s' "$1" | LC_ALL=C wc -c | tr -d ' ')" -eq 32 ]
}

# Sets CONFIGURED_KEY and ENV_KEY. Dies when the override sets a key other
# than the one .env gives, since setup.sh cannot tell which one signed the
# backups, or when the app would refuse the key.
read_configured_backup_key() {
  CONFIGURED_KEY=""
  ENV_KEY=""
  [ -f "$ENV_FILE" ] || [ -f "$OVERRIDE_FILE" ] || return 0
  ENV_FILE_ONLY=1 compose_backup_key -f "$COMPOSE_FILE"
  ENV_KEY="$COMPOSE_KEY"
  compose_backup_key
  CONFIGURED_KEY="$COMPOSE_KEY"
  if [ -n "$ENV_KEY" ] && [ "$CONFIGURED_KEY" != "$ENV_KEY" ]; then
    err "docker-compose.override.yaml sets INVENTARIO_RUN_BACKUP_SIGNING_KEY to a key other than BACKUP_SIGNING_KEY in .env,"
    err "and setup.sh is about to rewrite that file. The app uses the key from the override."
    die "Put the key your backups were signed with in .env as BACKUP_SIGNING_KEY, remove the other from the override, and re-run."
  fi
  if [ -n "$CONFIGURED_KEY" ] && ! valid_backup_key "$CONFIGURED_KEY"; then
    err "The backup signing key Compose passes to the app is neither 64 hex characters nor 32 bytes,"
    err "and the app refuses to start on it."
    die "Fix it where it is set (BACKUP_SIGNING_KEY in .env, or INVENTARIO_RUN_BACKUP_SIGNING_KEY in docker-compose.override.yaml) and re-run."
  fi
}

# The app prints the key to stderr, so read both streams of the container.
container_logs() {
  docker logs "$@" 2>&1
}

# Sets LOG_KEY to the backup key the app printed at its last start, or
# LOG_ERROR to why its log could not be read. The app prints the key once,
# while it starts and before it serves anything, so only the first match
# after the last start counts: a later line may come from a request.
read_logged_backup_key() {
  local cid started count
  local pattern='s/^INVENTARIO_RUN_BACKUP_SIGNING_KEY=\([0-9a-fA-F]\{64\}\)[[:space:]]*$/\1/p'
  LOG_KEY=""
  LOG_ERROR=""
  if ! run_capture "${COMPOSE[@]}" ps -a -q inventario; then
    LOG_ERROR="'${COMPOSE[*]} ps' failed: ${RUN_ERR}"
    return 0
  fi
  cid="$(printf '%s\n' "$RUN_OUT" | head -n1)"
  if [ -z "$cid" ]; then
    LOG_ERROR="there is no inventario container"
    return 0
  fi
  if ! run_capture docker inspect -f '{{.State.StartedAt}}' "$cid"; then
    LOG_ERROR="'docker inspect' failed: ${RUN_ERR}"
    return 0
  fi
  started="$RUN_OUT"
  if ! run_capture container_logs --since "$started" "$cid"; then
    LOG_ERROR="'docker logs' failed: $(printf '%s\n' "$RUN_OUT" | tail -n1)"
    return 0
  fi
  LOG_KEY="$(printf '%s\n' "$RUN_OUT" | sed -n "$pattern" | head -n1)"
  # Each start without a key prints a new one. Another key in the whole log
  # means the backups made before the last start were signed with it.
  if run_capture container_logs "$cid"; then
    count="$(printf '%s\n' "$RUN_OUT" | sed -n "$pattern" | sort -u | grep -cvx "${LOG_KEY:-none}" || true)"
    if [ "$count" -gt 0 ]; then
      warn "The app's log holds ${count} backup key(s) from earlier starts: it made a new one at each start without a key."
      warn "Backups made before its last start were signed with one of those and import only on a server with that key."
      warn "To keep them importable, find their keys with: docker logs ${cid} 2>&1 | grep INVENTARIO_RUN_BACKUP_SIGNING_KEY="
    fi
  fi
}

# Sets BACKUP_KEY and BACKUP_KEY_SOURCE, after read_configured_backup_key.
choose_backup_key() {
  BACKUP_KEY=""
  if [ -n "$CONFIGURED_KEY" ]; then
    BACKUP_KEY="$CONFIGURED_KEY"
    if [ "$CONFIGURED_KEY" = "$ENV_KEY" ]; then
      BACKUP_KEY_SOURCE="kept the key the app uses now"
    else
      BACKUP_KEY_SOURCE="kept the key the app gets from docker-compose.override.yaml or the shell, neither of which keeps it"
    fi
    return 0
  fi
  if [ "$EPHEMERAL_SECRETS" -eq 1 ]; then
    BACKUP_KEY_SOURCE="left empty (--ephemeral-secrets), so the app makes a new key at each start"
    return 0
  fi
  if [ -f "$ENV_FILE" ]; then
    read_logged_backup_key
    if [ -n "$LOG_KEY" ]; then
      BACKUP_KEY="$LOG_KEY"
      BACKUP_KEY_SOURCE="the key the app printed at its last start, so the backups made since then keep importing"
      return 0
    fi
    if [ -n "$LOG_ERROR" ]; then
      warn "Could not read the app's logs to find the backup key it printed at its last start: ${LOG_ERROR}."
      warn "If the app ran without a backup key, it signed its backups with a key it printed to its log at each start;"
      warn "those backups do not import with the key setup.sh generates now."
    fi
  fi
  BACKUP_KEY="$(gen_secret)"
  BACKUP_KEY_SOURCE="generated, 64-hex"
}

# ---------------------------------------------------------------------------
# Back up an existing file to <file>.bak.<n> (lowest free n).
# ---------------------------------------------------------------------------
backup_file() {
  local f="$1"
  [ -e "$f" ] || return 0
  local n=1
  while [ -e "$f.bak.$n" ]; do
    n=$((n + 1))
  done
  cp -p "$f" "$f.bak.$n"
  chmod 600 "$f.bak.$n" 2>/dev/null || true
  warn "Backed up existing $(basename "$f") -> $(basename "$f").bak.$n"
}

# ---------------------------------------------------------------------------
# .env generation. Reuse an existing .env unless --force.
# ---------------------------------------------------------------------------
ENV_REUSED=0

# Self-heal for a reused .env: one from before this version has no backup key,
# so the app makes a new one at every start and the backups made before a
# restart stop importing; and a key set in docker-compose.override.yaml is
# lost when write_override replaces that file. Either way, append the key to
# .env. An empty BACKUP_SIGNING_KEY= line, which --ephemeral-secrets writes,
# stays as it is.
heal_backup_key() {
  read_configured_backup_key
  if [ -n "$ENV_KEY" ]; then
    BACKUP_KEY_IN_ENV=1
    return 0
  fi
  if [ -z "$CONFIGURED_KEY" ] && \
     grep -qE '^[[:space:]]*(export[[:space:]]+)?BACKUP_SIGNING_KEY[[:space:]]*=' "$ENV_FILE"; then
    return 0
  fi
  choose_backup_key
  [ -n "$BACKUP_KEY" ] || return 0
  {
    printf '\n# Backup signing key — added by setup.sh. Keep it: a backup imports\n'
    printf '# only on a server with the key it was signed with.\n'
    printf 'BACKUP_SIGNING_KEY=%s\n' "$(esc_env "$BACKUP_KEY")"
  } >> "$ENV_FILE"
  BACKUP_KEY_IN_ENV=1
  warn "Existing .env lacked BACKUP_SIGNING_KEY — appended one (${BACKUP_KEY_SOURCE})."
  warn "The app uses it from its next start (${COMPOSE[*]} up -d)."
}

write_env() {
  section "Environment file (.env)"

  if [ -f "$ENV_FILE" ] && [ "$FORCE" -eq 0 ]; then
    ENV_REUSED=1
    success "Existing .env found — reusing it untouched (use --force to regenerate)."
    # Self-heal: a .env from before this version lacks BACKOFFICE_PASSWORD, which
    # the base compose now requires (fail-closed). Append the back-office block so
    # `git pull && ./setup.sh` on an existing deployment doesn't fail at validate.
    if [ -z "$(read_env_value BACKOFFICE_PASSWORD)" ]; then
      local bo_pw; bo_pw="$(gen_password)"
      {
        printf '\n# Back-office (platform operator) — added by a setup.sh upgrade.\n'
        printf 'BACKOFFICE_EMAIL=%s\n' "$(esc_env "$BACKOFFICE_EMAIL")"
        printf 'BACKOFFICE_NAME=%s\n' "$(esc_env "$BACKOFFICE_NAME")"
        printf 'BACKOFFICE_PASSWORD=%s\n' "$(esc_env "$bo_pw")"
        printf 'BACKOFFICE_MFA_ENFORCED=%s\n' "$BACKOFFICE_MFA_ENFORCED"
      } >> "$ENV_FILE"
      BACKOFFICE_PASSWORD="$bo_pw"
      BACKOFFICE_PASSWORD_GENERATED=1
      warn "Existing .env lacked BACKOFFICE_PASSWORD — appended back-office settings (generated password)."
      warn "The operator is auto-created only on first init; on an already-initialized stack, see README 'Upgrading an existing deployment'."
    fi
    heal_backup_key
    info "Secrets, ports and credentials already in .env are preserved."
    return 0
  fi

  # Unlike the JWT and file-signing keys, a new backup key would leave every
  # earlier backup unimportable, so --force keeps the one the app uses, also
  # with --ephemeral-secrets. Read it before anything is backed up or replaced.
  read_configured_backup_key
  choose_backup_key

  if [ -f "$ENV_FILE" ]; then
    if [ -e "$SCRIPT_DIR/data/init-state/data-initialized" ]; then
      warn "Stack already initialized: a regenerated ADMIN_PASSWORD will NOT replace the seeded admin,"
      warn "and rotated JWT/FILE_SIGNING keys will invalidate existing sessions and signed file URLs."
    fi
    backup_file "$ENV_FILE"
  fi

  local jwt_secret file_signing_key backup_signing_key
  if [ "$EPHEMERAL_SECRETS" -eq 1 ]; then
    jwt_secret=""
    file_signing_key=""
    warn "Ephemeral secrets: JWT_SECRET and FILE_SIGNING_KEY left empty (auto-generated per restart)."
  else
    jwt_secret="$(gen_secret)"
    file_signing_key="$(gen_secret)"
    success "Generated JWT_SECRET and FILE_SIGNING_KEY (64-hex each)."
  fi
  backup_signing_key="$BACKUP_KEY"
  if [ -n "$backup_signing_key" ]; then
    BACKUP_KEY_IN_ENV=1
    success "BACKUP_SIGNING_KEY: ${BACKUP_KEY_SOURCE}."
  else
    warn "BACKUP_SIGNING_KEY: ${BACKUP_KEY_SOURCE}."
  fi

  # User-supplied values may contain '$'; escape them so Compose does not
  # interpolate them away. Generated secrets/passwords are alnum/hex (no-op).
  local env_tenant_name env_tenant_slug env_admin_email env_admin_password
  local env_bo_email env_bo_name env_bo_password
  env_tenant_name="$(esc_env "$TENANT_NAME")"
  env_tenant_slug="$(esc_env "$TENANT_SLUG")"
  env_admin_email="$(esc_env "$ADMIN_EMAIL")"
  env_admin_password="$(esc_env "$ADMIN_PASSWORD")"
  env_bo_email="$(esc_env "$BACKOFFICE_EMAIL")"
  env_bo_name="$(esc_env "$BACKOFFICE_NAME")"
  env_bo_password="$(esc_env "$BACKOFFICE_PASSWORD")"
  backup_signing_key="$(esc_env "$backup_signing_key")"

  # Default DB credentials match .env.example (fine for a single-host example).
  # Subshell with a tight umask so the secrets file is 0600 from the first byte
  # (no world-readable window before the chmod below).
  ( umask 077
  cat > "$ENV_FILE" <<EOF
# Inventario deployment environment — generated by setup.sh on $(date -u '+%Y-%m-%dT%H:%M:%SZ')
# This file is gitignored and written mode 0600. It holds CLEARTEXT secrets
# (JWT/file-signing/backup signing keys, DB and admin passwords) — keep it private.
#
# Run mode and image tag are wired through docker-compose.override.yaml.

# Application Configuration
INVENTARIO_HOST_PORT=${PORT}

# Secrets. Generate each with: openssl rand -hex 32
# Empty values cause the app to auto-generate throwaway keys per restart, which
# invalidates existing sessions and previously-signed file URLs on every restart.
JWT_SECRET=${jwt_secret}
FILE_SIGNING_KEY=${file_signing_key}
FILE_URL_EXPIRATION=15m

# Backup signing key. The app signs each backup with it and imports only a
# backup that it verifies, so keep it, and a copy of it, as long as you keep
# backups. Empty: a new key at every start, and older backups stop importing.
BACKUP_SIGNING_KEY=${backup_signing_key}

# Worker limits
MAX_CONCURRENT_EXPORTS=3
MAX_CONCURRENT_IMPORTS=1

# Thumbnail Generation Configuration
THUMBNAIL_MAX_CONCURRENT_PER_USER=5
THUMBNAIL_RATE_LIMIT_PER_MINUTE=50

# Token blacklist (Redis)
TOKEN_BLACKLIST_REDIS_URL=redis://redis:6379

# System
TZ=UTC

# Database Configuration (local defaults — fine for a single-host example)
POSTGRES_DB=inventario
POSTGRES_USER=inventario
POSTGRES_PASSWORD=inventario_password
POSTGRES_MIGRATOR_USER=inventario_migrator
POSTGRES_MIGRATOR_PASSWORD=inventario_migrator_password

# Initial Data Setup (runs only once)
DEFAULT_TENANT_NAME=${env_tenant_name}
DEFAULT_TENANT_SLUG=${env_tenant_slug}
ADMIN_EMAIL=${env_admin_email}
ADMIN_PASSWORD=${env_admin_password}
ADMIN_NAME=System Administrator

# Back-office (platform operator) — auto-provisioned on first run (/backoffice/login).
BACKOFFICE_EMAIL=${env_bo_email}
BACKOFFICE_NAME=${env_bo_name}
BACKOFFICE_PASSWORD=${env_bo_password}
BACKOFFICE_MFA_ENFORCED=${BACKOFFICE_MFA_ENFORCED}
EOF
  )

  chmod 600 "$ENV_FILE"
  success "Wrote .env (mode 0600)"
}

# ---------------------------------------------------------------------------
# Override generation. Always (re)generate for the chosen mode.
# ---------------------------------------------------------------------------
write_override() {
  section "Compose override (docker-compose.override.yaml)"

  # Render to a temp file first; only back up + replace if the content actually
  # changed, so repeated runs with identical inputs don't litter .bak.<n> files.
  # No timestamp in the body, otherwise every run would differ.
  local tmp
  tmp="$(mktemp "${TMPDIR:-/tmp}/inventario-override.XXXXXX")"
  TMP_FILES+=("$tmp")

  if [ "$MODE" = "image" ]; then
    local image_ref="${IMAGE_REPO}:${IMAGE_TAG}"
    # Image mode: for ALL FOUR inventario services, remove the build block with
    # `build: !reset null` and pin `image:`. This guarantees a plain
    # `docker compose up` can never trigger a local Node+Go compile (the build
    # key is fully removed from the resolved config, not merely emptied).
    # The main service also publishes the host port and wires the file signing key.
    cat > "$tmp" <<EOF
# Inventario Compose override — IMAGE mode — generated by setup.sh.
#
# Runs the prebuilt multi-arch image ${image_ref} with NO local compilation.
# 'build: !reset null' fully removes the build block from the resolved config so
# 'docker compose up' can never rebuild from source. Requires Compose >= v2.24.0.
#
# Re-generated by setup.sh on each run; edit setup.sh flags rather than this file.

services:
  inventario-bootstrap:
    build: !reset null
    image: ${image_ref}

  inventario-migrate:
    build: !reset null
    image: ${image_ref}

  inventario-init-data:
    build: !reset null
    image: ${image_ref}

  inventario:
    build: !reset null
    image: ${image_ref}
    # Base compose publishes NO host port; the override must add it for reachability.
    ports:
      - "\${INVENTARIO_HOST_PORT:-3333}:3333"
    environment:
      # Base compose does NOT wire the file signing key into the main service;
      # supply it from .env so signed file URLs survive restarts.
      INVENTARIO_RUN_FILE_SIGNING_KEY: \${FILE_SIGNING_KEY:-}
      INVENTARIO_RUN_FILE_URL_EXPIRATION: \${FILE_URL_EXPIRATION:-15m}
EOF
  else
    # Source mode: services keep building from the local repository. The override
    # only adds the host port mapping and the file signing key wiring.
    cat > "$tmp" <<EOF
# Inventario Compose override — SOURCE mode — generated by setup.sh.
#
# Services keep building from the local repository (base compose 'build:' blocks).
# This override only publishes the host port and wires the file signing key.
#
# Re-generated by setup.sh on each run; edit setup.sh flags rather than this file.

services:
  inventario:
    # Base compose publishes NO host port; the override must add it for reachability.
    ports:
      - "\${INVENTARIO_HOST_PORT:-3333}:3333"
    environment:
      # Base compose does NOT wire the file signing key into the main service;
      # supply it from .env so signed file URLs survive restarts.
      INVENTARIO_RUN_FILE_SIGNING_KEY: \${FILE_SIGNING_KEY:-}
      INVENTARIO_RUN_FILE_URL_EXPIRATION: \${FILE_URL_EXPIRATION:-15m}
EOF
  fi

  # Opt-in DB seeding (setup.sh --seed): enable the public, unauthenticated,
  # RLS-bypassing seed endpoint + bundled blob fixtures on the main service.
  # These lines append under the inventario service's environment: block (the
  # last block in both modes). setup.sh enables them ONLY to seed, then
  # regenerates this override WITHOUT them and recreates the container, so the
  # endpoint is OFF in the steady state.
  if [ "${SEED:-0}" = "1" ]; then
    {
      printf '      %s\n' 'INVENTARIO_RUN_ENABLE_SEED_ENDPOINT: "true"'
      printf '      %s\n' 'INVENTARIO_SEED_ALLOW_BLOB_UPLOADS: "true"'
    } >> "$tmp"
  fi

  if [ -f "$OVERRIDE_FILE" ] && cmp -s "$tmp" "$OVERRIDE_FILE"; then
    rm -f "$tmp"
    success "docker-compose.override.yaml already current (${MODE} mode) — left unchanged."
    return 0
  fi

  backup_file "$OVERRIDE_FILE"
  mv "$tmp" "$OVERRIDE_FILE"
  chmod 600 "$OVERRIDE_FILE" 2>/dev/null || true
  if [ "$MODE" = "image" ]; then
    success "Wrote docker-compose.override.yaml (image mode -> ${IMAGE_REPO}:${IMAGE_TAG})"
  else
    success "Wrote docker-compose.override.yaml (source mode)"
  fi
}

# ---------------------------------------------------------------------------
# Validate the merged Compose configuration.
# ---------------------------------------------------------------------------
validate_config() {
  section "Validate"
  local errf
  errf="$(mktemp "${TMPDIR:-/tmp}/inventario-compose.XXXXXX")"
  TMP_FILES+=("$errf")
  if "${COMPOSE[@]}" config -q 2>"$errf"; then
    success "Compose configuration is valid ('${COMPOSE[*]} config -q' exited 0)."
    rm -f "$errf"
  else
    err "Compose configuration is INVALID:"
    cat "$errf" >&2 || true
    rm -f "$errf"
    die "Aborting — fix the configuration above and re-run."
  fi
}

# ---------------------------------------------------------------------------
# Determine whether the compose 'up' supports --wait.
# ---------------------------------------------------------------------------
compose_supports_wait() {
  "${COMPOSE[@]}" up --help 2>/dev/null | grep -q -- '--wait'
}

# ---------------------------------------------------------------------------
# Pre-create host bind-mount dirs. On native Linux, Docker auto-creates missing
# bind-mount dirs as root:root, which the non-root (uid 1001) app/init container
# cannot write — init-data's `touch /app/state/data-initialized` then fails and
# aborts the whole `up`. Pre-own the inventario-owned mounts to the image user.
# ---------------------------------------------------------------------------
prepare_data_dirs() {
  # redis uses a named volume (see docker-compose.yaml), so no ./data/redis here.
  mkdir -p data/postgres data/init-state data/uploads
  if [ "$(uname -s)" = "Linux" ]; then
    if ! chown -R 1001:1001 data/init-state data/uploads 2>/dev/null; then
      warn "Could not chown data/init-state, data/uploads to uid 1001. If 'up' fails with"
      warn "permission errors on native Linux, run: sudo chown -R 1001:1001 data/init-state data/uploads"
    fi
  fi
}

# ---------------------------------------------------------------------------
# Seed demo data via the (transiently enabled) seed endpoint. The caller is
# responsible for disabling the endpoint again afterwards.
# ---------------------------------------------------------------------------
seed_database() {
  section "Seed demo data"
  local port email slug body
  port="$(unesc_env "$(read_env_value INVENTARIO_HOST_PORT)")"; port="${port:-$PORT}"
  email="$(unesc_env "$(read_env_value ADMIN_EMAIL)")"; email="${email:-$ADMIN_EMAIL}"
  slug="$(unesc_env "$(read_env_value DEFAULT_TENANT_SLUG)")"; slug="${slug:-$TENANT_SLUG}"

  if ! command -v curl >/dev/null 2>&1; then
    warn "curl not found on host; skipping seeding. Seed manually: POST http://localhost:${port}/api/v1/seed"
    return 0
  fi

  body="$(printf '{"user_email":"%s","tenant_slug":"%s"}' "$email" "$slug")"
  log "Seeding demo data into tenant '${slug}' (user ${email}) ..."
  if curl -fsS --max-time 120 -X POST "http://localhost:${port}/api/v1/seed" \
       -H 'Content-Type: application/json' -d "$body" >/dev/null 2>&1; then
    SEEDED=1
    success "Database seeded with demo data."
  else
    warn "Seed request failed. The stack is up; retry with:"
    warn "  curl -X POST http://localhost:${port}/api/v1/seed -H 'Content-Type: application/json' -d '${body}'"
  fi
}

# ---------------------------------------------------------------------------
# Start the stack.
# ---------------------------------------------------------------------------
start_stack() {
  section "Start"
  # The seed endpoint is live from the moment the seed-enabled override comes up.
  if [ "${SEED:-0}" = "1" ]; then SEED_ENDPOINT_LIVE=1; fi
  local wait_flag=()
  if compose_supports_wait; then
    wait_flag=(--wait --wait-timeout 180)
  fi

  if [ "$MODE" = "image" ]; then
    log "Pulling prebuilt image ${IMAGE_REPO}:${IMAGE_TAG} ..."
    if ! "${COMPOSE[@]}" pull; then
      die "Pull failed for ${IMAGE_REPO}:${IMAGE_TAG}. Verify the tag exists at ghcr.io (edge/latest/master/sha-*/vX.Y.Z) and is reachable; for a private tag run 'docker login ghcr.io'."
    fi
    log "Starting stack (no build) ..."
    "${COMPOSE[@]}" up -d --no-build "${wait_flag[@]+"${wait_flag[@]}"}"
  else
    log "Building from source and starting stack ..."
    "${COMPOSE[@]}" up -d --build "${wait_flag[@]+"${wait_flag[@]}"}"
  fi
  success "Stack is up."

  # Seed demo data, then disable the seed endpoint again for a secure steady state.
  if [ "${SEED:-0}" = "1" ]; then
    seed_database
    log "Disabling the seed endpoint ..."
    SEED=0
    write_override
    if ! "${COMPOSE[@]}" up -d --no-build "${wait_flag[@]+"${wait_flag[@]}"}"; then
      err "Failed to recreate the app to disable the seed endpoint."
      err "The override on disk is clean, but the RUNNING container may still expose the unauthenticated POST /api/v1/seed."
      die "Recover by re-running: ${COMPOSE[*]} up -d --no-build"
    fi
    SEED_ENDPOINT_LIVE=0
    success "Seed endpoint disabled."
  fi
}

# ---------------------------------------------------------------------------
# Final summary / next steps.
# ---------------------------------------------------------------------------
print_access_info() {
  local started="$1"   # 1 if started, 0 if not
  local compose_str="${COMPOSE[*]}"

  section "Summary"
  info "Mode:        ${MODE}"
  if [ "$MODE" = "image" ]; then
    info "Image:       ${IMAGE_REPO}:${IMAGE_TAG}"
  fi
  info "Host port:   ${PORT}"
  info "Admin email: ${ADMIN_EMAIL}"
  if [ "$ADMIN_PASSWORD_GENERATED" -eq 1 ]; then
    printf '%s\n' "    Admin password (generated, shown once): ${C_BOLD}${ADMIN_PASSWORD}${C_RESET}" >&2
  elif [ "$ENV_REUSED" -eq 1 ]; then
    info "Admin password: (unchanged — taken from existing .env)"
    info "Recover it with: grep '^ADMIN_PASSWORD=' \"$ENV_FILE\""
  else
    info "Admin password: (as supplied via --admin-password)"
  fi
  info "Backoffice:  ${BACKOFFICE_EMAIL}  (sign in at /backoffice/login)"
  if [ "$BACKOFFICE_PASSWORD_GENERATED" -eq 1 ]; then
    printf '%s\n' "    Backoffice password (generated, shown once): ${C_BOLD}${BACKOFFICE_PASSWORD}${C_RESET}" >&2
  elif [ "$ENV_REUSED" -eq 1 ]; then
    info "Backoffice password: (unchanged — grep '^BACKOFFICE_PASSWORD=' \"$ENV_FILE\")"
  else
    info "Backoffice password: (as supplied via --backoffice-password)"
  fi
  info ".env:        $ENV_FILE"
  info "override:    $OVERRIDE_FILE"
  if [ "$BACKUP_KEY_IN_ENV" -eq 1 ]; then
    info "Backup key:  BACKUP_SIGNING_KEY in .env. Store a copy with your backups:"
    info "             a backup imports only on a server with this key."
  fi

  if [ "$started" -eq 1 ]; then
    printf '\n%s\n' "${C_GREEN}${C_BOLD}Inventario is starting.${C_RESET}" >&2
    info "Web UI:    http://localhost:${PORT}"
    info "Backoffice: http://localhost:${PORT}/backoffice/login"
    info "Swagger:   http://localhost:${PORT}/swagger  (if enabled by the app build)"
    info "Readiness: http://localhost:${PORT}/readyz"
    if [ "$SEEDED" -eq 1 ]; then
      info "Demo data: seeded (the app is pre-populated)."
    fi
    printf '\n%s\n' "    Follow logs:  ${compose_str} logs -f inventario" >&2
    info "Stop:         ${compose_str} down"
    info "Stop + wipe:  ${compose_str} down -v && rm -rf ./data   (-v also clears the redis volume)"
  else
    printf '\n%s\n' "${C_GREEN}${C_BOLD}Preparation complete.${C_RESET} To start the stack, run:" >&2
    if [ "$MODE" = "image" ]; then
      printf '%s\n' "    ${C_BOLD}${compose_str} pull && ${compose_str} up -d --no-build${C_RESET}" >&2
    else
      printf '%s\n' "    ${C_BOLD}${compose_str} up -d --build${C_RESET}" >&2
    fi
    info "Then open: http://localhost:${PORT}"
    info "Validate config any time: ${compose_str} config -q"
    if [ "$ADMIN_PASSWORD_GENERATED" -eq 1 ]; then
      printf '%s\n' "${C_YELLOW}Note:${C_RESET} the generated admin password above is also stored in .env (ADMIN_PASSWORD)." >&2
    fi
  fi
}

# ---------------------------------------------------------------------------
# Main.
# ---------------------------------------------------------------------------
main() {
  parse_args "$@"

  # Operator-supplied strings must not inject extra .env lines via a newline.
  reject_ctrl "$ADMIN_PASSWORD" "--admin-password"
  reject_ctrl "$ADMIN_EMAIL" "--admin-email"
  reject_ctrl "$TENANT_NAME" "--tenant-name"
  reject_ctrl "$TENANT_SLUG" "--tenant-slug"
  reject_ctrl "$BACKOFFICE_EMAIL" "--backoffice-email"
  reject_ctrl "$BACKOFFICE_PASSWORD" "--backoffice-password"

  [ -f "$COMPOSE_FILE" ] || die "docker-compose.yaml not found in $SCRIPT_DIR — run this from the example directory."

  section "Inventario setup"
  info "Working directory: $SCRIPT_DIR"

  preflight

  # Resolve mode (prompt if not given).
  if [ -z "$MODE" ]; then
    if [ "$ASSUME_YES" -eq 1 ]; then
      MODE="image"
    else
      local choice
      choice="$(prompt_default "Run mode — 'image' (prebuilt, no compile) or 'source' (build locally)" "image")"
      MODE="$choice"
    fi
  fi
  case "$MODE" in
    image|source) ;;
    *) die "Invalid --mode '$MODE' (expected 'image' or 'source')." ;;
  esac

  # Interactive refinement of common settings (skipped with -y).
  if [ "$ASSUME_YES" -eq 0 ] && [ -t 0 ]; then
    if [ "$MODE" = "image" ]; then
      IMAGE_TAG="$(prompt_default "Image tag" "$IMAGE_TAG")"
    fi
    PORT="$(prompt_default "Host port" "$PORT")"
    ADMIN_EMAIL="$(prompt_default "Admin email" "$ADMIN_EMAIL")"
  fi

  # Basic validation of port.
  case "$PORT" in
    ''|*[!0-9]*) die "Invalid --port '$PORT' (must be numeric)." ;;
  esac
  if [ "$PORT" -lt 1 ] || [ "$PORT" -gt 65535 ]; then
    die "Invalid --port '$PORT' (must be 1-65535)."
  fi

  # Validate the image tag (image mode only) for a clear message before we write.
  if [ "$MODE" = "image" ]; then
    case "$IMAGE_TAG" in
      '') die "--image-tag must not be empty." ;;
      *[!A-Za-z0-9._-]*) die "Invalid --image-tag '$IMAGE_TAG' (allowed: letters, digits, '.', '_', '-')." ;;
    esac
  fi

  # Image mode's 'build: !reset null' needs Docker Compose >= v2.24.4. Reject an
  # older / legacy v1 Compose up front, instead of failing later in validate_config
  # with an opaque YAML merge error.
  if [ "$MODE" = "image" ]; then
    local cver rest cmaj cmin cpat cnum
    cver="$("${COMPOSE[@]}" version --short 2>/dev/null | tr -dc '0-9.')"
    cmaj="${cver%%.*}"; rest="${cver#*.}"
    cmin="${rest%%.*}"; cpat="${rest#*.}"; cpat="${cpat%%.*}"
    case "${cmaj:-x}" in
      ''|*[!0-9]*)
        warn "Could not parse the Docker Compose version; image mode needs >= v2.24.4 for 'build: !reset null'." ;;
      *)
        cnum=$(( cmaj * 1000000 + ${cmin:-0} * 1000 + ${cpat:-0} ))
        if [ "$cnum" -lt 2024004 ]; then
          die "Image mode needs Docker Compose >= v2.24.4 (for 'build: !reset null'); found v${cmaj}.${cmin:-0}.${cpat:-0}. Use --mode source, or upgrade Compose."
        fi ;;
    esac
  fi

  # Resolve admin password (generate if omitted) — only matters when we (re)write .env.
  local will_write_env=0
  if [ ! -f "$ENV_FILE" ] || [ "$FORCE" -eq 1 ]; then
    will_write_env=1
  fi
  if [ "$will_write_env" -eq 1 ]; then
    # Fail fast on a weak supplied password instead of aborting later in init-data.
    if [ -z "$ADMIN_PASSWORD" ]; then
      ADMIN_PASSWORD="$(gen_password)"
      ADMIN_PASSWORD_GENERATED=1
    elif ! password_meets_policy "$ADMIN_PASSWORD"; then
      die "--admin-password must have 8 to 256 characters, with no space at either end and no space before '#' (.env would change it)."
    fi
    if [ -z "$BACKOFFICE_PASSWORD" ]; then
      BACKOFFICE_PASSWORD="$(gen_password)"
      BACKOFFICE_PASSWORD_GENERATED=1
    elif ! password_meets_policy "$BACKOFFICE_PASSWORD"; then
      die "--backoffice-password must have 8 to 256 characters, with no space at either end and no space before '#' (.env would change it)."
    fi
  fi

  write_env

  # When an existing .env is reused, .env-only flags (port/admin/tenant) are NOT
  # applied. Report the values actually in effect and warn if flags were passed.
  if [ "$ENV_REUSED" -eq 1 ]; then
    local eff_port eff_email eff_bo_email
    eff_port="$(unesc_env "$(read_env_value INVENTARIO_HOST_PORT)")"
    eff_email="$(unesc_env "$(read_env_value ADMIN_EMAIL)")"
    eff_bo_email="$(unesc_env "$(read_env_value BACKOFFICE_EMAIL)")"
    [ -n "$eff_port" ] && PORT="$eff_port"
    [ -n "$eff_email" ] && ADMIN_EMAIL="$eff_email"
    [ -n "$eff_bo_email" ] && BACKOFFICE_EMAIL="$eff_bo_email"
    if [ "$ENV_FLAGS_SUPPLIED" -eq 1 ]; then
      warn "Existing .env reused — --port/--admin-email/--admin-password/--tenant-* were ignored. Re-run with --force to apply them."
    fi
  fi

  # Resolve start + seed decisions BEFORE writing the override (seeding adds env
  # to it). --seed implies starting unless --no-start was explicit.
  if [ "${SEED:-}" = "1" ] && [ -z "$START" ]; then
    START=1
  fi
  if [ -z "$START" ]; then
    if [ "$ASSUME_YES" -eq 1 ]; then
      START=0
    elif prompt_yes_no "Start the stack now?" "n"; then
      START=1
    else
      START=0
    fi
  fi
  # Seeding only makes sense once the app is running.
  if [ -z "$SEED" ]; then
    if [ "$START" -eq 1 ] && [ "$ASSUME_YES" -eq 0 ] && \
       prompt_yes_no "Seed the database with demo data (so it is not empty)?" "n"; then
      SEED=1
    else
      SEED=0
    fi
  fi
  if [ "$SEED" -eq 1 ] && [ "$START" -ne 1 ]; then
    warn "--seed requires starting the stack; skipping seeding (start it, then re-run with --seed)."
    SEED=0
  fi

  write_override
  validate_config
  prepare_data_dirs

  if [ "$START" -eq 1 ]; then
    start_stack
    print_access_info 1
  else
    print_access_info 0
  fi

  success "Done."
}

main "$@"
